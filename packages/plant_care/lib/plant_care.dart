/// plant_care — 养花种草模块领域逻辑（纯 Dart，依赖 storage_core）。
///
/// 提供花草养护的纯业务计算：维护动作到期判定、参数校验、下次执行日推算。
/// 不碰 Flutter widget / 相机 / 媒体，可被任意 app（收纳组合版 / 独立养花版）复用。
library plant_care;

import 'package:storage_core/storage_core.dart';

/// 养护领域服务：基于 [Category.actions]（如 浇水/施肥/除虫/换盆）的
/// 到期判定与提醒计算。[careActivities] 来自 `storage_core` 的
/// [DatabaseService.getCareActivities]（P2 启用后写数据）。
class CareService {
  /// 取某类别的维护动作列表（预置花草类有 浇水/施肥/除虫/换盆）。
  ///
  /// [categoryRepository] 直接复用 storage_core 的仓储，避免在此重复建 DB 连接。
  List<Action> actionsFor(CategoryRepository categoryRepository, Category category) =>
      category.actions;

  /// 判断某个维护动作是否已到期（应提醒执行）。
  ///
  /// - [action.reminderIntervalDays] 为 null → 该动作不提醒，返回 false。
  /// - [lastPerformedAt] 为 null（从没执行过）→ 视为到期，提示首次执行。
  /// - 否则按「上次执行日 + 周期」与 [now] 比较，到期或超期均返回 true。
  bool isDue(Action action, DateTime? lastPerformedAt, DateTime now) {
    final interval = action.reminderIntervalDays;
    if (interval == null || interval <= 0) return false;
    if (lastPerformedAt == null) return true;
    final next = lastPerformedAt.add(Duration(days: interval));
    return !now.isBefore(next);
  }

  /// 返回某类别下所有已到期动作（按 reminderIntervalDays 升序，周期短的优先提醒）。
  /// [performedAtByActionId]：actionId → 最近一次执行时间（无记录则不放入 map）。
  List<Action> dueActions(
    Category category,
    Map<String, DateTime> performedAtByActionId, {
    DateTime? now,
  }) {
    final t = now ?? DateTime.now();
    return category.actions
        .where((a) => isDue(a, performedAtByActionId[a.id], t))
        .toList()
      ..sort((a, b) {
        final ia = a.reminderIntervalDays ?? 9999;
        final ib = b.reminderIntervalDays ?? 9999;
        return ia.compareTo(ib);
      });
  }

  /// 校验一次维护活动的参数是否满足动作定义（必填项齐全、select 值在选项内）。
  /// 返回 null 表示合法；否则返回首个不合法参数名的错误描述。
  ///
  /// [paramValues] 的 key 为 [ParamField.id]，value 为用户填的值
  /// （与 `items.attrValues` / `care_activities.paramValuesJson` 同构）。
  String? validateParams(Action action, Map<String, dynamic> paramValues) {
    for (final p in action.params) {
      final value = paramValues[p.id];
      if (p.required) {
        if (value == null || (value is String && value.trim().isEmpty)) {
          return '「${p.name}」为必填';
        }
      }
      if (p.type == ParamFieldType.select &&
          p.options.isNotEmpty &&
          value != null) {
        if (!p.options.contains(value)) {
          return '「${p.name}」取值须在选项内（${p.options.join(' / ')}）';
        }
      }
    }
    return null;
  }

  /// 把一次维护活动的参数值编码为 JSON（供写入 `care_activities.paramValuesJson`）。
  /// 委托 core 的 [CareActivity.encodeParamValues]——编码逻辑下沉到 storage_core，
  /// 避免 core 反向依赖本包（依赖方向 apps → packages → storage_core 不可逆）。
  String encodeParamValues(Map<String, dynamic> paramValues) =>
      CareActivity.encodeParamValues(paramValues);

  /// 下次应执行日期（上次执行 + 周期）。[action.reminderIntervalDays] 为 null 时返回 null。
  DateTime? nextDueDate(Action action, DateTime lastPerformedAt) {
    final interval = action.reminderIntervalDays;
    if (interval == null || interval <= 0) return null;
    return lastPerformedAt.add(Duration(days: interval));
  }
}
