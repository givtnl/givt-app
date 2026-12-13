import 'dart:io';

import 'package:equatable/equatable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/core/failures/failures.dart';
import 'package:givt_app/features/registration/analytics/registration_analytics.dart';
import 'package:givt_app/utils/analytics_helper.dart';

class _CapturedEvent extends Equatable {
  const _CapturedEvent({required this.name, required this.properties});

  final String name;
  final Map<String, Object> properties;

  @override
  List<Object> get props => [name, properties];
}

void main() {
  group('RegistrationStep', () {
    test('contains all 15 canonical registration screen names', () {
      expect(
        RegistrationStep.values.map((s) => s.screenName).toList(),
        const [
          'email_signup',
          'signup',
          'personal_info',
          'bacs_mandate_explanation',
          'sepa_mandate_explanation',
          'sign_bacs_mandate',
          'sign_sepa_mandate',
          'registration_payment_confirm',
          'registration_stripe_sheet',
          'registration_account_setup',
          'review_donations',
          'donations_processed_success',
          'gift_aid',
          'permit_biometric',
          'registration_success',
        ],
      );
    });
  });

  group('RegistrationAnalytics', () {
    late List<_CapturedEvent> captured;

    setUp(() {
      captured = [];
      AnalyticsHelper.testCaptureOverride = (name, props) async {
        captured.add(_CapturedEvent(name: name, properties: props));
      };
    });

    tearDown(() {
      AnalyticsHelper.testCaptureOverride = null;
    });

    test('logStepViewed normalizes country and omits empty country', () async {
      await RegistrationAnalytics.logStepViewed(
        step: RegistrationStep.emailSignup,
        country: ' gb ',
      );
      await RegistrationAnalytics.logStepViewed(
        step: RegistrationStep.emailSignup,
        country: '   ',
      );

      expect(captured, const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {'screen_name': 'email_signup', 'country': 'GB'},
        ),
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {'screen_name': 'email_signup'},
        ),
      ]);
    });

    test('logStepCompleted emits canonical properties', () async {
      await RegistrationAnalytics.logStepCompleted(
        step: RegistrationStep.signSepaMandate,
        country: 'nl',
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
    });

    test(
      'logRegistrationCompleted includes gift_aid_authorised only when set',
      () async {
        await RegistrationAnalytics.logRegistrationCompleted(
          country: 'gb',
          giftAidAuthorised: true,
        );
        await RegistrationAnalytics.logRegistrationCompleted(
          country: 'nl',
        );

        expect(captured, const [
          _CapturedEvent(
            name: 'registration_completed',
            properties: {
              'country': 'GB',
              'gift_aid_authorised': true,
            },
          ),
          _CapturedEvent(
            name: 'registration_completed',
            properties: {'country': 'NL'},
          ),
        ]);
      },
    );

    test(
      'logValidationError emits expected fields and asserts allowed screens',
      () async {
        await RegistrationAnalytics.logValidationError(
          step: RegistrationStep.personalInfo,
          field: RegistrationValidationField.sortCode,
          reason: 'invalid_sort_code_format',
          source: RegistrationValidationSource.client,
          country: 'gb',
        );

        expect(captured, const [
          _CapturedEvent(
            name: 'registration_validation_error',
            properties: {
              'screen_name': 'personal_info',
              'country': 'GB',
              'field': 'sort_code',
              'reason': 'invalid_sort_code_format',
              'source': 'client',
            },
          ),
        ]);

        expect(
          () => RegistrationAnalytics.logValidationError(
            step: RegistrationStep.signup,
            field: RegistrationValidationField.personalInfo,
            reason: 'required',
            source: RegistrationValidationSource.client,
          ),
          throwsAssertionError,
        );
      },
    );

    test(
      'inferServerErrorField matches backend field hints and falls back',
      () {
        expect(
          RegistrationAnalytics.inferServerErrorField(
            const GivtServerFailure(
              statusCode: 400,
              body: {'errorMessage': 'Sort code must be 6 digits'},
            ),
            fallback: RegistrationValidationField.mandate,
          ),
          RegistrationValidationField.sortCode,
        );
        expect(
          RegistrationAnalytics.inferServerErrorField(
            const GivtServerFailure(
              statusCode: 400,
              body: {'message': 'Invalid account number'},
            ),
            fallback: RegistrationValidationField.mandate,
          ),
          RegistrationValidationField.accountNumber,
        );
        expect(
          RegistrationAnalytics.inferServerErrorField(
            const GivtServerFailure(
              statusCode: 422,
              body: {'detail': 'IBAN is invalid'},
            ),
            fallback: RegistrationValidationField.personalInfo,
          ),
          RegistrationValidationField.iban,
        );
        expect(
          RegistrationAnalytics.inferServerErrorField(
            const GivtServerFailure(
              statusCode: 400,
              body: {'errorMessage': 'Postal code is required'},
            ),
            fallback: RegistrationValidationField.personalInfo,
          ),
          RegistrationValidationField.postcode,
        );
        expect(
          RegistrationAnalytics.inferServerErrorField(
            const GivtServerFailure(
              statusCode: 400,
              body: {'errorMessage': 'Phone invalid'},
            ),
            fallback: RegistrationValidationField.personalInfo,
          ),
          RegistrationValidationField.phone,
        );
        expect(
          RegistrationAnalytics.inferServerErrorField(
            const GivtServerFailure(
              statusCode: 500,
              body: {'errorMessage': 'Internal server error'},
            ),
            fallback: RegistrationValidationField.mandate,
          ),
          RegistrationValidationField.mandate,
        );
      },
    );

    test(
      'formatServerErrorReason encodes status, category, and truncates safely',
      () {
        final longMsg = 'x' * 250;
        final formattedLong = RegistrationAnalytics.formatServerErrorReason(
          GivtServerFailure(
            statusCode: 422,
            body: {'errorMessage': '  line1\n  $longMsg  '},
          ),
          category: 'bad_request',
        );
        expect(formattedLong.startsWith('bad_request:422:line1 '), isTrue);
        final suffix = formattedLong.split(':').sublist(2).join(':');
        expect(suffix.length, 200);

        expect(
          RegistrationAnalytics.formatServerErrorReason(
            const GivtServerFailure(statusCode: 500),
            category: 'failure',
          ),
          'failure:500',
        );
        expect(
          RegistrationAnalytics.formatServerErrorReason(
            const GivtServerFailure(statusCode: 409, body: {'raw': 'Conflict'}),
          ),
          'http_409:Conflict',
        );
        expect(
          RegistrationAnalytics.formatServerErrorReason(
            const SocketException('offline'),
            category: 'failure',
          ),
          'failure:network_error',
        );
      },
    );
  });
}
