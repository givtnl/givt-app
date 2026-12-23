import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:givt_app/app/routes/routes.dart';
import 'package:givt_app/core/config/app_config.dart';
import 'package:givt_app/features/amount_presets/models/models.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/auth/models/session.dart';
import 'package:givt_app/features/auth/repositories/auth_repository.dart';
import 'package:givt_app/features/family/shared/widgets/loading/custom_progress_indicator.dart';
import 'package:givt_app/features/family/shared/widgets/texts/texts.dart';
import 'package:givt_app/features/permit_biometric/cubit/permit_biometric_cubit.dart';
import 'package:givt_app/features/permit_biometric/models/permit_biometric_request.dart';
import 'package:givt_app/features/permit_biometric/pages/permit_biometric_page.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';
import 'package:givt_app/shared/design_system/design_system.dart';
import 'package:givt_app/shared/design_system/tokens/fun_givt_tokens.dart';
import 'package:givt_app/shared/models/stripe_response.dart';
import 'package:givt_app/shared/models/temp_user.dart';
import 'package:givt_app/shared/models/user_ext.dart';
import 'package:givt_app/shared/widgets/fun_scaffold.dart';
import 'package:givt_app/utils/analytics_helper.dart';
import 'package:givt_app/utils/biometrics_helper.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CapturedEvent extends Equatable {
  const _CapturedEvent({required this.name, required this.properties});

  final String name;
  final Map<String, Object> properties;

  @override
  List<Object> get props => [name, properties];
}

