import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:givt_app/core/failures/failure.dart';
import 'package:givt_app/features/amount_presets/models/models.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/auth/models/session.dart';
import 'package:givt_app/features/auth/repositories/auth_repository.dart';
import 'package:givt_app/features/registration/bloc/registration_bloc.dart';
import 'package:givt_app/shared/models/bacs_mandate_response.dart';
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
  late RegistrationBloc bloc;
  late List<_CapturedEvent> captured;

  const ukUser = UserExt(
    email: 'uk@givt.app',
    guid: 'existing-guid',
    amountLimit: 499,
    country: 'GB',
    sortCode: '12-34-56',
    accountNumber: '12345678',
  );

  const nlUser = UserExt(
    email: 'nl@givt.app',
    guid: 'existing-guid',
    amountLimit: 499,
    country: 'NL',
    iban: 'NL8610000000124300013',
  );

  const usUser = UserExt(
    email: 'us@givt.app',
    guid: 'existing-guid',
    amountLimit: 4999,
    country: 'US',
    tempUser: true,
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
    repository = _FakeAuthRepository();
    authCubit = AuthCubit(repository);
    bloc = RegistrationBloc(
      authRepositoy: repository,
      authCubit: authCubit,
      getLocalTimezone: () async => 'Europe/London',
      stripePollDelay: (_) => Duration.zero,
      maxStripePollTrials: 3,
    );
  });

  tearDown(() async {
    AnalyticsHelper.testCaptureOverride = null;
    await bloc.close();
    await authCubit.close();
    repository.dispose();
    await GetIt.instance.reset();
  });

  void emitUser(UserExt user) {
    authCubit.emit(
      authCubit.state.copyWith(
        status: AuthStatus.authenticated,
        user: user,
      ),
    );
  }

  test(
    'UK sign posts AuthCubit bank details even when fetchUser is stale',
    () async {
      emitUser(
        ukUser.copyWith(
          sortCode: '654321',
          accountNumber: '87654321',
        ),
      );
      repository.fetchUser = ukUser;

      bloc.add(
        const RegistrationSignMandate(
          guid: 'existing-guid',
          appLanguage: 'en',
        ),
      );

      await expectLater(
        bloc.stream,
        emitsThrough(
          predicate<RegistrationState>(
            (state) =>
                state.status == RegistrationStatus.bacsDirectDebitMandateSigned,
          ),
        ),
      );

      expect(repository.bacsSortCodes, ['654321']);
      expect(repository.bacsAccountNumbers, ['87654321']);
      expect(repository.signGuids, ['existing-guid']);
    },
  );

  test('UK sign patches BACS then signs with the existing GUID', () async {
    emitUser(ukUser);
    repository.fetchUser = ukUser;

    bloc.add(
      const RegistrationSignMandate(
        guid: 'existing-guid',
        appLanguage: 'en',
      ),
    );

    await expectLater(
      bloc.stream,
      emitsThrough(
        predicate<RegistrationState>(
          (state) =>
              state.status == RegistrationStatus.bacsDirectDebitMandateSigned,
        ),
      ),
    );

    expect(repository.bacsGuids, ['existing-guid']);
    expect(repository.bacsSortCodes, ['123456']);
    expect(repository.bacsAccountNumbers, ['12345678']);
    expect(repository.signGuids, ['existing-guid']);
    expect(repository.updateUserExtCalls, 0);
    expect(captured, const [
      _CapturedEvent(
        name: 'registration_step_completed',
        properties: {
          'screen_name': 'sign_bacs_mandate',
          'country': 'GB',
        },
      ),
    ]);
  });

  test(
    'UK BACS 400 keeps the existing GUID and emits bacsDetailsWrong',
    () async {
      emitUser(ukUser);
      repository.bacsError = const GivtServerFailure(
        statusCode: 400,
        body: {'errorMessage': 'Sort code must be 6 digits'},
      );

      bloc.add(
        const RegistrationSignMandate(
          guid: 'existing-guid',
          appLanguage: 'en',
        ),
      );

      await expectLater(
        bloc.stream,
        emitsThrough(
          predicate<RegistrationState>(
            (state) =>
                state.status == RegistrationStatus.bacsDetailsWrong &&
                state.errorMessage == 'Sort code must be 6 digits',
          ),
        ),
      );

      expect(repository.bacsGuids, ['existing-guid']);
      expect(repository.signGuids, isEmpty);
      expect(
        captured.where((e) => e.name == 'registration_step_completed'),
        isEmpty,
      );
      expect(
        captured.where((e) => e.name == 'registration_validation_error'),
        const [
          _CapturedEvent(
            name: 'registration_validation_error',
            properties: {
              'screen_name': 'sign_bacs_mandate',
              'country': 'GB',
              'field': 'sort_code',
              'reason': 'bacs_details_wrong:400:Sort code must be 6 digits',
              'source': 'server',
            },
          ),
        ],
      );
    },
  );

  test('UK 409 MANDATE_ALREADY_SIGNED emits signed status', () async {
    emitUser(ukUser);
    repository.fetchUser = ukUser.copyWith(mandateSigned: true);
    repository.bacsError = const GivtServerFailure(
      statusCode: 409,
      body: {'errorMessage': 'MANDATE_ALREADY_SIGNED: closed.completed'},
    );

    bloc.add(
      const RegistrationSignMandate(
        guid: 'existing-guid',
        appLanguage: 'en',
      ),
    );

    await expectLater(
      bloc.stream,
      emitsThrough(
        predicate<RegistrationState>(
          (state) =>
              state.status == RegistrationStatus.bacsDirectDebitMandateSigned,
        ),
      ),
    );

    expect(repository.signGuids, isEmpty);
    expect(captured, const [
      _CapturedEvent(
        name: 'registration_step_completed',
        properties: {
          'screen_name': 'sign_bacs_mandate',
          'country': 'GB',
        },
      ),
    ]);
  });

  test('non-UK sign does not call the pending BACS endpoint', () async {
    emitUser(nlUser);
    repository.fetchUser = nlUser;

    bloc.add(
      const RegistrationSignMandate(
        guid: 'existing-guid',
        appLanguage: 'en',
      ),
    );

    await expectLater(
      bloc.stream,
      emitsThrough(
        predicate<RegistrationState>(
          (state) => state.status == RegistrationStatus.success,
        ),
      ),
    );

    expect(repository.bacsGuids, isEmpty);
    expect(repository.signGuids, ['existing-guid']);
    expect(captured, const [
      _CapturedEvent(
        name: 'registration_step_completed',
        properties: {
          'screen_name': 'sign_sepa_mandate',
          'country': 'NL',
        },
      ),
    ]);
  });

  test(
    'NL 409 MANDATE_ALREADY_SIGNED emits completed and no validation error',
    () async {
      emitUser(nlUser);
      repository.fetchUser = nlUser.copyWith(mandateSigned: true);
      repository.signError = const GivtServerFailure(
        statusCode: 409,
        body: {'errorMessage': 'MANDATE_ALREADY_SIGNED'},
      );

      bloc.add(
        const RegistrationSignMandate(
          guid: 'existing-guid',
          appLanguage: 'nl',
        ),
      );

      await expectLater(
        bloc.stream,
        emitsThrough(
          predicate<RegistrationState>(
            (state) =>
                state.status == RegistrationStatus.bacsDirectDebitMandateSigned,
          ),
        ),
      );

      expect(captured, const [
        _CapturedEvent(
          name: 'registration_step_completed',
          properties: {
            'screen_name': 'sign_sepa_mandate',
            'country': 'NL',
          },
        ),
      ]);
    },
  );

  test(
    'SEPA 409 non-already-signed and 500 log server validation errors '
    'without completed',
    () async {
      emitUser(nlUser);
      repository.signError = const GivtServerFailure(
        statusCode: 409,
        body: {'errorMessage': 'Conflict on mandate'},
      );

      bloc.add(
        const RegistrationSignMandate(
          guid: 'existing-guid',
          appLanguage: 'nl',
        ),
      );

      await expectLater(
        bloc.stream,
        emitsThrough(
          predicate<RegistrationState>(
            (state) => state.status == RegistrationStatus.conflict,
          ),
        ),
      );

      expect(
        captured.where((e) => e.name == 'registration_step_completed'),
        isEmpty,
      );
      expect(
        captured.where((e) => e.name == 'registration_validation_error'),
        const [
          _CapturedEvent(
            name: 'registration_validation_error',
            properties: {
              'screen_name': 'sign_sepa_mandate',
              'country': 'NL',
              'field': 'mandate',
              'reason': 'conflict:409:Conflict on mandate',
              'source': 'server',
            },
          ),
        ],
      );

      captured.clear();
      repository.signError = const GivtServerFailure(statusCode: 500);

      bloc.add(
        const RegistrationSignMandate(
          guid: 'existing-guid',
          appLanguage: 'nl',
        ),
      );

      await expectLater(
        bloc.stream,
        emitsThrough(
          predicate<RegistrationState>(
            (state) => state.status == RegistrationStatus.failure,
          ),
        ),
      );

      expect(
        captured.where((e) => e.name == 'registration_step_completed'),
        isEmpty,
      );
      expect(
        captured.where((e) => e.name == 'registration_validation_error'),
        const [
          _CapturedEvent(
            name: 'registration_validation_error',
            properties: {
              'screen_name': 'sign_sepa_mandate',
              'country': 'NL',
              'field': 'mandate',
              'reason': 'failure:500',
              'source': 'server',
            },
          ),
        ],
      );
    },
  );

  test(
    'signup submission logs registration_step_completed for signup',
    () async {
      emitUser(ukUser);

      bloc.add(
        const RegistrationPasswordSubmitted(
          email: 'uk@givt.app',
          firstName: 'Jane',
          lastName: 'Doe',
          password: 'Password1',
        ),
      );

      await expectLater(
        bloc.stream,
        emitsThrough(
          predicate<RegistrationState>(
            (state) => state.status == RegistrationStatus.personalInfo,
          ),
        ),
      );

      expect(captured, const [
        _CapturedEvent(
          name: 'registration_step_completed',
          properties: {
            'screen_name': 'signup',
            'country': 'GB',
          },
        ),
      ]);
    },
  );

  test(
    'personal info submission logs completed on UK/NL/US success '
    'and validation error on server failure',
    () async {
      emitUser(ukUser);
      repository.fetchUser = ukUser;

      bloc.add(
        const RegistrationPersonalInfoSubmitted(
          address: '10 Downing St',
          city: 'London',
          postalCode: 'SW1A 2AA',
          country: 'GB',
          countryCode: 'GB',
          iban: '',
          accountNumber: '12345678',
          sortCode: '123456',
          phoneNumber: '+447123456789',
          appLanguage: 'en',
        ),
      );

      await expectLater(
        bloc.stream,
        emitsThrough(
          predicate<RegistrationState>(
            (state) =>
                state.status ==
                RegistrationStatus.bacsDirectDebitMandateExplanation,
          ),
        ),
      );

      expect(captured, const [
        _CapturedEvent(
          name: 'registration_step_completed',
          properties: {
            'screen_name': 'personal_info',
            'country': 'GB',
          },
        ),
      ]);

      captured.clear();
      emitUser(nlUser);
      repository.fetchUser = nlUser;

      bloc.add(
        const RegistrationPersonalInfoSubmitted(
          address: 'Damrak 1',
          city: 'Amsterdam',
          postalCode: '1012LG',
          country: 'NL',
          countryCode: 'NL',
          iban: 'NL8610000000124300013',
          accountNumber: '',
          sortCode: '',
          phoneNumber: '+31612345678',
          appLanguage: 'nl',
        ),
      );

      await expectLater(
        bloc.stream,
        emitsThrough(
          predicate<RegistrationState>(
            (state) =>
                state.status == RegistrationStatus.sepaMandateExplanation,
          ),
        ),
      );

      expect(captured, const [
        _CapturedEvent(
          name: 'registration_step_completed',
          properties: {
            'screen_name': 'personal_info',
            'country': 'NL',
          },
        ),
      ]);

      captured.clear();
      emitUser(usUser);
      repository.fetchUser = usUser;

      bloc.add(
        const RegistrationPersonalInfoSubmitted(
          address: '1600 Amphitheatre Pkwy',
          city: 'Mountain View',
          postalCode: '94043',
          country: 'US',
          countryCode: 'US',
          iban: 'FB66GIVT12345678',
          accountNumber: '',
          sortCode: '',
          phoneNumber: '+12025550123',
          appLanguage: 'en',
        ),
      );

      await expectLater(
        bloc.stream,
        emitsThrough(
          predicate<RegistrationState>(
            (state) => state.status == RegistrationStatus.confirmPaymentDetails,
          ),
        ),
      );

      expect(captured, const [
        _CapturedEvent(
          name: 'registration_step_completed',
          properties: {
            'screen_name': 'personal_info',
            'country': 'US',
          },
        ),
      ]);

      captured.clear();
      emitUser(ukUser);
      repository.registerError = const GivtServerFailure(
        statusCode: 422,
        body: {'errorMessage': 'Invalid postcode'},
      );

      bloc.add(
        const RegistrationPersonalInfoSubmitted(
          address: '10 Downing St',
          city: 'London',
          postalCode: 'BAD',
          country: 'GB',
          countryCode: 'GB',
          iban: '',
          accountNumber: '12345678',
          sortCode: '123456',
          phoneNumber: '+447123456789',
          appLanguage: 'en',
        ),
      );

      await expectLater(
        bloc.stream,
        emitsThrough(
          predicate<RegistrationState>(
            (state) => state.status == RegistrationStatus.failure,
          ),
        ),
      );

      expect(
        captured.where((e) => e.name == 'registration_step_completed'),
        isEmpty,
      );
      expect(
        captured.where((e) => e.name == 'registration_validation_error'),
        const [
          _CapturedEvent(
            name: 'registration_validation_error',
            properties: {
              'screen_name': 'personal_info',
              'country': 'GB',
              'field': 'postcode',
              'reason': 'failure:422:Invalid postcode',
              'source': 'server',
            },
          ),
        ],
      );
    },
  );

  test(
    'RegistrationStripeSuccess logs registration_account_setup completed '
    'when polling succeeds and skips it on timeout failure',
    () async {
      emitUser(usUser);
      repository.fetchUser = usUser.copyWith(tempUser: false);

      bloc.add(const RegistrationStripeSuccess());

      await expectLater(
        bloc.stream,
        emitsThrough(
          predicate<RegistrationState>(
            (state) => state.status == RegistrationStatus.success,
          ),
        ),
      );

      expect(captured, const [
        _CapturedEvent(
          name: 'registration_step_completed',
          properties: {
            'screen_name': 'registration_account_setup',
            'country': 'US',
          },
        ),
      ]);

      captured.clear();
      emitUser(usUser);
      repository.fetchUser = usUser;

      bloc.add(const RegistrationStripeSuccess(emitAuthenticated: false));

      await expectLater(
        bloc.stream,
        emitsThrough(
          predicate<RegistrationState>(
            (state) => state.status == RegistrationStatus.failure,
          ),
        ),
      );

      expect(
        captured.where((e) => e.name == 'registration_step_completed'),
        isEmpty,
      );
    },
  );
}

