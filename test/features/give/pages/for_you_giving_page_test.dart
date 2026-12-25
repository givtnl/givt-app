import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/app/injection/injection.dart';
import 'package:givt_app/core/config/app_config.dart';
import 'package:givt_app/core/enums/collect_group_type.dart';
import 'package:givt_app/core/network/network_info.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/auth/repositories/auth_repository.dart';
import 'package:givt_app/features/family/shared/widgets/texts/texts.dart';
import 'package:givt_app/features/give/bloc/bloc.dart';
import 'package:givt_app/features/give/models/for_you_flow_context.dart';
import 'package:givt_app/features/give/pages/for_you_giving_page.dart';
import 'package:givt_app/features/give/repositories/campaign_repository.dart';
import 'package:givt_app/features/give/widgets/for_you_more_general_goals_sheet.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';
import 'package:givt_app/shared/design_system/design_system.dart';
import 'package:givt_app/shared/models/collect_group.dart';
import 'package:givt_app/shared/models/organisation_goals.dart';
import 'package:givt_app/shared/models/user_ext.dart';
import 'package:givt_app/shared/repositories/collect_group_repository.dart';
import 'package:givt_app/shared/repositories/givt_repository.dart';
import 'package:givt_app/shared/repositories/organisation_goals_repository.dart';
import 'package:givt_app/utils/analytics_helper.dart';
import 'package:go_router/go_router.dart';

class _FakeNetworkInfo with NetworkInfo {
  @override
  bool isConnected = true;

  @override
  Stream<bool> hasInternetConnectionStream() => const Stream.empty();
}

class _FakeOrganisationGoalsRepository with OrganisationGoalsRepository {
  _FakeOrganisationGoalsRepository(this.response);

  final OrganisationGoalsResponse response;

  @override
  Future<OrganisationGoalsResponse> fetchGoals(
    String collectGroupId, {
    bool forceRefresh = false,
  }) async => response;

  @override
  Future<OrganisationGoalsSummary> fetchGoalsSummary(
    String collectGroupId, {
    bool forceRefresh = false,
  }) async => response.toSummary();

  @override
  void clearCache() {}
}

