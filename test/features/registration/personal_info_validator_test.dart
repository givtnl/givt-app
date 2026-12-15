import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/core/enums/country.dart';
import 'package:givt_app/features/registration/analytics/registration_analytics.dart';
import 'package:givt_app/features/registration/utils/personal_info_validator.dart';

void main() {
  group('personal_info_validator', () {
    test('validatePostalCode validates required and UK format', () {
      expect(
        validatePostalCode('', isUk: true),
        PersonalInfoValidationError.required,
      );
      expect(
        validatePostalCode('INVALID', isUk: true),
        PersonalInfoValidationError.invalidPostcode,
      );
      expect(validatePostalCode('sw1a1aa', isUk: true), isNull);
      expect(validatePostalCode('1234AB', isUk: false), isNull);
    });

    test('validatePhoneNumber handles UK, US, and EU rules', () {
      expect(
        validatePhoneNumber(' ', phoneCountry: Country.gb),
        PersonalInfoValidationError.required,
      );
      expect(
        validatePhoneNumber('123', phoneCountry: Country.gb),
        PersonalInfoValidationError.invalidPhoneNumber,
      );
      expect(
        validatePhoneNumber('07123456789', phoneCountry: Country.gb),
        isNull,
      );

      expect(
        validatePhoneNumber('12345', phoneCountry: Country.us),
        PersonalInfoValidationError.invalidPhoneNumber,
      );
      expect(
        validatePhoneNumber('2025550123', phoneCountry: Country.us),
        isNull,
      );

      expect(
        validatePhoneNumber('123', phoneCountry: Country.nl),
        PersonalInfoValidationError.invalidPhoneNumber,
      );
      expect(
        validatePhoneNumber('0612345678', phoneCountry: Country.nl),
        isNull,
      );
    });

    test('validateSortCode validates required and 6-digit dashed format', () {
      expect(validateSortCode(''), PersonalInfoValidationError.required);
      expect(
        validateSortCode('12-34'),
        PersonalInfoValidationError.invalidSortCodeFormat,
      );
      expect(validateSortCode('12-34-56'), isNull);
    });

    test('validateAccountNumber validates required and 8 digits', () {
      expect(validateAccountNumber(''), PersonalInfoValidationError.required);
      expect(
        validateAccountNumber('1234567'),
        PersonalInfoValidationError.invalidAccountNumberLength,
      );
      expect(validateAccountNumber('12345678'), isNull);
    });

    test('validateIban validates required and IBAN checksum', () {
      expect(validateIban(''), PersonalInfoValidationError.required);
      expect(
        validateIban('NL00BANK0123456789'),
        PersonalInfoValidationError.invalidIban,
      );
      expect(validateIban('NL91ABNA0417164300'), isNull);
    });
  });

  group('FieldValidationErrorTracker', () {
    test('deduplicates identical value+reason until value/reason changes '
        'or field is cleared', () {
      final tracker = FieldValidationErrorTracker();

      expect(
        tracker.shouldReport(
          field: RegistrationValidationField.sortCode,
          value: '12-34',
          reason: 'invalid_sort_code_format',
        ),
        isTrue,
      );
      expect(
        tracker.shouldReport(
          field: RegistrationValidationField.sortCode,
          value: ' 12-34 ',
          reason: 'invalid_sort_code_format',
        ),
        isFalse,
      );
      expect(
        tracker.shouldReport(
          field: RegistrationValidationField.sortCode,
          value: '12-34-5',
          reason: 'invalid_sort_code_format',
        ),
        isTrue,
      );

      tracker.clearField(RegistrationValidationField.sortCode);
      expect(
        tracker.shouldReport(
          field: RegistrationValidationField.sortCode,
          value: '12-34-5',
          reason: 'invalid_sort_code_format',
        ),
        isTrue,
      );
    });
  });
}
