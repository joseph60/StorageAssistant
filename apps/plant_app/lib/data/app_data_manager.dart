import 'package:storage_core/storage_core.dart' show DataManager, PresetDomains;
import '../services/media_service.dart';

/// app 侧数据门面：在 storage_core 的 [DataManager]（NFC/容器/物品/类别/备份）之上，
/// 补全依赖 Flutter 的媒体能力（拍照/选图/视频压缩/孤儿清理/存储用量）。
///
/// 页面统一 `final DataManager dm = AppDataManager();` 使用。
///
/// **本 app 是纯养花 app**：`activeDomains` 默认 `{PresetDomains.plant}`，
/// 所有"列出物品/容器"的查询自动按 plant 域过滤——收纳 app 的 storage 域物品
/// 不会出现在这里（逻辑隔离）。传 `activeDomains: null` 可显式放开（不隔离）。
class AppDataManager extends DataManager {
  AppDataManager({Set<String>? activeDomains})
      : super(activeDomains: activeDomains ?? {PresetDomains.plant});

  final MediaService _media = MediaService();

  MediaService get mediaService => _media;

  // ── 媒体 ─────────────────────────────────────────────────────────────────

  Future<dynamic> pickImage(dynamic source) => _media.pickImage(source);
  Future<dynamic> pickVideo(dynamic source) => _media.pickVideo(source);

  Future<int> cleanOrphanedMedia() async {
    final usedPaths = await getUsedMediaPaths();
    return _media.cleanOrphanedMedia(usedPaths);
  }

  Future<int> getMediaStorageSize() => _media.getMediaStorageSize();

  String formatFileSize(int bytes) => _media.formatFileSize(bytes);

  // ── 容器附图 ──────────────────────────────────────────────────────────────

  /// 从相册选图并压缩到 25% 存本地，返回本地路径；取消/失败返回 null。
  Future<String?> pickContainerCover() => _media.pickAndCompressImage(0.25);

  /// 删除一张本地附图（换图/删图时清理旧文件）。
  Future<void> deleteContainerCover(String? path) => _media.deleteFile(path);

  /// 清全部数据 = 清 DB 表 + 清孤儿媒体文件（媒体部分 app 侧负责）
  Future<void> clearAllData() async {
    await clearAllTables();
    await cleanOrphanedMedia();
  }
}
