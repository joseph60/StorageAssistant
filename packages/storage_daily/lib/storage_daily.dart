/// storage_daily — 日常收纳模块领域逻辑（纯 Dart，依赖 storage_core）。
///
/// 提供收纳业务的纯计算：失效日状态判定、物品检索归类、跨容器移动校验。
/// 不碰 Flutter widget / 相机 / 媒体，可被任意 app 复用。
library storage_daily;

import 'package:storage_core/storage_core.dart';

/// 失效日状态。
enum ExpiryStatus { notSet, valid, expiring, expired }

/// 收纳领域服务：围绕 [Item.expireDate] 的状态判定与检索辅助。
class StorageDailyService {
  /// 计算物品失效日状态。
  ///
  /// - [item.expireDate] 为 null → [ExpiryStatus.notSet]
  /// - 失效日在 [now] 之前 → [ExpiryStatus.expired]
  /// - 失效日在 [warnDays] 天内（含当天）→ [ExpiryStatus.expiring]
  /// - 其余 → [ExpiryStatus.valid]
  ///
  /// 日期比较只取年月日（忽略时分），与 UI 归一化到 00:00 的做法一致。
  ExpiryStatus expiryStatus(
    Item item, {
    DateTime? now,
    int warnDays = 7,
  }) {
    final expire = item.expireDate;
    if (expire == null) return ExpiryStatus.notSet;
    final t = now ?? DateTime.now();
    final today = DateTime(t.year, t.month, t.day);
    final expireDay = DateTime(expire.year, expire.month, expire.day);

    if (expireDay.isBefore(today)) return ExpiryStatus.expired;
    final warnBoundary = today.add(Duration(days: warnDays));
    if (!expireDay.isAfter(warnBoundary)) return ExpiryStatus.expiring;
    return ExpiryStatus.valid;
  }

  /// 是否已过期（等价于 [expiryStatus] == [ExpiryStatus.expired]）。
  bool isExpired(Item item, {DateTime? now}) =>
      expiryStatus(item, now: now) == ExpiryStatus.expired;

  /// 是否临近失效（[ExpiryStatus.expiring]）。
  bool isExpiring(
    Item item, {
    DateTime? now,
    int warnDays = 7,
  }) =>
      expiryStatus(item, now: now, warnDays: warnDays) == ExpiryStatus.expiring;

  /// 把一组物品按失效状态分桶，便于 UI 分组展示（已过期 / 即将失效 / 正常 / 未设）。
  Map<ExpiryStatus, List<Item>> groupByExpiry(
    List<Item> items, {
    DateTime? now,
    int warnDays = 7,
  }) {
    final buckets = <ExpiryStatus, List<Item>>{
      for (final s in ExpiryStatus.values) s: [],
    };
    for (final item in items) {
      buckets[expiryStatus(item, now: now, warnDays: warnDays)]!
          .add(item);
    }
    return buckets;
  }

  /// 跨容器移动校验：物品是否允许从 [from] 移到 [to]。
  ///
  /// 容器锁定规则（见 storage_core 的 [DataManager]）：
  /// - 目标容器若已锁定类别（[Container.categoryId] 非空），物品类别须与之相符；
  /// - 目标容器若已锁定业务模块（[Container.domain] 非空），物品模块须与之相符。
  /// 返回 null 表示可移动；否则返回原因描述。
  String? validateMove(
    Item item,
    Container from,
    Container to,
  ) {
    if (to.categoryId != null && item.categoryId != to.categoryId) {
      return '目标容器已锁定类别 ${to.categoryId}，物品类别为 ${item.categoryId ?? '未分类'}';
    }
    if (to.domain != null &&
        (PresetDomains.parse(item.domain)) !=
            (PresetDomains.parse(to.domain))) {
      return '目标容器属于「${PresetDomains.displayName(to.domain)}」模块，'
          '物品属于「${PresetDomains.displayName(item.domain)}」';
    }
    return null;
  }
}
