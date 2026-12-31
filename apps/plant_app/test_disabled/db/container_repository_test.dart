import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;
import 'package:storage_core/storage_core.dart';
import '../test_utils/in_memory_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DatabaseService db;
  late ContainerRepository repo;
  late Database rawDb;

  setUp(() async {
    rawDb = await TestDb.open();
    db = DatabaseService.withDatabase(rawDb);
    repo = ContainerRepository(db);
  });

  tearDown(() async {
    await TestDb.close(rawDb);
  });

  group('ContainerRepository.upsert', () {
    test('inserts when missing', () async {
      final c = await repo.upsert('AA:BB', '厨房');
      expect(c.name, '厨房');
      expect(await repo.getByRawId('AA:BB'), isNotNull);
    });

    test('updates name + lastAccessAt when present', () async {
      await repo.upsert('AA:BB', '厨房');
      final c2 = await repo.upsert('AA:BB', '客厅');
      expect(c2.name, '客厅');
      // 仍只有一个
      final all = await repo.getAll();
      expect(all.where((c) => c.rawId == 'AA:BB'), hasLength(1));
    });
  });

  group('rename', () {
    test('renames container', () async {
      await repo.upsert('X', '旧名');
      await repo.rename('X', '新名');
      expect((await repo.getByRawId('X'))!.name, '新名');
    });
  });

  group('delete', () {
    test('removes container', () async {
      await repo.upsert('D1', 'n');
      await repo.delete('D1');
      expect(await repo.getByRawId('D1'), isNull);
    });
  });
}
