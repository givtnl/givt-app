import 'dart:async';
import 'dart:convert';

import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:givt_app/core/logging/logging.dart';
import 'package:givt_app/core/network/api_service.dart';
import 'package:givt_app/features/amount_presets/models/models.dart';
import 'package:givt_app/features/auth/models/session.dart';
import 'package:givt_app/shared/models/bacs_mandate_response.dart';
import 'package:givt_app/shared/models/stripe_response.dart';
import 'package:givt_app/shared/models/temp_user.dart';
import 'package:givt_app/shared/models/user_ext.dart';
import 'package:givt_app/utils/utils.dart';
import 'package:shared_preferences/shared_preferences.dart';

mixin AuthRepository {
  Future<Session> refreshToken({bool refreshUserExt = false});

  Future<Session> login(String email, String password);

  Future<UserExt> fetchUserExtension(String guid);

  Future<(UserExt, Session, UserPresets)?> isAuthenticated();

  /// Persists `isLoggedIn: false` then notifies [hasSessionStream].
  ///
  /// Order matters: notifying first lets [AuthCubit.checkAuth] re-read a
  /// still-logged-in session and bounce the user back to home.
  Future<bool> logout();

  Future<bool> checkTld(String email);

  Future<String> checkEmail(String email);

  Future<bool> resetPassword(String email);

  Future<String> signSepaMandate({
    required String guid,
    required String appLanguage,
  });

  Future<StripeResponse> fetchStripeSetupIntent();

  Future<UserExt> registerUser({
    required TempUser tempUser,
    required bool isNewUser,
  });

  Future<bool> changeGiftAid({
    required String guid,
    required bool giftAid,
  });

  Future<bool> unregisterUser({
    required String email,
  });

  Future<bool> updateUser({
    required String guid,
    required Map<String, dynamic> newUserExt,
  });

  Future<bool> updateUserExt(Map<String, dynamic> newUserExt);

  /// Patches pending UK BACS details for an existing user before mandate sign.
  Future<BacsMandateResponse> updatePendingBacsBankDetails({
    required String guid,
    required String sortCode,
    required String accountNumber,
  }) {
    throw UnimplementedError();
  }

  Future<bool> updateLocalUserPresets({
    required UserPresets newUserPresets,
  });

  Future<void> checkUserExt({
    required String email,
  });

  Future<bool> updateNotificationId({
    required String guid,
    required String notificationId,
    required bool notificationPermissionStatus,
  });

  void updateSessionStream(bool hasSession);

  Stream<bool> hasSessionStream();

  void setHasSessionInitialValue(bool hasSession);

  Future<Session> getStoredSession();

  DateTime? lastLocalAuthAt() => null;

  Future<void> markLocalAuthSucceeded({DateTime? at}) async {}

  Future<void> clearLastLocalAuth() async {}
}

class AuthRepositoyImpl with AuthRepository {
  AuthRepositoyImpl(
    this._prefs,
    this._apiService,
  );

  final SharedPreferences _prefs;
  final APIService _apiService;
  bool? _hasSession;

  // bool hasSession
  final StreamController<bool> _hasSessionStreamController =
      StreamController<bool>.broadcast();

  @override
  Stream<bool> hasSessionStream() => _hasSessionStreamController.stream;

  @override
  Future<Session> refreshToken({bool refreshUserExt = false}) async {
    final currentSession = _prefs.getString(Session.tag);
    if (currentSession == null) {
      return const Session.empty();
    }
    final session = Session.fromJson(
      jsonDecode(currentSession) as Map<String, dynamic>,
    );
    final response = await _apiService.refreshToken(
      {
        'refresh_token': session.refreshToken,
        'grant_type': 'refresh_token',
      },
    );
    var newSession = Session.fromJson(response);
    newSession = newSession.copyWith(
      isLoggedIn: true,
    );

    // A concurrent logout persists isLoggedIn: false. Do not write the
    // refreshed tokens back over that logged-out session.
    final latestSessionString = _prefs.getString(Session.tag);
    if (latestSessionString != null) {
      final latestSession = Session.fromJson(
        jsonDecode(latestSessionString) as Map<String, dynamic>,
      );
      if (!latestSession.isLoggedIn) {
        return latestSession;
      }
    }

    await _prefs.setString(
      Session.tag,
      jsonEncode(
        newSession.toJson(),
      ),
    );
    if (refreshUserExt) {
      try {
        await fetchUserExtension(newSession.userGUID);
        updateSessionStream(true);
      } catch (e, s) {
        LoggingInfo.instance.error(
          e.toString(),
          methodName: s.toString(),
        );
      }
    }
    await _fetchUserExtension();
    return newSession;
  }

  Future<void> _fetchUserExtension() async {
    try {
      if (!_prefs.containsKey(UserExt.tag)) {
        return;
      }
      final userExt = UserExt.fromJson(
        jsonDecode(
              _prefs.getString(UserExt.tag)!,
            )
            as Map<String, dynamic>,
      );
      final response = await _apiService.getUserExtension(userExt.guid);
      final newUserExt = UserExt.fromJson(response);
      await _prefs.setString(
        UserExt.tag,
        jsonEncode(newUserExt.toJson()),
      );

      await setUserProperties(newUserExt);
    } catch (e, stacktrace) {
      LoggingInfo.instance.error(
        e.toString(),
        methodName: stacktrace.toString(),
      );
    }
  }

