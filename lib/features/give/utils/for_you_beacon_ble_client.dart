import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:givt_app/features/give/utils/for_you_beacon_native_stop.dart';

/// Stateless wrapper around [FlutterBluePlus] for For You beacon discovery.
class ForYouBeaconBleClient {
  const ForYouBeaconBleClient();

  Future<bool> isSupported() => FlutterBluePlus.isSupported;

  Stream<BluetoothAdapterState> get adapterState =>
      FlutterBluePlus.adapterState;

  BluetoothAdapterState get adapterStateNow => FlutterBluePlus.adapterStateNow;

  Stream<bool> get isScanning => FlutterBluePlus.isScanning;

  bool get isScanningNow => FlutterBluePlus.isScanningNow;

  Stream<List<ScanResult>> get scanResults => FlutterBluePlus.scanResults;

  Future<void> startScan({
    required Duration timeout,
    required bool androidUsesFineLocation,
  }) {
    return FlutterBluePlus.startScan(
      timeout: timeout,
      androidUsesFineLocation: androidUsesFineLocation,
    );
  }

  Future<bool> stopScanOnPlatform() => stopForYouBleScanOnPlatform();

  Future<void> turnOn({required int timeoutSeconds}) {
    return FlutterBluePlus.turnOn(timeout: timeoutSeconds);
  }
}
