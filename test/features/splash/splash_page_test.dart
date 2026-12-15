import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/app/injection/injection.dart';
import 'package:givt_app/app/routes/pages.dart';
import 'package:givt_app/core/config/app_config.dart';
import 'package:givt_app/core/enums/analytics_event_name.dart';
import 'package:givt_app/core/network/network_info.dart';
import 'package:givt_app/core/network/request_helper.dart';
import 'package:givt_app/features/amount_presets/models/models.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/auth/models/session.dart';
import 'package:givt_app/features/auth/repositories/auth_repository.dart';
import 'package:givt_app/features/family/shared/widgets/loading/custom_progress_indicator.dart';
import 'package:givt_app/features/give/models/organisation.dart';
import 'package:givt_app/features/give/repositories/campaign_repository.dart';
import 'package:givt_app/features/splash/cubit/splash_cubit.dart';
import 'package:givt_app/features/splash/pages/splash_page.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';
import 'package:givt_app/shared/bloc/organisation/organisation_bloc.dart';
import 'package:givt_app/shared/design_system/design_system.dart';
import 'package:givt_app/shared/models/collect_group.dart';
import 'package:givt_app/shared/models/stripe_response.dart';
import 'package:givt_app/shared/models/temp_user.dart';
import 'package:givt_app/shared/models/user_ext.dart';
import 'package:givt_app/shared/repositories/collect_group_repository.dart';
import 'package:givt_app/utils/analytics_helper.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeNetworkInfo with NetworkInfo {
  @override
  bool isConnected = true;

  @override
  Stream<bool> hasInternetConnectionStream() => const Stream.empty();
}

class _FakeAuthRepository with AuthRepository {
  int isAuthenticatedCalls = 0;

  @override
  Future<(UserExt, Session, UserPresets)?> isAuthenticated() async {
    isAuthenticatedCalls++;
    return null;
  }

  @override
  Future<Session> getStoredSession() async => const Session.empty();

  @override
  Future<Session> refreshToken({bool refreshUserExt = false}) async =>
      const Session.empty();

  @override
  Future<Session> login(String email, String password) async =>
      const Session.empty();

  @override
  Future<UserExt> fetchUserExtension(String guid) async =>
      const UserExt.empty();

  @override
  Future<bool> logout() async => true;

  @override
  Future<bool> checkTld(String email) async => true;

  @override
  Future<String> checkEmail(String email) async => '';

  @override
  Future<bool> resetPassword(String email) async => true;

  @override
  Future<String> signSepaMandate({
    required String guid,
    required String appLanguage,
  }) async => '';

  @override
  Future<StripeResponse> fetchStripeSetupIntent() async =>
      const StripeResponse.empty();

  @override
  Future<UserExt> registerUser({
    required TempUser tempUser,
    required bool isNewUser,
  }) async => const UserExt.empty();

  @override
  Future<bool> changeGiftAid({
    required String guid,
    required bool giftAid,
  }) async => true;

  @override
  Future<bool> unregisterUser({required String email}) async => true;

  @override
  Future<bool> updateUser({
    required String guid,
    required Map<String, dynamic> newUserExt,
  }) async => true;

  @override
  Future<bool> updateUserExt(Map<String, dynamic> newUserExt) async => true;

  @override
  Future<bool> updateLocalUserPresets({
    required UserPresets newUserPresets,
  }) async => true;

  @override
  Future<void> checkUserExt({required String email}) async {}

  @override
  Future<bool> updateNotificationId({
    required String guid,
    required String notificationId,
    required bool notificationPermissionStatus,
  }) async => true;

  @override
  void updateSessionStream(bool hasSession) {}

  @override
  Stream<bool> hasSessionStream() => const Stream.empty();

  @override
  void setHasSessionInitialValue(bool hasSession) {}
}

class _FakeCollectGroupRepository with CollectGroupRepository {
  @override
  Future<List<CollectGroup>> fetchCollectGroupList() async => [];

  @override
  Future<List<CollectGroup>> getCollectGroupList() async => [];
}

class _FakeCampaignRepository with CampaignRepository {
  @override
  Future<Organisation> getCachedOrganisation(String mediumId) async =>
      const Organisation.empty();

  @override
  Future<Organisation> getLastOrganisationDonated() async =>
      const Organisation.empty();

  @override
  Future<Organisation> getOrganisation(String mediumId) async =>
      const Organisation.empty();

  @override
  Future<bool> saveLastDonation(Organisation organisation) async => true;
}

class _SpyOrganisationBloc extends OrganisationBloc {
  _SpyOrganisationBloc(
    super.collectGroupRepository,
    super.campaignRepository,
    super.sharedPreferences,
  );

  final List<OrganisationEvent> recordedEvents = [];

  @override
  void add(OrganisationEvent event) {
    recordedEvents.add(event);
    super.add(event);
  }
}

