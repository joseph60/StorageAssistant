/// 业务模块（domain）常量与解析。
///
/// 数据行（item / container）上的"业务归属"标签，是"模块/功能域"在数据侧的投影：
/// 养花模块、收纳模块、工具维护模块…… 各 app 变体用 `activeDomains` 过滤只读自己启用的模块，
/// 实现"物理共享一份库、逻辑上隔离"。
///
/// 与 [Category] 正交：`categoryId` 是用户可改的细分类（如"肥料种类"），
/// `domain` 是粗粒度的业务归属（如"养花"），一个物品既属 plant 域、又可用类别属性。
class PresetDomains {
  /// 花草 / 养花种草模块。
  static const String plant = 'plant';

  /// 日常收纳模块（杂物/未分域默认归这）。
  static const String storage = 'storage';

  /// 工具维护模块（预置占位，近期不启用；启用时再配 `preset_tool` 类别 + 动作）。
  static const String tool = 'tool';

  /// 未分域兜底值（`domain` 列 NULL 时按 misc 处理）。
  static const String misc = 'misc';

  /// 全部已定义域（不含 misc 兜底，misc 是"无归属"而非一个真实模块）。
  static const Set<String> all = {plant, storage, tool};

  /// 所有可能取值（含 misc 兜底）。
  static const Set<String> allIncludingFallback = {plant, storage, tool, misc};

  /// 域名 → 显示名（中文）。
  static const Map<String, String> names = {
    plant: '养花种草',
    storage: '日常收纳',
    tool: '工具维护',
    misc: '未分域',
  };

  /// 容错解析：未知 / 空值 → [misc]（仿 [DeviceChannel._parseChannel] 风格）。
  static String parse(String? value) {
    if (value == null || value.isEmpty) return misc;
    if (allIncludingFallback.contains(value)) return value;
    return misc;
  }

  /// 显示名（未知值显示原串，便于排查脏数据）。
  static String displayName(String? value) {
    final v = parse(value);
    return names[v] ?? v;
  }
}
