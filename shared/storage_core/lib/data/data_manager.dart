import 'dart:io';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:uuid/uuid.dart';
import '../domain/models/container.dart';
import '../domain/models/item.dart';
import '../domain/models/item_event.dart';
import '../domain/models/domain.dart';
import '../services/database_service.dart';
import '../services/nfc_service.dart';
import 'container_repository.dart';
import 'item_repository.dart';
import 'category_repository.dart';
import 'db/migrations.dart';

/// 往已锁定类型的容器存入不符类别的物品时抛出。
/// 携带 [container]（含锁定类别）与 [requestedCategory]（本次想存的类别），
/// UI 可据此提示"该容器只能存放 X 类物品"。
class ContainerTypeMismatch implements Exception {
  final Container container;
  final String requestedCategory;
  ContainerTypeMismatch({required this.container, required this.requestedCategory});
  @override
  String toString() =>
      '容器「${container.name}」已锁定为 ${container.categoryId}，'
      '无法存入类别 $requestedCategory 的物品';
}

/// 往已锁定业务模块（domain）的容器存入不符模块物品时抛出。
/// 粗粒度业务隔离：花盆容器锁 plant 域，不能混进日常杂物。
class ContainerDomainMismatch implements Exception {
  final Container container;
  final String requestedDomain;
  ContainerDomainMismatch({required this.container, required this.requestedDomain});
  @override
  String toString() =>
      '容器「${container.name}」只能存放「${PresetDomains.displayName(container.domain)}」物品，'
      '不能存入「${PresetDomains.displayName(requestedDomain)}」';
}

/// 数据层门面：统一 API，聚合各仓储（NFC / 容器 / 物品 / 类别 / 备份恢复）。
///
/// 媒体相关能力（拍照/选图/视频压缩/孤儿清理/存储用量）依赖 Flutter，
/// 因此**不在此包内**——由 app 侧的子类（如 AppDataManager）补全。
/// 本类为普通可继承类：`NfcService`/`DatabaseService` 仍是各自全局单例，
/// 多个 DataManager 实例共享同一份底层状态，行为一致。
///
/// [activeDomains]：本实例启用的业务模块集合（"激活域"）。所有"列出物品/容器"
/// 的查询自动追加 `domain IN (activeDomains)` 过滤，实现"物理共享一份库、
/// 逻辑上各模块隔离"。单模块 app 传 `{plant}`，组合 app 传 `{plant, storage}`。
/// 缺省 = 全部模块（不隔离）。
class DataManager {
  DataManager({Set<String>? activeDomains})
      : _activeDomains = activeDomains {
    _containerRepo = ContainerRepository(_db);
    _itemRepo = ItemRepository(_db);
    _categoryRepo = CategoryRepository(_db);
  }

  final DatabaseService _db = DatabaseService();
  final NfcService _nfc = NfcService();
  final Set<String>? _activeDomains; // null = 全部模块
  final Uuid _uuid = const Uuid();

  late final ContainerRepository _containerRepo;
  late final ItemRepository _itemRepo;
  late final CategoryRepository _categoryRepo;

  /// 激活业务模块（null = 全部，不过滤）。
  Set<String>? get activeDomains => _activeDomains;

  NfcService get nfcService => _nfc;
  CategoryRepository get categoryRepository => _categoryRepo;
  ItemRepository get itemRepository => _itemRepo;
  ContainerRepository get containerRepository => _containerRepo;

  // ── NFC ───────────────────────────────────────────────────────────────────

  Future<bool> isNfcAvailable() => _nfc.isNfcAvailable();

  Future<void> startNfcSession({
    required Function(NfcTag) onTagDiscovered,
    String? alertMessage,
    String? errorMessage,
  }) =>
      _nfc.startSession(
        onTagDiscovered: onTagDiscovered,
        alertMessage: alertMessage,
        errorMessage: errorMessage,
      );

  Future<void> stopNfcSession({
    String? alertMessage,
    String? errorMessage,
  }) =>
      _nfc.stopSession(alertMessage: alertMessage, errorMessage: errorMessage);

  String getTagId(NfcTag tag) => _nfc.getTagId(tag);

  // ── 容器（原 Tag）────────────────────────────────────────────────────────

  /// 获取或创建容器（原 getOrCreateTag）
  Future<Container> getOrCreateContainer(String rawId, String name,
          {String? location}) =>
      _containerRepo.upsert(rawId, name, location: location);

  Future<Container?> getContainerByRawId(String rawId) =>
      _containerRepo.getByRawId(rawId);

  Future<List<Container>> getAllContainers() =>
      _containerRepo.getAll(domains: _activeDomains);

  Future<void> updateContainerName(String rawId, String name) =>
      _containerRepo.rename(rawId, name);