void main() {
  late _FakeAuthRepository authRepository;
  late AuthCubit authCubit;
  late SharedPreferences prefs;
  late List<_CapturedEvent> captured;

  const nlUser = UserExt(
    email: 'nl@givt.app',
    guid: 'nl-guid',
    amountLimit: 499,
    country: 'NL',
    firstName: 'Jan',
    lastName: 'Jansen',
    iban: 'NL8610000000124300013',
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await GetIt.instance.reset();
    prefs = await SharedPreferences.getInstance();
    GetIt.instance
      ..registerSingleton<SharedPreferences>(prefs)
      ..registerSingleton<AppConfig>(AppConfig());

    captured = [];
    AnalyticsHelper.testCaptureOverride = (name, props) async {
      captured.add(_CapturedEvent(name: name, properties: props));
    };

    authRepository = _FakeAuthRepository();
    authCubit = AuthCubit(authRepository);
    authCubit.emit(
      authCubit.state.copyWith(
        status: AuthStatus.unknown,
        user: nlUser,
      ),
    );
  });

  tearDown(() async {
    AnalyticsHelper.testCaptureOverride = null;
    await authCubit.close();
    authRepository.dispose();
    await GetIt.instance.reset();
  });

  Widget wrapApp(
    Widget child, {
    Locale locale = const Locale('en'),
  }) {
    return BlocProvider<AuthCubit>.value(
      value: authCubit,
      child: MaterialApp(
        theme: const FamilyAppTheme().toThemeData(),
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: child,
      ),
    );
  }

  GoRouter buildRouter(PermitBiometricCubit cubit) {
    return GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            body: Center(child: Text('Home')),
          ),
          routes: [
            GoRoute(
              path: Pages.permitBiometric.path,
              name: Pages.permitBiometric.name,
              builder: (_, _) => BlocProvider<PermitBiometricCubit>.value(
                value: cubit,
                child: const PermitBiometricPage(),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget wrapRouter(GoRouter router) {
    return BlocProvider<AuthCubit>.value(
      value: authCubit,
      child: MaterialApp.router(
        theme: const FamilyAppTheme().toThemeData(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    );
  }

  List<_CapturedEvent> eventsNamed(String name) =>
      captured.where((event) => event.name == name).toList();

  testWidgets(
    'Face ID propose renders FUN layout, updated copy, icon, CTA order, and '
    'enables biometric once',
    (tester) async {
      final cubit = _StubPermitBiometricCubit(
        permitBiometricRequest: PermitBiometricRequest.login(),
        enableSucceeds: true,
      )..seed(PermitBiometricStatus.propose, BiometricType.faceId);
      addTearDown(cubit.close);

      final router = buildRouter(cubit);
      addTearDown(router.dispose);

      await tester.pumpWidget(wrapRouter(router));
      unawaited(router.pushNamed(Pages.permitBiometric.name));
      await tester.pumpAndSettle();

      expect(find.byType(FunScaffold), findsOneWidget);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
      expect(scaffold.appBar, isNull);

      expect(find.byType(TitleLargeText), findsOneWidget);
      expect(find.text('Log in faster with Face ID'), findsOneWidget);
      expect(find.byType(BodyMediumText), findsOneWidget);
      expect(
        find.text(
          'Skip the password next time and keep your account secure. '
          'You can change this anytime in Account settings.',
        ),
        findsOneWidget,
      );

      final icon = tester.widget<SvgPicture>(
        find.byKey(const ValueKey('PermitBiometric-Icon')),
      );
      expect(
        (icon.bytesLoader as SvgAssetLoader).assetName,
        'assets/fun/illustrations/face_id_viewfinder.svg',
      );
      expect(icon.width, 112);
      expect(icon.height, 112);
      expect(
        icon.colorFilter,
        ColorFilter.mode(FunGivtTokens.instance.secondary20, BlendMode.srcIn),
      );

      final enableFinder = find.byKey(
        const ValueKey('PermitBiometric-Enable-Button'),
      );
      final denyFinder = find.byKey(
        const ValueKey('PermitBiometric-Deny-Button'),
      );
      final enableButton = tester.widget<FunButton>(enableFinder);
      final denyButton = tester.widget<FunButton>(denyFinder);

      expect(enableButton.text, 'Enable Face ID');
      expect(enableButton.variant, FunButtonVariant.primary);
      expect(denyButton.text, 'Not now');
      expect(denyButton.variant, FunButtonVariant.secondary);
      expect(
        tester.getTopLeft(enableFinder).dy,
        lessThan(tester.getTopLeft(denyFinder).dy),
      );

      await tester.tap(enableFinder);
      await tester.pumpAndSettle();

      expect(cubit.enableCalls, 1);
      expect(eventsNamed('activate_biometric_when_logged_in'), const [
        _CapturedEvent(
          name: 'activate_biometric_when_logged_in',
          properties: {'biometric_type': 'FaceID'},
        ),
      ]);
      expect(authCubit.state.status, AuthStatus.authenticated);
      expect(find.text('Home'), findsOneWidget);
    },
  );

  testWidgets(
    'Skip in login flow persists biometricsDeniedKey, preserves Maestro '
    'semantics identifier, logs once, and pops',
    (tester) async {
      final cubit = _RealDenyPermitBiometricCubit(
        permitBiometricRequest: PermitBiometricRequest.login(),
      )..seed(PermitBiometricStatus.propose, BiometricType.faceId);
      addTearDown(cubit.close);

      final router = buildRouter(cubit);
      addTearDown(router.dispose);

      await tester.pumpWidget(wrapRouter(router));
      unawaited(router.pushNamed(Pages.permitBiometric.name));
      await tester.pumpAndSettle();

      final denyFinder = find.byKey(
        const ValueKey('PermitBiometric-Deny-Button'),
      );
      final semantics = tester.widget<Semantics>(
        find
            .descendant(
              of: denyFinder,
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Semantics &&
                    widget.properties.identifier ==
                        'PermitBiometric-Deny-Button',
              ),
            )
            .first,
      );
      expect(semantics.properties.identifier, 'PermitBiometric-Deny-Button');

      await tester.tap(denyFinder);
      await tester.pumpAndSettle();

      expect(prefs.getBool('biometricsDeniedKey'), isTrue);
      expect(eventsNamed('skip_biometric_when_logged_in'), const [
        _CapturedEvent(
          name: 'skip_biometric_when_logged_in',
          properties: {'biometric_type': 'FaceID'},
        ),
      ]);
      expect(authCubit.state.status, AuthStatus.authenticated);
      expect(find.text('Home'), findsOneWidget);
    },
  );

  testWidgets(
    'Skip in registration flow does not persist biometricsDeniedKey, logs '
    'registration analytics, and invokes redirect',
    (tester) async {
      var redirected = false;
      final cubit = _RealDenyPermitBiometricCubit(
        permitBiometricRequest: PermitBiometricRequest.registration(
          redirect: (_) => redirected = true,
        ),
      )..seed(PermitBiometricStatus.propose, BiometricType.faceId);
      addTearDown(cubit.close);

      final router = buildRouter(cubit);
      addTearDown(router.dispose);

      await tester.pumpWidget(wrapRouter(router));
      unawaited(router.pushNamed(Pages.permitBiometric.name));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('PermitBiometric-Deny-Button')),
      );
      await tester.pumpAndSettle();

      expect(prefs.getBool('biometricsDeniedKey'), isNull);
      expect(eventsNamed('skip_biometric_when_registered'), const [
        _CapturedEvent(
          name: 'skip_biometric_when_registered',
          properties: {'biometric_type': 'FaceID'},
        ),
      ]);
      expect(eventsNamed('registration_step_completed'), const [
        _CapturedEvent(
          name: 'registration_step_completed',
          properties: {
            'screen_name': 'permit_biometric',
            'country': 'NL',
          },
        ),
      ]);
      expect(authCubit.state.status, AuthStatus.authenticated);
      expect(redirected, isTrue);
    },
  );

  testWidgets(
    'Cancelled biometric prompt stays in propose without persisting and '
    'allows retry or skip',
    (tester) async {
      final cubit = _StubPermitBiometricCubit(
        permitBiometricRequest: PermitBiometricRequest.login(),
      )..seed(PermitBiometricStatus.propose, BiometricType.faceId);
      addTearDown(cubit.close);

      final router = buildRouter(cubit);
      addTearDown(router.dispose);

      await tester.pumpWidget(wrapRouter(router));
      unawaited(router.pushNamed(Pages.permitBiometric.name));
      await tester.pumpAndSettle();

      final enableFinder = find.byKey(
        const ValueKey('PermitBiometric-Enable-Button'),
      );
      final denyFinder = find.byKey(
        const ValueKey('PermitBiometric-Deny-Button'),
      );

      await tester.tap(enableFinder);
      await tester.pumpAndSettle();

      expect(cubit.state.status, PermitBiometricStatus.propose);
      expect(prefs.getBool('canCheckBiometrics'), isNull);
      expect(prefs.getBool('biometricsDeniedKey'), isNull);
      expect(authCubit.state.status, AuthStatus.unknown);
      expect(eventsNamed('activate_biometric_when_logged_in'), hasLength(1));

      await tester.tap(enableFinder);
      await tester.pumpAndSettle();
      expect(cubit.enableCalls, 2);
      expect(cubit.state.status, PermitBiometricStatus.propose);

      await tester.tap(denyFinder);
      await tester.pumpAndSettle();
      expect(cubit.state.status, PermitBiometricStatus.denied);
      expect(find.text('Home'), findsOneWidget);
    },
  );

  testWidgets(
    'Touch ID device renders Touch ID copy, fallback icon, and analytics type',
    (tester) async {
      final cubit = _StubPermitBiometricCubit(
        permitBiometricRequest: PermitBiometricRequest.login(),
      )..seed(PermitBiometricStatus.propose, BiometricType.touchId);
      addTearDown(cubit.close);

      final router = buildRouter(cubit);
      addTearDown(router.dispose);

      await tester.pumpWidget(wrapRouter(router));
      unawaited(router.pushNamed(Pages.permitBiometric.name));
      await tester.pumpAndSettle();

      expect(find.text('Log in faster with Touch ID'), findsOneWidget);
      expect(find.text('Enable Touch ID'), findsOneWidget);
      expect(find.textContaining('Face ID'), findsNothing);

      final icon = tester.widget<SvgPicture>(
        find.byKey(const ValueKey('PermitBiometric-Icon')),
      );
      expect(
        (icon.bytesLoader as SvgAssetLoader).assetName,
        'assets/images/touch_id_image.svg',
      );
      expect(
        icon.colorFilter,
        ColorFilter.mode(FunGivtTokens.instance.secondary20, BlendMode.srcIn),
      );

      await tester.tap(
        find.byKey(const ValueKey('PermitBiometric-Enable-Button')),
      );
      await tester.pumpAndSettle();

      expect(eventsNamed('activate_biometric_when_logged_in'), const [
        _CapturedEvent(
          name: 'activate_biometric_when_logged_in',
          properties: {'biometric_type': 'TouchID'},
        ),
      ]);
    },
  );

  testWidgets(
    'Android Fingerprint renders localized EN and NL copy with fallback icon',
    (tester) async {
      final cubit = _StubPermitBiometricCubit(
        permitBiometricRequest: PermitBiometricRequest.login(),
      )..seed(PermitBiometricStatus.propose, BiometricType.fingerprint);
      addTearDown(cubit.close);

      final router = buildRouter(cubit);
      addTearDown(router.dispose);

      await tester.pumpWidget(wrapRouter(router));
      unawaited(router.pushNamed(Pages.permitBiometric.name));
      await tester.pumpAndSettle();

      expect(find.text('Log in faster with Fingerprint'), findsOneWidget);
      expect(find.text('Enable Fingerprint'), findsOneWidget);

      await tester.pumpWidget(
        wrapApp(
          BlocProvider<PermitBiometricCubit>.value(
            value: cubit,
            child: const PermitBiometricPage(),
          ),
          locale: const Locale('nl'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sneller inloggen met Vingerafdruk'), findsOneWidget);
      expect(
        find.text(
          'Sla de volgende keer je wachtwoord over en houd je account veilig. '
          'Je kunt dit altijd aanpassen in Accountinstellingen.',
        ),
        findsOneWidget,
      );
      expect(find.text('Vingerafdruk inschakelen'), findsOneWidget);
      expect(find.text('Niet nu'), findsOneWidget);

      final icon = tester.widget<SvgPicture>(
        find.byKey(const ValueKey('PermitBiometric-Icon')),
      );
      expect(
        (icon.bytesLoader as SvgAssetLoader).assetName,
        'assets/images/touch_id_image.svg',
      );
      expect(
        icon.colorFilter,
        ColorFilter.mode(FunGivtTokens.instance.secondary20, BlendMode.srcIn),
      );

      await tester.tap(
        find.byKey(const ValueKey('PermitBiometric-Enable-Button')),
      );
      await tester.pumpAndSettle();

      expect(eventsNamed('activate_biometric_when_logged_in'), const [
        _CapturedEvent(
          name: 'activate_biometric_when_logged_in',
          properties: {'biometric_type': 'Fingerprint'},
        ),
      ]);
    },
  );

  testWidgets('checking state renders CustomCircularProgressIndicator', (
    tester,
  ) async {
    final cubit = _StubPermitBiometricCubit(
      permitBiometricRequest: PermitBiometricRequest.login(),
    )..seed(PermitBiometricStatus.checking, BiometricType.none);
    addTearDown(cubit.close);

    await tester.pumpWidget(
      wrapApp(
        BlocProvider<PermitBiometricCubit>.value(
          value: cubit,
          child: const PermitBiometricPage(),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(CustomCircularProgressIndicator), findsOneWidget);
  });

  testWidgets(
    'unavailable state renders empty content, completes check, redirects, '
    'and does not log step viewed',
    (tester) async {
      var redirected = false;
      final cubit = _StubPermitBiometricCubit(
        permitBiometricRequest: PermitBiometricRequest.registration(
          redirect: (_) => redirected = true,
        ),
      )..seed(PermitBiometricStatus.checking, BiometricType.none);
      addTearDown(cubit.close);

      await tester.pumpWidget(
        wrapApp(
          BlocProvider<PermitBiometricCubit>.value(
            value: cubit,
            child: const PermitBiometricPage(),
          ),
        ),
      );
      await tester.pump();

      cubit.seed(PermitBiometricStatus.unavailable, BiometricType.none);
      await tester.pump();

      expect(find.byType(TitleLargeText), findsNothing);
      expect(find.byType(FunButton), findsNothing);
      expect(authCubit.state.status, AuthStatus.authenticated);
      expect(redirected, isTrue);
      expect(eventsNamed('registration_step_viewed'), isEmpty);
    },
  );

  testWidgets(
    'compact viewport (375x500) scrolls without overflow and keeps CTAs '
    'tappable',
    (tester) async {
      tester.view.physicalSize = const Size(375, 500);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final cubit = _StubPermitBiometricCubit(
        permitBiometricRequest: PermitBiometricRequest.login(),
      )..seed(PermitBiometricStatus.propose, BiometricType.faceId);
      addTearDown(cubit.close);

      final router = buildRouter(cubit);
      addTearDown(router.dispose);

      await tester.pumpWidget(wrapRouter(router));
      unawaited(router.pushNamed(Pages.permitBiometric.name));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final scrollable = tester.state<ScrollableState>(
        find.byType(Scrollable),
      );
      expect(scrollable.position.maxScrollExtent, greaterThan(0));

      final enableFinder = find.byKey(
        const ValueKey('PermitBiometric-Enable-Button'),
      );
      final denyFinder = find.byKey(
        const ValueKey('PermitBiometric-Deny-Button'),
      );

      await tester.tap(enableFinder);
      await tester.pumpAndSettle();
      expect(cubit.enableCalls, 1);

      await tester.tap(denyFinder);
      await tester.pumpAndSettle();
      expect(cubit.state.status, PermitBiometricStatus.denied);
      expect(tester.takeException(), isNull);
    },
  );
}

class _StubPermitBiometricCubit extends PermitBiometricCubit {
  _StubPermitBiometricCubit({
    required super.permitBiometricRequest,
    this.enableSucceeds = false,
  });

  final bool enableSucceeds;
  int enableCalls = 0;

  void seed(PermitBiometricStatus status, BiometricType biometricType) {
    emit(state.copyWith(status: status, biometricType: biometricType));
  }

  @override
  Future<void> enableBiometric() async {
    enableCalls += 1;
    if (enableSucceeds) {
      emit(state.copyWith(status: PermitBiometricStatus.enabled));
    }
  }

  @override
  Future<void> denyBiometric() async {
    emit(state.copyWith(status: PermitBiometricStatus.denied));
  }
}

class _RealDenyPermitBiometricCubit extends PermitBiometricCubit {
  _RealDenyPermitBiometricCubit({
    required super.permitBiometricRequest,
  });

  void seed(PermitBiometricStatus status, BiometricType biometricType) {
    emit(state.copyWith(status: status, biometricType: biometricType));
  }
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
