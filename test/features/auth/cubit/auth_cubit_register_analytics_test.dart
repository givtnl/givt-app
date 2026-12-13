import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/core/enums/country.dart';
import 'package:givt_app/core/failures/failures.dart';
import 'package:givt_app/features/amount_presets/models/models.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/auth/models/session.dart';
import 'package:givt_app/features/auth/repositories/auth_repository.dart';
import 'package:givt_app/shared/models/stripe_response.dart';
import 'package:givt_app/shared/models/temp_user.dart';
import 'package:givt_app/shared/models/user_ext.dart';
import 'package:givt_app/utils/analytics_helper.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CapturedEvent extends Equatable {
  const _CapturedEvent({required this.name, required this.properties});

  final String name;
  final Map<String, Object> properties;

  @override
  List<Object> get props => [name, properties];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeAuthRepository repository;
  late AuthCubit authCubit;
  late List<_CapturedEvent> captured;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    captured = [];
    AnalyticsHelper.testCaptureOverride = (name, props) async {
      captured.add(_CapturedEvent(name: name, properties: props));
    };

    repository = _FakeAuthRepository();
    authCubit = AuthCubit(
      repository,
      getLocalTimezone: () async => 'Europe/London',
    );
  });

  tearDown(() async {
    AnalyticsHelper.testCaptureOverride = null;
    await authCubit.close();
    repository.dispose();
  });

  test(
    'fires email_signup completed only after registerUser succeeds',
    () async {
      await authCubit.register(
        country: Country.gb,
        email: 'new@givt.app',
        locale: 'en',
      );

      expect(authCubit.state.status, AuthStatus.authenticated);
      final completedEvents = captured
          .where((e) => e.name == 'registration_step_completed')
          .toList();
      expect(completedEvents, const [
        _CapturedEvent(
          name: 'registration_step_completed',
          properties: {
            'screen_name': 'email_signup',
            'country': 'GB',
          },
        ),
      ]);
    },
  );

  test('does not fire email_signup completed when TLD check fails', () async {
    repository.tldValid = false;

    await authCubit.register(
      country: Country.gb,
      email: 'bad@invalid',
      locale: 'en',
    );

    expect(authCubit.state.status, AuthStatus.failure);
    expect(
      captured.where((e) => e.name == 'registration_step_completed'),
      isEmpty,
    );
  });

  test(
    'does not fire email_signup completed for existing registered user',
    () async {
      repository.checkEmailResult = 'true';

      await authCubit.register(
        country: Country.nl,
        email: 'existing@givt.app',
        locale: 'nl',
      );

      expect(authCubit.state.status, AuthStatus.loginRedirect);
      expect(
        captured.where((e) => e.name == 'registration_step_completed'),
        isEmpty,
      );
    },
  );

  test(
    'does not fire email_signup completed for returning temp user',
    () async {
      repository.checkEmailResult = 'temp';

      await authCubit.register(
        country: Country.nl,
        email: 'temp@givt.app',
        locale: 'nl',
      );

      expect(
        captured.where((e) => e.name == 'registration_step_completed'),
        isEmpty,
      );
    },
  );

  test(
    'does not fire email_signup completed when registerUser fails',
    () async {
      repository.registerError = const GivtServerFailure(
        statusCode: 500,
        body: {'errorMessage': 'Server error'},
      );

      await authCubit.register(
        country: Country.us,
        email: 'fail@givt.app',
        locale: 'en',
      );

      expect(authCubit.state.status, AuthStatus.failure);
      expect(
        captured.where((e) => e.name == 'registration_step_completed'),
        isEmpty,
      );
    },
  );
}

class _FakeAuthRepository with AuthRepository {
  final _sessionController = StreamController<bool>.broadcast();
  bool tldValid = true;
  String checkEmailResult = 'false';
  Object? registerError;

  static const _user = UserExt(
    email: 'user@givt.app',
    guid: 'user-guid',
    amountLimit: 499,
    country: 'GB',
    tempUser: true,
  );

  void dispose() {
    _sessionController.close();
  }

  @override
  Future<bool> checkTld(String email) async => tldValid;

  @override
  Future<String> checkEmail(String email) async => checkEmailResult;

  @override
  Future<UserExt> registerUser({
    required TempUser tempUser,
    required bool isNewUser,
  }) async {
    final err = registerError;
    if (err is Exception) {
      throw err;
    }
    if (err != null) {
      throw Exception(err);
    }
    return _user.copyWith(email: tempUser.email, country: tempUser.country);
  }

  @override
  Future<Session> login(String email, String password) async => Session(
    email: 'temp@givt.app',
    userGUID: 'user-guid',
    accessToken: 'token',
    refreshToken: 'refresh',
    expires: '',
    expiresIn: 3600,
    isLoggedIn: true,
  );

  @override
  Future<UserExt> fetchUserExtension(String guid) async => _user;

  @override
  Future<Session> refreshToken({bool refreshUserExt = false}) async =>
      const Session.empty();

  @override
  Future<(UserExt, Session, UserPresets)?> isAuthenticated() async => null;

  @override
  Future<bool> logout() async => true;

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
  void updateSessionStream(bool hasSession) {
    if (!_sessionController.isClosed) {
      _sessionController.add(hasSession);
    }
  }

  @override
  Stream<bool> hasSessionStream() => _sessionController.stream;

  @override
  void setHasSessionInitialValue(bool hasSession) {}

  @override
  Future<Session> getStoredSession() async => const Session.empty();
}