void main() {
  late _FakeNetworkInfo networkInfo;
  late _FakeAuthRepository authRepository;
  late AuthCubit authCubit;
  late _SpyOrganisationBloc organisationBloc;
  late RequestHelper requestHelper;
  late List<String> loggedEvents;

  Future<void> setupDependencies({
    required Future<http.Response> Function(http.Request request) handler,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    networkInfo = _FakeNetworkInfo();
    authRepository = _FakeAuthRepository();
    authCubit = AuthCubit(authRepository, networkInfo: networkInfo);
    organisationBloc = _SpyOrganisationBloc(
      _FakeCollectGroupRepository(),
      _FakeCampaignRepository(),
      prefs,
    );

    requestHelper = RequestHelper(
      networkInfo,
      prefs,
      apiURL: 'dev-backend.givtapp.net',
      euBaseUrl: 'dev-backend.givtapp.net',
      usBaseUrl: 'dev-backend.givt.app',
      certHttpClient: MockClient(handler),
      verifyAndExtractFingerprint: (token, apiUrl) async => 'pin:$apiUrl',
      certFetchTimeout: const Duration(seconds: 1),
      maxCertFetchRetries: 0,
      certRetryDelay: Duration.zero,
      sleep: (_) async {},
    );
    await requestHelper.init();

    await getIt.reset();
    getIt
      ..registerSingleton(AppConfig())
      ..registerFactory<SplashCubit>(
        () => SplashCubit(authRepository, networkInfo, requestHelper),
      )
      ..registerSingleton<OrganisationBloc>(organisationBloc);

    loggedEvents = [];
    AnalyticsHelper.testCaptureOverride = (eventName, properties) async {
      loggedEvents.add(eventName);
    };
  }

  tearDown(() async {
    AnalyticsHelper.testCaptureOverride = null;
    await authCubit.close();
    await organisationBloc.close();
    await requestHelper.dispose();
    await getIt.reset();
    getIt.registerSingleton(AppConfig());
  });

  Widget buildApp() {
    final router = GoRouter(
      initialLocation: Pages.loading.path,
      routes: [
        GoRoute(
          path: Pages.loading.path,
          name: Pages.loading.name,
          builder: (_, _) => const SplashPage(),
        ),
        GoRoute(
          path: Pages.welcome.path,
          name: Pages.welcome.name,
          builder: (_, _) => const Scaffold(
            body: Text('Welcome Screen'),
          ),
        ),
      ],
    );

    return BlocProvider<AuthCubit>.value(
      value: authCubit,
      child: MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    );
  }

  group('SplashPage', () {
    testWidgets(
      'shows noInternet message with Try again button and defers fetch when '
      'pins missing',
      (tester) async {
        await setupDependencies(
          handler: (_) async => throw const SocketException('unreachable'),
        );

        await tester.pumpWidget(buildApp());
        await tester.pump();
        await tester.pump();

        expect(
          find.text(
            "Whoops! It looks like you're not connected to the internet. "
            'Try again when you are connected with the internet.',
          ),
          findsOneWidget,
        );
        expect(find.widgetWithText(FunButton, 'Try again'), findsOneWidget);
        expect(find.byType(CustomCircularProgressIndicator), findsNothing);
        expect(organisationBloc.recordedEvents, isEmpty);
        expect(authRepository.isAuthenticatedCalls, 0);
      },
    );

    testWidgets(
      'returns to noInternet + Try again if retry still fails, then recovers '
      'when connectivity returns',
      (tester) async {
        var failCerts = true;
        Completer<void>? inFlightGate;

        await setupDependencies(
          handler: (_) async {
            final gate = inFlightGate;
            if (gate != null) {
              await gate.future;
            }
            if (failCerts) {
              throw const SocketException('offline');
            }
            return http.Response('"fresh-token"', 200);
          },
        );

        await tester.pumpWidget(buildApp());
        await tester.pump();
        await tester.pump();

        expect(find.widgetWithText(FunButton, 'Try again'), findsOneWidget);

        // First retry while still failing shows loading, then returns to error.
        inFlightGate = Completer<void>();
        await tester.tap(find.widgetWithText(FunButton, 'Try again'));
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byType(CustomCircularProgressIndicator), findsOneWidget);
        expect(find.widgetWithText(FunButton, 'Try again'), findsNothing);
        expect(
          loggedEvents,
          contains(AnalyticsEventName.splashNoConnectionRetryClicked.value),
        );

        inFlightGate.complete();
        inFlightGate = null;
        await tester.pump();
        await tester.pump();

        expect(find.widgetWithText(FunButton, 'Try again'), findsOneWidget);
        expect(organisationBloc.recordedEvents, isEmpty);
        expect(authRepository.isAuthenticatedCalls, 0);

        // Second retry succeeds and continues startup flow.
        failCerts = false;
        await tester.tap(find.widgetWithText(FunButton, 'Try again'));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();

        expect(requestHelper.hasInitializedCertificates, isTrue);
        expect(organisationBloc.recordedEvents, isNotEmpty);
        expect(authRepository.isAuthenticatedCalls, 1);
        expect(find.text('Welcome Screen'), findsOneWidget);
      },
    );
  });
}
