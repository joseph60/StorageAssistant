import 'package:flutter_test/flutter_test.dart';
import 'package:storage_daily/storage_daily.dart';
import 'package:storage_core/storage_core.dart';

Item _item({String? domain, DateTime? expireDate, String? categoryId}) => Item(
      containerId: 'C1',
      name: 'x',
      domain: domain,
      categoryId: categoryId,
      expireDate: expireDate,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

Container _container({String? domain, String? categoryId}) => Container(
      identity: DeviceIdentity(rawId: 'C1', channel: DeviceChannel.nfc),
      name: '箱',
      domain: domain,
      categoryId: categoryId,
      createdAt: DateTime(2026, 1, 1),
      lastAccessAt: DateTime(2026, 1, 1),
    );

void main() {
  final now = DateTime(2026, 12, 28);

  group('StorageDailyService.expiryStatus', () {
    test('null expireDate -> notSet', () {
      final svc = StorageDailyService();
      expect(svc.expiryStatus(_item(), now: now), ExpiryStatus.notSet);
    });

    test('future date far out -> valid', () {
      final svc = StorageDailyService();
      final i = _item(expireDate: DateTime(2028, 1, 1));
      expect(svc.expiryStatus(i, now: now), ExpiryStatus.valid);
    });

    test('date within warnDays -> expiring', () {
      final svc = StorageDailyService();
      final i = _item(expireDate: DateTime(2026, 12, 30)); // 2 天后
      expect(svc.expiryStatus(i, now: now), ExpiryStatus.expiring);
    });

    test('date in the past -> expired', () {
      final svc = StorageDailyService();
      final i = _item(expireDate: DateTime(2026, 12, 1));
      expect(svc.expiryStatus(i, now: now), ExpiryStatus.expired);
      expect(svc.isExpired(i, now: now), isTrue);
    });

    test('date today -> expiring (boundary, not expired)', () {
      final svc = StorageDailyService();
      final i = _item(expireDate: DateTime(2026, 12, 28));
      expect(svc.expiryStatus(i, now: now), ExpiryStatus.expiring);
    });
  });

  group('StorageDailyService.groupByExpiry', () {
    test('buckets items by status', () {
      final svc = StorageDailyService();
      final items = [
        _item(), // notSet
        _item(expireDate: DateTime(2026, 11, 1)), // expired
        _item(expireDate: DateTime(2026, 12, 30)), // expiring
        _item(expireDate: DateTime(2027, 6, 1)), // valid
      ];
      final groups = svc.groupByExpiry(items, now: now);
      expect(groups[ExpiryStatus.notSet]!.length, 1);
      expect(groups[ExpiryStatus.expired]!.length, 1);
      expect(groups[ExpiryStatus.expiring]!.length, 1);
      expect(groups[ExpiryStatus.valid]!.length, 1);
    });
  });

  group('StorageDailyService.validateMove', () {
    test('same domain+category move is ok', () {
      final svc = StorageDailyService();
      final item = _item(domain: PresetDomains.plant, categoryId: 'preset_plant');
      final from = _container(domain: PresetDomains.plant);
      final to = _container(domain: PresetDomains.plant, categoryId: 'preset_plant');
      expect(svc.validateMove(item, from, to), isNull);
    });

    test('domain mismatch blocks move', () {
      final svc = StorageDailyService();
      final item = _item(domain: PresetDomains.plant);
      final from = _container(domain: PresetDomains.plant);
      final to = _container(domain: PresetDomains.storage);
      expect(svc.validateMove(item, from, to), contains('模块'));
    });

    test('category mismatch blocks move', () {
      final svc = StorageDailyService();
      final item = _item(categoryId: 'preset_misc');
      final from = _container();
      final to = _container(categoryId: 'preset_plant');
      expect(svc.validateMove(item, from, to), contains('锁定类别'));
    });

    test('null container locks allow move', () {
      final svc = StorageDailyService();
      final item = _item(domain: PresetDomains.plant, categoryId: 'preset_plant');
      expect(svc.validateMove(item, _container(), _container()), isNull);
    });

    test('item with no domain falls back to misc, blocked by storage-locked target',
        () {
      final svc = StorageDailyService();
      // item.domain=null → parse→misc；目标锁 storage 域 → misc≠storage 被拦
      final item = _item(domain: null, categoryId: 'preset_misc');
      final to = _container(domain: PresetDomains.storage);
      expect(svc.validateMove(item, _container(), to), contains('模块'));
    });

    test('storage-locked container rejects plant item via domain', () {
      final svc = StorageDailyService();
      final item = _item(domain: PresetDomains.plant);
      final to = _container(domain: PresetDomains.storage);
      expect(svc.validateMove(item, _container(), to), contains('模块'));
    });

    test('same category+domain move passes even when source is locked', () {
      final svc = StorageDailyService();
      final item = _item(domain: PresetDomains.plant, categoryId: 'preset_plant');
      final from = _container(domain: PresetDomains.plant, categoryId: 'preset_plant');
      final to = _container(domain: PresetDomains.plant, categoryId: 'preset_plant');
      expect(svc.validateMove(item, from, to), isNull);
    });

    test('target lock checked, not source lock', () {
      final svc = StorageDailyService();
      // source 容器锁 plant，但目标未锁 → 不受 source 限制，只看目标
      final item = _item(domain: PresetDomains.plant, categoryId: 'preset_plant');
      final from = _container(domain: PresetDomains.plant, categoryId: 'preset_plant');
      final to = _container(); // 目标未锁定
      expect(svc.validateMove(item, from, to), isNull);
    });
  });
}
