import 'package:flutter_test/flutter_test.dart';
import 'package:storage_core/storage_core.dart';

void main() {
  group('PresetDomains', () {
    test('parse known values return themselves', () {
      expect(PresetDomains.parse(PresetDomains.plant), PresetDomains.plant);
      expect(PresetDomains.parse(PresetDomains.storage), PresetDomains.storage);
      expect(PresetDomains.parse(PresetDomains.tool), PresetDomains.tool);
      expect(PresetDomains.parse(PresetDomains.misc), PresetDomains.misc);
    });

    test('parse null/empty/unknown falls back to misc', () {
      expect(PresetDomains.parse(null), PresetDomains.misc);
      expect(PresetDomains.parse(''), PresetDomains.misc);
      expect(PresetDomains.parse('unknown_domain'), PresetDomains.misc);
      expect(PresetDomains.parse('PLANT'), PresetDomains.misc); // 大小写敏感
    });

    test('displayName for known + unknown values', () {
      expect(PresetDomains.displayName(PresetDomains.plant), '养花种草');
      expect(PresetDomains.displayName(PresetDomains.storage), '日常收纳');
      expect(PresetDomains.displayName(PresetDomains.tool), '工具维护');
      expect(PresetDomains.displayName(PresetDomains.misc), '未分域');
      // 未知值 → 回退到 misc 的显示名
      expect(PresetDomains.displayName('bogus'), PresetDomains.displayName(PresetDomains.misc));
    });

    test('all excludes misc (it is the fallback, not a real module)', () {
      expect(PresetDomains.all, isNot(contains(PresetDomains.misc)));
      expect(PresetDomains.all, containsAll([PresetDomains.plant, PresetDomains.storage, PresetDomains.tool]));
    });

    test('allIncludingFallback includes misc', () {
      expect(PresetDomains.allIncludingFallback, contains(PresetDomains.misc));
      expect(PresetDomains.allIncludingFallback.length, PresetDomains.all.length + 1);
    });
  });

  group('Item domain roundtrip', () {
    test('domain set roundtrips via toMap/fromMap', () {
      final item = Item(
        containerId: 'C1',
        name: '绿萝',
        domain: PresetDomains.plant,
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      final restored = Item.fromMap(item.toMap());
      expect(restored.domain, PresetDomains.plant);
    });

    test('domain null roundtrips as null', () {
      final item = Item(
        containerId: 'C1',
        name: 'x',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      expect(item.domain, isNull);
      expect(Item.fromMap(item.toMap()).domain, isNull);
    });

    test('copyWith clearDomain overrides to null', () {
      final item = Item(
        containerId: 'C1',
        name: 'x',
        domain: PresetDomains.plant,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      expect(item.copyWith(clearDomain: true).domain, isNull);
      expect(item.copyWith(domain: PresetDomains.storage).domain, PresetDomains.storage);
      expect(item.copyWith().domain, PresetDomains.plant); // 未动保持
    });
  });

  group('Container domain roundtrip', () {
    test('domain set roundtrips', () {
      final c = Container(
        identity: DeviceIdentity(rawId: 'AA:BB', channel: DeviceChannel.nfc),
        name: '花盆',
        domain: PresetDomains.plant,
        createdAt: DateTime(2026),
        lastAccessAt: DateTime(2026),
      );
      final restored = Container.fromMap(c.toMap());
      expect(restored.domain, PresetDomains.plant);
    });

    test('copyWith clearDomain symmetric', () {
      final c = Container(
        identity: DeviceIdentity(rawId: 'AA:BB', channel: DeviceChannel.nfc),
        name: '花盆',
        domain: PresetDomains.plant,
        createdAt: DateTime(2026),
        lastAccessAt: DateTime(2026),
      );
      expect(c.copyWith(clearDomain: true).domain, isNull);
      expect(c.copyWith(domain: PresetDomains.storage).domain, PresetDomains.storage);
    });
  });
}
