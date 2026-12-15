import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/core/failures/certificate_exception.dart';
import 'package:givt_app/core/network/network_info.dart';
import 'package:givt_app/core/network/request_helper.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeNetworkInfo with NetworkInfo {
  _FakeNetworkInfo({
    this.isConnected = true,
    this.replayInitialStatus = false,
  });

  @override
  bool isConnected;

  final bool replayInitialStatus;
  final _controller = StreamController<bool>.broadcast();
  int listenerCount = 0;

  @override
  Stream<bool> hasInternetConnectionStream() {
    return Stream<bool>.multi((controller) {
      listenerCount++;
      if (replayInitialStatus) {
        controller.add(isConnected);
      }
      final sub = _controller.stream.listen(
        controller.add,
        onError: controller.addError,
        onDone: controller.close,
      );
      controller
        ..onPause = sub.pause
        ..onResume = sub.resume
        ..onCancel = () async {
          listenerCount--;
          await sub.cancel();
        };
    }).distinct();
  }

  void emitConnected({required bool connected}) {
    isConnected = connected;
    if (!_controller.isClosed) {
      _controller.add(connected);
    }
  }

  Future<void> dispose() async {
    await _controller.close();
  }
}

Future<void> _pumpMicrotasks({int turns = 20}) async {
  for (var i = 0; i < turns; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const euApiUrl = 'dev-backend.givtapp.net';
  const usApiUrl = 'dev-backend.givt.app';
  const euCertHost = 'dev-certs.givtapp.net';
  const usCertHost = 'dev-certs.givt.app';

  late _FakeNetworkInfo networkInfo;
  late SharedPreferences prefs;
  late List<Duration> sleepDurations;
  late RequestHelper helper;

  Future<void> buildHelper({
    required Future<http.Response> Function(http.Request request) handler,
    Map<String, Object> initialPrefs = const {},
    Future<String> Function(String token, String apiUrl)? verify,
    Duration certFetchTimeout = const Duration(milliseconds: 80),
    int maxCertFetchRetries = 2,
    Duration certRetryDelay = const Duration(milliseconds: 5),
    bool isConnected = true,
    bool replayInitialStatus = false,
  }) async {
    SharedPreferences.setMockInitialValues(initialPrefs);
    prefs = await SharedPreferences.getInstance();
    networkInfo = _FakeNetworkInfo(
      isConnected: isConnected,
      replayInitialStatus: replayInitialStatus,
    );
    sleepDurations = [];

    helper = RequestHelper(
      networkInfo,
      prefs,
      apiURL: euApiUrl,
      euBaseUrl: euApiUrl,
      usBaseUrl: usApiUrl,
      certHttpClient: MockClient(handler),
      verifyAndExtractFingerprint:
          verify ?? (token, apiUrl) async => 'pin:$apiUrl:$token',
      certFetchTimeout: certFetchTimeout,
      maxCertFetchRetries: maxCertFetchRetries,
      certRetryDelay: certRetryDelay,
      sleep: (duration) async {
        sleepDurations.add(duration);
      },
    );
  }

  tearDown(() async {
    await helper.dispose();
    await networkInfo.dispose();
  });

  group('RequestHelper certificate initialization', () {
    test(
      'happy path fetches EU and US pins, persists them, and builds '
      'pinned clients',
      () async {
        await buildHelper(
          handler: (request) async {
            if (request.url.host == euCertHost) {
              return http.Response('"eu-token"', 200);
            }
            if (request.url.host == usCertHost) {
              return http.Response('"us-token"', 200);
            }
            return http.Response('unexpected', 404);
          },
        );

        await helper.init();

        expect(helper.certificateInitStatus, CertificateInitStatus.pinnedFresh);
        expect(helper.hasInitializedCertificates, isTrue);
        expect(prefs.getString(euApiUrl), 'pin:$euApiUrl:eu-token');
        expect(prefs.getString(usApiUrl), 'pin:$usApiUrl:us-token');
        expect(helper.euAllowedFingerprints, ['pin:$euApiUrl:eu-token']);
        expect(helper.usAllowedFingerprints, ['pin:$usApiUrl:us-token']);
        expect(() => helper.euClient, returnsNormally);
        expect(() => helper.usClient, returnsNormally);
        expect(sleepDurations, isEmpty);
        expect(networkInfo.listenerCount, 0);
      },
    );

    test(
      'retries TimeoutException, SocketException, and ClientException within '
      'budget without substring or isConnected gating',
      () async {
        var euAttempt = 0;
        var usAttempt = 0;

        await buildHelper(
          isConnected: false,
          certFetchTimeout: const Duration(milliseconds: 25),
          maxCertFetchRetries: 3,
          handler: (request) async {
            if (request.url.host == euCertHost) {
              euAttempt++;
              if (euAttempt == 1) {
                return Completer<http.Response>().future;
              }
              if (euAttempt == 2) {
                throw const SocketException('Network unreachable');
              }
              return http.Response('"eu-recovered"', 200);
            }
            usAttempt++;
            if (usAttempt == 1) {
              throw http.ClientException('Connection reset');
            }
            return http.Response('"us-recovered"', 200);
          },
        );

        await helper.init();

        expect(euAttempt, 3);
        expect(usAttempt, 2);
        expect(sleepDurations.length, 3);
        expect(helper.certificateInitStatus, CertificateInitStatus.pinnedFresh);
        expect(helper.hasInitializedCertificates, isTrue);
        expect(prefs.getString(euApiUrl), 'pin:$euApiUrl:eu-recovered');
        expect(prefs.getString(usApiUrl), 'pin:$usApiUrl:us-recovered');
      },
    );

    test(
      'falls back to saved pins when unreachable under 100% packet loss and '
      'refreshes in background',
      () async {
        var failRequests = true;
        var euAttempts = 0;
        var usAttempts = 0;

        await buildHelper(
          initialPrefs: {
            euApiUrl: 'saved-eu-pin',
            usApiUrl: 'saved-us-pin',
          },
          handler: (request) async {
            if (request.url.host == euCertHost) {
              euAttempts++;
              if (failRequests) {
                throw const SocketException('unreachable');
              }
              return http.Response('"fresh-eu"', 200);
            }
            usAttempts++;
            if (failRequests) {
              throw const SocketException('unreachable');
            }
            return http.Response('"fresh-us"', 200);
          },
        );

        await helper.init();

        expect(euAttempts, 3);
        expect(usAttempts, 3);
        expect(
          helper.certificateInitStatus,
          CertificateInitStatus.pinnedFromCache,
        );
        expect(helper.hasInitializedCertificates, isTrue);
        expect(helper.euAllowedFingerprints, ['saved-eu-pin']);
        expect(helper.usAllowedFingerprints, ['saved-us-pin']);
        expect(networkInfo.listenerCount, 1);

        failRequests = false;
        networkInfo.emitConnected(connected: true);
        await _pumpMicrotasks();

        expect(helper.certificateInitStatus, CertificateInitStatus.pinnedFresh);
        expect(prefs.getString(euApiUrl), 'pin:$euApiUrl:fresh-eu');
        expect(prefs.getString(usApiUrl), 'pin:$usApiUrl:fresh-us');
        expect(helper.euAllowedFingerprints, ['pin:$euApiUrl:fresh-eu']);
        expect(helper.usAllowedFingerprints, ['pin:$usApiUrl:fresh-us']);
        expect(networkInfo.listenerCount, 0);
      },
    );

    test(
      'refreshes saved pins while the device stays online',
      () async {
        var euAttempts = 0;
        var usAttempts = 0;

        await buildHelper(
          replayInitialStatus: true,
          initialPrefs: {
            euApiUrl: 'saved-eu-pin',
            usApiUrl: 'saved-us-pin',
          },
          handler: (request) async {
            if (request.url.host == euCertHost) {
              euAttempts++;
              if (euAttempts <= 3) {
                throw const SocketException('unreachable');
              }
              return http.Response('"fresh-eu"', 200);
            }
            usAttempts++;
            if (usAttempts <= 3) {
              throw const SocketException('unreachable');
            }
            return http.Response('"fresh-us"', 200);
          },
        );

        await helper.init();
        await _pumpMicrotasks();

        expect(helper.certificateInitStatus, CertificateInitStatus.pinnedFresh);
        expect(euAttempts, 4);
        expect(usAttempts, 4);
        expect(prefs.getString(euApiUrl), 'pin:$euApiUrl:fresh-eu');
        expect(prefs.getString(usApiUrl), 'pin:$usApiUrl:fresh-us');
        expect(helper.euAllowedFingerprints, ['pin:$euApiUrl:fresh-eu']);
        expect(helper.usAllowedFingerprints, ['pin:$usApiUrl:fresh-us']);
        expect(networkInfo.listenerCount, 0);
      },
    );

    test(
      'does not loop infinitely when NetworkInfo replays connected=true while '
      'still unreachable',
      () async {
        var euAttempts = 0;

        await buildHelper(
          replayInitialStatus: true,
          maxCertFetchRetries: 1,
          initialPrefs: {
            euApiUrl: 'saved-eu-pin',
            usApiUrl: 'saved-us-pin',
          },
          handler: (request) async {
            if (request.url.host == euCertHost) {
              euAttempts++;
            }
            throw const SocketException('still down');
          },
        );

        await helper.init();
        await _pumpMicrotasks(turns: 30);

        // Initial run (2 attempts) + 1 background refresh from replay.
        expect(euAttempts, 4);
        expect(
          helper.certificateInitStatus,
          CertificateInitStatus.pinnedFromCache,
        );
        expect(networkInfo.listenerCount, 1);
      },
    );

    test(
      'terminates within bounded window without saved pins and leaves clients '
      'uninitialized',
      () async {
        final stopwatch = Stopwatch()..start();
        var euAttempts = 0;
        var usAttempts = 0;

        await buildHelper(
          certFetchTimeout: const Duration(milliseconds: 25),
          handler: (request) async {
            if (request.url.host == euCertHost) {
              euAttempts++;
            } else {
              usAttempts++;
            }
            return Completer<http.Response>().future;
          },
        );

        await helper.init();
        stopwatch.stop();

        expect(stopwatch.elapsedMilliseconds, lessThan(1000));
        expect(euAttempts, 3);
        expect(usAttempts, 3);
        expect(
          helper.certificateInitStatus,
          CertificateInitStatus.noConnectionNoPins,
        );
        expect(helper.hasInitializedCertificates, isFalse);
        expect(helper.euAllowedFingerprints, isNull);
        expect(helper.usAllowedFingerprints, isNull);
        expect(() => helper.euClient, throwsA(isA<CertificatesException>()));
        expect(() => helper.usClient, throwsA(isA<CertificatesException>()));
        expect(() => helper.client, throwsA(isA<CertificatesException>()));
      },
    );

    test(
      'handles partial EU/US success with saved fallback independently',
      () async {
        await buildHelper(
          initialPrefs: {
            usApiUrl: 'saved-us-pin',
          },
          handler: (request) async {
            if (request.url.host == euCertHost) {
              return http.Response('"fresh-eu"', 200);
            }
            throw const SocketException('US unreachable');
          },
        );

        await helper.init();

        expect(
          helper.certificateInitStatus,
          CertificateInitStatus.pinnedFromCache,
        );
        expect(helper.hasInitializedCertificates, isTrue);
        expect(helper.euAllowedFingerprints, ['pin:$euApiUrl:fresh-eu']);
        expect(helper.usAllowedFingerprints, ['saved-us-pin']);
        expect(networkInfo.listenerCount, 1);
      },
    );

    test(
      'handles partial EU/US missing without leaving missing region unpinned',
      () async {
        await buildHelper(
          handler: (request) async {
            if (request.url.host == euCertHost) {
              return http.Response('"fresh-eu"', 200);
            }
            throw const SocketException('US unreachable');
          },
        );

        await helper.init();

        expect(
          helper.certificateInitStatus,
          CertificateInitStatus.noConnectionNoPins,
        );
        expect(helper.hasInitializedCertificates, isFalse);
        expect(helper.euAllowedFingerprints, ['pin:$euApiUrl:fresh-eu']);
        expect(prefs.getString(euApiUrl), 'pin:$euApiUrl:fresh-eu');
        expect(helper.usAllowedFingerprints, isNull);
        expect(() => helper.usClient, throwsA(isA<CertificatesException>()));
      },
    );

    test(
      'fails fast without retrying on non-200 HTML response or empty JWT '
      'claim and never stores empty pin',
      () async {
        var euCalls = 0;
        var usCalls = 0;

        await buildHelper(
          verify: (token, apiUrl) async => apiUrl == usApiUrl ? '' : 'ok-pin',
          handler: (request) async {
            if (request.url.host == euCertHost) {
              euCalls++;
              return http.Response('<html>Bad Gateway</html>', 502);
            }
            usCalls++;
            return http.Response('"us-token"', 200);
          },
        );

        await helper.init();

        expect(euCalls, 1);
        expect(usCalls, 1);
        expect(sleepDurations, isEmpty);
        expect(
          helper.certificateInitStatus,
          CertificateInitStatus.noConnectionNoPins,
        );
        expect(prefs.getString(euApiUrl), isNull);
        expect(prefs.getString(usApiUrl), isNull);
      },
    );

    test(
      'cancels prior connectivity listener before scheduling background '
      'refresh',
      () async {
        await buildHelper(
          initialPrefs: {
            euApiUrl: 'saved-eu-pin',
            usApiUrl: 'saved-us-pin',
          },
          handler: (_) async => throw const SocketException('offline'),
        );

        await helper.initializeCertificates();
        await helper.initializeCertificates();
        await helper.initializeCertificates();

        expect(networkInfo.listenerCount, 1);
      },
    );

    test(
      'shares single in-flight initialization across concurrent callers',
      () async {
        var euCalls = 0;
        final gate = Completer<void>();

        await buildHelper(
          handler: (request) async {
            if (request.url.host == euCertHost) {
              euCalls++;
              await gate.future;
              return http.Response('"eu-token"', 200);
            }
            return http.Response('"us-token"', 200);
          },
        );

        final first = helper.initializeCertificates();
        final second = helper.initializeCertificates();
        gate.complete();

        final results = await Future.wait([first, second]);

        expect(euCalls, 1);
        expect(results, [
          CertificateInitStatus.pinnedFresh,
          CertificateInitStatus.pinnedFresh,
        ]);
      },
    );
  });
}
