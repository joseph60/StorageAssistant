import 'package:nfc_manager/nfc_manager.dart';
import '../domain/models/container.dart';
import '../platform/device_reader.dart';
import '../services/nfc_service.dart';

/// NFC 实现：适配 NfcService 到 DeviceReader 接口。
class NfcDeviceReader implements DeviceReader {
  final NfcService _nfc;
  NfcDeviceReader(this._nfc);

  @override
  bool isAvailable() {
    // 同步版本返回 false，异步检测由 NfcService.isNfcAvailable() 负责
    return false;
  }

  @override
  void start({required void Function(DeviceIdentity) onDiscovered}) {
    _nfc.startSession(onTagDiscovered: (NfcTag tag) {
      final rawId = _nfc.getTagId(tag);
      if (rawId.isNotEmpty) {
        onDiscovered(DeviceIdentity(
          rawId: rawId,
          channel: DeviceChannel.nfc,
        ));
      }
    });
  }

  @override
  void stop() {
    _nfc.stopSession();
  }

  @override
  DeviceIdentity parse(String rawId, {String? readableName}) =>
      DeviceIdentity(rawId: rawId, channel: DeviceChannel.nfc, readableName: readableName);

  @override
  DeviceChannel get channel => DeviceChannel.nfc;
}
