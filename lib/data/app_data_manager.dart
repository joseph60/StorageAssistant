import 'package:storage_core/storage_core.dart' show DataManager;
import '../services/media_service.dart';

/// app 侧数据门面：在 storage_core 的 [DataManager]（NFC/容器/物品/类别/备份）之上，
/// 补全依赖 Flutter 的媒体能力（拍照/选图/视频压缩/孤儿清理/存储用量）。
///
/// 页面统一 `final DataManager dm = AppDataManager();` 使用。
///
/// [activeDomains]：本 app 启用的业务模块集合（"激活域"）。
/// - 收纳+养花组合 app（当前）：传 `{PresetDomains.plant, PresetDomains.storage}`
/// - 纯养花 app（未来 flavor）：传 `{PresetDomains.plant}`
/// - 纯收纳 app：传 `{PresetDomains.storage}`
/// 缺省 = 全部模块（不隔离，等价于旧行为）。所有"列出物品/容器"的查询自动按此过滤。
class AppDataManager extends DataManager {
  AppDataManager({super.activeDomains});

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
