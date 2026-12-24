import 'package:uuid/uuid.dart';
import '../../domain/models/item.dart';
import '../../domain/models/item_event.dart';
import '../../domain/models/container.dart';
import '../../services/database_service.dart';

/// 物品仓储：CRUD + 查询。
class ItemRepository {
  final DatabaseService _db;
  final Uuid _uuid = const Uuid();
  ItemRepository(this._db);

  Future<Item> create({
    required String containerId,
    required String name,
    String? imagePath,
    String? videoPath,
    String? remark,
    String? categoryId,
    Map<String, dynamic> attrValues = const {},
    DateTime? expireDate,
    String? domain,
  }) async {
    // items 表外键指向 containers(rawId) 且开启 PRAGMA foreign_keys，
    // 插入前确保容器存在（幂等），与旧 DataManager.createItem 的
    // "tag 不存在则建默认 tag" 行为保持一致。
    if (await _db.getContainerByRawId(containerId) == null) {
      final now = DateTime.now();
      await _db.insertContainer(Container(
        identity: DeviceIdentity(rawId: containerId, channel: DeviceChannel.nfc),
        name: '未命名容器',
        createdAt: now,
        lastAccessAt: now,
      ));
    }

    final now = DateTime.now();
    final item = Item(
      id: _uuid.v4(),
      containerId: containerId,
      name: name,
      imagePath: imagePath,
      videoPath: videoPath,
      remark: remark,
      categoryId: categoryId,
      attrValues: attrValues,
      expireDate: expireDate,
      domain: domain,
      createdAt: now,
      updatedAt: now,
    );
    await _db.insertItem(item);
    // 记录 create 事件
    await _db.insertItemEvent(ItemEvent(
      id: _uuid.v4(),
      itemId: item.id!,
      type: ItemEventType.create,
      detail: '创建物品「$name」',
      containerTo: containerId,
      occurredAt: now,
    ));
    return item;
  }

  Future<Item?> getById(String id) => _db.getItemById(id);

  Future<List<Item>> getByContainer(
    String containerId, {
    Set<String>? domains,
  }) =>
      _db.getItemsByContainerId(containerId, domains: domains);

  Future<List<Item>> getByCategory(
    String categoryId, {
    Set<String>? domains,
  }) =>
      _db.getItemsByCategory(categoryId, domains: domains);

  Future<List<Item>> getAll({Set<String>? domains}) => _db.getAllItems(domains: domains);

  Future<List<Item>> search({
    String? nameLike,
    String? categoryId,
    String? containerId,
    Set<String>? domains,
  }) =>
      _db.searchItems(
        nameLike: nameLike,
        categoryId: categoryId,
        containerId: containerId,
        domains: domains,
      );

  Future<Item> update(Item item) async {
    final updated = item.copyWith(updatedAt: DateTime.now());
    await _db.updateItem(updated);
    // 记录 edit 事件
    await _db.insertItemEvent(ItemEvent(
      id: _uuid.v4(),
      itemId: updated.id!,
      type: ItemEventType.edit,
      detail: '修改物品「${updated.name}」',
      occurredAt: DateTime.now(),
    ));
    return updated;
  }

  Future<void> delete(String id) async {
    final item = await _db.getItemById(id);
    if (item != null) {
      // item_events 无外键 CASCADE，物品删除后 delete 事件保留（审计日志）
      await _db.insertItemEvent(ItemEvent(
        id: _uuid.v4(),
        itemId: id,
        type: ItemEventType.delete,
        detail: '删除物品「${item.name}」',
        containerFrom: item.containerId,
        occurredAt: DateTime.now(),
      ));
      await _db.deleteItem(id);
    }
  }

  /// 批量删除容器下所有物品（"清空"按钮）。逐个删以保留 delete 事件日志。
  Future<void> deleteAllInContainer(String containerId) async {
    final items = await getByContainer(containerId);
    for (final item in items) {
      await delete(item.id!);
    }
  }

  /// 移动物品到新容器（记录 move 事件）
  Future<void> moveItem(String itemId, String fromContainerId,
      String toContainerId) async {
    final item = await _db.getItemById(itemId);
    if (item == null) return;
    await _db.updateItem(item.copyWith(
      containerId: toContainerId,
      updatedAt: DateTime.now(),
    ));
    await _db.insertItemEvent(ItemEvent(
      id: _uuid.v4(),
      itemId: itemId,
      type: ItemEventType.move,
      detail: '物品「${item.name}」从容器 $fromContainerId 移至 $toContainerId',
      containerFrom: fromContainerId,
      containerTo: toContainerId,
      occurredAt: DateTime.now(),
    ));
  }

  Future<List<ItemEvent>> getHistory(String itemId) =>
      _db.getItemEvents(itemId);

  Future<List<String>> getUsedMediaPaths() => _db.getUsedMediaPaths();
}
