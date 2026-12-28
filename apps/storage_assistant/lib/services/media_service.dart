import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;
import 'package:video_compress/video_compress.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import '../models/media_record.dart';

enum MediaSource { camera, gallery }

enum CameraMode { photo, video }

class MediaService {
  static final MediaService _instance = MediaService._internal();
  factory MediaService() => _instance;
  MediaService._internal();

  final ImagePicker _imagePicker = ImagePicker();
  final Uuid _uuid = const Uuid();
  GlobalKey<NavigatorState>? navigatorKey;

  /// 原生相册选择 channel（MainActivity 端实现）。
  /// 用 EXTRA_INITIAL_URI 预设文档选择器初始位置为"媒体图片"，使华为 documentsui
  /// 直接落"图库"标签；原生端已用 AtomicBoolean 防 onActivityResult 二次派发，
  /// 不会再触发 MethodChannel.Result "Reply already submitted" 崩溃。
  static const MethodChannel _pickChannel =
      MethodChannel('com.example/storage_assistant/pick_image');

  Future<String> get _mediaDirectory async {
    final appDir = await getApplicationDocumentsDirectory();
    return appDir.path;
  }

  Future<String> _getImageDirectory() async {
    final mediaDir = await _mediaDirectory;
    final imageDir = Directory('$mediaDir/images');
    if (!await imageDir.exists()) {
      await imageDir.create(recursive: true);
    }
    return imageDir.path;
  }

  Future<String> _getVideoDirectory() async {
    final mediaDir = await _mediaDirectory;
    final videoDir = Directory('$mediaDir/videos');
    if (!await videoDir.exists()) {
      await videoDir.create(recursive: true);
    }
    return videoDir.path;
  }

  Future<String> _getThumbnailDirectory() async {
    final mediaDir = await _mediaDirectory;
    final thumbDir = Directory('$mediaDir/thumbnails');
    if (!await thumbDir.exists()) {
      await thumbDir.create(recursive: true);
    }
    return thumbDir.path;
  }

  Future<String> _generateUuidFileName(String extension) async {
    return '${_uuid.v4()}.$extension';
  }

  Future<MediaRecord?> pickImage(MediaSource source) async {
    try {
      final String? pickedPath;
      if (source == MediaSource.camera) {
        final pickedFile = await _imagePicker.pickImage(
          source: ImageSource.camera,
          imageQuality: 80,
          maxWidth: 1920,
          maxHeight: 1080,
        );
        pickedPath = pickedFile?.path;
      } else {
        // 相册：走原生 channel（ACTION_PICK 直达系统图库，绕开华为 documentsui
        // 落"下载内容"的坑），原生不可用时回退 image_picker。
        pickedPath = await _pickFromNativeOrFallback();
      }

      if (pickedPath == null) return null;

      return await saveImage(pickedPath);
    } catch (e) {
      return null;
    }
  }

  /// 相册选图：优先原生 channel（API 33+ 系统 PhotoPicker，API 31/32 ACTION_PICK
  /// 直达图库；均绕开 documentsui 的"下载内容"入口），原生不可用时回退 image_picker。
  /// 取消→null。
  Future<String?> _pickFromNativeOrFallback() async {
    try {
      final nativePath = await _pickFromNativeGallery();
      // nativePath==null 是用户取消（原生端已区分取消 vs 选图，取消不回退避免二次弹）
      if (nativePath != null) return nativePath;
      return null;
    } on MissingPluginException {
      // 原生 channel 不存在（如 iOS / Web）→ 回退 image_picker
      return _pickFromImagePicker();
    }
  }

  Future<MediaRecord?> pickVideo(MediaSource source) async {
    try {
      final XFile? pickedFile = await _imagePicker.pickVideo(
        source: source == MediaSource.camera
            ? ImageSource.camera
            : ImageSource.gallery,
        maxDuration: const Duration(minutes: 2),
      );

      if (pickedFile == null) return null;

      return await saveVideo(pickedFile.path);
    } catch (e) {
      return null;
    }
  }

  Future<({String? imagePath, String? videoPath})?> pickMedia() async {
    if (navigatorKey?.currentContext == null) return null;

    final result = await showDialog<_MediaPickResult>(
      context: navigatorKey!.currentContext!,
      builder: (context) => const _MediaPickDialog(),
    );

    if (result == null) return null;

    String? imagePath;
    String? videoPath;

    if (result.source == _MediaSource.galleryImage) {
      final media = await pickImage(MediaSource.gallery);
      imagePath = media?.filePath;
    } else if (result.source == _MediaSource.galleryVideo) {
      final media = await pickVideo(MediaSource.gallery);
      videoPath = media?.filePath;
    } else if (result.source == _MediaSource.cameraPhoto) {
      final media = await pickImage(MediaSource.camera);
      imagePath = media?.filePath;
    } else if (result.source == _MediaSource.cameraVideo) {
      final media = await pickVideo(MediaSource.camera);
      videoPath = media?.filePath;
    }

    if (imagePath == null && videoPath == null) return null;

    return (imagePath: imagePath, videoPath: videoPath);
  }

