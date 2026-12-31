import 'package:sqflite/sqflite.dart'
    show Database, inMemoryDatabasePath, ConflictAlgorithm;
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;
import 'package:storage_core/storage_core.dart';

/// 测试用：封装 in-memory SQLite 的初始化与建库。
/// 依赖 sqflite_common_ffi（需联网下载原生 SQLite DLL）。
///
/// 用法（在测试组里）：
/// ```
/// final db = await TestDb.open();
/// final service = DatabaseService.withDatabase(db);
/// await TestDb.close(db);
/// ```
class TestDb {
  static bool _ffiInited = false;

  /// 初始化 FFI（进程级，只需一次）。在 setUpAll 里调用。
  static void ensureFfi() {
    if (!_ffiInited) {
      sqfliteFfiInit();
      _ffiInited = true;
    }
  }

  /// 打开一个全新 in-memory 库，并执行 v2 建表 + 预置类别。
  static Future<Database> open({
    void Function(Database)? onCreateExtra,
  }) async {
    ensureFfi();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute('PRAGMA foreign_keys = ON;');
    await DatabaseMigrations.onV2Create(db);
    await seedPresetCategories(db);
    if (onCreateExtra != null) onCreateExtra(db);
    return db;
  }

  /// 打开一个空的 in-memory 库（不建表），用于测试 v1→v2 迁移。
  static Future<Database> openEmpty() async {
    ensureFfi();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute('PRAGMA foreign_keys = ON;');
    return db;
  }

  /// 预置类别（花草 + 杂物 + 花草动作）。幂等：已存在则跳过。
  /// 独立出来便于测试直接复用，不依赖 DatabaseService 私有方法。
  static Future<void> seedPresetCategories(Database db) async {
    final existing = await db.query('categories', columns: ['id']);
    final ids = existing.map((r) => r['id'] as String).toSet();

    for (final p in PresetCategories.toMaps()) {
      if (!ids.contains(p['id'])) {
        await db.insert('categories', p,
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }

    // 花草动作（仅当该类别存在且动作表为空时）
    final plant = await db.query('categories',
        where: 'id = ?', whereArgs: [PresetCategories.CAT_PLANT_ID]);
    if (plant.isNotEmpty) {
      final ca = await db.query('category_actions',
          where: 'categoryId = ?',
          whereArgs: [PresetCategories.CAT_PLANT_ID]);
      if (ca.isEmpty) {
        for (final a in PresetCategories.plantActions()) {
          await db.insert('category_actions', a,
              conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }
    }
  }

  static Future<void> close(Database db) => db.close();
}
