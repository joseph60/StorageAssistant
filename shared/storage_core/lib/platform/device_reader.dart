import '../domain/models/container.dart';

/// 设备识别器接口：所有识别方式（NFC / 二维码 / 条形码）都实现此接口。
/// 新增识别方式 = 实现此接口，不动核心逻辑。
abstract class DeviceReader {
  /// 是否可用（设备有该硬件）
  bool isAvailable();

  /// 持续发现：标签/码贴近或扫到时回调
  void start({required void Function(DeviceIdentity) onDiscovered});

  /// 停止监听
  void stop();

  /// 将原始识别结果转为 DeviceIdentity
  DeviceIdentity parse(String rawId, {String? readableName});

  DeviceChannel get channel;
}
