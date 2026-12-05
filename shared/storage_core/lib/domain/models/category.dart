import 'dart:convert';

/// 参数字段类型
enum ParamFieldType { text, number, select, date }

/// 参数字段定义：挂在 Action 下，描述"某个动作需要什么参数"。
/// 例如：施肥 → 参数「肥料种类」(select) + 参数「用量」(text)。
class ParamField {
  final String id; // 预生成 UUID，存 item.attrValues 的 key
  final String name; // 参数名（如「肥料种类」）
  final ParamFieldType type;
  final List<String> options; // type=select 时可选列表（如 缓释肥/液肥/有机肥/骨粉）
  final String? unit; // 单位（如 毫升 / 克）
  final bool required;

  ParamField({
    required this.id,
    required this.name,
    required this.type,
    this.options = const [],
    this.unit,
    this.required = false,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'type': type.name,
        'options': options,
        'unit': unit,
        'required': required,
      };

  static ParamField fromMap(Map<String, dynamic> map) => ParamField(
        id: map['id'] as String,
        name: map['name'] as String,
        type: _parseParamFieldType(map['type'] as String?),
        options: (map['options'] as List?)?.cast<String>() ?? [],
        unit: map['unit'] as String?,
        required: map['required'] as bool? ?? false,
      );

  /// 未知/缺失 type 字符串时回退到 [ParamFieldType.text]（容错，避免 DB 里
  /// 脏数据导致解析崩溃）。
  static ParamFieldType _parseParamFieldType(String? name) {
    if (name == null) return ParamFieldType.text;
    final matched =
        ParamFieldType.values.where((t) => t.name == name).toList();
    return matched.isEmpty ? ParamFieldType.text : matched.first;
  }
}

/// 动作（Action）：类别可配的行为项。
/// 例如：花草类有 浇水/施肥/除虫/换盆；观赏鱼有 喂食/换水/换滤材。
class Action {
  final String id;
  final String categoryId;
  final String name; // 动作名（如「浇水」）
  final int? reminderIntervalDays; // 可配提醒周期（天），null 表示不提醒
  final List<ParamField> params; // 该动作的参数定义
  final int sortOrder;

  Action({
    required this.id,
    required this.categoryId,
    required this.name,
    this.reminderIntervalDays,
    this.params = const [],
    this.sortOrder = 0,
  });

  bool get hasParams => params.isNotEmpty;
  bool get hasReminder => reminderIntervalDays != null;

  Map<String, dynamic> toMap() => {
        'id': id,
        'categoryId': categoryId,
        'name': name,
        'reminderIntervalDays': reminderIntervalDays,
        'params': params.map((p) => p.toMap()).toList(),
        'sortOrder': sortOrder,
      };

  static Action fromMap(Map<String, dynamic> map) {
    // params 可能是 List<Map<String,dynamic>>（内存）或 String（DB 的 jsonEncode）
    List<Map<String, dynamic>> rawParams;
    if (map['params'] is String) {
      final s = map['params'] as String;
      try {
        rawParams = (jsonDecode(s) as List)
            .map((p) => Map<String, dynamic>.from(p))
            .toList();
      } catch (_) {
        rawParams = [];
      }
    } else if (map['params'] is List) {
      rawParams = (map['params'] as List)
          .map((p) => Map<String, dynamic>.from(p))
          .toList();
    } else {
      rawParams = [];
    }

    return Action(
      id: map['id'] as String,
      categoryId: map['categoryId'] as String,
      name: map['name'] as String,
      reminderIntervalDays: map['reminderIntervalDays'] as int?,
      params: rawParams.map((m) => ParamField.fromMap(m)).toList(),
      sortOrder: map['sortOrder'] as int? ?? 0,
    );
  }
}

/// 类别：用户可自定义；内置类别（花草/杂物）名称可改不可删。
class Category {
  final String id;
  final String name; // 「花草」「杂物」或用户自定义
  final bool isBuiltin; // 内置类别不可删除
  final bool hasActions; // 是否有维护动作（false = 纯存储/查询，如杂物类）
  final List<Action> actions; // 该类别可执行的动作
  final DateTime createdAt;

  Category({
    required this.id,
    required this.name,
    required this.isBuiltin,
    required this.hasActions,
    this.actions = const [],
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'isBuiltin': isBuiltin,
        'hasActions': hasActions,
        'actions': actions.map((a) => a.toMap()).toList(),
        'createdAt': createdAt.toIso8601String(),
      };

  static Category fromMap(Map<String, dynamic> map) => Category(
        id: map['id'] as String,
        name: map['name'] as String,
        isBuiltin: map['isBuiltin'] as bool? ?? false,
        hasActions: map['hasActions'] as bool? ?? false,
        actions: (map['actions'] as List?)
                ?.map((a) => Action.fromMap(a as Map<String, dynamic>))
                .toList() ??
            [],
        createdAt: DateTime.parse(map['createdAt'] as String),
      );
}
