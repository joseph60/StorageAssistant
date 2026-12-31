import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:storage_core/storage_core.dart';

import '../../test_utils/helpers.dart';

void main() {
  group('ParamField roundtrip', () {
    test('select type with options', () {
      final p = makeParamField(
        id: 'pf_fert_type',
        type: ParamFieldType.select,
        options: ['缓释肥', '液肥', '有机肥', '骨粉'],
        required: true,
      );
      final restored = ParamField.fromMap(p.toMap());
      expect(restored.type, ParamFieldType.select);
      expect(restored.options, ['缓释肥', '液肥', '有机肥', '骨粉']);
      expect(restored.required, isTrue);
    });

    test('number type with unit', () {
      final p = ParamField(
        id: 'p',
        name: '用量',
        type: ParamFieldType.number,
        unit: 'ml',
      );
      final restored = ParamField.fromMap(p.toMap());
      expect(restored.type, ParamFieldType.number);
      expect(restored.unit, 'ml');
      expect(restored.options, isEmpty);
    });

    test('unknown type string falls back to text', () {
      final restored =
          ParamField.fromMap({'id': 'a', 'name': 'n', 'type': 'bogus'});
      expect(restored.type, ParamFieldType.text);
    });
  });

  group('Action.fromMap — params polymorphism', () {
    test('parses params from JSON String (DB path)', () {
      final jsonStr = jsonEncode([
        {'id': 'p1', 'name': '肥料种类', 'type': 'select',
         'options': ['a', 'b'], 'unit': null, 'required': true},
        {'id': 'p2', 'name': '用量', 'type': 'text',
         'options': <String>[], 'unit': 'ml', 'required': false},
      ]);
      final action = Action.fromMap({
        'id': 'act',
        'categoryId': 'cat',
        'name': '施肥',
        'reminderIntervalDays': 30,
        'params': jsonStr,
        'sortOrder': 1,
      });
      expect(action.params, hasLength(2));
      expect(action.params.first.options, ['a', 'b']);
      expect(action.params.first.type, ParamFieldType.select);
      expect(action.params[1].unit, 'ml');
    });

    test('parses params from List (in-memory path)', () {
      final action = Action.fromMap({
        'id': 'act',
        'categoryId': 'cat',
        'name': '浇水',
        'reminderIntervalDays': 7,
        'params': [
          {'id': 'p1', 'name': 'n', 'type': 'text',
           'options': <String>[], 'unit': null, 'required': false}
        ],
        'sortOrder': 0,
      });
      expect(action.params, hasLength(1));
      expect(action.params.first.name, 'n');
    });

    test('missing params yields empty list', () {
      final action = Action.fromMap({
        'id': 'act',
        'categoryId': 'cat',
        'name': '换盆',
        'reminderIntervalDays': 180,
        'sortOrder': 2,
      });
      expect(action.params, isEmpty);
      expect(action.hasParams, isFalse);
    });

    test('malformed JSON string yields empty params (no crash)', () {
      final action = Action.fromMap({
        'id': 'act',
        'categoryId': 'cat',
        'name': 'x',
        'params': 'not-json{',
      });
      expect(action.params, isEmpty);
    });
  });

  group('Action helpers', () {
    test('hasParams / hasReminder', () {
      expect(makeAction(params: [makeParamField()]).hasParams, isTrue);
      expect(makeAction(params: const []).hasParams, isFalse);
      expect(makeAction(reminderIntervalDays: 7).hasReminder, isTrue);
      expect(makeAction(reminderIntervalDays: null).hasReminder, isFalse);
    });
  });

  group('Category roundtrip', () {
    test('full category with actions roundtrips', () {
      final cat = makeCategory(
        id: 'preset_plant',
        name: '花草',
        isBuiltin: true,
        hasActions: true,
        actions: [
          makeAction(id: 'a1', name: '浇水', reminderIntervalDays: 7),
          makeAction(id: 'a2', name: '施肥', reminderIntervalDays: 30,
              params: [makeParamField()]),
        ],
      );
      final restored = Category.fromMap(cat.toMap());
      expect(restored.name, '花草');
      expect(restored.isBuiltin, isTrue);
      expect(restored.hasActions, isTrue);
      expect(restored.actions, hasLength(2));
      expect(restored.actions[1].params, hasLength(1));
      expect(restored.actions[1].params.first.options, ['缓释肥', '液肥']);
    });

    test('toMap encodes actions for DB storage', () {
      final cat = makeCategory(hasActions: true,
          actions: [makeAction(params: [makeParamField()])]);
      final map = cat.toMap();
      expect(map['actions'], isA<List>());
      final actionMap = map['actions'][0];
      expect(actionMap['params'], isA<List>());
    });
  });
}