  /// 更新容器（名称/位置/附图）。
  Future<Container?> updateContainer(
    String rawId, {
    String? name,
    String? location,
    bool clearLocation = false,
    String? coverImagePath,
    bool clearCover = false,
  }) =>
      _containerRepo.update(
        rawId,
        name: name,
        location: location,
        clearLocation: clearLocation,
        coverImagePath: coverImagePath,
        clearCover: clearCover,
      );

  Future<void> deleteContainer(String rawId) async {
    // 先删容器下所有物品
    final items = await _itemRepo.getByContainer(rawId);
    for (final item in items) {
      await _itemRepo.delete(item.id!);
    }
    await _containerRepo.delete(rawId);
  }

  /// 容器当前锁定的类型（categoryId）；未锁定 / 容器不存在 → null。
  /// UI 用于判断下拉该显示哪些类别、是否拦截。
  Future<String?> getContainerLockedCategory(String rawId) async =>
      (await _containerRepo.getByRawId(rawId))?.categoryId;

  // ── 物品 ──────────────────────────────────────────────────────────────────

  /// 存入物品。附带"容器类型锁定" + "容器域锁定"逻辑：
  /// - 细粒度：容器 categoryId 未锁定 → 锁为本次物品类别（无则"杂物"）；
  ///   已锁定且不符 → 抛 [ContainerTypeMismatch]。
  /// - 粗粒度（业务模块）：容器 domain 未锁定 → 锁为本次物品 domain
  ///   （无则 PresetDomains.storage）；已锁定且不符 → 抛 [ContainerDomainMismatch]。
  ///   UI 应在选模块/选类别阶段拦截，此处为最后防线（兜底程序化调用）。
  Future<Item> createItem({
    required String containerId,
    required String itemName,
    String? imagePath,
    String? videoPath,
    String? remark,
    String? categoryId,
    Map<String, dynamic> attrValues = const {},
    DateTime? expireDate,
    String? domain,
  }) async {
    final container = await _containerRepo.getByRawId(containerId);
    // ── 细粒度：类别锁定 ──
    final effectiveCat = categoryId ?? PresetCategories.CAT_MISC_ID;
    if (container?.categoryId != null &&
        container!.categoryId != effectiveCat) {
      throw ContainerTypeMismatch(
        container: container,
        requestedCategory: effectiveCat,
      );
    }
    // ── 粗粒度：业务模块锁定 ──
    final effectiveDomain = domain ?? PresetDomains.storage;
    if (container?.domain != null &&
        container!.domain != effectiveDomain) {
      throw ContainerDomainMismatch(
        container: container,
        requestedDomain: effectiveDomain,
      );
    }
    final item = await _itemRepo.create(
      containerId: containerId,
      name: itemName,
      imagePath: imagePath,
      videoPath: videoPath,
      remark: remark,
      categoryId: categoryId,
      attrValues: attrValues,
      expireDate: expireDate,
      domain: domain,
    );
    // 首次存入（容器原先未锁定）→ 锁容器类型 + 锁容器域
    if (container?.categoryId == null) {
      await _containerRepo.setCategoryId(containerId, effectiveCat);
    }
    if (container?.domain == null) {
      await _containerRepo.setDomain(containerId, effectiveDomain);
    }
    return item;
  }

  /// 删除物品（取出 / 删除）。若容器因此清空（无剩余物品），自动解锁类型 + 解锁域。
  Future<void> deleteItem(String id) async {
    final item = await _itemRepo.getById(id);
    await _itemRepo.delete(id);
    if (item != null) {
      await _maybeUnlockContainer(item.containerId);
    }
  }

  /// 批量删除容器下所有物品（"清空"按钮）。清空后解锁容器类型 + 域。
  Future<void> deleteItemsByContainer(String containerId) async {
    await _itemRepo.deleteAllInContainer(containerId);
    await _maybeUnlockContainer(containerId);
  }

  /// 容器清空后解锁（categoryId 与 domain 均置 null）。
  Future<void> _maybeUnlockContainer(String containerId) async {
    final remaining = await _db.countItemsInContainer(containerId);
    if (remaining == 0) {
      await _containerRepo.setCategoryId(containerId, null);
      await _containerRepo.setDomain(containerId, null);
    }
  }

  Future<Item?> getItem(String id) => _itemRepo.getById(id);

  Future<List<Item>> getItemsByContainer(String containerId) =>
      _itemRepo.getByContainer(containerId, domains: _activeDomains);

  Future<List<Item>> searchItems({
    String? nameLike,
    String? categoryId,
    String? containerId,
  }) =>
      _itemRepo.search(
        nameLike: nameLike,
        categoryId: categoryId,
        containerId: containerId,
        domains: _activeDomains,
      );

