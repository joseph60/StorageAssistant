import 'package:flutter_test/flutter_test.dart';
import 'package:storage_core/storage_core.dart';

import '../../test_utils/helpers.dart';

void main() {
  group('Item.toMap / fromMap roundtrip', () {
    test('full item roundtrips', () {
      final item = makeItem(
        containerId: 'AA:BB',
        name: '龟背竹',
        categoryId: 'preset_plant',
        attrValues: const {
          'pf_fert_type': '缓释肥',
          'pf_amount': '30',
        },
        imagePath: '/img/a.jpg',
        videoPath: '/vid/b.mp4',
        remark: '阳台',
      );

      final restored = Item.fromMap(item.toMap());

      expect(restored.id, item.id);
      expect(restored.containerId, 'AA:BB');
      expect(restored.name, '龟背竹');
      expect(restored.categoryId, 'preset_plant');
      expect(restored.attrValues['pf_fert_type'], '缓释肥');
      expect(restored.attrValues['pf_amount'], '30');
      expect(restored.imagePath, '/img/a.jpg');
      expect(restored.videoPath, '/vid/b.mp4');
      expect(restored.remark, '阳台');
      expect(restored.createdAt, item.createdAt);
      expect(restored.updatedAt, item.updatedAt);
    });

    test('nullable fields stay null', () {
      final item = Item(
        containerId: 'AA:BB',
        name: 'x',
        createdAt: DateTime(2025),
        updatedAt: DateTime(2025),
      );
      final restored = Item.fromMap(item.toMap());
      expect(restored.id, isNull);
      expect(restored.categoryId, isNull);
      expect(restored.imagePath, isNull);
      expect(restored.attrValues, isEmpty);
    });

    test('empty attrValues maps to empty map not null', () {
      final restored = Item.fromMap(makeItem().toMap());
      expect(restored.attrValues, isA<Map<String, dynamic>>());
      expect(restored.attrValues, isEmpty);
    });

    test('expireDate roundtrips (set and null)', () {
      final withExpire = makeItem(expireDate: DateTime(2027, 6, 1));
      expect(Item.fromMap(withExpire.toMap()).expireDate,
          DateTime(2027, 6, 1));

      final noExpire = makeItem(); // expireDate 未设 = null
      expect(noExpire.expireDate, isNull);
      expect(Item.fromMap(noExpire.toMap()).expireDate, isNull);
    });

    test('copyWith clearExpireDate overrides the new value', () {
      final item = makeItem(expireDate: DateTime(2027, 6, 1));
      expect(item.copyWith(clearExpireDate: true).expireDate, isNull);
      expect(item.copyWith(expireDate: DateTime(2028)).expireDate,
          DateTime(2028, 1, 1));
      expect(item.copyWith().expireDate, DateTime(2027, 6, 1)); // 未动保持
    });
  });

  group('Item.copyWith', () {
    test('clearImagePath overrides the new value', () {
      final item = makeItem(imagePath: '/a.jpg', videoPath: '/b.mp4');
      final cleared = item.copyWith(imagePath: '/c.jpg', clearImagePath: true);
      expect(cleared.imagePath, isNull); // clear 标志优先

      final replaced = item.copyWith(imagePath: '/c.jpg');
      expect(replaced.imagePath, '/c.jpg'); // 不 clear 时替换
    });

    test('clearVideoPath symmetric', () {
      final item = makeItem(videoPath: '/b.mp4');
      expect(item.copyWith(videoPath: '/z.mp4', clearVideoPath: true).videoPath, isNull);
      expect(item.copyWith(videoPath: '/z.mp4').videoPath, '/z.mp4');
    });

    test('copyWith preserves unchanged fields', () {
      final item = makeItem(name: '酱油', categoryId: 'preset_misc');
      final updated = item.copyWith(name: '生抽', updatedAt: DateTime(2026));
      expect(updated.name, '生抽');
      expect(updated.updatedAt, DateTime(2026));
      expect(updated.categoryId, 'preset_misc'); // 未动
      expect(updated.containerId, item.containerId);
    });
  });
}