class _FakeAuthRepository with AuthRepository {
  final _sessionController = StreamController<bool>.broadcast();
  final bacsGuids = <String>[];
  final bacsSortCodes = <String>[];
  final bacsAccountNumbers = <String>[];
  final signGuids = <String>[];
  Object? bacsError;
  Object? signError;
  Object? registerError;
  UserExt fetchUser = const UserExt(email: '', guid: '', amountLimit: 0);
  int updateUserExtCalls = 0;

  void dispose() {
    _sessionController.close();
  }

  @override
  Future<BacsMandateResponse> updatePendingBacsBankDetails({
    required String guid,
    required String sortCode,
    required String accountNumber,
  }) async {
    bacsGuids.add(guid);
    bacsSortCodes.add(sortCode);
    bacsAccountNumbers.add(accountNumber);
    final error = bacsError;
    if (error is Exception) {
      throw error;
    }
    if (error != null) {
      throw Exception(error);
    }
    return BacsMandateResponse(
      sortCode: sortCode,
      accountNumber: accountNumber,
    );
  }

  @override
  Future<Session> refreshToken({bool refreshUserExt = false}) async =>
      const Session.empty();

  @override
  Future<Session> login(String email, String password) async =>
      const Session.empty();

  @override
  Future<UserExt> fetchUserExtension(String guid) async => fetchUser;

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
  }) async {
    signGuids.add(guid);
    final error = signError;
    if (error is Exception) {
      throw error;
    }
    if (error != null) {
      throw Exception(error);
    }
    return '';
  }

  @override
  Future<StripeResponse> fetchStripeSetupIntent() async =>
      const StripeResponse.empty();

  @override
  Future<UserExt> registerUser({
    required TempUser tempUser,
    required bool isNewUser,
  }) async {
    final error = registerError;
    if (error is Exception) {
      throw error;
    }
    if (error != null) {
      throw Exception(error);
    }
    return fetchUser;
  }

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
  Future<bool> updateUserExt(Map<String, dynamic> newUserExt) async {
    updateUserExtCalls++;
    return true;
  }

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
