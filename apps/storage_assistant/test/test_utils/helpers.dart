import 'package:storage_core/storage_core.dart';

/// 构造典型模型实例的工厂函数，供各测试复用。

Container makeContainer({
  String rawId = 'AA:BB:CC',
  String name = '厨房',
  DateTime? createdAt,
  DateTime? lastAccessAt,
}) {
  final now = DateTime(2025, 1, 1);
  return Container(
    identity: DeviceIdentity(rawId: rawId, channel: DeviceChannel.nfc),
    name: name,
    createdAt: createdAt ?? now,
    lastAccessAt: lastAccessAt ?? now,
  );
}

Item makeItem({
  String containerId = 'AA:BB:CC',
  String name = '酱油',
  String? categoryId,
  Map<String, dynamic> attrValues = const {},
  String? imagePath,
  String? videoPath,
  String? remark,
  DateTime? expireDate,
  DateTime? createdAt,
  DateTime? updatedAt,
}) {
  final now = DateTime(2025, 1, 1);
  return Item(
    id: 'item-1',
    containerId: containerId,
    name: name,
    categoryId: categoryId,
    attrValues: attrValues,
    imagePath: imagePath,
    videoPath: videoPath,
    remark: remark,
    expireDate: expireDate,
    createdAt: createdAt ?? now,
    updatedAt: updatedAt ?? now,
  );
}

Category makeCategory({
  String id = 'cat-1',
  String name = '餐具',
  bool isBuiltin = false,
  bool hasActions = false,
  List<Action> actions = const [],
}) {
  return Category(
    id: id,
    name: name,
    isBuiltin: isBuiltin,
    hasActions: hasActions,
    actions: actions,
    createdAt: DateTime(2025, 1, 1),
  );
}

Action makeAction({
  String id = 'act-1',
  String categoryId = 'cat-1',
  String name = '浇水',
  int? reminderIntervalDays = 7,
  List<ParamField> params = const [],
  int sortOrder = 0,
}) {
  return Action(
    id: id,
    categoryId: categoryId,
    name: name,
    reminderIntervalDays: reminderIntervalDays,
    params: params,
    sortOrder: sortOrder,
  );
}

ParamField makeParamField({
  String id = 'p-1',
  String name = '肥料种类',
  ParamFieldType type = ParamFieldType.select,
  List<String> options = const ['缓释肥', '液肥'],
  String? unit,
  bool required = false,
}) {
  return ParamField(
    id: id,
    name: name,
    type: type,
    options: options,
    unit: unit,
    required: required,
  );
}

ItemEvent makeEvent({
  String id = 'ev-1',
  String itemId = 'item-1',
  ItemEventType type = ItemEventType.create,
  String detail = '创建物品',
  String? containerFrom,
  String? containerTo,
  DateTime? occurredAt,
}) {
  return ItemEvent(
    id: id,
    itemId: itemId,
    type: type,
    detail: detail,
    containerFrom: containerFrom,
    containerTo: containerTo,
    occurredAt: occurredAt ?? DateTime(2025, 1, 1),
  );
}

CareActivity makeCareActivity({
  String? id,
  String itemId = 'item-1',
  String actionId = 'act-1',
  Map<String, dynamic> paramValues = const {},
  DateTime? performedAt,
}) {
  return CareActivity(
    id: id,
    itemId: itemId,
    actionId: actionId,
    paramValues: paramValues,
    performedAt: performedAt ?? DateTime(2025, 1, 1),
  );
}
