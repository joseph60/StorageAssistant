import 'package:storage_core/storage_core.dart' show PresetDomains;

/// 编译期业务模块配置——**单 app 多模块组合发布**的开关。
///
/// 用法（构建/运行时注入）：
/// ```bash
/// flutter run --dart-define=MODULES=plant            # 纯养花版（只显示养花模块）
/// flutter run --dart-define=MODULES=storage          # 纯收纳版
/// flutter run --dart-define=MODULES=plant,storage    # 收纳+养花版
/// flutter run                                        # 缺省 = 全部模块（不隔离）
/// ```
///
/// 机制：把 `MODULES` 解析成激活域集合，交给 [AppDataManager] 的
/// `activeDomains`，由 storage_core 的查询统一 `domain IN (...)` 过滤。
/// 非法/空值按"未指定"处理（= 全部模块，保持旧行为）。
class AppModules {
  const AppModules._();

  /// 编译期注入的原始值（缺省空串）。
  static const String _raw = String.fromEnvironment('MODULES');

  /// 已定义模块的固定顺序（用于下拉展示，保证选项顺序稳定）。
  static const List<String> order = [
    PresetDomains.plant,
    PresetDomains.storage,
    PresetDomains.tool,
  ];

  /// 解析后的合法模块集合；空集 = 未指定。
  static final Set<String> _parsed = parse(_raw);

  /// 当前构建启用的模块（有序）。未指定 / 全非法时为全部模块。
  static final List<String> enabled = _parsed.isEmpty
      ? order
      : order.where(_parsed.contains).toList(growable: false);

  /// 激活域集合（传给 `DataManager.activeDomains`）；null = 全部模块不隔离。
  static Set<String>? get activeDomains =>
      _parsed.isEmpty ? null : Set<String>.unmodifiable(_parsed);

  /// 新增物品时业务模块下拉的默认值：有 storage 就选 storage，否则取第一个启用模块。
  static String get defaultDomain => enabled.contains(PresetDomains.storage)
      ? PresetDomains.storage
      : enabled.first;

  /// 当前构建的应用显示名（纯养花版叫"养花小助手"，其余仍叫"收纳小助手"）。
  static String get appName =>
      enabled.length == 1 && enabled.first == PresetDomains.plant
          ? '养花小助手'
          : '收纳小助手';

  /// 纯函数解析：逗号分隔的模块名 → 合法模块集合（忽略空项/未知值/大小写差异）。
  static Set<String> parse(String raw) {
    final result = <String>{};
    for (final part in raw.split(',')) {
      final v = part.trim().toLowerCase();
      if (v.isEmpty) continue;
      if (PresetDomains.all.contains(v)) result.add(v);
    }
    return result;
  }
}
