import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;
import 'package:storage_core/storage_core.dart';
import '../test_utils/in_memory_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DatabaseService db;
  late CategoryRepository catRepo;
  late ItemRepository itemRepo;
  late Database rawDb;

  setUp(() async {
    rawDb = await TestDb.open();
    db = DatabaseService.withDatabase(rawDb);
    catRepo = CategoryRepository(db);
    itemRepo = ItemRepository(db);
  });

  tearDown(() async {
    await TestDb.close(rawDb);
  });

  group('CategoryRepository.create', () {
    test('creates a non-builtin category', () async {
      final cat = await catRepo.create('多肉', hasActions: true);
      expect(cat.isBuiltin, isFalse);
      expect(cat.hasActions, isTrue);

      final loaded = await db.getCategoryById(cat.id);
      expect(loaded!.name, '多肉');
    });
  });

  group('CategoryRepository.rename', () {
    test('builtin category can be renamed', () async {
      final plant = await db.getCategoryById('preset_plant');
      expect(plant, isNotNull);
      await catRepo.rename(plant!.id, '花草（改）');
      final reloaded = await db.getCategoryById(plant.id);
      expect(reloaded!.name, '花草（改）');
    });
  });

  group('CategoryRepository.delete', () {
    test('refuses to delete builtin category', () async {
      final plant = await db.getCategoryById('preset_plant');
      await catRepo.delete(plant!.id);
      // 仍在
      expect(await db.getCategoryById(plant.id), isNotNull);
    });

    test('deleting custom category nulls out items.categoryId', () async {
      final cat = await catRepo.create('临时类', hasActions: false);
      final item =
          await itemRepo.create(containerId: 'C1', name: 'a', categoryId: cat.id);
      await catRepo.delete(cat.id);

      expect(await db.getCategoryById(cat.id), isNull);
      final reloaded = await db.getItemById(item.id!);
      expect(reloaded!.categoryId, isNull); // 置空
    });
  });

  group('CategoryRepository.addAction / removeAction', () {
    test('adds and removes an action on a category', () async {
      final cat = await catRepo.create('鱼类', hasActions: true);
      final action = await catRepo.addAction(
        cat.id,
        Action(
          id: '',
          categoryId: cat.id,
          name: '喂食',
          reminderIntervalDays: 1,
          params: [],
          sortOrder: 0,
        ),
      );
      var loaded = await db.getCategoryById(cat.id);
      expect(loaded!.actions, hasLength(1));
      expect(loaded.actions.single.name, '喂食');

      await catRepo.removeAction(action.id);
      loaded = await db.getCategoryById(cat.id);
      expect(loaded!.actions, isEmpty);
    });
  });
}
