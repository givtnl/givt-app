import 'dart:async';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:givt_app/core/enums/enums.dart';
import 'package:givt_app/shared/models/models.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

class AnalyticsHelper {
  static const String amountKey = 'amount';
  static const String goalKey = 'goal_name';
  static const String firstNameKey = 'first_name';
  static const String walletAmountKey = 'wallet_amount';
  static const String mediumIdKey = 'medium_id';
  static const String locationKey = 'location';
  static const String interestKey = 'all_selected_interests';
  static const String recommendedCharitiesKey = 'recommended_charities';
  static const String charityNameKey = 'charity_name';
  static const String actOfServiceNameKey = 'act_of_service_name';
  static const String avatarImageKey = 'avatar_image_selected';
  static const String rewardKey = 'reward';
  static const String cityKey = 'city';
  static const String dateEUKey = 'start_date_eu_format';
  static const String familyNameKey = 'family_name';
  static const String isFamilyAppKey = 'is_family_app';
  static const String organizationNameKey = 'organization_name';
  static const String toggleStatusKey = 'toggle_status';
  static const String contributionLevelKey = 'contribution_level';
  static const String filterKey = 'filter';
  static const String filterValueKey = 'filter_value';
  static const String screenNameKey = 'screen_name';
  static const String countryKey = 'country';
  static const String giftAidAuthorisedKey = 'gift_aid_authorised';
  static const String fieldKey = 'field';
  static const String reasonKey = 'reason';
  static const String sourceKey = 'source';

  @visibleForTesting
  static Future<void> Function(
    String eventName,
    Map<String, Object> properties,
  )?
  testCaptureOverride;

  static bool _isInitialized = false;
  static Completer<void>? _initCompleter;

  static String? _appName;
  static String? _appType;
  static String? _appVersion;

  static void setAppMetadata({
    required String appName,
    required String appType,
    required String appVersion,
  }) {
    _appName = appName;
    _appType = appType;
    _appVersion = appVersion;
  }

  static Future<void> init(String key) async {
    if (_isInitialized) {
      return;
    }
    _initCompleter ??= Completer<void>();

    final config = PostHogConfig(key);
    config.host = 'https://eu.i.posthog.com';
    // Enable PostHog error tracking where it won't conflict with our existing
    // Crashlytics handlers. Flutter framework errors are already forwarded to
    // PostHog via AnalyticsHelper.logError in bootstrap.dart.
    config.errorTrackingConfig.captureFlutterErrors = false;
    config.errorTrackingConfig.capturePlatformDispatcherErrors = true;
    config.errorTrackingConfig.captureIsolateErrors = true;
    config.errorTrackingConfig.captureNativeExceptions = true; // Android only
    config.errorTrackingConfig.captureSilentFlutterErrors = false;

    await Posthog().setup(config);
    // Fetch feature flags early so pages can safely gate behavior at startup.
    await Posthog().reloadFeatureFlags();
    _isInitialized = true;
    _initCompleter?.complete();
  }

  static Future<void> ensureInitialized() async {
    if (_isInitialized) {
      return;
    }
    // If init() hasn't been called yet, there's nothing to await.
    await _initCompleter?.future;
  }

  /// Checks whether [key] is enabled in PostHog.
  ///
  /// When PostHog is not ready yet or evaluating the flag fails, returns
  /// [fallback]. Defaults to false so existing call sites keep backward
  /// compatibility.
  static Future<bool> isFeatureEnabled(
    String key, {
    bool fallback = false,
  }) async {
    if (!_isInitialized) {
      return fallback;
    }
    try {
      return await Posthog().isFeatureEnabled(key);
    } catch (_) {
      // Feature flag checks should never crash the app.
      return fallback;
    }
  }

  static Future<void> logChatScriptEvent({
    required String eventName,
    Map<String, dynamic>? eventProperties,
  }) => _logEvent(eventName, eventProperties);

  static Future<void> logEvent({
    required AnalyticsEventName eventName,
    Map<String, dynamic>? eventProperties,
  }) {
    return _logEvent(eventName.value, eventProperties);
  }

  static Future<void> _logEvent(
    String eventName,
    Map<String, dynamic>? eventProperties,
  ) async {
    final properties = <String, Object>{
      if (eventProperties != null)
        ...Map.fromEntries(
          eventProperties.entries
              .where((e) => e.value != null)
              .map((e) => MapEntry(e.key, e.value as Object)),
        ),
    };

    final fullProperties = _withCommonProperties(properties);
    if (testCaptureOverride != null) {
      await testCaptureOverride!(eventName, fullProperties);
    } else {
      await Posthog().capture(
        eventName: eventName,
        properties: fullProperties,
      );
    }

    log('$eventName pressed with event properties: $eventProperties');
  }

  static Future<void> clearUserProperties() async {
    await Posthog().reset();
  }

  static Future<void> setUserProperties({
    required String userId,
    Map<String, dynamic>? userProperties,
  }) async {
    log('PostHog, userId: $userId, setting user properties: $userProperties');

    final email = userProperties?['email'] as String?;

    if (email == null) {
      return;
    }

    final properties = <String, Object>{
      if (userProperties != null)
        ...Map.fromEntries(
          userProperties.entries
              .where((e) => e.value != null)
              .map((e) => MapEntry(e.key, e.value as Object)),
        ),
      'user_id': userId,
    };

    await Posthog().identify(userId: email, userProperties: properties);

    await Posthog().alias(alias: userId);

    // Make sure feature flags are evaluated for the identified user.
    await Posthog().reloadFeatureFlags();
  }

  static Map<String, dynamic> getUserPropertiesFromExt(UserExt user) {
    return {
      'email': user.email,
      'profile_country': user.country,
      'first_name': user.firstName,
      'phone_number': user.phoneNumber,
      AnalyticsHelper.isFamilyAppKey: false,
    };
  }

  static Map<String, Object> _withCommonProperties(
    Map<String, Object> properties,
  ) {
    final common = <String, Object>{
      if (_appName != null) 'app_name': _appName!,
      if (_appType != null) 'app_type': _appType!,
      if (_appVersion != null) 'app_version': _appVersion!,
    };

    if (common.isEmpty) {
      return properties;
    }

    return <String, Object>{...common, ...properties};
  }

  static Future<void> logError(
    Object error, {
    StackTrace? stackTrace,
    bool isFatal = false,
  }) async {
    // Avoid throwing from error logging
    try {
      final message = error.toString();
      final truncatedMessage = message.length > 500
          ? '${message.substring(0, 500)}...'
          : message;

      final stack = stackTrace?.toString();
      final truncatedStack = stack == null
          ? null
          : (stack.length > 2000 ? '${stack.substring(0, 2000)}...' : stack);

      final props = <String, Object>{
        'type': error.runtimeType.toString(),
        'message': truncatedMessage,
        if (truncatedStack != null) 'stack': truncatedStack,
        'is_fatal': isFatal,
      };

      await Posthog().capture(
        eventName: 'error_exception',
        properties: _withCommonProperties(props),
      );
    } catch (e, s) {
      log('Failed to log error to PostHog: $e', stackTrace: s);
    }
  }
}
