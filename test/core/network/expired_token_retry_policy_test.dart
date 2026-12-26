import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/core/failures/failure.dart';
import 'package:givt_app/core/network/api_service.dart';
import 'package:givt_app/core/network/expired_token_retry_policy.dart';
import 'package:givt_app/core/network/network_info.dart';
import 'package:givt_app/core/network/request_helper.dart';
import 'package:givt_app/core/network/token_interceptor.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/auth/models/session.dart';
import 'package:givt_app/features/auth/repositories/auth_repository.dart';
import 'package:givt_app/shared/models/user_ext.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const apiHost = 'dev-backend.givtapp.net';
  const userGuid = 'user-guid-1';

  Session makeSession({
    required String accessToken,
    required String refreshToken,
    required Duration ttl,
    bool isLoggedIn = true,
  }) {
    final expires = DateTime.now().toUtc().add(ttl).toIso8601String();
    return Session(
      email: 'user@givt.app',
      userGUID: userGuid,
      accessToken: accessToken,
      refreshToken: refreshToken,
      expires: expires,
      expiresIn: ttl.inSeconds,
      isLoggedIn: isLoggedIn,
    );
  }

  String tokenJson({
    required String accessToken,
    required String refreshToken,
  }) {
    final expires = DateTime.now()
        .toUtc()
        .add(const Duration(minutes: 30))
        .toIso8601String();
    return jsonEncode({
      'Email': 'user@givt.app',
      'GUID': userGuid,
      'access_token': accessToken,
      'refresh_token': refreshToken,
      '.expires': expires,
      'expires_in': 1800,
    });
  }

  String userExtJson() {
    return jsonEncode(
      const UserExt(
        email: 'user@givt.app',
        guid: userGuid,
        amountLimit: 499,
      ).toJson(),
    );
  }

  late SharedPreferences prefs;
  late APIService apiService;
  late AuthRepositoyImpl authRepository;
  late AuthCubit authCubit;

  Future<void> setUpHarness(
    Future<http.Response> Function(http.Request request) handler, {
    Session? initialSession,
  }) async {
    final session =
        initialSession ??
        makeSession(
          accessToken: 'old-access',
          refreshToken: 'old-refresh',
          ttl: const Duration(minutes: 10),
        );
    SharedPreferences.setMockInitialValues({
      Session.tag: jsonEncode(session.toJson()),
      UserExt.tag: userExtJson(),
    });
    prefs = await SharedPreferences.getInstance();

    final interceptedClient = InterceptedClient.build(
      client: MockClient((request) async {
        final response = await handler(request);
        return http.Response(
          response.body,
          response.statusCode,
          request: response.request ?? request,
          headers: response.headers,
          reasonPhrase: response.reasonPhrase,
        );
      }),
      interceptors: [TokenInterceptor()],
      retryPolicy: ExpiredTokenRetryPolicy(
        authCubitResolver: () => authCubit,
      ),
    );
    final helper = _StubRequestHelper(
      _FakeNetworkInfo(),
      prefs,
      apiURL: apiHost,
      stubClient: interceptedClient,
    );
    apiService = APIService(helper);
    authRepository = AuthRepositoyImpl(prefs, apiService);
    authCubit = AuthCubit(authRepository, networkInfo: _FakeNetworkInfo());
    authCubit.emit(
      authCubit.state.copyWith(
        status: AuthStatus.authenticated,
        user: const UserExt(
          email: 'user@givt.app',
          guid: userGuid,
          amountLimit: 499,
        ),
        session: session,
      ),
    );
  }

  tearDown(() async {
    await authCubit.close();
  });

  Future<bool?> storedIsLoggedIn() async {
    final raw = prefs.getString(Session.tag);
    if (raw == null) {
      return null;
    }
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return decoded['isLoggedIn'] as bool?;
  }

  group('ExpiredTokenRetryPolicy integration', () {
    test(
      'logs out and stops retrying when /oauth2/token returns invalid_grant',
      () async {
        var submitCalls = 0;
        var tokenCalls = 0;
        String? tokenAuthHeader;

        await setUpHarness((request) async {
          if (request.url.path == '/oauth2/token') {
            tokenCalls++;
            tokenAuthHeader = request.headers['Authorization'];
            return http.Response('{"error":"invalid_grant"}', 400);
          }
          if (request.url.path == '/api/v2/users/$userGuid/givts') {
            submitCalls++;
            return http.Response('', 401);
          }
          return http.Response('{}', 200);
        });

        await expectLater(
          () => apiService.submitGivts(
            body: const {'donations': <dynamic>[]},
            guid: userGuid,
          ),
          throwsA(
            isA<GivtServerFailure>()
                .having((e) => e.statusCode, 'statusCode', 401)
                .having((e) => e.body, 'body', isNull),
          ),
        );

        expect(tokenCalls, 1);
        expect(tokenAuthHeader, 'Bearer old-access');
        expect(submitCalls, 1);
        expect(authCubit.state.status, AuthStatus.unauthenticated);
        expect(authCubit.state.needsReauthentication, isFalse);
        expect(await storedIsLoggedIn(), isFalse);
      },
    );

    test(
      'logs out without recursion when /oauth2/token returns empty 401',
      () async {
        var submitCalls = 0;
        var tokenCalls = 0;
        String? tokenAuthHeader;

        await setUpHarness((request) async {
          if (request.url.path == '/oauth2/token') {
            tokenCalls++;
            tokenAuthHeader = request.headers['Authorization'];
            return http.Response('', 401);
          }
          if (request.url.path == '/api/v2/users/$userGuid/givts') {
            submitCalls++;
            return http.Response('', 401);
          }
          return http.Response('{}', 200);
        });

        await expectLater(
          () => apiService.submitGivts(
            body: const {'donations': <dynamic>[]},
            guid: userGuid,
          ),
          throwsA(
            isA<GivtServerFailure>()
                .having((e) => e.statusCode, 'statusCode', 401)
                .having((e) => e.body, 'body', isNull),
          ),
        );

        expect(tokenCalls, 1);
        expect(tokenAuthHeader, 'Bearer old-access');
        expect(submitCalls, 1);
        expect(authCubit.state.status, AuthStatus.unauthenticated);
        expect(authCubit.state.needsReauthentication, isFalse);
        expect(await storedIsLoggedIn(), isFalse);
      },
    );

    test(
      'marks needsReauthentication on recoverable /oauth2/token 500 failure',
      () async {
        var submitCalls = 0;
        var tokenCalls = 0;

        await setUpHarness((request) async {
          if (request.url.path == '/oauth2/token') {
            tokenCalls++;
            return http.Response('server error', 500);
          }
          if (request.url.path == '/api/v2/users/$userGuid/givts') {
            submitCalls++;
            return http.Response('', 401);
          }
          return http.Response('{}', 200);
        });

        await expectLater(
          () => apiService.submitGivts(
            body: const {'donations': <dynamic>[]},
            guid: userGuid,
          ),
          throwsA(
            isA<GivtServerFailure>()
                .having((e) => e.statusCode, 'statusCode', 401)
                .having((e) => e.body, 'body', isNull),
          ),
        );

        expect(tokenCalls, 1);
        expect(submitCalls, 1);
        expect(authCubit.state.status, AuthStatus.authenticated);
        expect(authCubit.state.needsReauthentication, isTrue);
        expect(await storedIsLoggedIn(), isTrue);
      },
    );

    test(
      'refreshes once and retries submitGivts with new Bearer token',
      () async {
        var submitCalls = 0;
        var tokenCalls = 0;
        final submitAuthHeaders = <String?>[];

        await setUpHarness((request) async {
          if (request.url.path == '/oauth2/token') {
            tokenCalls++;
            return http.Response(
              tokenJson(
                accessToken: 'new-access',
                refreshToken: 'new-refresh',
              ),
              200,
            );
          }
          if (request.url.path == '/api/v2/UsersExtension/$userGuid') {
            return http.Response(userExtJson(), 200);
          }
          if (request.url.path == '/api/v2/users/$userGuid/givts') {
            submitCalls++;
            submitAuthHeaders.add(request.headers['Authorization']);
            if (submitCalls == 1) {
              return http.Response('', 401);
            }
            return http.Response('{"TransactionIds":[42]}', 200);
          }
          return http.Response('{}', 200);
        });

        final ids = await apiService.submitGivts(
          body: const {'donations': <dynamic>[]},
          guid: userGuid,
        );

        expect(ids, [42]);
        expect(tokenCalls, 1);
        expect(submitCalls, 2);
        expect(submitAuthHeaders, ['Bearer old-access', 'Bearer new-access']);
        expect(authCubit.state.status, AuthStatus.authenticated);
        expect(authCubit.state.session.accessToken, 'new-access');
        expect(authCubit.state.needsReauthentication, isFalse);
      },
    );

    test(
      'coalesces concurrent 401s and skips duplicate refresh for late '
      'stale 401',
      () async {
        var tokenCalls = 0;
        final bothInitial401s = Completer<void>();
        var initial401Count = 0;
        final retryHeaders = <String?>[];

        await setUpHarness((request) async {
          if (request.url.path == '/oauth2/token') {
            tokenCalls++;
            await bothInitial401s.future;
            return http.Response(
              tokenJson(
                accessToken: 'new-access',
                refreshToken: 'new-refresh',
              ),
              200,
            );
          }
          if (request.url.path == '/api/v2/UsersExtension/$userGuid') {
            return http.Response(userExtJson(), 200);
          }
          if (request.url.path == '/api/v2/users/$userGuid/givts') {
            if (request.headers['Authorization'] == 'Bearer old-access') {
              initial401Count++;
              if (initial401Count == 2) {
                bothInitial401s.complete();
              }
              return http.Response('', 401);
            }
            retryHeaders.add(request.headers['Authorization']);
            return http.Response('{"TransactionIds":[7]}', 200);
          }
          return http.Response('{}', 200);
        });

        final results = await Future.wait([
          apiService.submitGivts(
            body: const {'donations': <dynamic>[]},
            guid: userGuid,
          ),
          apiService.submitGivts(
            body: const {'donations': <dynamic>[]},
            guid: userGuid,
          ),
        ]);

        expect(results, [
          [7],
          [7],
        ]);
        expect(tokenCalls, 1);
        expect(retryHeaders, ['Bearer new-access', 'Bearer new-access']);

        final policy = ExpiredTokenRetryPolicy(
          authCubitResolver: () => authCubit,
        );
        final staleRequest = http.Request(
          'GET',
          Uri.https(apiHost, '/api/v3/campaigns'),
        )..headers['Authorization'] = 'Bearer old-access';
        final shouldRetry = await policy.shouldAttemptRetryOnResponse(
          http.Response('', 401, request: staleRequest),
        );

        expect(shouldRetry, isTrue);
        expect(tokenCalls, 1);
      },
    );

    test(
      'does not deadlock when nested UsersExtension fetch returns 401',
      () async {
        var tokenCalls = 0;
        var userExtCalls = 0;
        var submitCalls = 0;

        await setUpHarness((request) async {
          if (request.url.path == '/oauth2/token') {
            tokenCalls++;
            return http.Response(
              tokenJson(
                accessToken: 'new-access',
                refreshToken: 'new-refresh',
              ),
              200,
            );
          }
          if (request.url.path == '/api/v2/UsersExtension/$userGuid') {
            userExtCalls++;
            return http.Response('', 401);
          }
          if (request.url.path == '/api/v2/users/$userGuid/givts') {
            submitCalls++;
            if (submitCalls == 1) {
              return http.Response('', 401);
            }
            return http.Response('{"TransactionIds":[99]}', 200);
          }
          return http.Response('{}', 200);
        });

        final ids = await apiService.submitGivts(
          body: const {'donations': <dynamic>[]},
          guid: userGuid,
        );

        expect(ids, [99]);
        expect(tokenCalls, 1);
        expect(userExtCalls, 1);
        expect(submitCalls, 2);
        expect(authCubit.state.status, AuthStatus.authenticated);
        expect(authCubit.state.session.accessToken, 'new-access');
      },
    );

    test(
      'does not retry or handle auth when login /oauth2/token returns 401',
      () async {
        var tokenCalls = 0;

        await setUpHarness((request) async {
          if (request.url.path == '/oauth2/token') {
            tokenCalls++;
            return http.Response('{"error":"invalid_grant"}', 401);
          }
          return http.Response('{}', 200);
        });

        await expectLater(
          () => apiService.login({
            'username': 'user@givt.app',
            'password': 'wrong',
            'grant_type': 'password',
          }),
          throwsA(isA<Exception>()),
        );

        expect(tokenCalls, 1);
        expect(authCubit.state.status, AuthStatus.authenticated);
        expect(authCubit.state.needsReauthentication, isFalse);
      },
    );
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
