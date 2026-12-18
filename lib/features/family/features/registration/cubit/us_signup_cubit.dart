import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:givt_app/core/enums/country.dart';
import 'package:givt_app/core/failures/failures.dart';
import 'package:givt_app/features/family/features/auth/data/family_auth_repository.dart';
import 'package:givt_app/features/family/features/registration/cubit/us_signup_custom.dart';
import 'package:givt_app/features/impact_groups_legacy_logic/repo/impact_groups_repository.dart';
import 'package:givt_app/shared/bloc/base_state.dart';
import 'package:givt_app/shared/bloc/common_cubit.dart';
import 'package:givt_app/shared/models/temp_user.dart';
import 'package:givt_app/shared/models/user_ext.dart';
import 'package:givt_app/utils/util.dart';

class UsSignupCubit extends CommonCubit<UserExt, UsSignupCustom> {
  UsSignupCubit(
    this._authRepository,
    this._impactGroupsRepository,
  ) : super(const BaseState.loading());

  final FamilyAuthRepository _authRepository;
  final ImpactGroupsRepository _impactGroupsRepository;

  Future<void> init() async {
    try {
      await _authRepository.refreshToken();
    } catch (_) {
      // do nothing, failing is fine
    }
    final user = _authRepository.getCurrentUser();

    if (user == null) {
      emitError(null);
      return;
    }

    emitData(user);
  }

  Future<void> savePersonalInfo({
    required String email,
    required String password,
    required String firstName,
    required String lastName,
    required String country,
    required String phoneNumber,
    required String appLanguage,
    required String countryCode,
    required String profilePicture,
  }) async {
    emitLoading();

    try {
      final tempUser = TempUser(
        email: email,
        country: country,
        appLanguage: appLanguage,
        timeZoneId: (await FlutterTimezone.getLocalTimezone()).identifier,
        amountLimit: country.toUpperCase() == Country.us.countryCode
            ? 4999
            : 499,
        address: Util.defaultAddress,
        city: Util.defaultCity,
        postalCode: Util.defaultPostCode,
        firstName: firstName,
        iban: Util.defaultIban,
        lastName: lastName,
        password: password,
        phoneNumber: phoneNumber,
        accountNumber: Util.empty,
        sortCode: Util.empty,
        profilePicture: profilePicture,
      );

      await _authRepository.registerUser(
        tempUser: tempUser,
        isNewUser: false,
      );

      try {
        await _authRepository.updateNotificationId();
      } catch (e) {
        // do nothing, failing is fine
      }

      // fetch impact groups
      await _impactGroupsRepository.getImpactGroups(fetchWhenEmpty: true);
      final invitedGroup = await _impactGroupsRepository.isInvitedToGroup();

      if (invitedGroup != null) {
        emitCustom(const UsSignupRedirectToHome());
        return;
      }

      emitCustom(const UsSignupRedirectToAddMembers());
    } catch (e) {
      final user = _authRepository.getCurrentUser();
      if (user != null) {
        emitData(user);
      }
      emitSnackbarMessage(usSignupFailureMessage(e), isError: true);
    }
  }
}

/// Snackbar text for a failed US family signup.
///
/// Registration throws [GivtServerFailure]. Its [Object.toString] is an
/// internal dump, so the snackbar shows the server message or raw body.
String usSignupFailureMessage(Object error) {
  if (error is! GivtServerFailure) {
    return error.toString();
  }
  final message = error.userFacingMessage;
  if (message != null) {
    return message;
  }
  final body = error.body;
  if (body != null && body.isNotEmpty) {
    return body.toString();
  }
  return 'Request failed';
}
