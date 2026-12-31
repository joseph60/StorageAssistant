import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;
import 'package:storage_core/storage_core.dart';
import '../../test_utils/in_memory_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DatabaseService svc;
  late Database rawDb;

  setUp(() async {
    rawDb = await TestDb.open();
    svc = DatabaseService.withDatabase(rawDb);
  });

  tearDown(() async {
    await TestDb.close(rawDb);
  });

  group('DatabaseService Container CRUD', () {
    test('insert / get / update / delete', () async {
      final c = Container(
        identity: DeviceIdentity(rawId: 'R1', channel: DeviceChannel.nfc),
        name: 'n',
        createdAt: DateTime(2025),
        lastAccessAt: DateTime(2025),
      );
      await svc.insertContainer(c);
      expect((await svc.getContainerByRawId('R1'))!.name, 'n');

      await svc.updateContainer(c.copyWith(name: 'n2'));
      expect((await svc.getContainerByRawId('R1'))!.name, 'n2');

      await svc.deleteContainer('R1');
      expect(await svc.getContainerByRawId('R1'), isNull);
    });
  });

  group('DatabaseService Item + attrValues JSON column', () {
    test('attrValues survives JSON encode/decode roundtrip', () async {
      final c = Container(
        identity: DeviceIdentity(rawId: 'RC', channel: DeviceChannel.nfc),
        name: 'n',
        createdAt: DateTime(2025),
        lastAccessAt: DateTime(2025),
      );
      await svc.insertContainer(c);

      final item = Item(
        containerId: 'RC',
        name: '龟背竹',
        categoryId: 'preset_plant',
        attrValues: const {
          'pf_fert_type': '液肥',
          'pf_amount': '40',
          'nested': {'ok': true},
        },
        createdAt: DateTime(2025),
        updatedAt: DateTime(2025),
      );
      await svc.insertItem(item);
      final loaded = (await svc.getItemsByContainerId('RC')).single;
      expect(loaded.attrValues['pf_fert_type'], '液肥');
      expect(loaded.attrValues['pf_amount'], '40');
      expect((loaded.attrValues['nested'] as Map)['ok'], isTrue);
    });

    test('empty attrValues stored as {} and read back as empty map',
        () async {
      final c = Container(
        identity: DeviceIdentity(rawId: 'RC2', channel: DeviceChannel.nfc),
        name: 'n',
        createdAt: DateTime(2025),
        lastAccessAt: DateTime(2025),
      );
      await svc.insertContainer(c);
      final item = Item(
        containerId: 'RC2',
        name: 'plain',
        createdAt: DateTime(2025),
        updatedAt: DateTime(2025),
      );
      await svc.insertItem(item);
      final loaded = (await svc.getItemsByContainerId('RC2')).single;
      expect(loaded.attrValues, isEmpty);
    });
  });

  group('DatabaseService searchItems', () {
    test('combines all three conditions', () async {
      await svc.insertContainer(Container(
        identity: DeviceIdentity(rawId: 'C', channel: DeviceChannel.nfc),
        name: 'n',
        createdAt: DateTime(2025),
        lastAccessAt: DateTime(2025),
      ));
      await svc.insertItem(Item(
        containerId: 'C',
        name: '酱油',
        categoryId: 'preset_misc',
        createdAt: DateTime(2025),
        updatedAt: DateTime(2025),
      ));
      await svc.insertItem(Item(
        containerId: 'C',
        name: '醋',
        categoryId: 'preset_misc',
        createdAt: DateTime(2025),
        updatedAt: DateTime(2025),
      ));

      final r = await svc.searchItems(
        nameLike: '酱',
        categoryId: 'preset_misc',
        containerId: 'C',
      );
      expect(r, hasLength(1));
      expect(r.single.name, '酱油');
    });
  });

  group('DatabaseService getUsedMediaPaths', () {
    test('collects image + video paths', () async {
      await svc.insertContainer(Container(
        identity: DeviceIdentity(rawId: 'M', channel: DeviceChannel.nfc),
        name: 'n',
        createdAt: DateTime(2025),
        lastAccessAt: DateTime(2025),
      ));
      await svc.insertItem(Item(
        containerId: 'M',
        name: 'x',
        imagePath: '/i/a.jpg',
        videoPath: '/v/b.mp4',
        createdAt: DateTime(2025),
        updatedAt: DateTime(2025),
      ));
      await svc.insertItem(Item(
        containerId: 'M',
        name: 'y',
        imagePath: '/i/c.jpg',
        createdAt: DateTime(2025),
        updatedAt: DateTime(2025),
      ));
      final paths = await svc.getUsedMediaPaths();
      expect(paths, containsAll(['/i/a.jpg', '/v/b.mp4', '/i/c.jpg']));
    });
  });
}
