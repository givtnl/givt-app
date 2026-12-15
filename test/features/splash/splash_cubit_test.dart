import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/core/network/network_info.dart';
import 'package:givt_app/core/network/request_helper.dart';
import 'package:givt_app/features/amount_presets/models/models.dart';
import 'package:givt_app/features/auth/models/session.dart';
import 'package:givt_app/features/auth/repositories/auth_repository.dart';
import 'package:givt_app/features/splash/cubit/splash_cubit.dart';
import 'package:givt_app/features/splash/cubit/splash_custom.dart';
import 'package:givt_app/shared/bloc/base_state.dart';
import 'package:givt_app/shared/models/stripe_response.dart';
import 'package:givt_app/shared/models/temp_user.dart';
import 'package:givt_app/shared/models/user_ext.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeNetworkInfo with NetworkInfo {
  _FakeNetworkInfo({this.isConnected = true});

  @override
  bool isConnected;

  final _controller = StreamController<bool>.broadcast();

  @override
  Stream<bool> hasInternetConnectionStream() {
    return Stream<bool>.multi((controller) {
      controller.add(isConnected);
      final sub = _controller.stream.listen(
        controller.add,
        onError: controller.addError,
        onDone: controller.close,
      );
      controller
        ..onPause = sub.pause
        ..onResume = sub.resume
        ..onCancel = sub.cancel;
    }).distinct();
  }

  Future<void> dispose() async {
    await _controller.close();
  }
}

class _FakeAuthRepository with AuthRepository {
  _FakeAuthRepository({this.storedSession = const Session.empty()});

  Session storedSession;

  @override
  Future<Session> getStoredSession() async => storedSession;

  @override
  Future<Session> refreshToken({bool refreshUserExt = false}) async =>
      storedSession;

  @override
  Future<Session> login(String email, String password) async => storedSession;

  @override
  Future<UserExt> fetchUserExtension(String guid) async =>
      const UserExt.empty();

  @override
  Future<(UserExt, Session, UserPresets)?> isAuthenticated() async => null;

  @override
  Future<bool> logout() async => true;

  @override
  Future<bool> checkTld(String email) async => true;

  @override
  Future<String> checkEmail(String email) async => '';

  @override
  Future<bool> resetPassword(String email) async => true;

  @override
  Future<String> signSepaMandate({
    required String guid,
    required String appLanguage,
  }) async => '';

  @override
  Future<StripeResponse> fetchStripeSetupIntent() async =>
      const StripeResponse.empty();

  @override
  Future<UserExt> registerUser({
    required TempUser tempUser,
    required bool isNewUser,
  }) async => const UserExt.empty();

  @override
  Future<bool> changeGiftAid({
    required String guid,
    required bool giftAid,
  }) async => true;

  @override
  Future<bool> unregisterUser({required String email}) async => true;

  @override
  Future<bool> updateUser({
    required String guid,
    required Map<String, dynamic> newUserExt,
  }) async => true;

  @override
  Future<bool> updateUserExt(Map<String, dynamic> newUserExt) async => true;

  @override
  Future<bool> updateLocalUserPresets({
    required UserPresets newUserPresets,
  }) async => true;

  @override
  Future<void> checkUserExt({required String email}) async {}

  @override
  Future<bool> updateNotificationId({
    required String guid,
    required String notificationId,
    required bool notificationPermissionStatus,
  }) async => true;

  @override
  void updateSessionStream(bool hasSession) {}

  @override
  Stream<bool> hasSessionStream() => const Stream.empty();

  @override
  void setHasSessionInitialValue(bool hasSession) {}
}

