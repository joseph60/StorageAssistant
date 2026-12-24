/// 物品：属于某个容器（原 tag），可挂类别，可填属性值（按类别的 Action.params 配置）。
///
/// attrValues: paramFieldId → 用户填的值（Map 或字符串），
/// 不同类别物品存不同属性（如花草存「肥料种类」，杂物存空）。
///
/// [domain]：业务模块归属（plant/storage/tool/misc，见 [PresetDomains]），
/// 与 [categoryId] 正交——domain 是粗粒度业务面，categoryId 是细分类属性。
class Item {
  final String? id;
  final String containerId; // 容器 rawId
  final String name;
  final String? imagePath;
  final String? videoPath;
  final String? remark;
  final String? categoryId; // 所属类别（可空 = 未分类）
  final Map<String, dynamic> attrValues; // 属性值，key 为 ParamField.id
  final String? domain; // 业务模块（可空 = 未分域，按 PresetDomains.misc 处理）
  final DateTime? expireDate; // 失效日期（可空）
  final DateTime createdAt;
  final DateTime updatedAt;

  Item({
    this.id,
    required this.containerId,
    required this.name,
    this.imagePath,
    this.videoPath,
    this.remark,
    this.categoryId,
    this.attrValues = const {},
    this.domain,
    this.expireDate,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'containerId': containerId,
        'name': name,
        'imagePath': imagePath,
        'videoPath': videoPath,
        'remark': remark,
        'categoryId': categoryId,
        'attrValues': attrValues,
        'domain': domain,
        'expireDate': expireDate?.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory Item.fromMap(Map<String, dynamic> map) => Item(
        id: map['id'] as String?,
        containerId: map['containerId'] as String,
        name: map['name'] as String,
        imagePath: map['imagePath'] as String?,
        videoPath: map['videoPath'] as String?,
        remark: map['remark'] as String?,
        categoryId: map['categoryId'] as String?,
        attrValues: (map['attrValues'] as Map<String, dynamic>?) ?? {},
        domain: map['domain'] as String?,
        expireDate:
            map['expireDate'] == null ? null : DateTime.parse(map['expireDate'] as String),
        createdAt: DateTime.parse(map['createdAt'] as String),
        updatedAt: DateTime.parse(map['updatedAt'] as String),
      );

  Item copyWith({
    String? id,
    String? containerId,
    String? name,
    String? imagePath,
    bool clearImagePath = false,
    String? videoPath,
    bool clearVideoPath = false,
    String? remark,
    String? categoryId,
    bool clearCategoryId = false,
    Map<String, dynamic>? attrValues,
    String? domain,
    bool clearDomain = false,
    DateTime? expireDate,
    bool clearExpireDate = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Item(
      id: id ?? this.id,
      containerId: containerId ?? this.containerId,
      name: name ?? this.name,
      imagePath: clearImagePath ? null : (imagePath ?? this.imagePath),
      videoPath: clearVideoPath ? null : (videoPath ?? this.videoPath),
      remark: remark ?? this.remark,
      categoryId: clearCategoryId ? null : (categoryId ?? this.categoryId),
      attrValues: attrValues ?? this.attrValues,
      domain: clearDomain ? null : (domain ?? this.domain),
      expireDate: clearExpireDate ? null : (expireDate ?? this.expireDate),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
