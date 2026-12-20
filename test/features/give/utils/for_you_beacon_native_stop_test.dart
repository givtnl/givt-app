import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/features/give/utils/for_you_beacon_native_stop.dart';

void main() {
  group('stopForYouBleScanOnPlatform', () {
    test('calls FBP stopScan when isScanningNow is true', () async {
      var fbpStopCalls = 0;
      var platformStopCalls = 0;

      final stopped = await stopForYouBleScanOnPlatform(
        isScanningNow: () => true,
        stopFbpScan: () async {
          fbpStopCalls++;
        },
        isAndroid: () => true,
        stopPlatformScan: () async {
          platformStopCalls++;
        },
      );

      expect(stopped, isTrue);
      expect(fbpStopCalls, 1);
      expect(platformStopCalls, 0);
    });

    test(
      'calls platform stopScan on Android when isScanningNow is false',
      () async {
        var fbpStopCalls = 0;
        var platformStopCalls = 0;

        final stopped = await stopForYouBleScanOnPlatform(
          isScanningNow: () => false,
          stopFbpScan: () async {
            fbpStopCalls++;
          },
          isAndroid: () => true,
          stopPlatformScan: () async {
            platformStopCalls++;
          },
        );

        expect(stopped, isTrue);
        expect(fbpStopCalls, 0);
        expect(platformStopCalls, 1);
      },
    );

    test(
      'returns false without stopping on non-Android when not scanning',
      () async {
        var fbpStopCalls = 0;
        var platformStopCalls = 0;

        final stopped = await stopForYouBleScanOnPlatform(
          isScanningNow: () => false,
          stopFbpScan: () async {
            fbpStopCalls++;
          },
          isAndroid: () => false,
          stopPlatformScan: () async {
            platformStopCalls++;
          },
        );

        expect(stopped, isFalse);
        expect(fbpStopCalls, 0);
        expect(platformStopCalls, 0);
      },
    );
  });
}
