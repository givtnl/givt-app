import 'package:givt_app/core/enums/country.dart';
import 'package:givt_app/features/registration/analytics/registration_analytics.dart';
import 'package:givt_app/utils/util.dart';
import 'package:iban/iban.dart';

enum PersonalInfoValidationError {
  required('required'),
  invalidSortCodeFormat('invalid_sort_code_format'),
  invalidAccountNumberLength('invalid_account_number_length'),
  invalidIban('invalid_iban'),
  invalidPostcode('invalid_postcode'),
  invalidPhoneNumber('invalid_phone_number');

  const PersonalInfoValidationError(this.reason);

  final String reason;
}

PersonalInfoValidationError? validatePostalCode(
  String? value, {
  required bool isUk,
}) {
  if (value == null || value.isEmpty) {
    return PersonalInfoValidationError.required;
  }
  if (!isUk) {
    return null;
  }
  if (Util.formatUkPostCode(value) == null) {
    return PersonalInfoValidationError.invalidPostcode;
  }
  return null;
}

PersonalInfoValidationError? validatePhoneNumber(
  String? value, {
  required Country phoneCountry,
}) {
  final cleanedValue = value?.replaceAll(RegExp(r'\s+'), '') ?? '';
  if (cleanedValue.isEmpty) {
    return PersonalInfoValidationError.required;
  }

  if (Country.unitedKingdomCodes().contains(phoneCountry.countryCode)) {
    final normalizedValue = Util.normalizePhoneNumber(
      country: phoneCountry,
      phoneNumber: cleanedValue,
    );
    if (normalizedValue.isEmpty) {
      return PersonalInfoValidationError.invalidPhoneNumber;
    }
    final withPrefix = '${phoneCountry.prefix}$normalizedValue';
    final matchesLocal = Util.ukPhoneNumberRegEx.hasMatch(cleanedValue);
    final matchesInternational = Util.ukPhoneNumberRegEx.hasMatch(withPrefix);
    if (!matchesLocal && !matchesInternational) {
      return PersonalInfoValidationError.invalidPhoneNumber;
    }
    return null;
  }

  if (phoneCountry == Country.us) {
    if (!Util.usPhoneNumberRegEx.hasMatch(Util.formatPhoneNrUs(cleanedValue))) {
      return PersonalInfoValidationError.invalidPhoneNumber;
    }
    return null;
  }

  final prefix = phoneCountry.prefix.replaceAll('+', '');
  final normalizedValue = Util.normalizePhoneNumber(
    country: phoneCountry,
    phoneNumber: cleanedValue,
  );
  if (normalizedValue.isEmpty) {
    return PersonalInfoValidationError.invalidPhoneNumber;
  }
  if (!Util.phoneNumberRegEx(prefix).hasMatch('+$prefix$normalizedValue')) {
    return PersonalInfoValidationError.invalidPhoneNumber;
  }
  return null;
}

PersonalInfoValidationError? validateSortCode(String? value) {
  if (value == null || value.isEmpty) {
    return PersonalInfoValidationError.required;
  }
  if (!Util.ukSortCodeRegEx.hasMatch(value)) {
    return PersonalInfoValidationError.invalidSortCodeFormat;
  }
  return null;
}

PersonalInfoValidationError? validateAccountNumber(String? value) {
  if (value == null || value.isEmpty) {
    return PersonalInfoValidationError.required;
  }
  if (value.length != 8) {
    return PersonalInfoValidationError.invalidAccountNumberLength;
  }
  return null;
}

PersonalInfoValidationError? validateIban(String? value) {
  if (value == null || value.isEmpty) {
    return PersonalInfoValidationError.required;
  }
  if (!isValid(value)) {
    return PersonalInfoValidationError.invalidIban;
  }
  return null;
}

class FieldValidationErrorTracker {
  final Map<RegistrationValidationField, ({String value, String reason})>
  _lastReported = {};

  bool shouldReport({
    required RegistrationValidationField field,
    required String value,
    required String reason,
  }) {
    final normalizedValue = value.trim();
    final previous = _lastReported[field];
    if (previous != null &&
        previous.value == normalizedValue &&
        previous.reason == reason) {
      return false;
    }
    _lastReported[field] = (value: normalizedValue, reason: reason);
    return true;
  }

  void clearField(RegistrationValidationField field) {
    _lastReported.remove(field);
  }
}
