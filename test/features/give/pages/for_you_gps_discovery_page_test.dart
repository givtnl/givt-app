import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:givt_app/features/give/models/for_you_flow_context.dart';
import 'package:givt_app/features/give/pages/for_you_gps_discovery_page.dart';
import 'package:givt_app/features/give/utils/for_you_gps_location_permission.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';

void main() {
  const flowContext = ForYouFlowContext(source: ForYouEntrySource.emptyState);

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('posthog_flutter'),
      (methodCall) async => null,
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('posthog_flutter'), null);
  });

  testWidgets(
    'leaves searching after permission request throws and check is denied',
    (tester) async {
      final permissionHelper = ForYouGpsLocationPermission(
        requestPermission: () async {
          throw const PermissionRequestInProgressException(null);
        },
        checkPermission: () async => LocationPermission.denied,
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ForYouGpsDiscoveryPage(
            flowContext: flowContext,
            locationPermission: permissionHelper,
            isLocationServiceEnabled: () async => true,
          ),
        ),
      );

      expect(
        find.text('Looking for organisations near you'),
        findsOneWidget,
      );

      await tester.pump(const Duration(seconds: 3));
      await tester.pump();

      expect(
        find.text('Looking for organisations near you'),
        findsNothing,
      );
      expect(find.text('Location access needed'), findsOneWidget);
    },
  );
}