  Future<List<Item>> getItemsByCategory(String categoryId) =>
      _itemRepo.getByCategory(categoryId, domains: _activeDomains);

  Future<List<Item>> getAllItems() => _itemRepo.getAll(domains: _activeDomains);

  Future<Item> updateItem(Item item) => _itemRepo.update(item);

  /// 获取容器锁定的业务模块（domain）；未锁定 / 容器不存在 → null。
  Future<String?> getContainerLockedDomain(String rawId) async =>
      (await _containerRepo.getByRawId(rawId))?.domain;

  Future<void> moveItem(String itemId, String fromId, String toId) =>
      _itemRepo.moveItem(itemId, fromId, toId);

  Future<List<ItemEvent>> getItemHistory(String itemId) =>
      _itemRepo.getHistory(itemId);

  // ── 维护活动（care_activities，P2 启用）───────────────────────────────────

  /// 记录一次维护活动（如「浇水」「保养」）。[paramValues] 的 key 为
  /// `Action.params` 里的 ParamField.id。返回写入的记录。
  ///
  /// 落库为 `care_activities` 一行，paramValues 以 JSON 存入 paramValuesJson。
  Future<CareActivity> recordCareActivity({
    required String itemId,
    required String actionId,
    Map<String, dynamic> paramValues = const {},
    DateTime? performedAt,
  }) async {
    final activity = CareActivity(
      id: _uuid.v4(),
      itemId: itemId,
      actionId: actionId,
      paramValues: paramValues,
      performedAt: performedAt ?? DateTime.now(),
    );
    await _db.insertCareActivity(activity);
    return activity;
  }

  /// 某物品的维护活动（按 performedAt 倒序）。
  Future<List<CareActivity>> getCareActivities(String itemId) =>
      _db.getCareActivities(itemId);

  // ── 媒体路径（供 app 侧清理孤儿文件）────────────────────────────────────

  Future<List<String>> getUsedMediaPaths() => _itemRepo.getUsedMediaPaths();

  // ── 全量清除 ─────────────────────────────────────────────────────────────

  /// 只清 DB 表。媒体文件清理由 app 侧子类结合 getUsedMediaPaths 完成。
  Future<void> clearAllTables() => _db.clearAllTables();

  // ── 旧方法兼容（供未迁移的页面调用）────────────────────────────────────

  /// 原 getItemsByTag → getItemsByContainer
  Future<List<Item>> getItemsByTag(String tagId) =>
      _itemRepo.getByContainer(tagId);

  /// 原 createTag → getOrCreateContainer
  Future<Container> createTag(String tagId, String name) =>
      _containerRepo.upsert(tagId, name);

  /// 原 getTagByTagId → getContainerByRawId
  Future<Container?> getTagByTagId(String tagId) =>
      _containerRepo.getByRawId(tagId);

  /// 原 getAllTags → getAllContainers
  Future<List<Container>> getAllTags() =>
      _containerRepo.getAll(domains: _activeDomains);

  /// 原 deleteTag → deleteContainer
  Future<void> deleteTag(String tagId) => _containerRepo.delete(tagId);

  /// 原 updateTagName → updateContainerName
  Future<void> updateTagName(String tagId, String name) =>
      _containerRepo.rename(tagId, name);

  /// 原 deleteItemsByTag → deleteItemsByContainer
  Future<void> deleteItemsByTag(String tagId) =>
      deleteItemsByContainer(tagId);

  /// itemToMap：将 Item 转为 Map（旧页面兼容）
  Map<String, dynamic> itemToMap(Item item) => {
        'id': item.id,
        'tagId': item.containerId,
        'itemName': item.name,
        'imagePath': item.imagePath,
        'videoPath': item.videoPath,
        'remark': item.remark,
        'categoryId': item.categoryId,
        'attrValues': item.attrValues,
        'domain': item.domain,
        'expireDate': item.expireDate?.toIso8601String(),
        'createdAt': item.createdAt.toIso8601String(),
        'updatedAt': item.updatedAt.toIso8601String(),
      };

  // ── 备份/恢复 ────────────────────────────────────────────────────────────

  Future<String> getDatabasePath() async {
    await _db.database;
    return _db.getDatabasePath();
  }

  Future<void> restoreDatabase(String sourcePath) async {
    final source = File(sourcePath);
    final raf = await source.open();
    final header = await raf.read(16);
    await raf.close();
    if (header.length < 16 ||
        String.fromCharCodes(header.sublist(0, 15)) != 'SQLite format 3') {
      throw Exception('所选文件不是有效的 SQLite 数据库');
    }
    final dbPath = await _db.getDatabasePath();
    await _db.close();
    await source.copy(dbPath);
  }
}
