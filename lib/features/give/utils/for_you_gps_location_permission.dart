import 'package:geolocator/geolocator.dart';

/// Serializes [Geolocator.requestPermission] for For You GPS discovery so
/// overlapping opens do not throw [PermissionRequestInProgressException].
class ForYouGpsLocationPermission {
  ForYouGpsLocationPermission({
    Future<LocationPermission> Function()? requestPermission,
    Future<LocationPermission> Function()? checkPermission,
  }) : _requestPermission = requestPermission ?? Geolocator.requestPermission,
       _checkPermission = checkPermission ?? Geolocator.checkPermission;

  final Future<LocationPermission> Function() _requestPermission;
  final Future<LocationPermission> Function() _checkPermission;

  static Future<LocationPermission>? _inFlight;

  /// Requests location permission once for concurrent callers; falls back to
  /// [Geolocator.checkPermission] when the platform throws.
  Future<LocationPermission> request() {
    final inFlight = _inFlight;
    if (inFlight != null) {
      return inFlight;
    }
    final future = _request();
    _inFlight = future;
    return future.whenComplete(() {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    });
  }

  Future<LocationPermission> _request() async {
    try {
      return await _requestPermission();
    } on PermissionRequestInProgressException {
      return _checkPermission();
    } on Object {
      return _checkPermission();
    }
  }
}