class _StubAuthRepository implements AuthRepository {
  @override
  Stream<bool> hasSessionStream() => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestAuthCubit extends AuthCubit {
  _TestAuthCubit(super.repository) {
    emit(
      state.copyWith(
        status: AuthStatus.authenticated,
        user: const UserExt(
          email: 'test@givt.app',
          guid: 'test-guid',
          amountLimit: 500,
          country: 'NL',
        ),
      ),
    );
  }
}

class _StubCampaignRepository implements CampaignRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubGivtRepository implements GivtRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubCollectGroupRepository implements CollectGroupRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

OrganisationAllocation _allocation(String collectId, String name) {
  return OrganisationAllocation(
    collectId: collectId,
    allocationName: name,
    collectGroupId: 'org-1',
  );
}

OrganisationQrCode _qr(String name, String mediumId) {
  return OrganisationQrCode(
    mediumId: mediumId,
    allocationName: name,
    collectGroupId: 'org-1',
  );
}

List<String> _orderedTexts(WidgetTester tester, Finder finder) {
  final matches = tester.widgetList<Text>(finder).toList();
  final positioned = [
    for (var i = 0; i < matches.length; i++)
      (
        y: tester.getTopLeft(finder.at(i)).dy,
        text: matches[i].data ?? '',
      ),
  ]..sort((a, b) => a.y.compareTo(b.y));
  return positioned.map((entry) => entry.text).toList();
}

void main() {
  const organisation = CollectGroup(
    nameSpace: '61f7ed014e4c0620d000',
    orgName: 'Test Church',
    hasCelebration: false,
    type: CollectGroupType.church,
  );

  final collections = [
    _allocation('3', 'Avond'),
    _allocation('1', 'Zondag'),
    _allocation('2', 'Collecte'),
  ];

  late _TestAuthCubit authCubit;
  late GiveBloc giveBloc;

  setUp(() async {
    await getIt.reset();
    getIt
      ..registerSingleton<AppConfig>(AppConfig())
      ..registerSingleton<NetworkInfo>(_FakeNetworkInfo());
    AnalyticsHelper.testCaptureOverride = (_, _) async {};
    authCubit = _TestAuthCubit(_StubAuthRepository());
    giveBloc = GiveBloc(
      _StubCampaignRepository(),
      _StubGivtRepository(),
      _StubCollectGroupRepository(),
    );
  });

  tearDown(() async {
    AnalyticsHelper.testCaptureOverride = null;
    await authCubit.close();
    await giveBloc.close();
    await getIt.reset();
  });

  Future<void> pumpGivingPage(
    WidgetTester tester, {
    required OrganisationGoalsResponse response,
    Locale locale = const Locale('en'),
  }) async {
    // 640px matches showModalBottomSheet maxWidth (avoiding FunBottomSheet's
    // MediaQuery width math overflow) while giving Ahem monospace glyphs room
    // in FunTextButton rows across nl, en, de, and es copy.
    tester.view.physicalSize = const Size(640, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    if (getIt.isRegistered<OrganisationGoalsRepository>()) {
      await getIt.unregister<OrganisationGoalsRepository>();
    }
    getIt.registerSingleton<OrganisationGoalsRepository>(
      _FakeOrganisationGoalsRepository(response),
    );

    final router = GoRouter(
      initialLocation: '/give',
      routes: [
        GoRoute(
          path: '/give',
          builder: (_, _) => MultiBlocProvider(
            providers: [
              BlocProvider<AuthCubit>.value(value: authCubit),
              BlocProvider<GiveBloc>.value(value: giveBloc),
            ],
            child: ForYouGivingPage(
              key: ValueKey(locale.languageCode),
              flowContext: const ForYouFlowContext(
                source: ForYouEntrySource.search,
                selectedOrganisation: organisation,
              ),
            ),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp.router(
        theme: const FamilyAppTheme().toThemeData(),
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> accordionTitles(WidgetTester tester) {
    final finder = find.descendant(
      of: find.byType(FunAccordion),
      matching: find.descendant(
        of: find.byType(TitleSmallText),
        matching: find.byType(Text),
      ),
    );
    return _orderedTexts(tester, finder);
  }

  List<String> sheetGoalLabels(WidgetTester tester) {
    final finder = find.descendant(
      of: find.byType(ForYouMoreGeneralGoalsSheet),
      matching: find.descendant(
        of: find.byType(LabelMediumText),
        matching: find.byType(Text),
      ),
    );
    return _orderedTexts(tester, finder);
  }

  testWidgets(
    'keeps collections 1-3 in slot order while sorting More goals A-Z',
    (tester) async {
      await pumpGivingPage(
        tester,
        response: OrganisationGoalsResponse(
          allocations: collections,
          qrCodes: [
            _qr('Koffiegeld', 'ns.4'),
            _qr('Kaarsengeld', 'ns.3'),
            _qr('één', 'ns.2'),
            _qr('Apple', 'ns.1'),
          ],
        ),
      );

      expect(accordionTitles(tester), ['Zondag', 'Collecte', 'Avond']);

      await tester.tap(find.byType(FunTextButton));
      await tester.pumpAndSettle();

      expect(
        sheetGoalLabels(tester),
        ['Apple', 'één', 'Kaarsengeld', 'Koffiegeld'],
      );
    },
  );

  testWidgets(
    'orders normalized name ties by ascending case-insensitive mediumId',
    (tester) async {
      await pumpGivingPage(
        tester,
        response: OrganisationGoalsResponse(
          allocations: collections,
          qrCodes: [
            _qr('Cafe', 'ns.B'),
            _qr('café', 'ns.a'),
          ],
        ),
      );

      await tester.tap(find.byType(FunTextButton));
      await tester.pumpAndSettle();

      expect(sheetGoalLabels(tester), ['café', 'Cafe']);
    },
  );

  testWidgets(
    'filters invalid goals, appends confirmed goals alphabetically, '
    'and hides link when none remain',
    (tester) async {
      await pumpGivingPage(
        tester,
        response: OrganisationGoalsResponse(
          allocations: collections,
          qrCodes: [
            _qr('', 'ns.empty-name'),
            _qr('   ', 'ns.whitespace-name'),
            _qr('No Medium', ''),
            _qr('Koffiegeld', 'ns.3'),
            _qr('Apple', 'ns.1'),
            _qr('Kaarsengeld', 'ns.2'),
          ],
        ),
      );

      await tester.tap(find.byType(FunTextButton));
      await tester.pumpAndSettle();

      expect(
        sheetGoalLabels(tester),
        ['Apple', 'Kaarsengeld', 'Koffiegeld'],
      );

      final primaryButtonFinder = find.descendant(
        of: find.byType(ForYouMoreGeneralGoalsSheet),
        matching: find.byType(FunButton),
      );
      expect(
        tester.widget<FunButton>(primaryButtonFinder).isDisabled,
        isTrue,
      );

      await tester.tap(
        find.descendant(
          of: find.byType(ForYouMoreGeneralGoalsSheet),
          matching: find.text('Koffiegeld'),
        ),
      );
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byType(ForYouMoreGeneralGoalsSheet),
          matching: find.text('Apple'),
        ),
      );
      await tester.pump();

      expect(
        tester.widget<FunButton>(primaryButtonFinder).isDisabled,
        isFalse,
      );
      await tester.tap(primaryButtonFinder);
      await tester.pumpAndSettle();

      expect(
        accordionTitles(tester),
        ['Zondag', 'Collecte', 'Avond', 'Apple', 'Koffiegeld'],
      );

      await tester.tap(find.byType(FunTextButton));
      await tester.pumpAndSettle();

      expect(sheetGoalLabels(tester), ['Kaarsengeld']);

      await tester.tap(
        find.descendant(
          of: find.byType(ForYouMoreGeneralGoalsSheet),
          matching: find.text('Kaarsengeld'),
        ),
      );
      await tester.pump();
      await tester.tap(primaryButtonFinder);
      await tester.pumpAndSettle();

      expect(
        accordionTitles(tester),
        ['Zondag', 'Collecte', 'Avond', 'Apple', 'Koffiegeld', 'Kaarsengeld'],
      );
      expect(find.byType(FunTextButton), findsNothing);
    },
  );

  testWidgets(
    'hides More goals link when response only has invalid QR goals',
    (tester) async {
      await pumpGivingPage(
        tester,
        response: OrganisationGoalsResponse(
          allocations: collections,
          qrCodes: [
            _qr('', 'ns.empty-name'),
            _qr('   ', 'ns.whitespace-name'),
            _qr('No Medium', ''),
          ],
        ),
      );

      expect(find.byType(FunTextButton), findsNothing);
    },
  );

  testWidgets(
    'produces identical More goals ordering across nl, en, de, and es locales',
    (tester) async {
      final response = OrganisationGoalsResponse(
        allocations: collections,
        qrCodes: [
          _qr('Koffiegeld', 'ns.4'),
          _qr('Kaarsengeld', 'ns.3'),
          _qr('één', 'ns.2'),
          _qr('Apple', 'ns.1'),
        ],
      );

      for (final locale in const [
        Locale('nl'),
        Locale('en'),
        Locale('de'),
        Locale('es'),
      ]) {
        await pumpGivingPage(tester, response: response, locale: locale);

        await tester.tap(find.byType(FunTextButton));
        await tester.pumpAndSettle();

        expect(
          sheetGoalLabels(tester),
          ['Apple', 'één', 'Kaarsengeld', 'Koffiegeld'],
          reason: 'Unexpected order for locale ${locale.languageCode}',
        );

        await tester.tap(
          find.descendant(
            of: find.byType(ForYouMoreGeneralGoalsSheet),
            matching: find.byType(IconButton),
          ),
        );
        await tester.pumpAndSettle();
      }
    },
  );
}