  @override
  Future<Session> login(String email, String password) async {
    final newSession = await _apiService.login(
      {
        'username': email,
        'password': password,
        'grant_type': 'password',
      },
    );

    var session = Session.fromJson(newSession);
    session = session.copyWith(
      isLoggedIn: true,
    );
    await _prefs.setString(
      Session.tag,
      jsonEncode(
        session.toJson(),
      ),
    );

    return session;
  }

  @override
  Future<void> checkUserExt({
    required String email,
  }) async {
    if (!_prefs.containsKey(UserExt.tag)) {
      return;
    }
    final userExt = UserExt.fromJson(
      jsonDecode(
            _prefs.getString(UserExt.tag)!,
          )
          as Map<String, dynamic>,
    );
    if (userExt.email == email) {
      return;
    }
    await _prefs.clear();
  }

  @override
  Future<UserExt> fetchUserExtension(String guid) async {
    final response = await _apiService.getUserExtension(guid);
    final userExt = UserExt.fromJson(response);
    await _prefs.setString(
      UserExt.tag,
      jsonEncode(userExt.toJson()),
    );

    await setUserProperties(userExt);
    return userExt;
  }

  @override
  Future<Session> getStoredSession() async {
    final sessionString = _prefs.getString(Session.tag);
    if (sessionString == null) {
      return const Session.empty();
    }
    final session = Session.fromJson(
      jsonDecode(sessionString) as Map<String, dynamic>,
    );
    return session;
  }

  @override
  Future<(UserExt, Session, UserPresets)?> isAuthenticated() async {
    final sessionString = _prefs.getString(Session.tag);
    if (sessionString == null) {
      return null;
    }
    final session = Session.fromJson(
      jsonDecode(sessionString) as Map<String, dynamic>,
    );
    if (session.accessToken.isEmpty) {
      return null;
    }

    final userExtString = _prefs.getString(UserExt.tag);
    if (userExtString == null) {
      return null;
    }

    if (userExtString.isEmpty) {
      return null;
    }

    final decodedJson = jsonDecode(userExtString);
    if (decodedJson is! Map<String, dynamic>) {
      return null;
    }

    final userExt = UserExt.fromJson(decodedJson);

    if (userExt.guid.isEmpty) {
      return null;
    }
    if (userExt.email.isEmpty) {
      return null;
    }
    if (userExt.country.isEmpty) {
      return null;
    }
    if (userExt.needRegistration && !userExt.tempUser) {
      return null;
    }

    if (!_prefs.containsKey(AmountPresets.tag)) {
      return (userExt, session, const UserPresets.empty());
    }

    /// if the amount presets are not present in the cache set it to empty
    if (!_prefs.containsKey(AmountPresets.tag)) {
      await _prefs.setString(
        AmountPresets.tag,
        jsonEncode(
          const AmountPresets.empty().toJson(),
        ),
      );
    }

    final amountPresetsString = _prefs.getString(AmountPresets.tag);

    final amountPresets = AmountPresets.fromJson(
      jsonDecode(
            amountPresetsString!,
          )
          as Map<String, dynamic>,
    );

    if (amountPresets.presets.isEmpty) {
      return (userExt, session, const UserPresets.empty());
    }
    final userPreset = amountPresets.presets.firstWhere(
      (element) => element.guid == userExt.guid,
      orElse: () => const UserPresets.empty(),
    );

    if (userPreset.guid.isEmpty) {
      return (userExt, session, userPreset.copyWith(guid: userExt.guid));
    }

    // if (DateTime.parse(session.expires).isBefore(DateTime.now())) {
    //   return false;
    // }

    return (userExt, session, userPreset);
  }

  @override
  Future<bool> logout() async {
    // _prefs.clear();
    final sessionString = _prefs.getString(Session.tag);

    await clearLastLocalAuth();

    // Persist logged-out session before notifying listeners so checkAuth
    // cannot re-read a still-logged-in session and bounce back to home.
    if (sessionString != null) {
      final session = Session.fromJson(
        jsonDecode(sessionString) as Map<String, dynamic>,
      );
      await _prefs.setString(
        Session.tag,
        jsonEncode(
          session
              .copyWith(
                isLoggedIn: false,
              )
              .toJson(),
        ),
      );
    }

    updateSessionStream(false);
    return true;
  }

  @override
  Future<bool> checkTld(String email) async => _apiService.checktld(email);

  @override
  Future<String> signSepaMandate({
    required String guid,
    required String appLanguage,
  }) async {
    final response = await _apiService.signSepaMandate(
      guid,
      appLanguage,
    );
    return response;
  }

  @override
  Future<String> checkEmail(String email) async =>
      _apiService.checkEmail(email);

