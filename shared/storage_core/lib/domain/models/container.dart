/// 设备识别通道：未来可扩展为 nfc / qr / barcode
enum DeviceChannel { nfc, qr, barcode }

/// 统一设备标识：所有识别方式（NFC、二维码、条形码）都产生一个 DeviceIdentity。
class DeviceIdentity {
  final String rawId; // NFC 的 tagId / 二维码内容 / 条形码
  final DeviceChannel channel;
  final String? readableName; // 可读名（如二维码里编码的容器名）

  DeviceIdentity({
    required this.rawId,
    required this.channel,
    this.readableName,
  });

  Map<String, dynamic> toMap() => {
        'rawId': rawId,
        'channel': channel.name,
        'readableName': readableName,
      };

  static DeviceIdentity fromMap(Map<String, dynamic> map) {
    return DeviceIdentity(
      rawId: map['rawId'] as String,
      channel: _parseChannel(map['channel'] as String?),
      readableName: map['readableName'] as String?,
    );
  }

  /// 未知/缺失 channel 时回退到 [DeviceChannel.nfc]（当前唯一实现通道）。
  static DeviceChannel _parseChannel(String? name) {
    if (name == null) return DeviceChannel.nfc;
    final matched = DeviceChannel.values.where((c) => c.name == name).toList();
    return matched.isEmpty ? DeviceChannel.nfc : matched.first;
  }
}

/// 容器（取代原 TagRecord）：一个 NFC 标签 / 二维码 / 条形码对应一个容器。
///
/// [categoryId]：该容器锁定的物品类别（如"花草"）。null = 未锁定，可存放
/// 任意类别。锁定规则：首次存入物品后锁定为该物品类别（无类别回退"杂物"）；
/// 容器清空（无物品）后自动解锁（置 null）。
///
/// [domain]：该容器锁定的业务模块（plant/storage/tool/misc，见 [PresetDomains]）。
/// null = 未锁定，可存任意模块物品。粗粒度业务锁定：花盆容器锁 plant 域，
/// 不能混进日常杂物。容器清空后自动解锁（置 null）。
class Container {
  final String? id;
  final DeviceIdentity identity;
  final String name;
  final String? location; // 所在位置（如"客厅沙发旁"）
  final String? coverImagePath; // 容器附图（本地文件路径）
  final String? categoryId; // 锁定的物品类别；null = 未锁定
  final String? domain; // 锁定的业务模块；null = 未锁定
  final DateTime createdAt;
  final DateTime lastAccessAt;

  Container({
    this.id,
    required this.identity,
    required this.name,
    this.location,
    this.coverImagePath,
    this.categoryId,
    this.domain,
    required this.createdAt,
    required this.lastAccessAt,
  });

  String get rawId => identity.rawId;
  DeviceChannel get channel => identity.channel;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'rawId': identity.rawId,
      'channel': identity.channel.name,
      'name': name,
      'readableName': identity.readableName,
      'location': location,
      'coverImagePath': coverImagePath,
      'categoryId': categoryId,
      'domain': domain,
      'createdAt': createdAt.toIso8601String(),
      'lastAccessAt': lastAccessAt.toIso8601String(),
    };
  }

  factory Container.fromMap(Map<String, dynamic> map) {
    return Container(
      id: map['id'] as String?,
      identity: DeviceIdentity.fromMap(map),
      name: map['name'] as String,
      location: map['location'] as String?,
      coverImagePath: map['coverImagePath'] as String?,
      categoryId: map['categoryId'] as String?,
      domain: map['domain'] as String?,
      createdAt: DateTime.parse(map['createdAt'] as String),
      lastAccessAt: DateTime.parse(map['lastAccessAt'] as String),
    );
  }

  Container copyWith({
    String? id,
    DeviceIdentity? identity,
    String? name,
    String? location,
    bool clearLocation = false,
    String? coverImagePath,
    bool clearCover = false,
    String? categoryId,
    bool clearCategory = false,
    String? domain,
    bool clearDomain = false,
    DateTime? createdAt,
    DateTime? lastAccessAt,
  }) {
    return Container(
      id: id ?? this.id,
      identity: identity ?? this.identity,
      name: name ?? this.name,
      location: clearLocation ? null : (location ?? this.location),
      coverImagePath: clearCover ? null : (coverImagePath ?? this.coverImagePath),
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      domain: clearDomain ? null : (domain ?? this.domain),
      createdAt: createdAt ?? this.createdAt,
      lastAccessAt: lastAccessAt ?? this.lastAccessAt,
    );
  }
}
