import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/core/failures/failures.dart';
import 'package:givt_app/features/amount_presets/models/user_presets.dart';
import 'package:givt_app/features/auth/models/session.dart';
import 'package:givt_app/features/family/features/auth/data/family_auth_repository.dart';
import 'package:givt_app/features/family/features/impact_groups/models/impact_group.dart';
import 'package:givt_app/features/family/features/registration/cubit/us_signup_cubit.dart';
import 'package:givt_app/features/give/models/organisation.dart';
import 'package:givt_app/features/impact_groups_legacy_logic/repo/impact_groups_repository.dart';
import 'package:givt_app/shared/bloc/base_state.dart';
import 'package:givt_app/shared/models/temp_user.dart';
import 'package:givt_app/shared/models/user_ext.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const timezoneChannel = MethodChannel('flutter_timezone');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(timezoneChannel, (call) async {
          if (call.method == 'getLocalTimezone') {
            return 'America/New_York';
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(timezoneChannel, null);
  });

  group('usSignupFailureMessage', () {
    test('uses the server message instead of the failure dump', () {
      const failure = GivtServerFailure(
        statusCode: 400,
        body: {'errorMessage': 'Email already in use'},
      );

      expect(usSignupFailureMessage(failure), 'Email already in use');
      expect(
        usSignupFailureMessage(failure),
        isNot(contains('GivtServerFailure')),
      );
    });

    test('uses a raw response body when there is no message field', () {
      const failure = GivtServerFailure(
        statusCode: 400,
        body: {'raw': 'account already exists'},
      );

      expect(usSignupFailureMessage(failure), 'account already exists');
    });

    test('falls back when the server sends an empty body', () {
      const failure = GivtServerFailure(statusCode: 500);

      expect(usSignupFailureMessage(failure), 'Request failed');
    });
  });

  test('savePersonalInfo snackbar shows the server message', () async {
    final cubit = UsSignupCubit(
      _FakeFamilyAuth(
        const GivtServerFailure(
          statusCode: 409,
          body: {'message': 'Email already registered'},
        ),
      ),
      _UnusedImpactGroups(),
    );

    await cubit.savePersonalInfo(
      email: 'parent@givt.app',
      password: 'Secret1',
      firstName: 'Ada',
      lastName: 'Lovelace',
      country: 'US',
      phoneNumber: '5551234567',
      appLanguage: 'en',
      countryCode: 'US',
      profilePicture: 'avatar.png',
    );

    expect(cubit.state, isA<SnackbarState<UserExt, dynamic>>());
    final snackbar = cubit.state as SnackbarState<UserExt, dynamic>;
    expect(snackbar.text, 'Email already registered');
    expect(snackbar.isError, isTrue);
    expect(snackbar.text, isNot(contains('GivtServerFailure')));

    await cubit.close();
  });
}

class _FakeFamilyAuth implements FamilyAuthRepository {
  _FakeFamilyAuth(this.registerError);

  final Exception registerError;

  @override
  Future<void> registerUser({
    required TempUser tempUser,
    required bool isNewUser,
  }) async {
    throw registerError;
  }

  @override
  Future<Session> refreshToken() => throw UnimplementedError();

  @override
  Future<void> login(String email, String password) =>
      throw UnimplementedError();

  @override
  Future<(UserExt, Session, UserPresets)?> isAuthenticated() =>
      throw UnimplementedError();

  @override
  Future<bool> logout() => throw UnimplementedError();

  @override
  Future<bool> updateUser({
    required String guid,
    required Map<String, dynamic> newUserExt,
  }) => throw UnimplementedError();

  @override
  Future<bool> updateUserExt(Map<String, dynamic> newUserExt) =>
      throw UnimplementedError();

  @override
  Future<void> checkUserExt({required String email}) =>
      throw UnimplementedError();

  @override
  Future<String> checkEmail({required String email}) =>
      throw UnimplementedError();

  @override
  Future<UserExt> fetchUserExtension(String guid) => throw UnimplementedError();

  @override
  Future<void> updateNotificationId() => throw UnimplementedError();

  @override
  Stream<UserExt?> authenticatedUserStream() => throw UnimplementedError();

  @override
  Stream<void> registrationFinishedStream() => throw UnimplementedError();

  @override
  Stream<void> refreshTokenFailedStream() => throw UnimplementedError();

  @override
  Session getStoredSession() => throw UnimplementedError();

  @override
  UserExt? getCurrentUser() => throw UnimplementedError();

  @override
  Future<void> initAuth() => throw UnimplementedError();

  @override
  Future<void> refreshUser() => throw UnimplementedError();

  @override
  Future<void> onRegistrationFinished() => throw UnimplementedError();

  @override
  void onRegistrationStarted() => throw UnimplementedError();

  @override
  void onRegistrationCancelled() => throw UnimplementedError();

  @override
  bool hasUserStartedRegistration() => throw UnimplementedError();

  @override
  Future<void> updateNumber(String number) => throw UnimplementedError();

  @override
  Future<void> updateEmail(String email) => throw UnimplementedError();
}

class _UnusedImpactGroups implements ImpactGroupsRepository {
  @override
  Future<void> acceptGroupInvite({required String groupId}) =>
      throw UnimplementedError();

  @override
  Future<List<ImpactGroup>> getImpactGroups({bool fetchWhenEmpty = false}) =>
      throw UnimplementedError();

  @override
  Future<String?> getFamilyGroupName() => throw UnimplementedError();

  @override
  Future<List<ImpactGroup>> refreshImpactGroups() => throw UnimplementedError();

  @override
  Future<ImpactGroup?> isInvitedToGroup() => throw UnimplementedError();

  @override
  Future<bool> setBoxOrigin(String churchId) => throw UnimplementedError();

  @override
  Future<Organisation?> getBoxOrigin() => throw UnimplementedError();

  @override
  Future<void> setBoxOriginModalShown() => throw UnimplementedError();

  @override
  Future<bool> wasBoxOriginModalShown() => throw UnimplementedError();

  @override
  void clearBoxOriginModalShown() => throw UnimplementedError();

  @override
  Stream<List<ImpactGroup>> onImpactGroupsChanged() =>
      throw UnimplementedError();
}