  @override
  Future<UserExt> registerUser({
    required TempUser tempUser,
    required bool isNewUser,
  }) async {
    /// register user
    final userGUID = await _apiService.registerUser(tempUser.toJson());

    /// create session
    await login(
      tempUser.email,
      tempUser.password,
    );

    final userExt = UserExt(
      email: tempUser.email,
      guid: userGUID,
      amountLimit: tempUser.amountLimit,
      tempUser: isNewUser,
      country: tempUser.country,
      phoneNumber: tempUser.phoneNumber,
      firstName: tempUser.firstName,
      lastName: tempUser.lastName,
      appLanguage: tempUser.appLanguage,
      address: tempUser.address,
      city: tempUser.city,
      postalCode: tempUser.postalCode,
      iban: tempUser.iban,
      sortCode: tempUser.sortCode,
      accountNumber: tempUser.accountNumber,
    );

    await _prefs.setString(
      UserExt.tag,
      jsonEncode(userExt.toJson()),
    );

    return userExt;
  }

  @override
  Future<bool> changeGiftAid({
    required String guid,
    required bool giftAid,
  }) async {
    return _apiService.changeGiftAid(
      guid,
      {'authorised': giftAid},
    );
  }

  @override
  Future<bool> resetPassword(String email) =>
      _apiService.resetPassword({'email': email});

  @override
  Future<bool> unregisterUser({
    required String email,
  }) async {
    final isSuccess = await _apiService.unregisterUser({
      'email': email,
    });
    if (isSuccess) {
      await _prefs.clear();
    }
    return isSuccess;
  }

  @override
  Future<bool> updateUser({
    required String guid,
    required Map<String, dynamic> newUserExt,
  }) async => _apiService.updateUser(guid, newUserExt);

  @override
  Future<bool> updateUserExt(
    Map<String, dynamic> newUserExt,
  ) async => _apiService.updateUserExt(newUserExt);

  @override
  Future<BacsMandateResponse> updatePendingBacsBankDetails({
    required String guid,
    required String sortCode,
    required String accountNumber,
  }) async {
    final item = await _apiService.updatePendingBacsBankDetails(
      guid: guid,
      sortCode: sortCode,
      accountNumber: accountNumber,
    );
    return BacsMandateResponse.fromJson(item);
  }

  @override
  Future<StripeResponse> fetchStripeSetupIntent() async {
    final reponse = await _apiService.fetchStripeSetupIntent();
    return StripeResponse.fromJson(reponse);
  }

  @override
  Future<bool> updateLocalUserPresets({
    required UserPresets newUserPresets,
  }) async {
    if (!_prefs.containsKey(AmountPresets.tag)) {
      await _prefs.setString(
        AmountPresets.tag,
        jsonEncode(
          AmountPresets(
            presets: [newUserPresets],
          ).toJson(),
        ),
      );
    }

    final amountPresets = AmountPresets.fromJson(
      jsonDecode(
            _prefs.getString(AmountPresets.tag)!,
          )
          as Map<String, dynamic>,
    );

    for (final userPreset in amountPresets.presets) {
      if (userPreset.guid == newUserPresets.guid) {
        amountPresets.updateUserPresets(
          userPreset.copyWith(
            presets: newUserPresets.presets,
            isEnabled: newUserPresets.isEnabled,
          ),
        );
      }
    }

    final isSuccess = _prefs.setString(
      AmountPresets.tag,
      jsonEncode(amountPresets.toJson()),
    );

    return isSuccess;
  }

  @override
  Future<bool> updateNotificationId({
    required String guid,
    required String notificationId,
    required bool notificationPermissionStatus,
  }) => _apiService.updateNotificationId(
    guid: guid,
    body: {
      'PushNotificationId': notificationId,
      'PushNotificationsEnabled': notificationPermissionStatus,
    },
  );

  Future<void> setUserProperties(UserExt newUserExt) {
    FirebaseCrashlytics.instance.setUserIdentifier(newUserExt.guid);

    return AnalyticsHelper.setUserProperties(
      userId: newUserExt.guid,
      userProperties: AnalyticsHelper.getUserPropertiesFromExt(newUserExt),
    );
  }

  @override
  void updateSessionStream(bool hasSession) {
    if (_hasSession != hasSession) {
      _hasSession = hasSession;
      _hasSessionStreamController.add(hasSession);
    }
  }

  @override
  void setHasSessionInitialValue(bool hasSession) {
    _hasSession = hasSession;
  }

  @override
  DateTime? lastLocalAuthAt() {
    final value = _prefs.getString(NativeSharedPreferencesKeys.lastLocalAuthAt);
    if (value == null || value.isEmpty) {
      return null;
    }
    return DateTime.tryParse(value)?.toUtc();
  }

  @override
  Future<void> markLocalAuthSucceeded({DateTime? at}) async {
    final timestamp = (at ?? DateTime.now()).toUtc().toIso8601String();
    await _prefs.setString(
      NativeSharedPreferencesKeys.lastLocalAuthAt,
      timestamp,
    );
  }

  @override
  Future<void> clearLastLocalAuth() async {
    await _prefs.remove(NativeSharedPreferencesKeys.lastLocalAuthAt);
  }
}
