import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/core/failures/failure.dart';
import 'package:givt_app/core/network/api_service.dart';
import 'package:givt_app/core/network/network_info.dart';
import 'package:givt_app/core/network/request_helper.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const apiHost = 'dev-backend.givtapp.net';

  Future<APIService> createApiService(
    Future<http.Response> Function(http.Request request) handler,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final helper = _StubRequestHelper(
      _FakeNetworkInfo(),
      prefs,
      apiURL: apiHost,
      stubClient: MockClient(handler),
    );
    return APIService(helper);
  }

  group('APIService.submitGivts error parsing', () {
    for (final statusCode in [401, 408, 417, 500]) {
      test(
        'throws GivtServerFailure with null body on empty $statusCode',
        () async {
          final apiService = await createApiService(
            (_) async => http.Response('', statusCode),
          );

          await expectLater(
            () => apiService.submitGivts(
              body: const {'donations': <dynamic>[]},
              guid: 'user-guid',
            ),
            throwsA(
              isA<GivtServerFailure>()
                  .having((e) => e.statusCode, 'statusCode', statusCode)
                  .having((e) => e.body, 'body', isNull),
            ),
          );
        },
      );
    }

    test('throws GivtServerFailure with raw body on non-JSON 502', () async {
      const html = '<html>Bad Gateway</html>';
      final apiService = await createApiService(
        (_) async => http.Response(html, 502),
      );

      await expectLater(
        () => apiService.submitGivts(
          body: const {'donations': <dynamic>[]},
          guid: 'user-guid',
        ),
        throwsA(
          isA<GivtServerFailure>()
              .having((e) => e.statusCode, 'statusCode', 502)
              .having((e) => e.body, 'body', {'raw': html}),
        ),
      );
    });

    test('throws GivtServerFailure with decoded map on JSON 400', () async {
      final apiService = await createApiService(
        (_) async => http.Response('{"errorMessage":"invalid"}', 400),
      );

      await expectLater(
        () => apiService.submitGivts(
          body: const {'donations': <dynamic>[]},
          guid: 'user-guid',
        ),
        throwsA(
          isA<GivtServerFailure>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.body, 'body', {'errorMessage': 'invalid'}),
        ),
      );
    });
  });

  group('APIService.getOrganisationDetailsFromMedium error parsing', () {
    for (final statusCode in [401, 500]) {
      test(
        'throws GivtServerFailure with null body on empty $statusCode',
        () async {
          final apiService = await createApiService(
            (_) async => http.Response('', statusCode),
          );

          await expectLater(
            () => apiService.getOrganisationDetailsFromMedium(
              const {'code': 'abc'},
            ),
            throwsA(
              isA<GivtServerFailure>()
                  .having((e) => e.statusCode, 'statusCode', statusCode)
                  .having((e) => e.body, 'body', isNull),
            ),
          );
        },
      );
    }

    test('throws GivtServerFailure with raw body on non-JSON 502', () async {
      const html = '<html>Unavailable</html>';
      final apiService = await createApiService(
        (_) async => http.Response(html, 502),
      );

      await expectLater(
        () => apiService.getOrganisationDetailsFromMedium(
          const {'code': 'abc'},
        ),
        throwsA(
          isA<GivtServerFailure>()
              .having((e) => e.statusCode, 'statusCode', 502)
              .having((e) => e.body, 'body', {'raw': html}),
        ),
      );
    });
  });
}

class _StubRequestHelper extends RequestHelper {
  _StubRequestHelper(
    super.networkInfo,
    super.sharedPreferences, {
    required super.apiURL,
    required this.stubClient,
  }) : super(euBaseUrl: apiURL, usBaseUrl: apiURL);

  final Client stubClient;

  @override
  Client get client => stubClient;
}

class _FakeNetworkInfo with NetworkInfo {
  @override
  bool isConnected = true;

  @override
  Stream<bool> hasInternetConnectionStream() => const Stream.empty();
}
