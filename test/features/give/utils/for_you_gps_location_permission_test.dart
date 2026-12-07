import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:givt_app/features/give/utils/for_you_gps_location_permission.dart';

void main() {
  group('ForYouGpsLocationPermission.request', () {
    test('concurrent callers share one underlying permission request', () async {
      var requests = 0;
      var permission = LocationPermission.denied;
      final helper = ForYouGpsLocationPermission(
        requestPermission: () async {
          requests++;
          await Future<void>.delayed(const Duration(milliseconds: 30));
          permission = LocationPermission.whileInUse;
          return permission;
        },
        checkPermission: () async => permission,
      );

      final results = await Future.wait([
        helper.request(),
        helper.request(),
      ]);

      expect(results, [LocationPermission.whileInUse, LocationPermission.whileInUse]);
      expect(requests, 1);
    });

    test(
      'PermissionRequestInProgressException falls back to checkPermission',
      () async {
        var checked = false;
        final helper = ForYouGpsLocationPermission(
          requestPermission: () async {
            throw const PermissionRequestInProgressException(null);
          },
          checkPermission: () async {
            checked = true;
            return LocationPermission.denied;
          },
        );

        expect(await helper.request(), LocationPermission.denied);
        expect(checked, isTrue);
      },
    );

    test('other request errors fall back to checkPermission', () async {
      final helper = ForYouGpsLocationPermission(
        requestPermission: () async {
          throw StateError('unexpected');
        },
        checkPermission: () async => LocationPermission.deniedForever,
      );

      expect(await helper.request(), LocationPermission.deniedForever);
    });
  });
}