  Future<MediaRecord?> saveImage(String sourcePath) async {
    try {
      final imageDir = await _getImageDirectory();
      final uuidFileName = await _generateUuidFileName('jpg');
      final destPath = '$imageDir/$uuidFileName';

      final sourceFile = File(sourcePath);
      final bytes = await sourceFile.readAsBytes();

      final image = img.decodeImage(bytes);
      if (image == null) return null;

      final resized = img.copyResize(image, width: 1024);
      final compressed = img.encodeJpg(resized, quality: 80);

      await File(destPath).writeAsBytes(compressed);

      return MediaRecord(
        id: uuidFileName.split('.').first,
        filePath: destPath,
        type: MediaType.image,
        createdAt: DateTime.now(),
      );
    } catch (e) {
      return null;
    }
  }

  /// 从相册选一张图，缩放到原图的 [scale]（默认 0.25 = 25%）后存本地。
  /// 用于容器附图等"小图"场景。返回存好的本地文件路径（MediaRecord.filePath），
  /// 选图取消或失败返回 null。
  ///
  /// 选图走 `_pickFromNativeOrFallback`（原生 channel 直达图库，回退 image_picker），
  /// 与物品附图选图同一条路，保证两处都直达相册而非"下载内容"。
  Future<String?> pickAndCompressImage(double scale) async {
    final sourcePath = await _pickFromNativeOrFallback();
    if (sourcePath == null) return null;

    try {
      final imageDir = await _getImageDirectory();
      final fileName = await _generateUuidFileName('jpg');
      final destPath = '$imageDir/$fileName';

      final bytes = await File(sourcePath).readAsBytes();
      final image = img.decodeImage(bytes);
      if (image == null) return null;

      final newW = (image.width * scale).round().clamp(1, 4096);
      final newH = (image.height * scale).round().clamp(1, 4096);
      final scaled = img.copyResize(image, width: newW, height: newH);
      final compressed = img.encodeJpg(scaled, quality: 80);

      await File(destPath).writeAsBytes(compressed);
      return destPath;
    } catch (e) {
      return null;
    }
  }

  /// 原生相册选图（MainActivity MethodChannel，EXTRA_INITIAL_URI 预设图库）。
  /// 选中→本地文件路径；取消→null；channel 不存在→抛 MissingPluginException。
  Future<String?> _pickFromNativeGallery() async {
    return await _pickChannel.invokeMethod<String>('pickFromGallery');
  }

  /// 回退：image_picker 选图（华为上可能进"下载内容"，但能选到图）。
  Future<String?> _pickFromImagePicker() async {
    try {
      final picked = await _imagePicker.pickImage(source: ImageSource.gallery);
      return picked?.path;
    } catch (_) {
      return null;
    }
  }

