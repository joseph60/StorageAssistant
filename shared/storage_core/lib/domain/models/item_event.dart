import 'dart:convert';

/// 物品履历事件（append-only）：记录对物品的所有操作。
enum ItemEventType { create, edit, delete, rename, move }

/// 一次维护活动（P2 用，P1 先存 schema 不填数据）。
/// 例如：2025-01-15 给「龟背竹」浇了水。
class CareActivity {
  final String? id;
  final String itemId;
  final String actionId; // 对应 Action.id
  final Map<String, dynamic> paramValues; // 各参数填的值
  final DateTime performedAt;

  CareActivity({
    this.id,
    required this.itemId,
    required this.actionId,
    this.paramValues = const {},
    required this.performedAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'itemId': itemId,
        'actionId': actionId,
        'paramValues': paramValues,
        'performedAt': performedAt.toIso8601String(),
      };

  /// 把参数值编码成 JSON（写 `care_activities.paramValuesJson` 用）。
  static String encodeParamValues(Map<String, dynamic> paramValues) =>
      jsonEncode(paramValues);

  /// 从 JSON 解码参数值；脏数据 / 空串容错为 `{}`。
  static Map<String, dynamic> decodeParamValues(String? json) {
    if (json == null || json.isEmpty || json == '{}') return {};
    try {
      final decoded = jsonDecode(json);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return {};
  }

  static CareActivity fromMap(Map<String, dynamic> map) => CareActivity(
        id: map['id'] as String?,
        itemId: map['itemId'] as String,
        actionId: map['actionId'] as String,
        // 兼容两种来源：内存 map（paramValues）与 DB 行（paramValuesJson 字符串）
        paramValues: map['paramValues'] is Map
            ? Map<String, dynamic>.from(map['paramValues'] as Map)
            : decodeParamValues(map['paramValuesJson'] as String?),
        performedAt: DateTime.parse(map['performedAt'] as String),
      );
}

class ItemEvent {
  final String id;
  final String itemId;
  final ItemEventType type;
  final String detail; // 改动摘要（JSON 或纯文本）
  final String? containerFrom; // type=move 时原容器
  final String? containerTo; // type=move 时目标容器
  final DateTime occurredAt;

  ItemEvent({
    required this.id,
    required this.itemId,
    required this.type,
    this.detail = '',
    this.containerFrom,
    this.containerTo,
    required this.occurredAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'itemId': itemId,
        'type': type.name,
        'detail': detail,
        'containerFrom': containerFrom,
        'containerTo': containerTo,
        'occurredAt': occurredAt.toIso8601String(),
      };

  factory ItemEvent.fromMap(Map<String, dynamic> map) => ItemEvent(
        id: map['id'] as String,
        itemId: map['itemId'] as String,
        type: ItemEventType.values.byName(map['type'] as String),
        detail: map['detail'] as String? ?? '',
        containerFrom: map['containerFrom'] as String?,
        containerTo: map['containerTo'] as String?,
        occurredAt: DateTime.parse(map['occurredAt'] as String),
      );
}
