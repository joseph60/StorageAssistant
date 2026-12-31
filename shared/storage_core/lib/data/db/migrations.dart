import 'dart:convert';
import 'package:sqflite/sqflite.dart';

/// 数据库迁移：v1 → v2（新增 categories / category_actions / item_events /
/// care_activities 表，items 表增加 category_id / attr_values 列，
/// tags 表更名为 containers 并增加 channel / readable_name 列）。
///
/// v1 表（已有）：
///   tags   (id, tagId, tagName, createdAt, lastAccessAt)
///   items  (id, tagId, itemName, imagePath, videoPath, remark, createdAt, updatedAt)
///
/// v2 表：
///   containers    (id, rawId, channel, readableName, name, createdAt, lastAccessAt)
///   items         (id, containerId, name, imagePath, videoPath, remark,
///                   categoryId, attrValues, createdAt, updatedAt)
///   categories    (id, name, isBuiltin, hasActions, createdAt)
///   category_actions (id, categoryId, name, reminderIntervalDays, paramsJson, sortOrder)
///   item_events   (id, itemId, type, detail, containerFrom, containerTo, occurredAt)
///   care_activities (id, itemId, actionId, paramValuesJson, performedAt)

class DatabaseMigrations {
  static const int databaseVersion = 2;

  /// v2 完整 schema（新建数据库时）
  static Future<void> onV2Create(Database db) async {
    await _createContainersTable(db);
    await _createItemsTable(db);
    await _createCategoriesTable(db);
    await _createCategoryActionsTable(db);
    await _createItemEventsTable(db);
    await _createCareActivitiesTable(db);
  }

  /// 容器类型回填入口（供 DatabaseService 在打开/升级/自愈后调用）。
  /// 幂等：仅当容器 categoryId 为空且有物品时回填，已有值不动。
  static Future<void> backfillContainerCategories(Database db) async {
    final tables = await _existingTables(db);
    if (!tables.contains('containers') || !tables.contains('items')) return;
    // 列不存在则跳过（ensureV2Schema 的 _ensureContainerColumns 会补列）
    final cols = await _existingColumns(db, 'containers');
    if (!cols.contains('categoryId')) return;
    await _backfillContainerCategories(db);
  }

