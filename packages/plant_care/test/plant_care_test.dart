import 'package:flutter_test/flutter_test.dart';
import 'package:plant_care/plant_care.dart';
import 'package:storage_core/storage_core.dart';

Action _action({
  String id = 'pa_water',
  String name = '浇水',
  int? reminderIntervalDays = 7,
  List<ParamField> params = const [],
}) =>
    Action(
      id: id,
      categoryId: 'preset_plant',
      name: name,
      reminderIntervalDays: reminderIntervalDays,
      params: params,
      sortOrder: 0,
    );

void main() {
  final now = DateTime(2026, 12, 28);

  group('CareService.isDue', () {
    test('never performed is due', () {
      final svc = CareService();
      expect(svc.isDue(_action(), null, now), isTrue);
    });

    test('performed within interval is not due', () {
      final svc = CareService();
      // 7 天周期，6 天前浇过 → 未到期
      expect(svc.isDue(_action(), now.subtract(Duration(days: 6)), now), isFalse);
    });

    test('performed at exactly interval boundary is due', () {
      final svc = CareService();
      expect(svc.isDue(_action(), now.subtract(Duration(days: 7)), now), isTrue);
    });

    test('no reminder interval never due', () {
      final svc = CareService();
      final a = _action(reminderIntervalDays: null);
      expect(svc.isDue(a, now.subtract(Duration(days: 1000)), now), isFalse);
    });
  });

  group('CareService.dueActions', () {
    test('returns due actions sorted by interval ascending', () {
      final svc = CareService();
      final cat = Category(
        id: 'preset_plant',
        name: '花草',
        isBuiltin: true,
        hasActions: true,
        actions: [
          _action(id: 'pa_repot', name: '换盆', reminderIntervalDays: 180),
          _action(id: 'pa_water', name: '浇水', reminderIntervalDays: 7),
          _action(id: 'pa_fert', name: '施肥', reminderIntervalDays: 30),
        ],
        createdAt: now,
      );
      // 全部从未执行 → 全部到期，按周期升序：浇水(7) → 施肥(30) → 换盆(180)
      final due = svc.dueActions(cat, {}, now: now);
      expect(due.map((a) => a.id).toList(),
          ['pa_water', 'pa_fert', 'pa_repot']);
    });

    test('filters out non-due actions', () {
      final svc = CareService();
      final cat = Category(
        id: 'preset_plant',
        name: '花草',
        isBuiltin: true,
        hasActions: true,
        actions: [
          _action(id: 'pa_water', name: '浇水', reminderIntervalDays: 7),
        ],
        createdAt: now,
      );
      // 2 天前浇过 → 未到期
      final due = svc.dueActions(cat, {'pa_water': now.subtract(Duration(days: 2))},
          now: now);
      expect(due, isEmpty);
    });
  });

  group('CareService.validateParams', () {
    final withParams = Action(
      id: 'pa_fert',
      categoryId: 'preset_plant',
      name: '施肥',
      reminderIntervalDays: 30,
      params: [
        ParamField(
          id: 'pf_fert_type',
          name: '肥料种类',
          type: ParamFieldType.select,
          options: ['缓释肥', '液肥', '有机肥', '骨粉'],
          required: true,
        ),
        ParamField(id: 'pf_amount', name: '用量', type: ParamFieldType.text,
            unit: 'ml', required: false),
      ],
      sortOrder: 0,
    );

    test('valid values pass', () {
      final svc = CareService();
      expect(
          svc.validateParams(withParams, {
            'pf_fert_type': '缓释肥',
            'pf_amount': '50',
          }),
          isNull);
    });

    test('missing required field fails', () {
      final svc = CareService();
      expect(svc.validateParams(withParams, {}), contains('必填'));
    });

    test('select value outside options fails', () {
      final svc = CareService();
      expect(
          svc.validateParams(withParams, {'pf_fert_type': '不存在的肥'}),
          contains('选项'));
    });

    test('empty map encodes to {}', () {
      final svc = CareService();
      expect(svc.encodeParamValues(const {}), '{}');
      expect(
          svc.encodeParamValues({'a': 1}), '{"a":1}');
    });
  });

  group('CareService.nextDueDate', () {
    test('adds interval to last performed', () {
      final svc = CareService();
      final last = DateTime(2026, 12, 1);
      expect(svc.nextDueDate(_action(), last), DateTime(2026, 12, 8));
    });

    test('null interval returns null', () {
      final svc = CareService();
      final a = _action(reminderIntervalDays: null);
      expect(svc.nextDueDate(a, DateTime(2026, 1, 1)), isNull);
    });
  });
}
