import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:givt_app/core/failures/failures.dart';
import 'package:givt_app/features/amount_presets/models/models.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/auth/models/session.dart';
import 'package:givt_app/features/auth/repositories/auth_repository.dart';
import 'package:givt_app/features/registration/cubit/gift_aid_registration_cubit.dart';
import 'package:givt_app/shared/bloc/base_state.dart';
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
  late GiftAidRegistrationCubit cubit;
  late List<_CapturedEvent> captured;

  const ukUser = UserExt(
    email: 'uk@givt.app',
    guid: 'uk-guid',
    amountLimit: 499,
    country: 'GB',
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await GetIt.instance.reset();
    GetIt.instance.registerSingleton<SharedPreferences>(
      await SharedPreferences.getInstance(),
    );

    captured = [];
    AnalyticsHelper.testCaptureOverride = (name, props) async {
      captured.add(_CapturedEvent(name: name, properties: props));
    };

    repository = _FakeAuthRepository(fetchUser: ukUser);
    authCubit = AuthCubit(repository);
    authCubit.emit(
      authCubit.state.copyWith(
        status: AuthStatus.authenticated,
        user: ukUser,
      ),
    );
    cubit = GiftAidRegistrationCubit(authCubit, repository);
    await pumpEventQueue();
  });

  tearDown(() async {
    AnalyticsHelper.testCaptureOverride = null;
    await cubit.close();
    await authCubit.close();
    repository.dispose();
    await GetIt.instance.reset();
  });

  test(
    'activateForThisTaxYear emits gift_aid completed and '
    'registration_completed with gift_aid_authorised: true on success',
    () async {
      cubit.onCheckboxChanged(true);
      captured.clear();

      await cubit.activateForThisTaxYear();

      expect(
        captured,
        const [
          _CapturedEvent(
            name: 'registration_step_completed',
            properties: {
              'screen_name': 'gift_aid',
              'country': 'GB',
            },
          ),
          _CapturedEvent(
            name: 'registration_completed',
            properties: {
              'country': 'GB',
              'gift_aid_authorised': true,
            },
          ),
        ],
      );
      expect(repository.giftAidCalls, [(guid: 'uk-guid', giftAid: true)]);
    },
  );

  test(
    'activateForThisTaxYear does not fire completed events on API failure',
    () async {
      repository.giftAidError = const GivtServerFailure(statusCode: 500);
      cubit.onCheckboxChanged(true);
      captured.clear();

      await cubit.activateForThisTaxYear();

      expect(
        cubit.state,
        isA<
          ErrorState<GiftAidRegistrationUIModel, GiftAidRegistrationCustom>
        >(),
      );
      expect(captured, isEmpty);
    },
  );

  test(
    'skipForNow emits gift_aid completed and registration_completed '
    'with gift_aid_authorised: false without calling backend',
    () async {
      captured.clear();

      await cubit.skipForNow();

      expect(
        captured,
        const [
          _CapturedEvent(
            name: 'registration_step_completed',
            properties: {
              'screen_name': 'gift_aid',
              'country': 'GB',
            },
          ),
          _CapturedEvent(
            name: 'registration_completed',
            properties: {
              'country': 'GB',
              'gift_aid_authorised': false,
            },
          ),
        ],
      );
      expect(repository.giftAidCalls, isEmpty);
    },
  );
}

class _FakeAuthRepository with AuthRepository {
  _FakeAuthRepository({required this.fetchUser});

  final _sessionController = StreamController<bool>.broadcast();
  final UserExt fetchUser;
  Object? giftAidError;
  final giftAidCalls = <({String guid, bool giftAid})>[];

  void dispose() {
    _sessionController.close();
  }

  @override
  Future<bool> changeGiftAid({
    required String guid,
    required bool giftAid,
  }) async {
    giftAidCalls.add((guid: guid, giftAid: giftAid));
    final err = giftAidError;
    if (err is Exception) {
      throw err;
    }
    if (err != null) {
      throw Exception(err);
    }
    return true;
  }

  @override
  Future<UserExt> fetchUserExtension(String guid) async => fetchUser;

  @override
  Future<Session> refreshToken({bool refreshUserExt = false}) async =>
      const Session.empty();

  @override
  Future<Session> login(String email, String password) async =>
      const Session.empty();

  @override
  Future<(UserExt, Session, UserPresets)?> isAuthenticated() async => (
    fetchUser,
    const Session.empty(),
    const UserPresets.empty(),
  );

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
  }) async => fetchUser;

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
