import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:givt_app/core/enums/country.dart';
import 'package:givt_app/core/failures/certificate_exception.dart';
import 'package:givt_app/core/failures/failure.dart';
import 'package:givt_app/core/logging/logging_service.dart';
import 'package:givt_app/core/network/certificate_check_interceptor.dart';
import 'package:givt_app/core/network/expired_token_retry_policy.dart';
import 'package:givt_app/core/network/family_expired_token_retry_policy.dart';
import 'package:givt_app/core/network/network.dart';
import 'package:givt_app/shared/models/certificate_response.dart';
import 'package:givt_app/shared/models/user_ext.dart';
import 'package:http/http.dart' as http;
import 'package:http_certificate_pinning/http_certificate_pinning.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum CertificateInitStatus {
  initializing,
  pinnedFresh,
  pinnedFromCache,
  noConnectionNoPins,
}

enum _HostPinSource { fresh, cache, missing }

typedef _HostPinResult = ({
  List<String>? fingerprints,
  _HostPinSource source,
});

/// Handles certificate pinning, EU/US HTTP clients, and active base URLs.
class RequestHelper {
  RequestHelper(
    this._networkInfo,
    this._sharedPreferences, {
    required String apiURL,
    String? euBaseUrl,
    String? usBaseUrl,
    http.Client? certHttpClient,
    Future<String> Function(String token, String apiUrl)?
    verifyAndExtractFingerprint,
    Duration certFetchTimeout = defaultCertFetchTimeout,
    int maxCertFetchRetries = defaultMaxCertFetchRetries,
    Duration certRetryDelay = defaultCertRetryDelay,
    Future<void> Function(Duration)? sleep,
  }) : _apiURL = apiURL,
       euBaseUrl = euBaseUrl ?? const String.fromEnvironment('API_URL_EU'),
       usBaseUrl = usBaseUrl ?? const String.fromEnvironment('API_URL_US'),
       _certHttpClient = certHttpClient,
       _verifyAndExtractFingerprint =
           verifyAndExtractFingerprint ?? _defaultVerifyAndExtractFingerprint,
       _certFetchTimeout = certFetchTimeout,
       _maxCertFetchRetries = maxCertFetchRetries,
       _certRetryDelay = certRetryDelay,
       _sleep = sleep ?? Future<void>.delayed;

  static const Duration defaultCertFetchTimeout = Duration(seconds: 5);
  static const int defaultMaxCertFetchRetries = 2;
  static const Duration defaultCertRetryDelay = Duration(seconds: 1);

  final NetworkInfo _networkInfo;
  final SharedPreferences _sharedPreferences;
  final http.Client? _certHttpClient;
  final Future<String> Function(String token, String apiUrl)
  _verifyAndExtractFingerprint;
  final Duration _certFetchTimeout;
  final int _maxCertFetchRetries;
  final Duration _certRetryDelay;
  final Future<void> Function(Duration) _sleep;

  StreamSubscription<bool>? _internetSubscription;
  Future<CertificateInitStatus>? _inFlightInit;
  bool _androidTrustedCertChecked = false;
  CertificateInitStatus _certificateInitStatus =
      CertificateInitStatus.initializing;

  SecureHttpClient? _secureEuClient;
  SecureHttpClient? _secureUsClient;
  Client? _euClient;
  Client? _usClient;

  String euBaseUrl;
  String usBaseUrl;
  String country = Country.nl.countryCode;

  String _apiURL;

  String get apiURL => _apiURL;

  CertificateInitStatus get certificateInitStatus => _certificateInitStatus;

  bool get hasInitializedCertificates =>
      _certificateInitStatus == CertificateInitStatus.pinnedFresh ||
      _certificateInitStatus == CertificateInitStatus.pinnedFromCache;

  @visibleForTesting
  List<String>? get euAllowedFingerprints =>
      _secureEuClient?.allowedSHAFingerprints;

  @visibleForTesting
  List<String>? get usAllowedFingerprints =>
      _secureUsClient?.allowedSHAFingerprints;

  Client get euClient {
    final client = _euClient;
    if (client == null) {
      throw const CertificatesException(
        message: 'EU certificate pins are not initialized',
      );
    }
    return client;
  }

  Client get usClient {
    final client = _usClient;
    if (client == null) {
      throw const CertificatesException(
        message: 'US certificate pins are not initialized',
      );
    }
    return client;
  }

  Client get client => country == Country.us.countryCode ? usClient : euClient;

  void updateApiUrl(String url) {
    _apiURL = url;
  }

  Future<void> init() async {
    country = await _checkCountry();
    await initializeCertificates();
  }

