import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/core/enums/analytics_event_name.dart';

void main() {
  group('AnalyticsEventName.homeFaqIconClicked', () {
    test('uses the expected PostHog event name', () {
      expect(
        AnalyticsEventName.homeFaqIconClicked.value,
        'home_faq_icon_clicked',
      );
    });

    test('builds an AnalyticsEvent without parameters', () {
      final event = AnalyticsEventName.homeFaqIconClicked.toEvent();

      expect(event.name, AnalyticsEventName.homeFaqIconClicked);
      expect(event.parameters, isEmpty);
    });
  });

  group('recurring donation step 1', () {
    test('names the list method button', () {
      expect(
        AnalyticsEventName.recurringStep1SelectOrganisationListClicked.value,
        'recurring_step1_select_organisation_list_clicked',
      );
      final event = AnalyticsEventName
          .recurringStep1SelectOrganisationListClicked
          .toEvent();
      expect(
        event.name,
        AnalyticsEventName.recurringStep1SelectOrganisationListClicked,
      );
      expect(event.parameters, isEmpty);
    });

    test('names the receiver button and keeps the organization', () {
      expect(
        AnalyticsEventName
            .recurringStep1SelectOrganisationContinueClicked
            .value,
        'recurring_step1_select_organisation_continue_clicked',
      );
      final event = AnalyticsEventName
          .recurringStep1SelectOrganisationContinueClicked
          .toEvent(
            parameters: {'organization': 'Red Cross'},
          );
      expect(
        event.name,
        AnalyticsEventName.recurringStep1SelectOrganisationContinueClicked,
      );
      expect(event.parameters['organization'], 'Red Cross');
    });
  });

  group('registration flow tracking events', () {
    test('pins exact PostHog event names for registration funnel', () {
      expect(
        AnalyticsEventName.registrationStepViewed.value,
        'registration_step_viewed',
      );
      expect(
        AnalyticsEventName.registrationStepCompleted.value,
        'registration_step_completed',
      );
      expect(
        AnalyticsEventName.registrationCompleted.value,
        'registration_completed',
      );
      expect(
        AnalyticsEventName.registrationValidationError.value,
        'registration_validation_error',
      );
    });
  });

  group('splash no connection retry event', () {
    test('pins exact PostHog event name and creates event', () {
      expect(
        AnalyticsEventName.splashNoConnectionRetryClicked.value,
        'splash_no_connection_retry_clicked',
      );
      final event = AnalyticsEventName.splashNoConnectionRetryClicked.toEvent();
      expect(event.name, AnalyticsEventName.splashNoConnectionRetryClicked);
      expect(event.parameters, isEmpty);
    });
  });
}
