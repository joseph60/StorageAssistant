import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;
import 'package:storage_core/storage_core.dart';
import '../test_utils/in_memory_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DatabaseService db;
  late ItemRepository repo;
  late Database rawDb;

  setUp(() async {
    rawDb = await TestDb.open();
    db = DatabaseService.withDatabase(rawDb);
    repo = ItemRepository(db);
    // items 表外键指向 containers(rawId)，先建好测试用的容器
    for (final cid in ['C1', 'C2']) {
      await db.insertContainer(Container(
        identity: DeviceIdentity(rawId: cid, channel: DeviceChannel.nfc),
        name: '容器 $cid',
        createdAt: DateTime(2025),
        lastAccessAt: DateTime(2025),
      ));
    }
  });

  tearDown(() async {
    await TestDb.close(rawDb);
  });

  group('ItemRepository.create', () {
    test('persists item + writes a create event', () async {
      final item = await repo.create(
        containerId: 'AA:BB',
        name: '龟背竹',
        categoryId: 'preset_plant',
        attrValues: const {'pf_fert_type': '缓释肥'},
      );
      expect(item.id, isNotNull);

      final loaded = await db.getItemById(item.id!);
      expect(loaded!.name, '龟背竹');
      expect(loaded.categoryId, 'preset_plant');
      expect(loaded.attrValues['pf_fert_type'], '缓释肥');

      final events = await db.getItemEvents(item.id!);
      expect(events, hasLength(1));
      expect(events.single.type, ItemEventType.create);
      expect(events.single.containerTo, 'AA:BB');
    });
  });

  group('ItemRepository.search', () {
    setUp(() async {
      await repo.create(containerId: 'C1', name: '酱油', categoryId: 'preset_misc');
      await repo.create(containerId: 'C1', name: '龟背竹', categoryId: 'preset_plant');
      await repo.create(containerId: 'C2', name: '发财树', categoryId: 'preset_plant');
    });

    test('by nameLike', () async {
      final r = await repo.search(nameLike: '树');
      expect(r.map((i) => i.name), ['发财树']);
    });

    test('by categoryId', () async {
      final r = await repo.search(categoryId: 'preset_plant');
      expect(r, hasLength(2));
      expect(r.map((i) => i.name), containsAll(['龟背竹', '发财树']));
    });

    test('combined name + category + container', () async {
      final r =
          await repo.search(nameLike: '树', categoryId: 'preset_plant', containerId: 'C2');
      expect(r, hasLength(1));
      expect(r.single.name, '发财树');
      // 同条件但容器不同 → 空
      final none =
          await repo.search(nameLike: '树', categoryId: 'preset_plant', containerId: 'C1');
      expect(none, isEmpty);
    });

    test('no conditions returns all', () async {
      expect(await repo.search(), hasLength(3));
    });
  });

  group('ItemRepository.moveItem', () {
    test('changes containerId + writes move event with from/to', () async {
      final item = await repo.create(containerId: 'C1', name: '东西');
      await repo.moveItem(item.id!, 'C1', 'C2');

      final loaded = await db.getItemById(item.id!);
      expect(loaded!.containerId, 'C2');

      final events = await db.getItemEvents(item.id!);
      final move = events.firstWhere((e) => e.type == ItemEventType.move);
      expect(move.containerFrom, 'C1');
      expect(move.containerTo, 'C2');
    });
  });

  group('ItemRepository.delete', () {
    test('removes item but KEEPS its delete event (no CASCADE)', () async {
      final item = await repo.create(containerId: 'C1', name: '临时物');
      await repo.delete(item.id!);

      // 物品没了
      expect(await db.getItemById(item.id!), isNull);
      // 但事件保留（item_events 无外键 CASCADE）
      final events = await db.getItemEvents(item.id!);
      expect(events, hasLength(2)); // create + delete
      expect(events.map((e) => e.type), containsAll([
        ItemEventType.create,
        ItemEventType.delete,
      ]));
    });
  });

  group('ItemRepository.getHistory', () {
    test('returns events in descending order', () async {
      final item = await repo.create(containerId: 'C1', name: 'x');
      await repo.moveItem(item.id!, 'C1', 'C2');
      final h = await repo.getHistory(item.id!);
      expect(h, hasLength(2));
      // 最新在前：move（发生时间 == 现在）在 create 前，或按 occurredAt 倒序
      expect(h.first.occurredAt.isAfter(h.last.occurredAt) ||
          h.first.occurredAt.isAtSameMomentAs(h.last.occurredAt), isTrue);
    });
  });
}
