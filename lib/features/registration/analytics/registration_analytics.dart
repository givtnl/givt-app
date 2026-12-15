import 'dart:io';

import 'package:givt_app/core/enums/analytics_event_name.dart';
import 'package:givt_app/core/failures/failures.dart';
import 'package:givt_app/utils/analytics_helper.dart';

enum RegistrationStep {
  emailSignup('email_signup'),
  signup('signup'),
  personalInfo('personal_info'),
  bacsMandateExplanation('bacs_mandate_explanation'),
  sepaMandateExplanation('sepa_mandate_explanation'),
  signBacsMandate('sign_bacs_mandate'),
  signSepaMandate('sign_sepa_mandate'),
  registrationPaymentConfirm('registration_payment_confirm'),
  registrationStripeSheet('registration_stripe_sheet'),
  registrationAccountSetup('registration_account_setup'),
  reviewDonations('review_donations'),
  donationsProcessedSuccess('donations_processed_success'),
  giftAid('gift_aid'),
  permitBiometric('permit_biometric'),
  registrationSuccess('registration_success');

  const RegistrationStep(this.screenName);

  final String screenName;
}

enum RegistrationValidationField {
  sortCode('sort_code'),
  accountNumber('account_number'),
  iban('iban'),
  postcode('postcode'),
  phone('phone'),
  mandate('mandate'),
  personalInfo('personal_info');

  const RegistrationValidationField(this.value);

  final String value;
}

enum RegistrationValidationSource {
  client('client'),
  server('server');

  const RegistrationValidationSource(this.value);

  final String value;
}

class RegistrationAnalytics {
  const RegistrationAnalytics._();

  static String? _normalizeCountry(String? country) {
    final trimmed = country?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    return trimmed.toUpperCase();
  }

  static Future<void> logStepViewed({
    required RegistrationStep step,
    String? country,
  }) {
    final normalizedCountry = _normalizeCountry(country);
    return AnalyticsHelper.logEvent(
      eventName: AnalyticsEventName.registrationStepViewed,
      eventProperties: {
        AnalyticsHelper.screenNameKey: step.screenName,
        if (normalizedCountry != null)
          AnalyticsHelper.countryKey: normalizedCountry,
      },
    );
  }

  static Future<void> logStepCompleted({
    required RegistrationStep step,
    String? country,
  }) {
    final normalizedCountry = _normalizeCountry(country);
    return AnalyticsHelper.logEvent(
      eventName: AnalyticsEventName.registrationStepCompleted,
      eventProperties: {
        AnalyticsHelper.screenNameKey: step.screenName,
        if (normalizedCountry != null)
          AnalyticsHelper.countryKey: normalizedCountry,
      },
    );
  }

  static Future<void> logRegistrationCompleted({
    String? country,
    bool? giftAidAuthorised,
  }) {
    final normalizedCountry = _normalizeCountry(country);
    return AnalyticsHelper.logEvent(
      eventName: AnalyticsEventName.registrationCompleted,
      eventProperties: {
        if (normalizedCountry != null)
          AnalyticsHelper.countryKey: normalizedCountry,
        if (giftAidAuthorised != null)
          AnalyticsHelper.giftAidAuthorisedKey: giftAidAuthorised,
      },
    );
  }

  static Future<void> logValidationError({
    required RegistrationStep step,
    required RegistrationValidationField field,
    required String reason,
    required RegistrationValidationSource source,
    String? country,
  }) {
    assert(
      step == RegistrationStep.personalInfo ||
          step == RegistrationStep.signBacsMandate ||
          step == RegistrationStep.signSepaMandate,
      'registration_validation_error is only valid for '
      'personal_info, sign_bacs_mandate, or sign_sepa_mandate',
    );
    final normalizedCountry = _normalizeCountry(country);
    return AnalyticsHelper.logEvent(
      eventName: AnalyticsEventName.registrationValidationError,
      eventProperties: {
        AnalyticsHelper.screenNameKey: step.screenName,
        if (normalizedCountry != null)
          AnalyticsHelper.countryKey: normalizedCountry,
        AnalyticsHelper.fieldKey: field.value,
        AnalyticsHelper.reasonKey: reason,
        AnalyticsHelper.sourceKey: source.value,
      },
    );
  }

  static RegistrationValidationField inferServerErrorField(
    Object error, {
    required RegistrationValidationField fallback,
  }) {
    if (error is! GivtServerFailure) {
      return fallback;
    }
    final message = error.userFacingMessage?.toLowerCase();
    if (message == null || message.isEmpty) {
      return fallback;
    }
    if (message.contains('sort code') || message.contains('sortcode')) {
      return RegistrationValidationField.sortCode;
    }
    if (message.contains('account number') ||
        message.contains('accountnumber')) {
      return RegistrationValidationField.accountNumber;
    }
    if (message.contains('iban')) {
      return RegistrationValidationField.iban;
    }
    if (message.contains('postcode') || message.contains('postal')) {
      return RegistrationValidationField.postcode;
    }
    if (message.contains('phone')) {
      return RegistrationValidationField.phone;
    }
    return fallback;
  }

  static String formatServerErrorReason(
    Object error, {
    String? category,
  }) {
    final hasCategory = category != null && category.isNotEmpty;
    if (error is GivtServerFailure) {
      final sanitized = _sanitizeErrorMessage(error.userFacingMessage);
      final parts = <String>[
        if (hasCategory) category else 'http_${error.statusCode}',
        if (hasCategory) '${error.statusCode}',
        if (sanitized != null) sanitized,
      ];
      return parts.join(':');
    }
    if (error is SocketException) {
      return hasCategory ? '$category:network_error' : 'network_error';
    }
    return hasCategory ? category : error.runtimeType.toString();
  }

  static String? _sanitizeErrorMessage(String? message) {
    if (message == null) {
      return null;
    }
    final collapsed = message.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (collapsed.isEmpty) {
      return null;
    }
    if (collapsed.length <= 200) {
      return collapsed;
    }
    return collapsed.substring(0, 200);
  }
}