  /// Initializes or retries EU and US certificate pins and pinned HTTP clients.
  Future<CertificateInitStatus> initializeCertificates() async {
    final inFlight = _inFlightInit;
    if (inFlight != null) {
      return inFlight;
    }

    final future = _startForegroundCertificateInitialization();
    _inFlightInit = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightInit, future)) {
        _inFlightInit = null;
      }
    }
  }

  Future<CertificateInitStatus>
  _startForegroundCertificateInitialization() async {
    await _cancelInternetSubscription();
    _certificateInitStatus = CertificateInitStatus.initializing;
    return _runCertificateInitialization(scheduleRefreshOnCache: true);
  }

  Future<void> dispose() async {
    await _cancelInternetSubscription();
  }

  Future<CertificateInitStatus> _runCertificateInitialization({
    required bool scheduleRefreshOnCache,
  }) async {
    await _checkForAndroidTrustedCertificate();

    final (euResult, usResult) = await (
      _resolveHostFingerprints(euBaseUrl),
      _resolveHostFingerprints(usBaseUrl),
    ).wait;

    if (euResult.fingerprints != null) {
      _secureEuClient = _getSecureClient(euResult.fingerprints!);
      _euClient = createEUClient(client: _secureEuClient);
    }

    if (usResult.fingerprints != null) {
      _secureUsClient = _getSecureClient(usResult.fingerprints!);
      _usClient = createUSClient(client: _secureUsClient);
    }

    final nextStatus = _computeStatus(euResult, usResult);
    _certificateInitStatus = nextStatus;

    if (nextStatus == CertificateInitStatus.pinnedFresh) {
      await _cancelInternetSubscription();
    } else if (nextStatus == CertificateInitStatus.pinnedFromCache &&
        scheduleRefreshOnCache) {
      await _scheduleBackgroundRefresh();
    }

    return nextStatus;
  }

  CertificateInitStatus _computeStatus(
    _HostPinResult euResult,
    _HostPinResult usResult,
  ) {
    if (euResult.source == _HostPinSource.fresh &&
        usResult.source == _HostPinSource.fresh) {
      return CertificateInitStatus.pinnedFresh;
    }
    if (euResult.fingerprints != null && usResult.fingerprints != null) {
      return CertificateInitStatus.pinnedFromCache;
    }
    return CertificateInitStatus.noConnectionNoPins;
  }

  Future<void> _scheduleBackgroundRefresh() async {
    await _cancelInternetSubscription();
    _internetSubscription = _networkInfo.hasInternetConnectionStream().listen(
      (hasConnection) {
        if (!hasConnection ||
            _certificateInitStatus == CertificateInitStatus.pinnedFresh) {
          return;
        }
        unawaited(_refreshCertificatesInBackground());
      },
    );
  }

  Future<void> _refreshCertificatesInBackground() async {
    // The connectivity replay is delivered while foreground init still holds
    // `_inFlightInit`. Wait for that attempt so an already-online device still
    // refreshes cached pins. Returning here would consume the event, and
    // `distinct()` would not emit `true` again until connectivity changes.
    final inFlight = _inFlightInit;
    if (inFlight != null) {
      try {
        await inFlight;
      } on Object catch (e, s) {
        LoggingInfo.instance.info(
          'Certificate init failed before background refresh: $e\n$s',
        );
      }
    }
    if (_inFlightInit != null ||
        _certificateInitStatus != CertificateInitStatus.pinnedFromCache) {
      return;
    }

    // Keep the existing listener. Re-subscribing would replay `true` and loop.
    final future = _runCertificateInitialization(scheduleRefreshOnCache: false);
    _inFlightInit = future;
    try {
      await future;
    } finally {
      if (identical(_inFlightInit, future)) {
        _inFlightInit = null;
      }
    }
  }

  Future<void> _cancelInternetSubscription() async {
    await _internetSubscription?.cancel();
    _internetSubscription = null;
  }

  Future<_HostPinResult> _resolveHostFingerprints(String apiUrl) async {
    if (apiUrl.trim().isEmpty) {
      return (fingerprints: null, source: _HostPinSource.missing);
    }

    try {
      final fingerprints = await _fetchAllowedFingerprintsWithRetry(apiUrl);
      return (fingerprints: fingerprints, source: _HostPinSource.fresh);
    } on Object catch (e, s) {
      LoggingInfo.instance.info(
        'Error while fetching certificate pins for $apiUrl: $e\n$s',
      );
      final saved = _getSavedFingerprints(apiUrl);
      if (saved != null) {
        return (fingerprints: saved, source: _HostPinSource.cache);
      }
      return (fingerprints: null, source: _HostPinSource.missing);
    }
  }

  List<String>? _getSavedFingerprints(String apiUrl) {
    final saved = _sharedPreferences.getString(apiUrl)?.trim();
    if (saved == null || saved.isEmpty) {
      return null;
    }
    return [saved];
  }

  Future<List<String>> _fetchAllowedFingerprintsWithRetry(String apiUrl) async {
    for (var attempt = 0; attempt <= _maxCertFetchRetries; attempt++) {
      try {
        return await _getAllowedFingerprints(apiUrl);
      } on Object catch (e) {
        final shouldRetry =
            attempt < _maxCertFetchRetries && _isTransientNetworkError(e);
        if (!shouldRetry) {
          rethrow;
        }
        await _sleep(_certRetryDelay);
      }
    }
    throw CertificatesException(
      message: 'Certificate fetch retries exhausted for $apiUrl',
    );
  }

  bool _isTransientNetworkError(Object error) {
    return error is TimeoutException ||
        error is SocketException ||
        error is http.ClientException;
  }

  Future<void> _checkForAndroidTrustedCertificate() async {
    if (_androidTrustedCertChecked) {
      return;
    }
    _androidTrustedCertChecked = true;
    try {
      if (Platform.isAndroid) {
        final data = await PlatformAssetBundle().load(
          'assets/ca/isrgrootx1.pem',
        );
        SecurityContext.defaultContext.setTrustedCertificatesBytes(
          data.buffer.asUint8List(),
        );
      }
    } on Object catch (e, s) {
      LoggingInfo.instance.info(
        'Android specific check for trusted certificate failed: $e\n$s',
      );
    }
  }

  Future<String> _checkCountry() async {
    if (_sharedPreferences.containsKey(UserExt.tag)) {
      final userExtString = _sharedPreferences.getString(UserExt.tag);
      if (userExtString != null) {
        final user = UserExt.fromJson(
          jsonDecode(userExtString) as Map<String, dynamic>,
        );
        return user.country;
      }
    }

    return Country.nl.countryCode;
  }

  Client createEUClient({Client? client}) {
    return InterceptedClient.build(
      client: client,
      requestTimeout: const Duration(seconds: 30),
      interceptors: [
        if (client == null) CertificateCheckInterceptor(),
        TokenInterceptor(),
      ],
      retryPolicy: ExpiredTokenRetryPolicy(),
    );
  }

  Client createUSClient({Client? client}) {
    return InterceptedClient.build(
      client: client,
      requestTimeout: const Duration(seconds: 30),
      interceptors: [
        if (client == null) CertificateCheckInterceptor(),
        TokenInterceptor(),
      ],
      retryPolicy: FamilyExpiredTokenRetryPolicy(),
    );
  }

  Future<List<String>> _getAllowedFingerprints(String apiUrl) async {
    final response = await _requestCerts(apiUrl);
    final fingerprint = (await _verifyAndExtractFingerprint(
      response.token,
      apiUrl,
    )).trim();
    if (fingerprint.isEmpty) {
      throw CertificatesException(
        message: 'Empty certificate fingerprint for $apiUrl',
      );
    }

    await _sharedPreferences.setString(response.apiURL, fingerprint);
    return [fingerprint];
  }

  static Future<String> _defaultVerifyAndExtractFingerprint(
    String token,
    String apiUrl,
  ) async {
    final publicKey = await rootBundle.loadString(
      'assets/ca/certificatekey.txt',
    );
    final jwtVerified = JWT.verify(token, RSAPublicKey(publicKey));
    final payload = jwtVerified.payload;
    final rawFingerprint = payload is Map ? payload[apiUrl] : null;
    if (rawFingerprint is! String || rawFingerprint.trim().isEmpty) {
      throw CertificatesException(
        message: 'Missing certificate fingerprint for $apiUrl',
      );
    }
    return rawFingerprint.trim();
  }

  Future<CertificateResponse> _requestCerts(String apiUrl) async {
    final url = _getCertsUrl(apiUrl);
    final response = await _certHttpGet(url);

    if (response.statusCode != 200) {
      throw GivtServerFailure.fromHttpResponse(
        statusCode: response.statusCode,
        body: response.body,
      );
    }
    return CertificateResponse(
      token: response.body.trim().replaceAll('"', ''),
      apiURL: apiUrl,
    );
  }

  Future<http.Response> _certHttpGet(Uri url) async {
    final injectedClient = _certHttpClient;
    if (injectedClient != null) {
      return injectedClient.get(url).timeout(_certFetchTimeout);
    }

    final client = http.Client();
    try {
      return await client.get(url).timeout(_certFetchTimeout);
    } finally {
      client.close();
    }
  }

  Uri _getCertsUrl(String apiUrl) {
    final isEu = apiUrl.contains('givtapp.net');
    final isDev = apiUrl.contains('dev');

    if (isDev) {
      if (isEu) {
        return Uri.https('dev-certs.givtapp.net', '/v1');
      }
      return Uri.https('dev-certs.givt.app', '/v1');
    } else if (isEu) {
      return Uri.https('certs.givtapp.net', '/v1');
    }
    return Uri.https('certs.givt.app', '/v1');
  }

  SecureHttpClient _getSecureClient(List<String> allowedSHAFingerprints) {
    return SecureHttpClient.build(allowedSHAFingerprints);
  }
}