  /// v1 → v2 升级。
  ///
  /// 加固要点（"升级保留旧数据"）：
  ///  1. **整体原子化**：tags→containers 与 items 重建都在**同一个事务**里，
  ///     中途失败自动回滚，绝不出现"旧表已删、新表半搬"的损坏态。
  ///  2. **缺表容忍**：旧库可能没有 tags/items（空库 / 异常库 / 部分升级过），
  ///     先探测表是否存在，缺哪张就跳过哪张的搬数据，不报错、不丢已有数据。
  ///  3. 建 v2 新表用 CREATE TABLE IF NOT EXISTS 风格语义（先探存在），避免重复建表报错。
  static Future<void> onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2 && newVersion >= 2) {
      await _migrateV1toV2(db);
    }
  }

  /// v1→v2 迁移核心。可被 onUpgrade 与"启动自愈"复用。
  /// 幂等：已是 v2 结构则只做补表，不重复搬数据、不丢数据。
  static Future<void> _migrateV1toV2(Database db) async {
    final tables = await _existingTables(db);

    // 迁移前先把 v1 旧数据读进内存（此时旧表还在、可查），
    // 搬数据时不依赖事务内建表，避免把 Transaction 传给只接受 Database 的 helper。
    bool itemsIsV1 = false;
    List<Map<String, dynamic>> oldItems = [];
    if (tables.contains('items')) {
      final cols = await _existingColumns(db, 'items');
      itemsIsV1 = cols.contains('tagId');
      if (itemsIsV1) {
        oldItems = await db.query('items');
      }
    }

    // 1) 建缺失的 v2 表（不碰已存在的，保证幂等 + 不丢数据）
    await _createTablesIfMissing(db, tables);

    // 2) 若 v1 旧表仍在，整体在**一个事务**里搬数据并删旧表
    await db.transaction((tx) async {
      if (tables.contains('tags')) {
        final oldTags = await tx.query('tags');
        for (final row in oldTags) {
          await tx.insert('containers', {
            'id': row['id'],
            'rawId': row['tagId'],
            'channel': 'nfc',
            'readableName': null,
            'name': row['tagName'],
            'createdAt': row['createdAt'],
            'lastAccessAt': row['lastAccessAt'],
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
        await tx.execute('DROP TABLE tags');
      }

      if (itemsIsV1) {
        // 旧 items 是 v1 结构（含 tagId）。_createTablesIfMissing 因 items
        // 已存在而没建 v2 items，这里：删旧 items → 建 v2 items → 搬数据。
        await tx.execute('DROP TABLE items');
        await _createItemsTableDdl(tx);
        for (final row in oldItems) {
          await tx.insert('items', {
            'id': row['id'],
            'containerId': row['tagId'],
            'name': row['itemName'],
            'imagePath': row['imagePath'],
            'videoPath': row['videoPath'],
            'remark': row['remark'],
            'categoryId': null,
            'attrValues': '{}',
            'createdAt': row['createdAt'],
            'updatedAt': row['updatedAt'],
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }
    });
  }

  /// v2 items 表的建表 DDL（内联在事务里执行，避免把 Transaction 传给
  /// 只接受 Database 的 _createItemsTable）。
  static Future<void> _createItemsTableDdl(dynamic db) async {
    await db.execute('''
      CREATE TABLE items (
        id TEXT PRIMARY KEY,
        containerId TEXT NOT NULL,
        name TEXT NOT NULL,
        imagePath TEXT,
        videoPath TEXT,
        remark TEXT,
        categoryId TEXT,
        attrValues TEXT NOT NULL DEFAULT '{}',
        domain TEXT,
        expireDate TEXT,
        createdAt TEXT NOT NULL,
        updatedAt TEXT NOT NULL,
        FOREIGN KEY (containerId) REFERENCES containers (rawId) ON DELETE CASCADE
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_items_containerId ON items (containerId)');
    await db.execute(
        'CREATE INDEX idx_items_categoryId ON items (categoryId)');
  }

  /// 启动自愈入口：确保当前库具备完整 v2 结构，且 v1 旧数据（若还在）已搬入。
  /// 幂等、不丢数据。在 DatabaseService 打开库后调用一次，覆盖
  /// "onUpgrade 因 version 字段异常未触发" 等漏网情况。
  static Future<void> ensureV2Schema(Database db) async {
    final tables = await _existingTables(db);
    // 旧 v2 库可能缺 containers 的新列（location / coverImagePath / categoryId），先补列
    if (tables.contains('containers')) {
      await _ensureContainerColumns(db);
    }
    // 旧 v2 库可能缺 items 的新列（expireDate），先补列
    if (tables.contains('items')) {
      await _ensureItemsColumns(db);
    }
    // 若已是完整 v2 且无 v1 残留，直接返回（快路径）
    if (!tables.contains('tags') &&
        !tables.contains('items') &&
        tables.contains('containers') &&
        tables.contains('categories')) {
      // 快路径也要做容器类型回填 + 域回填（幂等，仅填空）
      await backfillContainerCategories(db);
      await backfillDomains(db);
      return;
    }
    await _migrateV1toV2(db);
    // 迁移完成后（新库或搬完旧数据）回填容器类型 + 域
    await backfillContainerCategories(db);
    await backfillDomains(db);
  }

  /// 旧库 containers 表缺新列时 ALTER 补上（幂等、不丢数据）。
  static Future<void> _ensureContainerColumns(Database db) async {
    final cols = await _existingColumns(db, 'containers');
    if (!cols.contains('location')) {
      await db.execute('ALTER TABLE containers ADD COLUMN location TEXT');
    }
    if (!cols.contains('coverImagePath')) {
      await db.execute(
          'ALTER TABLE containers ADD COLUMN coverImagePath TEXT');
    }
    if (!cols.contains('categoryId')) {
      await db.execute('ALTER TABLE containers ADD COLUMN categoryId TEXT');
    }
    if (!cols.contains('domain')) {
      await db.execute('ALTER TABLE containers ADD COLUMN domain TEXT');
    }
  }

  /// 旧库 items 表缺新列时 ALTER 补上（幂等、不丢数据）。
  /// 已有 v2 items 表的旧库不会重建（走快路径），新加的列需在此补齐。
  static Future<void> _ensureItemsColumns(Database db) async {
    final cols = await _existingColumns(db, 'items');
    if (!cols.contains('expireDate')) {
      await db.execute('ALTER TABLE items ADD COLUMN expireDate TEXT');
    }
    if (!cols.contains('domain')) {
      await db.execute('ALTER TABLE items ADD COLUMN domain TEXT');
    }
  }

  /// 容器类型回填：对 categoryId 为空但已有物品的容器，按"首个有类别物品"
  /// 回填其锁定类型；若物品全为无类别则回填"杂物"（preset_misc）。
  /// 空容器（无物品）保持 null（未锁定）。
  ///
  /// 幂等：只在 categoryId IS NULL 时回填，已有值不动。
  static Future<void> _backfillContainerCategories(Database db) async {
    // 1) 容器有"有类别"物品 → 取最早一件的 categoryId
    await db.execute('''
      UPDATE containers
      SET categoryId = (
        SELECT i.categoryId FROM items i
        WHERE i.containerId = containers.rawId AND i.categoryId IS NOT NULL
        ORDER BY i.createdAt ASC LIMIT 1
      )
      WHERE containers.categoryId IS NULL
        AND EXISTS (
          SELECT 1 FROM items i2
          WHERE i2.containerId = containers.rawId AND i2.categoryId IS NOT NULL
        )
    ''');
    // 2) 容器只有"无类别"物品 → 回填"杂物"（与"无类别=杂物"锁定时序一致）
    await db.execute('''
      UPDATE containers
      SET categoryId = 'preset_misc'
      WHERE categoryId IS NULL
        AND EXISTS (
          SELECT 1 FROM items i3
          WHERE i3.containerId = containers.rawId
        )
    ''');
  }

  /// 业务模块（domain）回填：旧库没有 domain 列的数据，统一回填为 `storage`
  /// （日常收纳），因为现有数据全部来自收纳 app。
  /// 容器 domain 按"容器内首个物品 domain"回填，空容器保持 NULL（未锁定）。
  /// 幂等：只在 domain IS NULL 时回填，已有值不动。
  static Future<void> _backfillDomains(Database db) async {
    // 1) 物品旧数据 → storage（日常收纳）
    await db.execute(
        "UPDATE items SET domain = 'storage' WHERE domain IS NULL");
    // 2) 容器按首个物品的 domain 回填
    await db.execute('''
      UPDATE containers
      SET domain = (
        SELECT i.domain FROM items i
        WHERE i.containerId = containers.rawId AND i.domain IS NOT NULL
        ORDER BY i.createdAt ASC LIMIT 1
      )
      WHERE containers.domain IS NULL
        AND EXISTS (
          SELECT 1 FROM items i2
          WHERE i2.containerId = containers.rawId AND i2.domain IS NOT NULL
        )
    ''');
  }

  /// 域回填入口（供 DatabaseService / ensureV2Schema 调用）。幂等。
  static Future<void> backfillDomains(Database db) async {
    final tables = await _existingTables(db);
    if (!tables.contains('containers') || !tables.contains('items')) return;
    final itemCols = await _existingColumns(db, 'items');
    final contCols = await _existingColumns(db, 'containers');
    if (!itemCols.contains('domain') || !contCols.contains('domain')) return;
    await _backfillDomains(db);
  }

  /// 当前库中已存在的表名集合。
  static Future<Set<String>> _existingTables(Database db) async {
    final rows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'");
    return rows.map((r) => r['name'] as String).toSet();
  }

  /// 指定表的列名集合（用于判断 items 是 v1 还是 v2 结构）。
  static Future<Set<String>> _existingColumns(
      Database db, String table) async {
    final rows = await db.rawQuery('PRAGMA table_info($table)');
    return rows.map((r) => r['name'] as String).toSet();
  }

  /// 只建**缺失**的 v2 表（已存在的跳过，保证幂等、不覆盖数据）。
  static Future<void> _createTablesIfMissing(
      Database db, Set<String> existing) async {
    if (!existing.contains('containers')) await _createContainersTable(db);
    if (!existing.contains('items')) await _createItemsTable(db);
    if (!existing.contains('categories')) await _createCategoriesTable(db);
    if (!existing.contains('category_actions')) {
      await _createCategoryActionsTable(db);
    }
    if (!existing.contains('item_events')) await _createItemEventsTable(db);
    if (!existing.contains('care_activities')) {
      await _createCareActivitiesTable(db);
    }
  }

  static Future<void> _createContainersTable(Database db) async {
    await db.execute('''
      CREATE TABLE containers (
        id TEXT PRIMARY KEY,
        rawId TEXT NOT NULL UNIQUE,
        channel TEXT NOT NULL DEFAULT 'nfc',
        readableName TEXT,
        name TEXT NOT NULL,
        location TEXT,
        coverImagePath TEXT,
        categoryId TEXT,
        domain TEXT,
        createdAt TEXT NOT NULL,
        lastAccessAt TEXT NOT NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_containers_rawId ON containers (rawId)');
  }

  static Future<void> _createItemsTable(Database db) async {
    // 新库直接建 v2 items 表
    await db.execute('''
      CREATE TABLE items (
        id TEXT PRIMARY KEY,
        containerId TEXT NOT NULL,
        name TEXT NOT NULL,
        imagePath TEXT,
        videoPath TEXT,
        remark TEXT,
        categoryId TEXT,
        attrValues TEXT NOT NULL DEFAULT '{}',
        domain TEXT,
        expireDate TEXT,
        createdAt TEXT NOT NULL,
        updatedAt TEXT NOT NULL,
        FOREIGN KEY (containerId) REFERENCES containers (rawId) ON DELETE CASCADE
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_items_containerId ON items (containerId)');
    await db.execute(
        'CREATE INDEX idx_items_categoryId ON items (categoryId)');
  }

  static Future<void> _createCategoriesTable(Database db) async {
    await db.execute('''
      CREATE TABLE categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL UNIQUE,
        isBuiltin INTEGER NOT NULL DEFAULT 0,
        hasActions INTEGER NOT NULL DEFAULT 0,
        createdAt TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _createCategoryActionsTable(Database db) async {
    await db.execute('''
      CREATE TABLE category_actions (
        id TEXT PRIMARY KEY,
        categoryId TEXT NOT NULL,
        name TEXT NOT NULL,
        reminderIntervalDays INTEGER,
        paramsJson TEXT NOT NULL DEFAULT '[]',
        sortOrder INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (categoryId) REFERENCES categories (id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_ca_categoryId ON category_actions (categoryId)');
  }

  static Future<void> _createItemEventsTable(Database db) async {
    // 注意：item_events 不加外键 CASCADE，物品删除后事件保留（作为审计日志）。
    // 查询"已删物品"的履历时直接按 itemId 查，即使物品已不在 items 表中。
    await db.execute('''
      CREATE TABLE item_events (
        id TEXT PRIMARY KEY,
        itemId TEXT NOT NULL,
        type TEXT NOT NULL,
        detail TEXT NOT NULL DEFAULT '',
        containerFrom TEXT,
        containerTo TEXT,
        occurredAt TEXT NOT NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_ie_itemId ON item_events (itemId)');
  }

  static Future<void> _createCareActivitiesTable(Database db) async {
    await db.execute('''
      CREATE TABLE care_activities (
        id TEXT PRIMARY KEY,
        itemId TEXT NOT NULL,
        actionId TEXT NOT NULL,
        paramValuesJson TEXT NOT NULL DEFAULT '{}',
        performedAt TEXT NOT NULL,
        FOREIGN KEY (itemId) REFERENCES items (id) ON DELETE CASCADE
      )
    ''');
  }
}

/// 预置类别数据：花草（含动作）+ 杂物（纯存储）
class PresetCategories {
  static const String CAT_PLANT_ID = 'preset_plant';
  static const String CAT_MISC_ID = 'preset_misc';
  static const String CAT_TOOL_ID = 'preset_tool';

  static List<Map<String, dynamic>> toMaps() {
    final now = DateTime.now().toIso8601String();
    return [
      // 花草
      {
        'id': CAT_PLANT_ID,
        'name': '花草',
        'isBuiltin': 1,
        'hasActions': 1,
        'createdAt': now,
      },
      // 杂物
      {
        'id': CAT_MISC_ID,
        'name': '杂物',
        'isBuiltin': 1,
        'hasActions': 0,
        'createdAt': now,
      },
      // 工具（维护类，含保养/换刃/更换动作）
      {
        'id': CAT_TOOL_ID,
        'name': '工具',
        'isBuiltin': 1,
        'hasActions': 1,
        'createdAt': now,
      },
    ];
  }

  static List<Map<String, dynamic>> plantActions() {
    final actions = <Map<String, dynamic>>[];
    int order = 0;

    // 浇水
    actions.add({
      'id': 'pa_water',
      'categoryId': CAT_PLANT_ID,
      'name': '浇水',
      'reminderIntervalDays': 7,
      'paramsJson': jsonEncode([]),
      'sortOrder': order++,
    });

    // 施肥（有参数：肥料种类 + 用量）
    actions.add({
      'id': 'pa_fertilize',
      'categoryId': CAT_PLANT_ID,
      'name': '施肥',
      'reminderIntervalDays': 30,
      'paramsJson': jsonEncode([
        {
          'id': 'pf_fert_type',
          'name': '肥料种类',
          'type': 'select',
          'options': ['缓释肥', '液肥', '有机肥', '骨粉'],
          'unit': null,
          'required': true,
        },
        {
          'id': 'pf_amount',
          'name': '用量',
          'type': 'text',
          'options': <String>[],
          'unit': 'ml',
          'required': false,
        },
      ]),
      'sortOrder': order++,
    });

    // 除虫
    actions.add({
      'id': 'pa_pest',
      'categoryId': CAT_PLANT_ID,
      'name': '除虫',
      'reminderIntervalDays': 14,
      'paramsJson': jsonEncode([
        {
          'id': 'pp_type',
          'name': '虫种',
          'type': 'text',
          'options': <String>[],
          'unit': null,
          'required': false,
        },
      ]),
      'sortOrder': order++,
    });

    // 换盆
    actions.add({
      'id': 'pa_repot',
      'categoryId': CAT_PLANT_ID,
      'name': '换盆',
      'reminderIntervalDays': 180,
      'paramsJson': jsonEncode([]),
      'sortOrder': order++,
    });

    return actions;
  }

  /// 工具类预置维护动作（保养 / 换刃 / 更换）。
  static List<Map<String, dynamic>> toolActions() {
    final actions = <Map<String, dynamic>>[];
    int order = 0;

    // 保养（有参数：部位 + 方式）
    actions.add({
      'id': 'ta_maintain',
      'categoryId': CAT_TOOL_ID,
      'name': '保养',
      'reminderIntervalDays': 90,
      'paramsJson': jsonEncode([
        {
          'id': 'tm_part',
          'name': '部位',
          'type': 'text',
          'options': <String>[],
          'unit': null,
          'required': false,
        },
        {
          'id': 'tm_method',
          'name': '方式',
          'type': 'select',
          'options': ['上油', '打磨', '更换配件', '除锈'],
          'unit': null,
          'required': true,
        },
      ]),
      'sortOrder': order++,
    });

    // 换刃（周期 365 天）
    actions.add({
      'id': 'ta_blade',
      'categoryId': CAT_TOOL_ID,
      'name': '换刃',
      'reminderIntervalDays': 365,
      'paramsJson': jsonEncode([]),
      'sortOrder': order++,
    });

    // 更换（周期 730 天，12 个月为半年? 这里 730≈2 年；用 730 表示 2 年整检）
    actions.add({
      'id': 'ta_replace',
      'categoryId': CAT_TOOL_ID,
      'name': '更换',
      'reminderIntervalDays': 730,
      'paramsJson': jsonEncode([]),
      'sortOrder': order++,
    });

    return actions;
  }
}
