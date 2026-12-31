import 'package:flutter_test/flutter_test.dart';
import 'package:storage_core/storage_core.dart';

import '../../test_utils/helpers.dart';

void main() {
  group('ItemEvent roundtrip', () {
    test('create event', () {
      final e = makeEvent(type: ItemEventType.create, containerTo: 'AA:BB');
      final restored = ItemEvent.fromMap(e.toMap());
      expect(restored.type, ItemEventType.create);
      expect(restored.containerTo, 'AA:BB');
      expect(restored.containerFrom, isNull);
      expect(restored.itemId, 'item-1');
    });

    test('move event carries from + to', () {
      final e = makeEvent(
        type: ItemEventType.move,
        containerFrom: 'AA:BB',
        containerTo: 'CC:DD',
        detail: '从客厅到卧室',
      );
      final restored = ItemEvent.fromMap(e.toMap());
      expect(restored.type, ItemEventType.move);
      expect(restored.containerFrom, 'AA:BB');
      expect(restored.containerTo, 'CC:DD');
      expect(restored.detail, '从客厅到卧室');
    });

    test('all 5 event types roundtrip their name', () {
      for (final t in ItemEventType.values) {
        final e = makeEvent(type: t);
        expect(ItemEvent.fromMap(e.toMap()).type, t);
      }
    });

    test('unknown type string throws (byName)', () {
      expect(() => ItemEvent.fromMap({
            'id': 'x',
            'itemId': 'i',
            'type': 'bogus',
            'detail': '',
            'occurredAt': DateTime(2025).toIso8601String(),
          }), throwsA(anything));
    });
  });

  group('CareActivity roundtrip', () {
    test('roundtrips with paramValues', () {
      final a = makeCareActivity(
        id: 'ca-1',
        itemId: 'item-1',
        actionId: 'pa_fertilize',
        paramValues: const {'pf_fert_type': '液肥', 'pf_amount': '50'},
      );
      final restored = CareActivity.fromMap(a.toMap());
      expect(restored.itemId, 'item-1');
      expect(restored.actionId, 'pa_fertilize');
      expect(restored.paramValues['pf_fert_type'], '液肥');
      expect(restored.paramValues['pf_amount'], '50');
    });

    test('null paramValues becomes empty map', () {
      final a = CareActivity(
        itemId: 'i',
        actionId: 'a',
        performedAt: DateTime(2025),
      );
      expect(a.paramValues, isEmpty);
      final restored = CareActivity.fromMap(a.toMap());
      expect(restored.paramValues, isEmpty);
    });

    test('encodeParamValues / decodeParamValues roundtrip', () {
      const values = {'pf_fert_type': '液肥', 'pf_amount': '50'};
      final json = CareActivity.encodeParamValues(values);
      expect(json, isNotEmpty);
      expect(CareActivity.decodeParamValues(json), values);
      // 空串 / 脏数据容错
      expect(CareActivity.decodeParamValues(null), isEmpty);
      expect(CareActivity.decodeParamValues(''), isEmpty);
      expect(CareActivity.decodeParamValues('{}'), isEmpty);
      expect(CareActivity.decodeParamValues('not-json'), isEmpty);
    });

    test('fromMap accepts DB row shape (paramValuesJson)', () {
      final row = {
        'id': 'ca-2',
        'itemId': 'item-1',
        'actionId': 'ta_maintain',
        'paramValuesJson': '{"tm_method":"上油"}',
        'performedAt': '2026-12-31T10:00:00.000',
      };
      final restored = CareActivity.fromMap(row);
      expect(restored.id, 'ca-2');
      expect(restored.actionId, 'ta_maintain');
      expect(restored.paramValues['tm_method'], '上油');
    });
  });
}
