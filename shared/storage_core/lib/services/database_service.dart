import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../domain/models/container.dart';
import '../domain/models/item.dart';
import '../domain/models/category.dart';
import '../domain/models/item_event.dart';
import '../data/db/migrations.dart';

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  /// 可测性构造：注入一个已打开的 [Database]（如测试用的 in-memory 库），
  /// 跳过 openDatabase/路径逻辑。生产代码仍走上方工厂单例。
  DatabaseService.withDatabase(Database db) : _database = db;

  Database? _database;

  Future<String> getDatabasePath() async {
    return join(await getDatabasesPath(), 'storage_assistant.db');
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    String path = await getDatabasePath();
    final db = await openDatabase(
      path,
      version: DatabaseMigrations.databaseVersion,
      onCreate: (d, version) async {
        // 新库：直接建 v2 schema
        await DatabaseMigrations.onV2Create(d);
        // 预置类别
        await _seedPresetCategories(d);
      },
      onUpgrade: (d, oldVersion, newVersion) async {
        await DatabaseMigrations.onUpgrade(d, oldVersion, newVersion);
        // 升级时也要确保预置类别存在（可能缺新类别）
        await _seedPresetCategories(d);
      },
    );
    await db.execute('PRAGMA foreign_keys = ON;');

    // 启动自愈：无论库是从 onCreate / onUpgrade 进入的，还是 version 字段异常
    // 导致 onUpgrade 未触发（旧 v1 库被直接当 v2 打开），都补齐 v2 结构并
    // 把残留的 v1 旧数据搬入，确保不丢数据。
    await DatabaseMigrations.ensureV2Schema(db);
    await _seedPresetCategories(db);

    _database = db;
    return db;
  }

  Future<void> _seedPresetCategories(Database db) async {
    final existing = await db.query('categories',
        columns: ['id'], where: "isBuiltin = 1");
    final existingIds = existing.map((r) => r['id'] as String).toSet();

    final presets = PresetCategories.toMaps();
    for (final p in presets) {
      if (!existingIds.contains(p['id'])) {
        await db.insert('categories', p,
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }

    // 预置花草动作（只在类别存在且动作表为空时写入）
    final plantRow =
        await db.query('categories', where: "id = ?", whereArgs: [PresetCategories.CAT_PLANT_ID]);
    if (plantRow.isNotEmpty) {
      final caCount =
          await db.query('category_actions', where: "categoryId = ?",
              whereArgs: [PresetCategories.CAT_PLANT_ID]);
      if (caCount.isEmpty) {
        for (final a in PresetCategories.plantActions()) {
          await db.insert('category_actions', a,
              conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }
    }

    // 预置工具动作（同上，幂等）
    final toolRow =
        await db.query('categories', where: "id = ?", whereArgs: [PresetCategories.CAT_TOOL_ID]);
    if (toolRow.isNotEmpty) {
      final toolCount =
          await db.query('category_actions', where: "categoryId = ?",
              whereArgs: [PresetCategories.CAT_TOOL_ID]);
      if (toolCount.isEmpty) {
        for (final a in PresetCategories.toolActions()) {
          await db.insert('category_actions', a,
              conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }
    }
  }

  // ── Container ──────────────────────────────────────────────────────────────

  Future<int> insertContainer(Container c) async {
    final db = await database;
    return db.insert(
      'containers',
      c.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> updateContainer(Container c) async {
    final db = await database;
    return db.update(
      'containers',
      c.toMap(),
      where: 'rawId = ?',
      whereArgs: [c.rawId],
    );
  }

  Future<int> deleteContainer(String rawId) async {
    final db = await database;
    return db.delete('containers', where: 'rawId = ?', whereArgs: [rawId]);
  }

  /// 仅更新容器的 categoryId（锁定/解锁类型）。传 null 即解锁。
  Future<int> setContainerCategory(String rawId, String? categoryId) async {
    final db = await database;
    return db.update(
      'containers',
      {'categoryId': categoryId},
      where: 'rawId = ?',
      whereArgs: [rawId],
    );
  }

  /// 容器内剩余物品数（用于"清空后解锁类型"判断）。
  Future<int> countItemsInContainer(String containerId) async {
    final db = await database;
    final maps = await db.query('items',
        columns: ['COUNT(*) as c'], where: 'containerId = ?',
        whereArgs: [containerId]);
    return maps.isEmpty ? 0 : (maps.first['c'] as int);
  }

  Future<Container?> getContainerByRawId(String rawId) async {
    final db = await database;
    final maps =
        await db.query('containers', where: 'rawId = ?', whereArgs: [rawId]);
    if (maps.isEmpty) return null;
    return Container.fromMap(maps.first);
  }

  Future<List<Container>> getAllContainers({Set<String>? domains}) async {
    final db = await database;
    String? where;
    List<dynamic>? whereArgs;
    if (domains != null && domains.isNotEmpty) {
      // 已锁定模块的容器按激活域过滤；未锁定（空容器）仍可见（可用于任意模块）
      final placeholders = List.filled(domains.length, '?').join(', ');
      where = 'domain IS NULL OR domain IN ($placeholders)';
      whereArgs = domains.toList();
    }
    final maps = await db.query(
      'containers',
      where: where,
      whereArgs: whereArgs,
      orderBy: 'lastAccessAt DESC',
    );
    return maps.map((m) => Container.fromMap(m)).toList();
  }

  // ── Item ──────────────────────────────────────────────────────────────────

  Future<int> insertItem(Item item) async {
    final db = await database;
    return db.insert(
      'items',
      _itemToRow(item),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> updateItem(Item item) async {
    final db = await database;
    return db.update(
      'items',
      _itemToRow(item),
      where: 'id = ?',
      whereArgs: [item.id],
    );
  }

  Future<int> deleteItem(String id) async {
    final db = await database;
    return db.delete('items', where: 'id = ?', whereArgs: [id]);
  }

  Future<Item?> getItemById(String id) async {
    final db = await database;
    final maps =
        await db.query('items', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return _rowToItem(maps.first);
  }

  /// 按名称模糊查询
  Future<List<Item>> searchItemsByName(String keyword) async {
    final db = await database;
    final maps = await db.query(
      'items',
      where: 'name LIKE ?',
      whereArgs: ['%$keyword%'],
      orderBy: 'updatedAt DESC',
    );
    return maps.map((m) => _rowToItem(m)).toList();
  }

  /// 组合查询：名称 + 类别 + 容器 + 激活业务模块（domain）
  Future<List<Item>> searchItems({
    String? nameLike,
    String? categoryId,
    String? containerId,
    Set<String>? domains,
  }) async {
    final db = await database;
    final conditions = <String>[];
    final args = <dynamic>[];
    if (nameLike != null) {
      conditions.add('name LIKE ?');
      args.add('%$nameLike%');
    }
    if (categoryId != null) {
      conditions.add('categoryId = ?');
      args.add(categoryId);
    }
    if (containerId != null) {
      conditions.add('containerId = ?');
      args.add(containerId);
    }
    if (domains != null && domains.isNotEmpty) {
      // "domain IN (?, ?, ...)"；NULL 域（未分域）不匹配，符合"未启用模块不显示"语义
      conditions.add('domain IN (${List.filled(domains.length, '?').join(', ')})');
      args.addAll(domains);
    }
    final where = conditions.isEmpty ? null : conditions.join(' AND ');
    final maps = await db.query(
      'items',
      where: where,
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'updatedAt DESC',
    );
    return maps.map((m) => _rowToItem(m)).toList();
  }

  /// 按容器列出物品（可选按激活业务模块过滤）。
  Future<List<Item>> getItemsByContainerId(
      String containerId, {
    Set<String>? domains,
  }) async {
    final db = await database;
    final conditions = <String>['containerId = ?'];
    final args = <dynamic>[containerId];
    if (domains != null && domains.isNotEmpty) {
      conditions.add('domain IN (${List.filled(domains.length, '?').join(', ')})');
      args.addAll(domains);
    }
    final maps = await db.query(
      'items',
      where: conditions.join(' AND '),
      whereArgs: args,
      orderBy: 'createdAt DESC',
    );
    return maps.map((m) => _rowToItem(m)).toList();
  }

  /// 按类别列出物品（可选按激活业务模块过滤）。
  Future<List<Item>> getItemsByCategory(
      String categoryId, {
    Set<String>? domains,
  }) async {
    final db = await database;
    final conditions = <String>['categoryId = ?'];
    final args = <dynamic>[categoryId];
    if (domains != null && domains.isNotEmpty) {
      conditions.add('domain IN (${List.filled(domains.length, '?').join(', ')})');
      args.addAll(domains);
    }
    final maps = await db.query(
      'items',
      where: conditions.join(' AND '),
      whereArgs: args,
      orderBy: 'updatedAt DESC',
    );
    return maps.map((m) => _rowToItem(m)).toList();
  }

  /// 列出所有物品（可选按激活业务模块过滤）。
  Future<List<Item>> getAllItems({Set<String>? domains}) async {
    final db = await database;
    String? where;
    List<dynamic>? whereArgs;
    if (domains != null && domains.isNotEmpty) {
      where = 'domain IN (${List.filled(domains.length, '?').join(', ')})';
      whereArgs = domains.toList();
    }
    final maps = await db.query(
      'items',
      where: where,
      whereArgs: whereArgs,
      orderBy: 'updatedAt DESC',
    );
    return maps.map((m) => _rowToItem(m)).toList();
  }

  /// 获取所有正在使用的媒体文件路径
  Future<List<String>> getUsedMediaPaths() async {
    final db = await database;
    final List<String> paths = [];
    final imagePaths = await db.query(
        'items',
        columns: ['imagePath'],
        where: 'imagePath IS NOT NULL');
    for (var map in imagePaths) {
      if (map['imagePath'] != null) paths.add(map['imagePath'] as String);
    }
    final videoPaths = await db.query(
        'items',
        columns: ['videoPath'],
        where: 'videoPath IS NOT NULL');
    for (var map in videoPaths) {
      if (map['videoPath'] != null) paths.add(map['videoPath'] as String);
    }
    return paths;
  }

  // ── Category ──────────────────────────────────────────────────────────────

  Future<int> insertCategory(Category c) async {
    final db = await database;
    return db.insert(
      'categories',
      _categoryToRow(c),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> updateCategory(Category c) async {
    final db = await database;
    return db.update(
      'categories',
      _categoryToRow(c),
      where: 'id = ?',
      whereArgs: [c.id],
    );
  }

  Future<int> deleteCategory(String id) async {
    final db = await database;
    return db.delete('categories', where: 'id = ?', whereArgs: [id]);
  }

  Future<Category?> getCategoryById(String id) async {
    final db = await database;
    final maps =
        await db.query('categories', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return _rowToCategory(maps.first, await _loadActions(db, id));
  }

  Future<List<Category>> getAllCategories() async {
    final db = await database;
    final catMaps =
        await db.query('categories', orderBy: 'isBuiltin DESC, name ASC');
    final cats = <Category>[];
    for (final m in catMaps) {
      final actions = await _loadActions(db, m['id'] as String);
      cats.add(_rowToCategory(m, actions));
    }
    return cats;
  }

  Future<int> insertCategoryAction(Action a) async {
    final db = await database;
    return db.insert('category_actions', _actionToRow(a));
  }

  Future<int> deleteCategoryAction(String id) async {
    final db = await database;
    return db.delete(
        'category_actions',
        where: 'id = ?',
        whereArgs: [id]);
  }

  // ── ItemEvent ─────────────────────────────────────────────────────────────

  Future<int> insertItemEvent(ItemEvent e) async {
    final db = await database;
    return db.insert('item_events', e.toMap());
  }

  Future<List<ItemEvent>> getItemEvents(String itemId) async {
    final db = await database;
    final maps = await db.query(
      'item_events',
      where: 'itemId = ?',
      whereArgs: [itemId],
      orderBy: 'occurredAt DESC',
    );
    return maps.map((m) => ItemEvent.fromMap(m)).toList();
  }

  Future<List<ItemEvent>> getItemEventsByContainer(
      String containerId) async {
    final db = await database;
    final maps = await db.query(
      'item_events',
      where: 'containerTo = ? OR containerFrom = ?',
      whereArgs: [containerId, containerId],
      orderBy: 'occurredAt DESC',
    );
    return maps.map((m) => ItemEvent.fromMap(m)).toList();
  }

  // ── CareActivity（P2）──────────────────────────────────────────────────────

  Future<int> insertCareActivity(CareActivity a) async {
    final db = await database;
    // 表列是 paramValuesJson（JSON 串），toMap() 里的 paramValues 键不能直接写库
    final row = a.toMap()
      ..remove('paramValues')
      ..['paramValuesJson'] = CareActivity.encodeParamValues(a.paramValues);
    return db.insert(
      'care_activities',
      row,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<CareActivity>> getCareActivities(String itemId) async {
    final db = await database;
    final maps = await db.query(
      'care_activities',
      where: 'itemId = ?',
      whereArgs: [itemId],
      orderBy: 'performedAt DESC',
    );
    return maps.map((m) => CareActivity.fromMap(m)).toList();
  }

  // ── 全量清除 ──────────────────────────────────────────────────────────────

  Future<void> clearAllTables() async {
    final db = await database;
    await db.transaction((tx) async {
      await tx.execute('DELETE FROM care_activities');
      await tx.execute('DELETE FROM item_events');
      await tx.execute('DELETE FROM category_actions');
      await tx.execute('DELETE FROM categories');
      await tx.execute('DELETE FROM items');
      await tx.execute('DELETE FROM containers');
    });
  }

  // ── 内部工具 ─────────────────────────────────────────────────────────────

  Map<String, dynamic> _itemToRow(Item item) => {
        'id': item.id,
        'containerId': item.containerId,
        'name': item.name,
        'imagePath': item.imagePath,
        'videoPath': item.videoPath,
        'remark': item.remark,
        'categoryId': item.categoryId,
        'attrValues': item.attrValues.isNotEmpty
            ? jsonEncode(item.attrValues)
            : '{}',
        'domain': item.domain,
        'expireDate': item.expireDate?.toIso8601String(),
        'createdAt': item.createdAt.toIso8601String(),
        'updatedAt': item.updatedAt.toIso8601String(),
      };

  Item _rowToItem(Map<String, dynamic> row) {
    Map<String, dynamic> attrMap = {};
    final attrStr = row['attrValues'] as String?;
    if (attrStr != null && attrStr.isNotEmpty && attrStr != '{}') {
      try {
        final decoded = jsonDecode(attrStr);
        if (decoded is Map<String, dynamic>) {
          attrMap = decoded;
        }
      } catch (_) {}
    }
    return Item(
      id: row['id'] as String?,
      containerId: row['containerId'] as String,
      name: row['name'] as String,
      imagePath: row['imagePath'] as String?,
      videoPath: row['videoPath'] as String?,
      remark: row['remark'] as String?,
      categoryId: row['categoryId'] as String?,
      attrValues: attrMap,
      domain: row['domain'] as String?,
      expireDate: row['expireDate'] == null
          ? null
          : DateTime.parse(row['expireDate'] as String),
      createdAt: DateTime.parse(row['createdAt'] as String),
      updatedAt: DateTime.parse(row['updatedAt'] as String),
    );
  }

  Map<String, dynamic> _categoryToRow(Category c) => {
        'id': c.id,
        'name': c.name,
        'isBuiltin': c.isBuiltin ? 1 : 0,
        'hasActions': c.hasActions ? 1 : 0,
        'createdAt': c.createdAt.toIso8601String(),
      };

  Category _rowToCategory(
      Map<String, dynamic> row, List<Action> actions) {
    return Category(
      id: row['id'] as String,
      name: row['name'] as String,
      isBuiltin: (row['isBuiltin'] as int) == 1,
      hasActions: (row['hasActions'] as int) == 1,
      actions: actions,
      createdAt: DateTime.parse(row['createdAt'] as String),
    );
  }

  Map<String, dynamic> _actionToRow(Action a) => {
        'id': a.id,
        'categoryId': a.categoryId,
        'name': a.name,
        'reminderIntervalDays': a.reminderIntervalDays,
        'paramsJson': jsonEncode(a.params.map((p) => p.toMap()).toList()),
        'sortOrder': a.sortOrder,
      };

  Future<List<Action>> _loadActions(
      Database db, String categoryId) async {
    final maps = await db.query(
      'category_actions',
      where: 'categoryId = ?',
      whereArgs: [categoryId],
      orderBy: 'sortOrder ASC',
    );
    return maps.map((m) {
      List<Map<String, dynamic>> paramList = [];
      final raw = m['paramsJson'];
      if (raw is String && raw.isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            paramList =
                decoded.map((p) => Map<String, dynamic>.from(p)).toList();
          }
        } catch (_) {}
      }
      return Action.fromMap({
        'id': m['id'],
        'categoryId': m['categoryId'],
        'name': m['name'],
        'reminderIntervalDays': m['reminderIntervalDays'],
        'params': paramList,
        'sortOrder': m['sortOrder'],
      });
    }).toList();
  }

  Future<void> close() async {
    final db = _database;
    if (db != null) {
      await db.close();
      _database = null;
    }
  }
}
