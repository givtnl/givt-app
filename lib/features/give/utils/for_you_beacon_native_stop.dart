import 'dart:io';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_blue_plus_platform_interface/flutter_blue_plus_platform_interface.dart';

/// Returns whether a platform stop scan was invoked.
///
/// FBP 1.36.8 [FlutterBluePlus.stopScan] only calls native stop when
/// [FlutterBluePlus.isScanningNow] is true; otherwise it logs and returns.
/// Relies on that FBP 1.36.8 stopScan behaviour; re-check when bumping FBP.
Future<bool> stopForYouBleScanOnPlatform({
  bool Function()? isScanningNow,
  Future<void> Function()? stopFbpScan,
  bool Function()? isAndroid,
  Future<void> Function()? stopPlatformScan,
}) async {
  final scanningNow = isScanningNow ?? () => FlutterBluePlus.isScanningNow;
  if (scanningNow()) {
    await (stopFbpScan ?? FlutterBluePlus.stopScan)();
    return true;
  }
  final android = isAndroid ?? () => Platform.isAndroid;
  if (!android()) {
    return false;
  }
  await (stopPlatformScan ??
      () => FlutterBluePlusPlatform.instance.stopScan(BmStopScanRequest()))();
  return true;
}
