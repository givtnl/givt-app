import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/app/injection/injection.dart';
import 'package:givt_app/core/enums/collect_group_type.dart';
import 'package:givt_app/core/network/network_info.dart';
import 'package:givt_app/features/amount_presets/models/models.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/auth/models/session.dart';
import 'package:givt_app/features/auth/pages/login_page.dart';
import 'package:givt_app/features/auth/repositories/auth_repository.dart';
import 'package:givt_app/features/donation_overview/models/donation_item.dart';
import 'package:givt_app/features/external_donations/shared/models/external_donation.dart';
import 'package:givt_app/features/external_donations/shared/models/external_donation_transaction.dart';
import 'package:givt_app/features/give/bloc/give/give_bloc.dart';
import 'package:givt_app/features/give/models/for_you_flow_context.dart';
import 'package:givt_app/features/give/models/givt_transaction.dart';
import 'package:givt_app/features/give/models/organisation.dart';
import 'package:givt_app/features/give/pages/for_you_giving_page.dart';
import 'package:givt_app/features/give/repositories/campaign_repository.dart';
import 'package:givt_app/features/pledges/shared/models/pledge.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';
import 'package:givt_app/shared/design_system/design_system.dart';
import 'package:givt_app/shared/dialogs/warning_dialog.dart';
import 'package:givt_app/shared/models/givt.dart';
import 'package:givt_app/shared/models/models.dart';
import 'package:givt_app/shared/repositories/collect_group_repository.dart';
import 'package:givt_app/shared/repositories/givt_repository.dart';
import 'package:givt_app/shared/repositories/organisation_goals_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const user = UserExt(
    email: 'user@givt.app',
    guid: 'guid-1',
    amountLimit: 499,
    country: 'NL',
  );

  const collectGroup = CollectGroup(
    nameSpace: '0123456789abcd',
    orgName: 'Test Church',
    hasCelebration: false,
    type: CollectGroupType.church,
  );

  Session validSession() => Session(
    email: user.email,
    userGUID: user.guid,
    accessToken: 'access',
    refreshToken: 'refresh',
    expires: DateTime.now()
        .toUtc()
        .add(const Duration(minutes: 30))
        .toIso8601String(),
    expiresIn: 1800,
    isLoggedIn: true,
  );

  late _FakeAuthRepository authRepository;
  late _RecordingAuthCubit authCubit;
  late GiveBloc giveBloc;
  late _FakeNetworkInfo networkInfo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    authRepository = _FakeAuthRepository();
    authCubit = _RecordingAuthCubit(authRepository);
    authCubit.emit(
      authCubit.state.copyWith(
        status: AuthStatus.authenticated,
        user: user,
        session: validSession(),
      ),
    );
    giveBloc = GiveBloc(
      _FakeCampaignRepository(),
      _FakeGivtRepository(),
      _FakeCollectGroupRepository(),
    );
    networkInfo = _FakeNetworkInfo();

    if (getIt.isRegistered<NetworkInfo>()) {
      await getIt.unregister<NetworkInfo>();
    }
    if (getIt.isRegistered<OrganisationGoalsRepository>()) {
      await getIt.unregister<OrganisationGoalsRepository>();
    }
    getIt
      ..registerSingleton<NetworkInfo>(networkInfo)
      ..registerSingleton<OrganisationGoalsRepository>(
        _FakeOrganisationGoalsRepository(),
      );
  });

  tearDown(() async {
    await giveBloc.close();
    await authCubit.close();
    authRepository.dispose();
    if (getIt.isRegistered<NetworkInfo>()) {
      await getIt.unregister<NetworkInfo>();
    }
    if (getIt.isRegistered<OrganisationGoalsRepository>()) {
      await getIt.unregister<OrganisationGoalsRepository>();
    }
  });

  Future<void> pumpGivingPage(WidgetTester tester) async {
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.toString().contains('overflowed')) {
        return;
      }
      previousOnError?.call(details);
    };
    addTearDown(() {
      FlutterError.onError = previousOnError;
    });

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AuthCubit>.value(value: authCubit),
          BlocProvider<GiveBloc>.value(value: giveBloc),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ForYouGivingPage(
            flowContext: ForYouFlowContext(
              source: ForYouEntrySource.search,
              selectedOrganisation: collectGroup,
              initialAmount: 5,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  bool isPrimaryButtonLoading(WidgetTester tester) {
    final buttons = tester.widgetList<FunButton>(find.byType(FunButton));
    return buttons.any((button) => button.isLoading);
  }

  group('ForYouGivingPage error listener', () {
    testWidgets(
      'clears loading and shows WarningDialog when authenticated without '
      'reauth',
      (tester) async {
        await pumpGivingPage(tester);

        giveBloc.emit(const GiveState(status: GiveStatus.loading));
        await tester.pump();
        giveBloc.emit(const GiveState(status: GiveStatus.error));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(isPrimaryButtonLoading(tester), isFalse);
        expect(find.byType(WarningDialog), findsOneWidget);
        expect(find.byType(LoginPage), findsNothing);
        expect(authCubit.refreshCallCount, 0);
      },
    );

    testWidgets(
      'clears loading and suppresses WarningDialog when unauthenticated',
      (tester) async {
        await pumpGivingPage(tester);

        giveBloc.emit(const GiveState(status: GiveStatus.loading));
        await tester.pump();

        authCubit.emit(
          authCubit.state.copyWith(
            status: AuthStatus.unauthenticated,
            needsReauthentication: false,
          ),
        );
        giveBloc.emit(const GiveState(status: GiveStatus.error));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(isPrimaryButtonLoading(tester), isFalse);
        expect(find.byType(WarningDialog), findsNothing);
        expect(find.byType(LoginPage), findsNothing);
        expect(authCubit.refreshCallCount, 0);
      },
    );

    testWidgets(
      'clears loading, suppresses WarningDialog, and triggers reauth when '
      'needsReauthentication is true',
      (tester) async {
        authCubit.refreshResult = RefreshSessionResult.failure;
        await pumpGivingPage(tester);

        giveBloc.emit(const GiveState(status: GiveStatus.loading));
        await tester.pump();

        authCubit.emit(
          authCubit.state.copyWith(
            status: AuthStatus.authenticated,
            needsReauthentication: true,
          ),
        );
        giveBloc.emit(const GiveState(status: GiveStatus.error));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(isPrimaryButtonLoading(tester), isFalse);
        expect(find.byType(WarningDialog), findsNothing);
        expect(authCubit.refreshCallCount, 1);
        expect(authCubit.lastForce, isTrue);
        expect(find.byType(LoginPage), findsOneWidget);
      },
    );
  });
}

class _RecordingAuthCubit extends AuthCubit {
  _RecordingAuthCubit(super.repository);

  int refreshCallCount = 0;
  bool? lastForce;
  RefreshSessionResult refreshResult = RefreshSessionResult.success;

  @override
  Future<RefreshSessionResult> refreshSession({
    bool emitAuthentication = true,
    bool force = false,
  }) async {
    refreshCallCount++;
    lastForce = force;
    return refreshResult;
  }
}

class _FakeNetworkInfo with NetworkInfo {
  @override
  bool isConnected = true;

  @override
  Stream<bool> hasInternetConnectionStream() => const Stream.empty();
}

class _FakeOrganisationGoalsRepository with OrganisationGoalsRepository {
  @override
  void clearCache() {}

  @override
  Future<OrganisationGoalsResponse> fetchGoals(
    String collectGroupId, {
    bool forceRefresh = false,
  }) async => const OrganisationGoalsResponse();

  @override
  Future<OrganisationGoalsSummary> fetchGoalsSummary(
    String collectGroupId, {
    bool forceRefresh = false,
  }) async => const OrganisationGoalsResponse().toSummary();
}

class _FakeCampaignRepository with CampaignRepository {
  @override
  Future<Organisation> getOrganisation(String mediumId) async =>
      const Organisation.empty();

  @override
  Future<bool> saveLastDonation(Organisation organisation) async => true;

  @override
  Future<Organisation> getLastOrganisationDonated() async =>
      const Organisation.empty();

  @override
  Future<Organisation> getCachedOrganisation(String mediumId) async =>
      const Organisation.empty();
}

class _FakeGivtRepository with GivtRepository {
  @override
  Stream<void> get offlineQueueChanged => const Stream.empty();

  @override
  List<GivtTransaction> getCachedOfflineGivtTransactions() => const [];

  @override
  Future<void> syncOfflineGivts() async {}

  @override
  Future<List<int>> submitGivts({
    required String guid,
    required Map<String, dynamic> body,
  }) async => const [];

  @override
  Future<List<Givt>> fetchGivts() => throw UnimplementedError();

  @override
  Future<List<DonationItem>> fetchDonationHistory({
    DateTime? startDate,
    DateTime? endDate,
  }) => throw UnimplementedError();

  @override
  Future<List<Pledge>> fetchPledges() => throw UnimplementedError();

  @override
  Future<PledgeGroup> fetchPledgeGroupDetail(String pledgeGroupId) =>
      throw UnimplementedError();

  @override
  Future<List<ExternalDonation>> fetchExternalDonations() =>
      throw UnimplementedError();

  @override
  Future<List<ExternalDonation>> fetchExternalDonationSummary({
    required String fromDate,
    required String tillDate,
  }) => throw UnimplementedError();

  @override
  Future<List<ExternalDonationTransaction>> fetchExternalDonationTransactions(
    String externalDonationId,
  ) => throw UnimplementedError();

  @override
  Future<bool> stopExternalDonation(String id) => throw UnimplementedError();

  @override
  Future<bool> deleteGivt(List<dynamic> ids) => throw UnimplementedError();

  @override
  Future<bool> downloadYearlyOverview({
    required String fromDate,
    required String toDate,
  }) => throw UnimplementedError();

  @override
  Future<ExternalDonation?> addExternalDonation({
    required Map<String, dynamic> body,
  }) => throw UnimplementedError();

  @override
  Future<ExternalDonation?> fetchExternalDonationDetail(String id) =>
      throw UnimplementedError();

  @override
  Future<bool> updateExternalDonation({
    required String id,
    required Map<String, dynamic> body,
  }) => throw UnimplementedError();

  @override
  Future<bool> deleteExternalDonation(String id) => throw UnimplementedError();

  @override
  Future<bool> bulkUpdateExternalDonationTransactions({
    required List<String> transactionIds,
    required double newAmount,
  }) => throw UnimplementedError();

  @override
  Future<bool> bulkDeleteExternalDonationTransactions({
    required List<String> transactionIds,
  }) => throw UnimplementedError();

  @override
  Future<List<SummaryItem>> fetchSummary({
    required String guid,
    required String fromDate,
    required String tillDate,
    required String orderType,
    required String groupType,
  }) => throw UnimplementedError();
}

class _FakeCollectGroupRepository with CollectGroupRepository {
  @override
  Future<List<CollectGroup>> fetchCollectGroupList() async => const [];

  @override
  Future<List<CollectGroup>> getCollectGroupList() async => const [];
}

class _FakeAuthRepository with AuthRepository {
  final _sessionController = StreamController<bool>.broadcast();

  void dispose() {
    _sessionController.close();
  }

  @override
  Future<Session> refreshToken({bool refreshUserExt = false}) async =>
      const Session.empty();

  @override
  Future<Session> login(String email, String password) async =>
      const Session.empty();

  @override
  Future<UserExt> fetchUserExtension(String guid) async =>
      const UserExt(email: '', guid: '', amountLimit: 0);

  @override
  Future<(UserExt, Session, UserPresets)?> isAuthenticated() async => null;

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
  }) async => const UserExt(email: '', guid: '', amountLimit: 0);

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
  void updateSessionStream(bool hasSession) {
    if (!_sessionController.isClosed) {
      _sessionController.add(hasSession);
    }
  }

  @override
  Stream<bool> hasSessionStream() => _sessionController.stream;

  @override
  void setHasSessionInitialValue(bool hasSession) {}

  @override
  Future<Session> getStoredSession() async => const Session.empty();
}