  /// 删除一个本地媒体文件（容器换图/删图时清理旧附图）。
  Future<void> deleteFile(String? path) async {
    if (path == null) return;
    try {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }

  Future<MediaRecord?> saveVideo(String sourcePath) async {
    try {
      final videoDir = await _getVideoDirectory();
      final uuidFileName = await _generateUuidFileName('mp4');
      final destPath = '$videoDir/$uuidFileName';

      MediaRecord? record;

      try {
        final info = await VideoCompress.compressVideo(
          sourcePath,
          quality: VideoQuality.MediumQuality,
          deleteOrigin: false,
          includeAudio: true,
        );

        if (info != null && info.file != null) {
          // 压缩成功：用压缩后的文件作为最终视频
          await info.file!.copy(destPath);

          String? thumbnailPath;
          final thumbnailDir = await _getThumbnailDirectory();
          final thumbFileName = await _generateUuidFileName('jpg');
          thumbnailPath = '$thumbnailDir/$thumbFileName';

          final thumbnail = await VideoThumbnail.thumbnailFile(
            video: destPath,
            thumbnailPath: thumbnailDir,
            imageFormat: ImageFormat.JPEG,
            maxHeight: 200,
            quality: 75,
          );

          if (thumbnail != null) {
            await File(thumbnail).copy(thumbnailPath);
            await File(thumbnail).delete();
          }

          record = MediaRecord(
            id: uuidFileName.split('.').first,
            filePath: destPath,
            type: MediaType.video,
            thumbnailPath: thumbnailPath,
            createdAt: DateTime.now(),
          );
        } else {
          // 压缩失败但源文件存在：回退为直接复制原文件，
          // 保证用户至少保留一份可播放的视频
          final sourceFile = File(sourcePath);
          if (await sourceFile.exists()) {
            await sourceFile.copy(destPath);
            record = MediaRecord(
              id: uuidFileName.split('.').first,
              filePath: destPath,
              type: MediaType.video,
              createdAt: DateTime.now(),
            );
          }
        }
      } catch (_) {
        // 压缩过程抛异常时同样回退复制原文件
        final sourceFile = File(sourcePath);
        if (await sourceFile.exists()) {
          await sourceFile.copy(destPath);
          record = MediaRecord(
            id: uuidFileName.split('.').first,
            filePath: destPath,
            type: MediaType.video,
            createdAt: DateTime.now(),
          );
        }
      }

      return record;
    } catch (e) {
      return null;
    }
  }

  Future<bool> deleteMediaFile(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
      }
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<bool> deleteMediaWithThumbnail(MediaRecord media) async {
    try {
      await deleteMediaFile(media.filePath);
      if (media.thumbnailPath != null) {
        await deleteMediaFile(media.thumbnailPath!);
      }
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<int> cleanOrphanedMedia(List<String> usedPaths) async {
    try {
      int deletedCount = 0;

      final imageDir = await _getImageDirectory();
      final imageDirectory = Directory(imageDir);
      if (await imageDirectory.exists()) {
        await for (var entity in imageDirectory.list()) {
          if (entity is File && !usedPaths.contains(entity.path)) {
            await entity.delete();
            deletedCount++;
          }
        }
      }

      final videoDir = await _getVideoDirectory();
      final videoDirectory = Directory(videoDir);
      if (await videoDirectory.exists()) {
        await for (var entity in videoDirectory.list()) {
          if (entity is File && !usedPaths.contains(entity.path)) {
            await entity.delete();
            deletedCount++;
          }
        }
      }

      final thumbDir = await _getThumbnailDirectory();
      final thumbDirectory = Directory(thumbDir);
      if (await thumbDirectory.exists()) {
        await for (var entity in thumbDirectory.list()) {
          if (entity is File && !usedPaths.contains(entity.path)) {
            await entity.delete();
            deletedCount++;
          }
        }
      }

      return deletedCount;
    } catch (e) {
      return 0;
    }
  }

  Future<int> getMediaStorageSize() async {
    try {
      int totalSize = 0;

      final dirs = [
        await _getImageDirectory(),
        await _getVideoDirectory(),
        await _getThumbnailDirectory(),
      ];

      for (var dirPath in dirs) {
        final dir = Directory(dirPath);
        if (await dir.exists()) {
          await for (var entity in dir.list()) {
            if (entity is File) {
              totalSize += await entity.length();
            }
          }
        }
      }

      return totalSize;
    } catch (e) {
      return 0;
    }
  }

  String formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}

enum _MediaSource { galleryImage, galleryVideo, cameraPhoto, cameraVideo }

class _MediaPickResult {
  final _MediaSource source;
  _MediaPickResult(this.source);
}

class _MediaPickDialog extends StatefulWidget {
  const _MediaPickDialog();

  @override
  State<_MediaPickDialog> createState() => _MediaPickDialogState();
}

class _MediaPickDialogState extends State<_MediaPickDialog> {
  CameraMode _cameraMode = CameraMode.photo;

  void _toggleCameraMode() {
    setState(() {
      _cameraMode =
          _cameraMode == CameraMode.photo ? CameraMode.video : CameraMode.photo;
    });
  }

  void _takePhoto() async {
    final result = _MediaPickResult(_MediaSource.cameraPhoto);
    if (mounted) {
      Navigator.pop(context, result);
    }
  }

  void _startVideoRecording() async {
    final result = _MediaPickResult(_MediaSource.cameraVideo);
    if (mounted) {
      Navigator.pop(context, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('请选择'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: const Text('从相册选择'),
            onTap: () async {
              final source = await showDialog<_MediaPickResult>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('请选择'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListTile(
                        leading: const Icon(Icons.image),
                        title: const Text('图片'),
                        onTap: () => Navigator.pop(context,
                            _MediaPickResult(_MediaSource.galleryImage)),
                      ),
                      ListTile(
                        leading: const Icon(Icons.videocam),
                        title: const Text('视频'),
                        onTap: () => Navigator.pop(context,
                            _MediaPickResult(_MediaSource.galleryVideo)),
                      ),
                    ],
                  ),
                ),
              );
              if (source != null && mounted) {
                Navigator.pop(context, source);
              }
            },
          ),
          const Divider(),
          Column(
            children: [
              ToggleButtons(
                borderRadius: BorderRadius.circular(8),
                selectedColor: Colors.white,
                fillColor: Colors.blue,
                color: Colors.grey,
                onPressed: (index) {
                  setState(() {
                    _cameraMode =
                        index == 0 ? CameraMode.photo : CameraMode.video;
                  });
                },
                isSelected: [
                  _cameraMode == CameraMode.photo,
                  _cameraMode == CameraMode.video,
                ],
                children: const [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        Icon(Icons.camera_alt, size: 18),
                        SizedBox(width: 4),
                        Text('拍照'),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        Icon(Icons.videocam, size: 18),
                        SizedBox(width: 4),
                        Text('录像'),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              GestureDetector(
                onTap: () {
                  if (_cameraMode == CameraMode.photo) {
                    _takePhoto();
                  } else {
                    _startVideoRecording();
                  }
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(vertical: 12, horizontal: 24),
                  decoration: BoxDecoration(
                    color: _cameraMode == CameraMode.photo
                        ? Colors.orange
                        : Colors.red,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _cameraMode == CameraMode.photo
                            ? Icons.camera_alt
                            : Icons.videocam,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _cameraMode == CameraMode.photo ? '点击拍照' : '点击录像',
                        style:
                            const TextStyle(color: Colors.white, fontSize: 14),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