Future<void> _pumpMicrotasks({int turns = 15}) async {
  for (var i = 0; i < turns; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const euApiUrl = 'dev-backend.givtapp.net';
  const usApiUrl = 'dev-backend.givt.app';

  late _FakeNetworkInfo networkInfo;
  late _FakeAuthRepository authRepository;
  late RequestHelper requestHelper;
  late SplashCubit cubit;
  late List<SplashCustom> emittedCustomStates;
  late StreamSubscription<BaseState<void, SplashCustom>> stateSub;

  Future<void> createHarness({
    required Future<http.Response> Function(http.Request request) handler,
    Map<String, Object> prefsValues = const {},
    Session storedSession = const Session.empty(),
    bool isConnected = true,
  }) async {
    SharedPreferences.setMockInitialValues(prefsValues);
    final prefs = await SharedPreferences.getInstance();
    networkInfo = _FakeNetworkInfo(isConnected: isConnected);
    authRepository = _FakeAuthRepository(storedSession: storedSession);

    requestHelper = RequestHelper(
      networkInfo,
      prefs,
      apiURL: euApiUrl,
      euBaseUrl: euApiUrl,
      usBaseUrl: usApiUrl,
      certHttpClient: MockClient(handler),
      verifyAndExtractFingerprint: (token, apiUrl) async => 'pin:$apiUrl',
      certFetchTimeout: const Duration(milliseconds: 50),
      maxCertFetchRetries: 1,
      certRetryDelay: Duration.zero,
      sleep: (_) async {},
    );
    await requestHelper.init();

    cubit = SplashCubit(authRepository, networkInfo, requestHelper);
    emittedCustomStates = [];
    stateSub = cubit.stream.listen((state) {
      if (state is CustomState<void, SplashCustom>) {
        emittedCustomStates.add(state.custom);
      }
    });
  }

  tearDown(() async {
    await stateSub.cancel();
    await cubit.close();
    await requestHelper.dispose();
    await networkInfo.dispose();
  });

  group('SplashCubit', () {
    test(
      'redirects to welcome when certificates are initialized for fresh '
      'install',
      () async {
        await createHarness(
          handler: (_) async => http.Response('"token"', 200),
        );

        await cubit.init();
        await _pumpMicrotasks();

        expect(requestHelper.hasInitializedCertificates, isTrue);
        expect(emittedCustomStates, contains(isA<SplashRedirectToWelcome>()));
      },
    );

    test(
      'redirects to email signup when certificates are from cache and '
      'session is logged out',
      () async {
        const user = UserExt(
          email: 'user@givt.app',
          guid: 'guid-1',
          amountLimit: 100,
        );
        await createHarness(
          prefsValues: {
            euApiUrl: 'saved-eu-pin',
            usApiUrl: 'saved-us-pin',
            UserExt.tag: jsonEncode(user.toJson()),
          },
          storedSession: Session(
            email: 'user@givt.app',
            userGUID: 'guid-1',
            accessToken: 'token',
            refreshToken: 'refresh',
            expires: '',
            expiresIn: 3600,
            isLoggedIn: false,
          ),
          handler: (_) async => throw const SocketException('offline'),
        );

        await cubit.init();
        await _pumpMicrotasks();

        expect(
          requestHelper.certificateInitStatus,
          CertificateInitStatus.pinnedFromCache,
        );
        expect(
          emittedCustomStates,
          contains(
            isA<SplashRedirectToEmailSignup>().having(
              (s) => s.email,
              'email',
              'user@givt.app',
            ),
          ),
        );
      },
    );

    test(
      'emits noInternet when cached pins exist but device is offline',
      () async {
        await createHarness(
          isConnected: false,
          prefsValues: {
            euApiUrl: 'saved-eu-pin',
            usApiUrl: 'saved-us-pin',
          },
          handler: (_) async => throw const SocketException('offline'),
        );

        await cubit.init();
        await _pumpMicrotasks();

        expect(requestHelper.hasInitializedCertificates, isTrue);
        expect(emittedCustomStates, isNotEmpty);
        expect(emittedCustomStates, everyElement(isA<NoInternet>()));
      },
    );

    test(
      'emits noInternet instead of redirecting when certificates could not '
      'initialize even if network reports online',
      () async {
        await createHarness(
          handler: (_) async => throw const SocketException('packet loss'),
        );

        await cubit.init();
        await _pumpMicrotasks();

        expect(requestHelper.hasInitializedCertificates, isFalse);
        expect(emittedCustomStates, [isA<NoInternet>()]);
      },
    );

    test(
      'retry returns to noInternet when connectivity is still broken',
      () async {
        await createHarness(
          handler: (_) async => throw const SocketException('still down'),
        );

        await cubit.init();
        await _pumpMicrotasks();
        emittedCustomStates.clear();

        await cubit.retry();
        await _pumpMicrotasks();

        expect(emittedCustomStates, [
          isA<SplashRetrying>(),
          isA<NoInternet>(),
        ]);
        expect(requestHelper.hasInitializedCertificates, isFalse);
      },
    );

    test(
      'retry initializes certificates and continues startup redirect once '
      'connectivity returns',
      () async {
        var shouldFail = true;
        await createHarness(
          handler: (_) async {
            if (shouldFail) {
              throw const SocketException('unreachable');
            }
            return http.Response('"fresh-token"', 200);
          },
        );

        await cubit.init();
        await _pumpMicrotasks();
        emittedCustomStates.clear();

        shouldFail = false;
        await cubit.retry();
        await _pumpMicrotasks();

        expect(requestHelper.hasInitializedCertificates, isTrue);
        expect(emittedCustomStates, [
          isA<SplashRetrying>(),
          isA<SplashCertificatesInitialized>(),
          isA<SplashRedirectToWelcome>(),
        ]);
      },
    );

    test(
      'does not emit redirect when logged-in session is present and retry '
      'recovers',
      () async {
        const user = UserExt(
          email: 'user@givt.app',
          guid: 'guid-1',
          amountLimit: 100,
        );
        var shouldFail = true;
        await createHarness(
          prefsValues: {
            UserExt.tag: jsonEncode(user.toJson()),
          },
          storedSession: Session(
            email: 'user@givt.app',
            userGUID: 'guid-1',
            accessToken: 'token',
            refreshToken: 'refresh',
            expires: '',
            expiresIn: 3600,
            isLoggedIn: true,
          ),
          handler: (_) async {
            if (shouldFail) {
              throw const SocketException('unreachable');
            }
            return http.Response('"fresh-token"', 200);
          },
        );

        await cubit.init();
        await _pumpMicrotasks();
        expect(emittedCustomStates, [isA<NoInternet>()]);
        emittedCustomStates.clear();

        shouldFail = false;
        await cubit.retry();
        await _pumpMicrotasks();

        expect(emittedCustomStates, [
          isA<SplashRetrying>(),
          isA<SplashCertificatesInitialized>(),
        ]);
      },
    );

    test(
      'retry ignores duplicate calls while a retry is already in flight',
      () async {
        final gate = Completer<void>();
        var certCalls = 0;

        await createHarness(
          handler: (_) async {
            certCalls++;
            if (certCalls <= 4) {
              throw const SocketException('down');
            }
            await gate.future;
            return http.Response('"fresh-token"', 200);
          },
        );

        await cubit.init();
        await _pumpMicrotasks();
        emittedCustomStates.clear();
        final callsBeforeRetry = certCalls;

        final firstRetry = cubit.retry();
        final duplicateRetry = cubit.retry();
        gate.complete();
        await Future.wait([firstRetry, duplicateRetry]);
        await _pumpMicrotasks();

        // One EU + one US request during the single retry.
        expect(certCalls - callsBeforeRetry, 2);
        expect(
          emittedCustomStates.whereType<SplashRetrying>(),
          hasLength(1),
        );
      },
    );
  });
}
