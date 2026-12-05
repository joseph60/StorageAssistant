import 'package:flutter_test/flutter_test.dart';
import 'package:storage_core/storage_core.dart';

import '../../test_utils/helpers.dart';

void main() {
  group('DeviceIdentity roundtrip', () {
    test('toMap/fromMap with all fields', () {
      final di = DeviceIdentity(
        rawId: 'AA:BB:CC',
        channel: DeviceChannel.nfc,
        readableName: '厨房',
      );
      final restored = DeviceIdentity.fromMap(di.toMap());
      expect(restored.rawId, 'AA:BB:CC');
      expect(restored.channel, DeviceChannel.nfc);
      expect(restored.readableName, '厨房');
    });

    test('fromMap defaults channel to nfc when missing', () {
      final restored = DeviceIdentity.fromMap({'rawId': 'X', 'channel': null});
      expect(restored.channel, DeviceChannel.nfc);
    });

    test('channel name roundtrip for every value', () {
      for (final c in DeviceChannel.values) {
        final restored = DeviceIdentity.fromMap({
          'rawId': 'r',
          'channel': c.name,
        });
        expect(restored.channel, c);
      }
    });
  });

  group('Container', () {
    test('location/coverImagePath roundtrip + copyWith clear', () {
      final c = Container(
        identity: DeviceIdentity(rawId: 'AA', channel: DeviceChannel.nfc),
        name: '书房',
        location: '主卧',
        coverImagePath: '/data/cover.jpg',
        createdAt: DateTime(2026),
        lastAccessAt: DateTime(2026),
      );
      final restored = Container.fromMap(c.toMap());
      expect(restored.location, '主卧');
      expect(restored.coverImagePath, '/data/cover.jpg');

      // copyWith 替换
      expect(restored.copyWith(location: '客厅').location, '客厅');
      // copyWith 清空
      expect(
          restored.copyWith(clearLocation: true).location, isNull);
      expect(
          restored.copyWith(clearCover: true).coverImagePath, isNull);
    });

    test('toMap exposes rawId/channel/name + fromMap rebuilds identity', () {
      final c = makeContainer(rawId: 'FF:EE', name: '阳台');
      final restored = Container.fromMap(c.toMap());
      expect(restored.rawId, 'FF:EE');
      expect(restored.channel, DeviceChannel.nfc);
      expect(restored.name, '阳台');
      expect(restored.identity.readableName, isNull);
      expect(restored.createdAt, c.createdAt);
      expect(restored.lastAccessAt, c.lastAccessAt);
    });

    test('toMap carries readableName into identity', () {
      final c = Container(
        identity:
            DeviceIdentity(rawId: 'QR-1', channel: DeviceChannel.qr, readableName: '绿植架'),
        name: 'n',
        createdAt: DateTime(2025),
        lastAccessAt: DateTime(2025),
      );
      final restored = Container.fromMap(c.toMap());
      expect(restored.identity.readableName, '绿植架');
      expect(restored.channel, DeviceChannel.qr);
    });

    test('copyWith updates fields, keeps identity when unspecified', () {
      final c = makeContainer(rawId: 'AA', name: '厨房');
      final renamed = c.copyWith(name: '客厅', lastAccessAt: DateTime(2026));
      expect(renamed.name, '客厅');
      expect(renamed.lastAccessAt, DateTime(2026));
      expect(renamed.rawId, 'AA');
    });
  });
}
