import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;
import 'package:storage_core/storage_core.dart';
import '../../test_utils/in_memory_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('onV2Create', () {
    late Database db;

    setUp(() async {
      db = await TestDb.openEmpty();
      await DatabaseMigrations.onV2Create(db);
    });

    tearDown(() async {
      await TestDb.close(db);
    });

    Future<List<String>> tableColumns(String table) async {
      final rows = await db.rawQuery('PRAGMA table_info($table)');
      return rows.map((r) => r['name'] as String).toList();
    }

    test('creates all 6 tables', () async {
      for (final t in ['containers', 'items', 'categories',
          'category_actions', 'item_events', 'care_activities']) {
        expect(await tableExists(db, t), isTrue, reason: 'table $t');
      }
    });

    test('containers has channel + rawId columns', () async {
      final cols = await tableColumns('containers');
      expect(cols, containsAll(['rawId', 'channel', 'readableName', 'name']));
    });

    test('items has categoryId + attrValues columns', () async {
      final cols = await tableColumns('items');
      expect(cols, containsAll(['containerId', 'categoryId', 'attrValues']));
      // 旧列名 tagId / itemName 不应存在
      expect(cols, isNot(contains('tagId')));
    });
  });

  group('preset categories seeding', () {
    late Database db;

    setUp(() async {
      db = await TestDb.openEmpty();
      await DatabaseMigrations.onV2Create(db);
    });

    tearDown(() async {
      await TestDb.close(db);
    });

    test('seeds builtin categories + plant actions', () async {
      await TestDb.seedPresetCategories(db);

      final cats = await db.query('categories', where: 'isBuiltin = 1');
      expect(cats, hasLength(2));
      final ids = cats.map((c) => c['id']).toSet();
      expect(ids, containsAll([PresetCategories.CAT_PLANT_ID, PresetCategories.CAT_MISC_ID]));

      final actions = await db.query(
          'category_actions',
          where: 'categoryId = ?',
          whereArgs: [PresetCategories.CAT_PLANT_ID]);
      expect(actions, hasLength(4)); // 浇水/施肥/除虫/换盆
    });

    test('seeding is idempotent', () async {
      await TestDb.seedPresetCategories(db);
      await TestDb.seedPresetCategories(db);

      final cats = await db.query('categories');
      final actions = await db.query('category_actions');
      expect(cats, hasLength(2));
      expect(actions, hasLength(4));
    });
  });

  group('container type backfill', () {
    late Database db;

    Future<void> seed({String? catA, String? catB, String? catC}) async {
      db = await TestDb.open();
      final ts = '2024-01-01T00:00:00.000';
      // 容器 A：有"花草"类物品
      await db.insert('containers', {
        'id': 'c1', 'rawId': 'A', 'channel': 'nfc', 'name': '花盆',
        'createdAt': ts, 'lastAccessAt': ts,
      });
      await db.insert('items', {
        'id': 'i1', 'containerId': 'A', 'name': '绿萝',
        'imagePath': null, 'videoPath': null, 'remark': null,
        'categoryId': 'preset_plant', 'attrValues': '{}',
        'createdAt': ts, 'updatedAt': ts,
      });
      // 容器 B：只有"无类别"物品
      await db.insert('containers', {
        'id': 'c2', 'rawId': 'B', 'channel': 'nfc', 'name': '杂物箱',
        'createdAt': ts, 'lastAccessAt': ts,
      });
      await db.insert('items', {
        'id': 'i2', 'containerId': 'B', 'name': '螺丝刀',
        'imagePath': null, 'videoPath': null, 'remark': null,
        'categoryId': null, 'attrValues': '{}',
        'createdAt': ts, 'updatedAt': ts,
      });
      // 容器 C：空容器
      await db.insert('containers', {
        'id': 'c3', 'rawId': 'C', 'channel': 'nfc', 'name': '空箱',
        'createdAt': ts, 'lastAccessAt': ts,
      });
    }

    tearDown(() async {
      await TestDb.close(db);
    });

    test('backfills from items: plant -> preset_plant, no-cat -> preset_misc, empty -> null',
        () async {
      await seed();
      await DatabaseMigrations.backfillContainerCategories(db);

      final a = (await db.query('containers', where: 'rawId = ?', whereArgs: ['A'])).single;
      final b = (await db.query('containers', where: 'rawId = ?', whereArgs: ['B'])).single;
      final c = (await db.query('containers', where: 'rawId = ?', whereArgs: ['C'])).single;
      expect(a['categoryId'], 'preset_plant');
      expect(b['categoryId'], 'preset_misc');
      expect(c['categoryId'], isNull);
    });

    test('is idempotent: does not overwrite an already-set categoryId', () async {
      await seed();
      // 先手动给容器 A 一个自定义类别，回填不应覆盖
      await db.update('containers', {'categoryId': 'custom_x'},
          where: 'rawId = ?', whereArgs: ['A']);
      await DatabaseMigrations.backfillContainerCategories(db);
      final a = (await db.query('containers', where: 'rawId = ?', whereArgs: ['A'])).single;
      expect(a['categoryId'], 'custom_x');
    });

    test('ensureV2Schema fast path also backfills (already-v2 db)', () async {
      // 已完整 v2 的库（TestDb.open 建了全部表），直接跑 ensureV2Schema
      await seed();
      await DatabaseMigrations.ensureV2Schema(db);
      final a = (await db.query('containers', where: 'rawId = ?', whereArgs: ['A'])).single;
      expect(a['categoryId'], 'preset_plant');
    });
  });

  group('onUpgrade v1 -> v2', () {
    test('migrates tags->containers and items.tagId->containerId', () async {
      final db = await TestDb.openEmpty();
      // 建 v1 schema 并灌数据
      await db.execute('''
        CREATE TABLE tags (
          id TEXT PRIMARY KEY, tagId TEXT NOT NULL UNIQUE,
          tagName TEXT NOT NULL, createdAt TEXT NOT NULL, lastAccessAt TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE items (
          id TEXT PRIMARY KEY, tagId TEXT NOT NULL, itemName TEXT NOT NULL,
          imagePath TEXT, videoPath TEXT, remark TEXT,
          createdAt TEXT NOT NULL, updatedAt TEXT NOT NULL
        )
      ''');
      final ts = '2020-01-01T00:00:00.000';
      await db.insert('tags', {
        'id': 't1', 'tagId': 'AA:BB', 'tagName': '客厅',
        'createdAt': ts, 'lastAccessAt': ts,
      });
      await db.insert('items', {
        'id': 'i1', 'tagId': 'AA:BB', 'itemName': '沙发',
        'imagePath': null, 'videoPath': null, 'remark': null,
        'createdAt': ts, 'updatedAt': ts,
      });

      // 跑迁移：老 v1 库直接 onUpgrade（不先 onV2Create，避免重复建 items）
      await DatabaseMigrations.onUpgrade(db, 1, 2);

      // tags 表被删
      expect(await tableExists(db, 'tags'), isFalse);

      // 容器数据承接
      final containers = await db.query('containers');
      expect(containers, hasLength(1));
      expect(containers.first['rawId'], 'AA:BB');
      expect(containers.first['name'], '客厅');
      expect(containers.first['channel'], 'nfc');

      // items 列改名 + 数据承接
      final items = await db.query('items');
      expect(items, hasLength(1));
      expect(items.first['containerId'], 'AA:BB');
      expect(items.first['name'], '沙发');

      await TestDb.close(db);
    });

    test('old data preserved on upgrade (multiple rows, no loss)', () async {
      final db = await TestDb.openEmpty();
      await db.execute('''
        CREATE TABLE tags (
          id TEXT PRIMARY KEY, tagId TEXT NOT NULL UNIQUE,
          tagName TEXT NOT NULL, createdAt TEXT NOT NULL, lastAccessAt TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE items (
          id TEXT PRIMARY KEY, tagId TEXT NOT NULL, itemName TEXT NOT NULL,
          imagePath TEXT, videoPath TEXT, remark TEXT,
          createdAt TEXT NOT NULL, updatedAt TEXT NOT NULL
        )
      ''');
      final ts = '2020-01-01T00:00:00.000';
      await db.insert('tags', {
        'id': 't1', 'tagId': 'AA', 'tagName': '客厅',
        'createdAt': ts, 'lastAccessAt': ts,
      });
      await db.insert('tags', {
        'id': 't2', 'tagId': 'BB', 'tagName': '厨房',
        'createdAt': ts, 'lastAccessAt': ts,
      });
      await db.insert('items', {
        'id': 'i1', 'tagId': 'AA', 'itemName': '沙发',
        'imagePath': null, 'videoPath': null, 'remark': null,
        'createdAt': ts, 'updatedAt': ts,
      });
      await db.insert('items', {
        'id': 'i2', 'tagId': 'BB', 'itemName': '酱油',
        'imagePath': '/a.jpg', 'videoPath': null, 'remark': 'r',
        'createdAt': ts, 'updatedAt': ts,
      });

      await DatabaseMigrations.onUpgrade(db, 1, 2);

      // 两个容器、两个物品都在，且旧字段映射正确、媒体/备注保留
      expect(await db.query('containers'), hasLength(2));
      final items = await db.query('items');
      expect(items, hasLength(2));
      final soy = items.firstWhere((m) => m['name'] == '酱油');
      expect(soy['containerId'], 'BB');
      expect(soy['imagePath'], '/a.jpg');
      expect(soy['remark'], 'r');
      expect(soy['categoryId'], isNull);
      await TestDb.close(db);
    });

    test('upgrades gracefully when items table is absent (tags only)', () async {
      final db = await TestDb.openEmpty();
      final ts = '2020-01-01T00:00:00.000';
      await db.execute('''
        CREATE TABLE tags (
          id TEXT PRIMARY KEY, tagId TEXT NOT NULL UNIQUE,
          tagName TEXT NOT NULL, createdAt TEXT NOT NULL, lastAccessAt TEXT NOT NULL
        )
      ''');
      await db.insert('tags', {
        'id': 't1', 'tagId': 'AA', 'tagName': '阳台',
        'createdAt': ts, 'lastAccessAt': ts,
      });

      // 不抛异常，containers 承接、items 表被建出来（空）
      await DatabaseMigrations.onUpgrade(db, 1, 2);
      expect(await tableExists(db, 'tags'), isFalse);
      expect((await db.query('containers')).single['rawId'], 'AA');
      expect(await tableExists(db, 'items'), isTrue);
      await TestDb.close(db);
    });

    test('is idempotent when run on an already-v2 database (no data loss)',
        () async {
      final db = await TestDb.openEmpty();
      await db.execute('''
        CREATE TABLE containers (
          id TEXT PRIMARY KEY, rawId TEXT NOT NULL UNIQUE, channel TEXT NOT NULL
            DEFAULT 'nfc', readableName TEXT, name TEXT NOT NULL,
          createdAt TEXT NOT NULL, lastAccessAt TEXT NOT NULL
        )
      ''');
      await db.insert('containers', {
        'id': 'c1', 'rawId': 'ZZ', 'channel': 'nfc', 'name': '书房',
        'createdAt': '2024-01-01', 'lastAccessAt': '2024-01-01',
      });

      // 已是 v2，再跑一遍 ensureV2Schema 不应丢数据、不应报错
      await DatabaseMigrations.ensureV2Schema(db);
      expect((await db.query('containers')).single['rawId'], 'ZZ');
      // 各 v2 表都在
      for (final t in [
        'items',
        'categories',
        'category_actions',
        'item_events',
        'care_activities'
      ]) {
        expect(await tableExists(db, t), isTrue, reason: 'table $t');
      }
      await TestDb.close(db);
    });

    test('ensureV2Schema heals a v1 db left without onUpgrade running',
        () async {
      // 模拟"version 字段异常导致 onUpgrade 没触发"：库还是 v1 结构
      final db = await TestDb.openEmpty();
      final ts = '2020-01-01T00:00:00.000';
      await db.execute('''
        CREATE TABLE tags (
          id TEXT PRIMARY KEY, tagId TEXT NOT NULL UNIQUE,
          tagName TEXT NOT NULL, createdAt TEXT NOT NULL, lastAccessAt TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE items (
          id TEXT PRIMARY KEY, tagId TEXT NOT NULL, itemName TEXT NOT NULL,
          imagePath TEXT, videoPath TEXT, remark TEXT,
          createdAt TEXT NOT NULL, updatedAt TEXT NOT NULL
        )
      ''');
      await db.insert('tags', {
        'id': 't1', 'tagId': 'CC', 'tagName': '柜子',
        'createdAt': ts, 'lastAccessAt': ts,
      });
      await db.insert('items', {
        'id': 'i1', 'tagId': 'CC', 'itemName': '书',
        'imagePath': null, 'videoPath': null, 'remark': null,
        'createdAt': ts, 'updatedAt': ts,
      });

      await DatabaseMigrations.ensureV2Schema(db);
      expect(await tableExists(db, 'tags'), isFalse);
      expect((await db.query('containers')).single['rawId'], 'CC');
      expect((await db.query('items')).single['name'], '书');
      await TestDb.close(db);
    });

    test('ensureV2Schema adds missing containers columns to old v2 db',
        () async {
      // 模拟旧 v2 库：containers 表已建但没有 location/coverImagePath 列
      final db = await TestDb.openEmpty();
      await db.execute('''
        CREATE TABLE containers (
          id TEXT PRIMARY KEY, rawId TEXT NOT NULL UNIQUE, channel TEXT NOT NULL
            DEFAULT 'nfc', readableName TEXT, name TEXT NOT NULL,
          createdAt TEXT NOT NULL, lastAccessAt TEXT NOT NULL
        )
      ''');
      final ts = '2024-01-01T00:00:00.000';
      await db.insert('containers', {
        'id': 'c1', 'rawId': 'ZZ', 'channel': 'nfc', 'name': '书房',
        'createdAt': ts, 'lastAccessAt': ts,
      });

      await DatabaseMigrations.ensureV2Schema(db);

      // 新列已补上，旧数据保留
      final cols = await db.rawQuery('PRAGMA table_info(containers)');
      final names = cols.map((r) => r['name']).toSet();
      expect(names, containsAll(['location', 'coverImagePath']));
      expect((await db.query('containers')).single['rawId'], 'ZZ');
      expect((await db.query('containers')).single['name'], '书房');

      // 可写入新列
      await db.update('containers', {'location': '主卧'},
          where: 'rawId = ?', whereArgs: ['ZZ']);
      expect((await db.query('containers')).single['location'], '主卧');
      await TestDb.close(db);
    });
  });
}

/// 表是否存在
Future<bool> tableExists(Database db, String table) async {
  final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='$table'");
  return rows.isNotEmpty;
}
