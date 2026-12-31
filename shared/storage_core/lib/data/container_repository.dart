import '../../domain/models/container.dart';
import '../../services/database_service.dart';

/// 容器仓储：封装 DatabaseService 的 container 相关操作。
class ContainerRepository {
  final DatabaseService _db;
  ContainerRepository(this._db);

  Future<Container> upsert(String rawId, String name,
      {DateTime? createdAt,
      DateTime? lastAccessAt,
      String? location,
      String? coverImagePath,
      bool clearLocation = false,
      bool clearCover = false}) async {
    final now = DateTime.now();
    final existing = await _db.getContainerByRawId(rawId);
    final container = existing != null
        ? existing.copyWith(
            name: name,
            location: location,
            clearLocation: clearLocation,
            coverImagePath: coverImagePath,
            clearCover: clearCover,
            lastAccessAt: now)
        : Container(
            identity: DeviceIdentity(rawId: rawId, channel: DeviceChannel.nfc),
            name: name,
            location: location,
            coverImagePath: coverImagePath,
            createdAt: createdAt ?? now,
            lastAccessAt: lastAccessAt ?? now,
          );
    existing != null
        ? await _db.updateContainer(container)
        : await _db.insertContainer(container);
    return container;
  }

  Future<Container?> getByRawId(String rawId) =>
      _db.getContainerByRawId(rawId);

  Future<List<Container>> getAll({Set<String>? domains}) =>
      _db.getAllContainers(domains: domains);

  Future<void> rename(String rawId, String newName) async {
    final c = await _db.getContainerByRawId(rawId);
    if (c != null) {
      await _db.updateContainer(c.copyWith(name: newName));
    }
  }

  /// 更新容器（名称 / 位置 / 附图）。传 null 的字段保持原值；
  /// 用 [clearLocation]/[clearCover] 显式清空。
  Future<Container?> update(String rawId,
      {String? name,
      String? location,
      bool clearLocation = false,
      String? coverImagePath,
      bool clearCover = false}) async {
    final c = await _db.getContainerByRawId(rawId);
    if (c == null) return null;
    final updated = c.copyWith(
      name: name,
      location: location,
      clearLocation: clearLocation,
      coverImagePath: coverImagePath,
      clearCover: clearCover,
      lastAccessAt: DateTime.now(),
    );
    await _db.updateContainer(updated);
    return updated;
  }

  Future<void> delete(String rawId) => _db.deleteContainer(rawId);

  /// 锁定 / 解锁容器类型（细粒度类别）。[categoryId] 传 null 即解锁。
  Future<void> setCategoryId(String rawId, String? categoryId) =>
      _db.setContainerCategory(rawId, categoryId);

  /// 锁定 / 解锁容器业务模块（粗粒度 domain）。[domain] 传 null 即解锁。
  Future<void> setDomain(String rawId, String? domain) async {
    final c = await _db.getContainerByRawId(rawId);
    if (c == null) return;
    final updated = c.copyWith(
      domain: domain,
      clearDomain: domain == null,
      lastAccessAt: DateTime.now(),
    );
    await _db.updateContainer(updated);
  }
}
