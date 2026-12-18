import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:givt_app/core/auth/password_save_service.dart';
import 'package:givt_app/core/config/app_config.dart';
import 'package:givt_app/core/enums/country.dart';
import 'package:givt_app/core/network/network_info.dart';
import 'package:givt_app/core/network/request_helper.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/auth/pages/login_page.dart';
import 'package:givt_app/features/auth/repositories/auth_repository.dart';
import 'package:givt_app/features/email_signup/cubit/email_signup_cubit.dart';
import 'package:givt_app/features/email_signup/presentation/pages/email_signup_page.dart';
import 'package:givt_app/features/family/features/add_member/widgets/family_member_form.dart';
import 'package:givt_app/features/family/features/auth/data/family_auth_repository.dart';
import 'package:givt_app/features/family/features/avatars/cubit/avatars_cubit.dart';
import 'package:givt_app/features/family/features/avatars/models/avatar.dart';
import 'package:givt_app/features/family/features/avatars/repositories/avatars_repository.dart';
import 'package:givt_app/features/family/features/login/cubit/family_login_cubit.dart';
import 'package:givt_app/features/family/features/login/presentation/pages/family_login_sheet.dart';
import 'package:givt_app/features/family/features/registration/cubit/us_signup_cubit.dart';
import 'package:givt_app/features/family/features/registration/cubit/us_signup_custom.dart';
import 'package:givt_app/features/family/features/registration/pages/us_signup_page.dart';
import 'package:givt_app/features/impact_groups_legacy_logic/repo/impact_groups_repository.dart';
import 'package:givt_app/features/internet_connection/internet_connection_cubit.dart';
import 'package:givt_app/features/registration/bloc/registration_bloc.dart';
import 'package:givt_app/features/registration/pages/personal_info_page.dart';
import 'package:givt_app/features/registration/pages/signup_page.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';
import 'package:givt_app/shared/design_system/design_system.dart';
import 'package:givt_app/shared/dialogs/warning_dialog.dart';
import 'package:givt_app/shared/models/user_ext.dart';
import 'package:givt_app/shared/widgets/theme/app_theme_switcher.dart';
import 'package:givt_app/utils/analytics_helper.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<bool> _finishAutofillCalls(WidgetTester tester) {
  return tester.testTextInput.log
      .where((call) => call.method == 'TextInput.finishAutofillContext')
      .map((call) => call.arguments as bool)
      .toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeAuthRepository authRepository;
  late _FakeFamilyAuthRepository familyAuthRepository;
  late _FakeImpactGroupsRepository impactGroupsRepository;
  late _FakeNetworkInfo networkInfo;
  late _FakePasswordSaveService passwordSaveService;
  late _StubAuthCubit authCubit;
  late AvatarsCubit avatarsCubit;
  late _StubUsSignupCubit usSignupCubit;
  late RegistrationBloc registrationBloc;

  void setMobileViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(540, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await GetIt.instance.reset();
    final prefs = await SharedPreferences.getInstance();

    authRepository = _FakeAuthRepository();
    familyAuthRepository = _FakeFamilyAuthRepository();
    impactGroupsRepository = _FakeImpactGroupsRepository();
    networkInfo = _FakeNetworkInfo();
    passwordSaveService = _FakePasswordSaveService();
    avatarsCubit = AvatarsCubit(_FakeAvatarsRepository());
    usSignupCubit = _StubUsSignupCubit(
      familyAuthRepository,
      impactGroupsRepository,
    );

    GetIt.instance
      ..registerSingleton<SharedPreferences>(prefs)
      ..registerSingleton<AppConfig>(AppConfig())
      ..registerSingleton<PasswordSaveService>(passwordSaveService)
      ..registerSingleton<NetworkInfo>(networkInfo)
      ..registerSingleton<RequestHelper>(_FakeRequestHelper())
      ..registerSingleton<AvatarsCubit>(avatarsCubit)
      ..registerFactory<FamilyLoginCubit>(
        () => FamilyLoginCubit(familyAuthRepository),
      )
      ..registerFactory<EmailSignupCubit>(
        () => EmailSignupCubit(familyAuthRepository),
      )
      ..registerFactory<UsSignupCubit>(() => usSignupCubit)
      ..registerFactory<InternetConnectionCubit>(
        () => InternetConnectionCubit(networkInfo),
      );

    AnalyticsHelper.testCaptureOverride = (_, _) async {};

    authCubit = _StubAuthCubit(authRepository);
    registrationBloc = RegistrationBloc(
      authRepositoy: authRepository,
      authCubit: authCubit,
      getLocalTimezone: () async => 'Europe/Amsterdam',
    );
  });

  tearDown(() async {
    AnalyticsHelper.testCaptureOverride = null;
    if (!registrationBloc.isClosed) await registrationBloc.close();
    if (!authCubit.isClosed) await authCubit.close();
    if (!avatarsCubit.isClosed) await avatarsCubit.close();
    if (!usSignupCubit.isClosed) await usSignupCubit.close();
    authRepository.dispose();
    familyAuthRepository.dispose();
    await GetIt.instance.reset();
  });

  Widget wrapWithRouter({
    required Widget home,
    Map<String, WidgetBuilder> routes = const {},
  }) {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => home,
        ),
        for (final entry in routes.entries)
          GoRoute(
            path: '/${entry.key}',
            name: entry.key,
            builder: (context, _) => entry.value(context),
          ),
      ],
    );
    return AppThemeSwitcherWidget(
      builder: (_, themeData, {required isFamilyApp}) => MultiBlocProvider(
        providers: [
          BlocProvider<AuthCubit>.value(value: authCubit),
          BlocProvider<RegistrationBloc>.value(value: registrationBloc),
        ],
        child: MaterialApp.router(
          theme: themeData,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
  }

  group('LoginPage autofill lifecycle', () {
    testWidgets(
      'wraps email and password in cancel-on-dispose AutofillGroup and '
      'cancels when dismissed',
      (tester) async {
        setMobileViewport(tester);
        await tester.pumpWidget(
          wrapWithRouter(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () {
                    showModalBottomSheet<bool>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => const LoginPage(
                        email: 'user@givt.app',
                        isEmailEditable: false,
                      ),
                    );
                  },
                  child: const Text('Open Login'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Login'));
        await tester.pumpAndSettle();

        final group = tester.widget<AutofillGroup>(find.byType(AutofillGroup));
        expect(group.onDisposeAction, AutofillContextAction.cancel);

        final fields = tester.widgetList<TextField>(
          find.descendant(
            of: find.byType(AutofillGroup),
            matching: find.byType(TextField),
          ),
        );
        expect(fields.length, 2);
        expect(
          fields.first.autofillHints,
          [
            AutofillHints.username,
            AutofillHints.email,
            androidSaveSuppressionCredentialHint,
          ],
        );
        expect(
          fields.last.autofillHints,
          [
            AutofillHints.password,
            androidSaveSuppressionCredentialHint,
          ],
        );

        tester.testTextInput.log.clear();

        // Close sheet without logging in.
        Navigator.of(tester.element(find.byType(LoginPage))).pop();
        await tester.pumpAndSettle();

        final calls = _finishAutofillCalls(tester);
        expect(calls, isNotEmpty);
        expect(calls, everyElement(isFalse));
        expect(passwordSaveService.savedCredentials, isEmpty);
      },
    );

    testWidgets(
      'commits autofill context once on successful login and does not '
      'commit on failed login',
      (tester) async {
        setMobileViewport(tester);
        authCubit.nextLoginStatus = AuthStatus.twoAttemptsLeft;

        await tester.pumpWidget(
          wrapWithRouter(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () {
                    showModalBottomSheet<bool>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => const LoginPage(
                        email: 'user@givt.app',
                        isEmailEditable: true,
                      ),
                    );
                  },
                  child: const Text('Open Login'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Login'));
        await tester.pumpAndSettle();

        final passwordField = find.byType(TextField).last;
        await tester.enterText(passwordField, 'WrongPass1');
        await tester.pump();

        tester.testTextInput.log.clear();

        // Failed login should never commit.
        final submitButton = find.byType(FunButton).last;
        await tester.tap(submitButton);
        await tester.pumpAndSettle();

        expect(_finishAutofillCalls(tester), isEmpty);
        expect(passwordSaveService.savedCredentials, isEmpty);

        // Dismiss the wrong-credentials dialog.
        Navigator.of(tester.element(find.byType(WarningDialog))).pop();
        await tester.pumpAndSettle();

        // Successful login should commit once and not double-commit on pop.
        authCubit.nextLoginStatus = AuthStatus.authenticated;
        await tester.enterText(passwordField, 'RightPass1');
        await tester.pump();

        tester.testTextInput.log.clear();
        await tester.tap(submitButton);
        await tester.pumpAndSettle();

        final calls = _finishAutofillCalls(tester);
        expect(calls.where((save) => save).length, 1);
        expect(calls.first, isTrue);
        expect(
          passwordSaveService.savedCredentials,
          [(username: 'user@givt.app', password: 'RightPass1')],
        );
      },
    );

    testWidgets(
      'commits autofill context before AppRouter goNamed unmounts LoginPage '
      'on authenticated',
      (tester) async {
        setMobileViewport(tester);
        authCubit.nextLoginStatus = AuthStatus.authenticated;

        await tester.pumpWidget(
          wrapWithRouter(
            routes: {
              'home': (_) => const Scaffold(body: Text('Home')),
            },
            home: BlocListener<AuthCubit, AuthState>(
              listener: (context, state) {
                if (state.status == AuthStatus.authenticated) {
                  context.goNamed('home');
                }
              },
              child: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () {
                      showModalBottomSheet<bool>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => const LoginPage(
                          email: 'user@givt.app',
                          isEmailEditable: true,
                        ),
                      );
                    },
                    child: const Text('Open Login'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Login'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).last, 'RightPass1');
        await tester.pump();

        tester.testTextInput.log.clear();
        await tester.tap(find.byType(FunButton).last);
        await tester.pumpAndSettle();

        expect(find.text('Home'), findsOneWidget);
        expect(find.byType(LoginPage), findsNothing);

        final calls = _finishAutofillCalls(tester);
        expect(calls.where((save) => save).length, 1);
        expect(calls.first, isTrue);
        expect(
          passwordSaveService.savedCredentials,
          [(username: 'user@givt.app', password: 'RightPass1')],
        );
      },
    );

    testWidgets(
      'commits autofill context and pops even when session stream flips '
      'status to loading immediately after biometricCheck',
      (tester) async {
        setMobileViewport(tester);
        authCubit
          ..nextLoginStatus = AuthStatus.biometricCheck
          ..emitLoadingAfterSuccess = true;

        await tester.pumpWidget(
          wrapWithRouter(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () {
                    showModalBottomSheet<bool>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => const LoginPage(
                        email: 'user@givt.app',
                        isEmailEditable: true,
                      ),
                    );
                  },
                  child: const Text('Open Login'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Login'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).last, 'RightPass1');
        await tester.pump();

        tester.testTextInput.log.clear();
        await tester.tap(find.byType(FunButton).last);
        await tester.pumpAndSettle();

        expect(find.byType(LoginPage), findsNothing);
        final calls = _finishAutofillCalls(tester);
        expect(calls.where((save) => save).length, 1);
        expect(calls.first, isTrue);
        expect(
          passwordSaveService.savedCredentials,
          [(username: 'user@givt.app', password: 'RightPass1')],
        );
      },
    );
  });

  group('FamilyLoginSheet autofill lifecycle', () {
    testWidgets(
      'keeps AutofillGroup mounted across loading state and commits only on '
      'LoginSuccess',
      (tester) async {
        setMobileViewport(tester);
        final loginCompleter = Completer<void>();
        familyAuthRepository.loginHandler = (_, _) => loginCompleter.future;

        await tester.pumpWidget(
          wrapWithRouter(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () {
                    showModalBottomSheet<bool>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => FamilyLoginSheet(
                        email: 'parent@givt.app',
                        navigate: (_) async {},
                      ),
                    );
                  },
                  child: const Text('Open Family Login'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Family Login'));
        await tester.pumpAndSettle();

        final group = tester.widget<AutofillGroup>(find.byType(AutofillGroup));
        expect(group.onDisposeAction, AutofillContextAction.cancel);

        await tester.enterText(find.byType(TextField).last, 'Secret123');
        await tester.pump();

        final passwordStateBefore = tester.state<EditableTextState>(
          find.byType(EditableText).last,
        );

        tester.testTextInput.log.clear();

        // Start login -> enters loading state. AutofillGroup and fields must
        // stay mounted so the TextInputConnection remains active.
        await tester.tap(find.byType(FunButton).last);
        await tester.pump();

        expect(find.byType(AutofillGroup), findsOneWidget);
        expect(find.byType(EditableText), findsNWidgets(2));
        expect(
          identical(
            passwordStateBefore,
            tester.state<EditableTextState>(find.byType(EditableText).last),
          ),
          isTrue,
        );
        expect(_finishAutofillCalls(tester), isEmpty);
        expect(passwordSaveService.savedCredentials, isEmpty);

        // Complete login successfully -> commits once before pop.
        loginCompleter.complete();
        await tester.pumpAndSettle();

        final calls = _finishAutofillCalls(tester);
        expect(calls.where((save) => save).length, 1);
        expect(calls.first, isTrue);
        expect(
          passwordSaveService.savedCredentials,
          [(username: 'parent@givt.app', password: 'Secret123')],
        );
      },
    );

    testWidgets(
      'does not commit autofill context on failed family login',
      (tester) async {
        setMobileViewport(tester);
        familyAuthRepository.loginHandler = (_, _) async {
          throw Exception('TwoAttemptsLeft');
        };

        await tester.pumpWidget(
          wrapWithRouter(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () {
                    showModalBottomSheet<bool>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => FamilyLoginSheet(
                        email: 'parent@givt.app',
                        navigate: (_) async {},
                      ),
                    );
                  },
                  child: const Text('Open Family Login'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Family Login'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).last, 'WrongPass1');
        await tester.pump();

        tester.testTextInput.log.clear();
        await tester.tap(find.byType(FunButton).last);
        await tester.pumpAndSettle();

        expect(_finishAutofillCalls(tester), isEmpty);
        expect(passwordSaveService.savedCredentials, isEmpty);
      },
    );
  });

  group('EmailSignupPage autofill lifecycle', () {
    testWidgets(
      'wraps form in cancel-on-dispose AutofillGroup and cancels context on '
      'Continue',
      (tester) async {
        setMobileViewport(tester);

        final prefs = GetIt.instance<SharedPreferences>();
        await prefs.setString(
          UserExt.tag,
          jsonEncode(
            const UserExt(
              email: 'user@givt.app',
              guid: 'nl-guid',
              amountLimit: 499,
              country: 'NL',
            ).toJson(),
          ),
        );

        await tester.pumpWidget(
          wrapWithRouter(
            home: const EmailSignupPage(),
          ),
        );
        await tester.pumpAndSettle();

        final group = tester.widget<AutofillGroup>(find.byType(AutofillGroup));
        expect(group.onDisposeAction, AutofillContextAction.cancel);

        tester.testTextInput.log.clear();
        await tester.tap(find.byType(FunButton).last);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();

        final calls = _finishAutofillCalls(tester);
        expect(calls, contains(false));
        expect(calls, everyElement(isFalse));
      },
    );
  });

  group('SignUpPage autofill lifecycle', () {
    testWidgets(
      'uses cancel-on-dispose AutofillGroup, username-first hints, and '
      'commits once on valid submit',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          wrapWithRouter(
            home: const SignUpPage(email: 'newuser@givt.app'),
            routes: {
              'PERSONAL-INFO': (_) => const Scaffold(body: Text('Next')),
            },
          ),
        );
        await tester.pumpAndSettle();

        final group = tester.widget<AutofillGroup>(find.byType(AutofillGroup));
        expect(group.onDisposeAction, AutofillContextAction.cancel);

        final fields = tester
            .widgetList<TextField>(find.byType(TextField))
            .toList();
        expect(fields[0].autofillHints, [AutofillHints.givenName]);
        expect(fields[1].autofillHints, [AutofillHints.familyName]);
        expect(
          fields[2].autofillHints,
          [
            AutofillHints.username,
            AutofillHints.email,
            androidSaveSuppressionCredentialHint,
          ],
        );
        expect(
          fields[3].autofillHints,
          [
            AutofillHints.newPassword,
            androidSaveSuppressionCredentialHint,
          ],
        );

        // Invalid submit (empty password, unchecked terms) must NOT commit.
        tester.testTextInput.log.clear();
        await tester.tap(find.byType(FunButton).last);
        await tester.pump();
        expect(_finishAutofillCalls(tester), isEmpty);
        expect(passwordSaveService.savedCredentials, isEmpty);

        await tester.enterText(find.byType(TextField).at(0), 'Jane');
        await tester.enterText(find.byType(TextField).at(1), 'Doe');
        await tester.enterText(find.byType(TextField).at(3), 'Secret123');
        await tester.tap(find.byType(Checkbox));
        await tester.pump();

        tester.testTextInput.log.clear();
        await tester.tap(find.byType(FunButton).last);
        await tester.pumpAndSettle();

        final calls = _finishAutofillCalls(tester);
        expect(calls.where((save) => save).length, 1);
        // Backend registration happens on PersonalInfoPage, not SignUpPage.
        expect(passwordSaveService.savedCredentials, isEmpty);
      },
    );

    testWidgets(
      'cancels autofill context when SignUpPage is disposed without submit',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          wrapWithRouter(
            home: const SignUpPage(email: 'newuser@givt.app'),
          ),
        );
        await tester.pumpAndSettle();

        tester.testTextInput.log.clear();

        // Replace tree to dispose SignUpPage without submitting.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        final calls = _finishAutofillCalls(tester);
        expect(calls, isNotEmpty);
        expect(calls, everyElement(isFalse));
      },
    );
  });

  group('UsSignUpPage autofill lifecycle', () {
    testWidgets(
      'keeps cancel-on-dispose AutofillGroup mounted across loading state and '
      'commits once on redirect',
      (tester) async {
        setMobileViewport(tester);

        await tester.pumpWidget(
          wrapWithRouter(
            home: const UsSignUpPage(email: 'ususer@givt.app'),
            routes: {
              'US-PERMIT-BIOMETRIC-US': (_) =>
                  const Scaffold(body: Text('Biometric')),
            },
          ),
        );
        await tester.pumpAndSettle();

        final group = tester.widget<AutofillGroup>(find.byType(AutofillGroup));
        expect(group.onDisposeAction, AutofillContextAction.cancel);

        final fields = tester
            .widgetList<TextField>(find.byType(TextField))
            .toList();
        expect(fields[0].autofillHints, [AutofillHints.givenName]);
        expect(fields[1].autofillHints, [AutofillHints.familyName]);
        expect(fields[2].autofillHints, [AutofillHints.telephoneNumber]);
        expect(
          fields[3].autofillHints,
          [
            AutofillHints.username,
            AutofillHints.email,
            androidSaveSuppressionCredentialHint,
          ],
        );
        expect(
          fields[4].autofillHints,
          [
            AutofillHints.newPassword,
            androidSaveSuppressionCredentialHint,
          ],
        );

        await tester.enterText(find.byType(TextField).at(0), 'Jane');
        await tester.enterText(find.byType(TextField).at(1), 'Doe');
        await tester.enterText(find.byType(TextField).at(2), '2025550123');
        await tester.enterText(find.byType(TextField).at(4), 'Secret123');
        await tester.tap(find.byType(Checkbox));
        await tester.pump();

        final passwordStateBefore = tester.state<EditableTextState>(
          find.byType(EditableText).at(4),
        );

        tester.testTextInput.log.clear();

        // Tap register -> cubit enters loading state without unmounting fields
        // or committing.
        await tester.tap(find.byType(FunButton).last);
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byType(AutofillGroup), findsOneWidget);
        expect(find.byType(EditableText), findsNWidgets(5));
        expect(
          identical(
            passwordStateBefore,
            tester.state<EditableTextState>(find.byType(EditableText).at(4)),
          ),
          isTrue,
        );
        expect(_finishAutofillCalls(tester), isEmpty);
        expect(passwordSaveService.savedCredentials, isEmpty);

        // Complete registration -> commits once on redirect.
        usSignupCubit.completeRegistration();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('Biometric'), findsOneWidget);
        final calls = _finishAutofillCalls(tester);
        expect(calls.where((save) => save).length, 1);
        expect(
          passwordSaveService.savedCredentials,
          [(username: 'ususer@givt.app', password: 'Secret123')],
        );
      },
    );

    testWidgets(
      'saves password via Credential Manager on UsSignupRedirectToHome',
      (tester) async {
        setMobileViewport(tester);
        usSignupCubit.nextCustom = const UsSignupRedirectToHome();

        await tester.pumpWidget(
          wrapWithRouter(
            home: const UsSignUpPage(email: 'ususer@givt.app'),
            routes: {
              'US-PERMIT-BIOMETRIC-US': (_) =>
                  const Scaffold(body: Text('Biometric')),
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).at(0), 'Jane');
        await tester.enterText(find.byType(TextField).at(1), 'Doe');
        await tester.enterText(find.byType(TextField).at(2), '2025550123');
        await tester.enterText(find.byType(TextField).at(4), 'Secret123');
        await tester.tap(find.byType(Checkbox));
        await tester.pump();

        await tester.tap(find.byType(FunButton).last);
        await tester.pump(const Duration(milliseconds: 50));
        expect(passwordSaveService.savedCredentials, isEmpty);

        usSignupCubit.completeRegistration();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('Biometric'), findsOneWidget);
        expect(
          passwordSaveService.savedCredentials,
          [(username: 'ususer@givt.app', password: 'Secret123')],
        );
      },
    );
  });

  group('PersonalInfoPage autofill lifecycle', () {
    testWidgets(
      'wraps form in cancel-on-dispose AutofillGroup, passes null hints on '
      'bank fields, and commits only on mandate transition',
      (tester) async {
        setMobileViewport(tester);

        authCubit.emit(
          authCubit.state.copyWith(
            status: AuthStatus.authenticated,
            user: const UserExt(
              email: 'nl@givt.app',
              guid: 'nl-guid',
              amountLimit: 499,
              country: 'NL',
            ),
          ),
        );

        await tester.pumpWidget(
          wrapWithRouter(
            home: const PersonalInfoPage(),
            routes: {
              'SEPA-MANDATE-EXPLANATION': (_) =>
                  const Scaffold(body: Text('SEPA')),
            },
          ),
        );
        await tester.pumpAndSettle();

        final group = tester.widget<AutofillGroup>(find.byType(AutofillGroup));
        expect(group.onDisposeAction, AutofillContextAction.cancel);

        // Bank detail field (IBAN for NL) should have null autofillHints,
        // not an empty list.
        final fields = tester
            .widgetList<TextField>(find.byType(TextField))
            .toList();
        expect(fields.any((field) => field.autofillHints == null), isTrue);
        expect(
          fields.any(
            (field) =>
                field.autofillHints != null && field.autofillHints!.isEmpty,
          ),
          isFalse,
        );

        // Invalid tap on Next must not commit autofill context or save.
        tester.testTextInput.log.clear();
        await tester.tap(find.byType(FunButton).last);
        await tester.pump();
        expect(_finishAutofillCalls(tester), isEmpty);
        expect(passwordSaveService.savedCredentials, isEmpty);

        // Backend registration failure must not save.
        registrationBloc.emit(
          registrationBloc.state.copyWith(
            status: RegistrationStatus.failure,
            email: 'nl@givt.app',
            password: 'Secret123',
          ),
        );
        await tester.pump();
        expect(_finishAutofillCalls(tester), isEmpty);
        expect(passwordSaveService.savedCredentials, isEmpty);

        // Transitioning RegistrationBloc to sepaMandateExplanation commits
        // once and triggers Credential Manager save with state email/password.
        registrationBloc.emit(
          registrationBloc.state.copyWith(
            status: RegistrationStatus.sepaMandateExplanation,
            email: 'nl@givt.app',
            password: 'Secret123',
          ),
        );
        await tester.pumpAndSettle();

        final calls = _finishAutofillCalls(tester);
        expect(calls.where((save) => save).length, 1);
        expect(
          passwordSaveService.savedCredentials,
          [(username: 'nl@givt.app', password: 'Secret123')],
        );
      },
    );
  });

  group('Android Credential Manager password save', () {
    test('credentialAutofillHints appends saveSuppressionCredential on Android '
        'and omits it on iOS', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      expect(
        credentialAutofillHints(const [AutofillHints.password]),
        [AutofillHints.password, androidSaveSuppressionCredentialHint],
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(
        credentialAutofillHints(const [AutofillHints.password]),
        [AutofillHints.password],
      );
    });

    test(
      'MethodChannelPasswordSaveService maps statuses, trims username, '
      'and handles errors without throwing',
      () async {
        const channel = MethodChannel('net.givtapp/credentials_test');
        final recordedCalls = <MethodCall>[];
        Object? nextResponse = 'saved';

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              recordedCalls.add(call);
              if (nextResponse is Exception) {
                throw nextResponse;
              }
              return nextResponse;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
          debugDefaultTargetPlatformOverride = null;
        });

        final logs = <({String message, bool isWarning})>[];
        final service = MethodChannelPasswordSaveService(
          channel: channel,
          logger: (message, {isWarning = false}) =>
              logs.add((message: message, isWarning: isWarning)),
        );

        debugDefaultTargetPlatformOverride = TargetPlatform.android;

        expect(
          await service.savePassword(
            username: '  user@givt.app ',
            password: 'Secret123',
          ),
          PasswordSaveResult.saved,
        );
        expect(recordedCalls.length, 1);
        expect(recordedCalls.first.method, 'savePassword');
        expect(recordedCalls.first.arguments, {
          'username': 'user@givt.app',
          'password': 'Secret123',
        });

        nextResponse = 'cancelled';
        expect(
          await service.savePassword(
            username: 'user@givt.app',
            password: 'Secret123',
          ),
          PasswordSaveResult.cancelled,
        );

        nextResponse = 'no_provider';
        expect(
          await service.savePassword(
            username: 'user@givt.app',
            password: 'Secret123',
          ),
          PasswordSaveResult.noProvider,
        );

        nextResponse = PlatformException(code: 'ERR');
        expect(
          await service.savePassword(
            username: 'user@givt.app',
            password: 'Secret123',
          ),
          PasswordSaveResult.error,
        );

        nextResponse = MissingPluginException();
        expect(
          await service.savePassword(
            username: 'user@givt.app',
            password: 'Secret123',
          ),
          PasswordSaveResult.unsupported,
        );
        expect(
          logs.last,
          (
            message:
                'Android Credential Manager channel not registered '
                '(MissingPluginException)',
            isWarning: true,
          ),
        );

        // Blank credentials are rejected without invoking platform channel.
        final callsBeforeBlank = recordedCalls.length;
        expect(
          await service.savePassword(username: '   ', password: 'Secret123'),
          PasswordSaveResult.error,
        );
        expect(
          await service.savePassword(username: 'user@givt.app', password: ''),
          PasswordSaveResult.error,
        );
        expect(recordedCalls.length, callsBeforeBlank);

        // Non-Android platforms are a no-op.
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        nextResponse = 'saved';
        expect(
          await service.savePassword(
            username: 'user@givt.app',
            password: 'Secret123',
          ),
          PasswordSaveResult.unsupported,
        );
        expect(recordedCalls.length, callsBeforeBlank);
        expect(logs, isNotEmpty);
      },
    );
  });

  group('FamilyMemberForm autofill hints', () {
    testWidgets(
      'does not attach login autofillHints to adult invite email field',
      (tester) async {
        final formKey = GlobalKey<FormState>();
        final nameController = TextEditingController();
        final emailController = TextEditingController();
        final ageController = TextEditingController();
        addTearDown(() {
          nameController.dispose();
          emailController.dispose();
          ageController.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: const FamilyAppTheme().toThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(
                child: FamilyMemberForm(
                  formKey: formKey,
                  nameController: nameController,
                  emailController: emailController,
                  ageController: ageController,
                  selectedIndex: 1, // Adult tab
                  allowanceAmount: 0,
                  onAmountChanged: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final fields = tester
            .widgetList<TextField>(find.byType(TextField))
            .toList();
        expect(fields.length, 2);
        expect(fields.last.autofillHints, isNull);
      },
    );
  });
}

class _StubAuthCubit extends AuthCubit {
  _StubAuthCubit(super.authRepositoy);

  AuthStatus nextLoginStatus = AuthStatus.authenticated;
  bool emitLoadingAfterSuccess = false;

  @override
  Future<void> login({
    required String email,
    required String password,
    Future<void> Function(BuildContext context)? navigate,
    VoidCallback? onCredentialsVerified,
  }) async {
    emit(state.copyWith(status: AuthStatus.loading));
    if (nextLoginStatus == AuthStatus.authenticated ||
        nextLoginStatus == AuthStatus.biometricCheck) {
      onCredentialsVerified?.call();
    }
    emit(state.copyWith(status: nextLoginStatus));
    if (emitLoadingAfterSuccess) {
      emit(state.copyWith(status: AuthStatus.loading));
    }
  }

  @override
  Future<void> register({
    required Country country,
    required String email,
    required String locale,
  }) async {
    // No-op for testing EmailSignupPage autofill cancellation on Continue.
  }
}

class _FakeRequestHelper extends Fake implements RequestHelper {
  @override
  String country = 'NL';

  @override
  void updateApiUrl(String url) {}
}

class _FakeNetworkInfo extends Fake implements NetworkInfo {
  @override
  bool get isConnected => true;

  @override
  Stream<bool> hasInternetConnectionStream() => const Stream<bool>.empty();
}

class _FakeAuthRepository extends Fake implements AuthRepository {
  final _sessionController = StreamController<bool>.broadcast();

  void dispose() {
    _sessionController.close();
  }

  @override
  Stream<bool> hasSessionStream() => _sessionController.stream;

  @override
  void setHasSessionInitialValue(bool value) {}

  @override
  void updateSessionStream(bool value) {}
}

class _FakeAvatarsRepository with AvatarsRepository {
  @override
  Future<List<Avatar>> fetchAvatars() async => List.generate(
    10,
    (index) => Avatar(fileName: 'Hero${index + 1}.svg'),
  );
}

class _FakeImpactGroupsRepository extends Fake
    implements ImpactGroupsRepository {}

class _StubUsSignupCubit extends UsSignupCubit {
  _StubUsSignupCubit(super.authRepository, super.impactGroupsRepository);

  Completer<void>? _pendingSave;
  UsSignupCustom nextCustom = const UsSignupRedirectToAddMembers();

  @override
  Future<void> init() async {
    emitData(
      const UserExt(
        email: 'ususer@givt.app',
        guid: 'test-guid',
        amountLimit: 4999,
        country: 'US',
      ),
    );
  }

  @override
  Future<void> savePersonalInfo({
    required String email,
    required String password,
    required String firstName,
    required String lastName,
    required String country,
    required String phoneNumber,
    required String appLanguage,
    required String countryCode,
    required String profilePicture,
  }) async {
    emitLoading();
    _pendingSave = Completer<void>();
    await _pendingSave!.future;
    emitCustom(nextCustom);
  }

  void completeRegistration() {
    _pendingSave?.complete();
  }
}

class _FakePasswordSaveService extends PasswordSaveService {
  final savedCredentials = <({String username, String password})>[];

  @override
  Future<PasswordSaveResult> savePassword({
    required String username,
    required String password,
  }) async {
    savedCredentials.add((username: username, password: password));
    return PasswordSaveResult.saved;
  }
}

class _FakeFamilyAuthRepository extends Fake implements FamilyAuthRepository {
  Future<void> Function(String email, String password)? loginHandler;

  void dispose() {}

  @override
  Future<void> login(String email, String password) async {
    if (loginHandler != null) {
      await loginHandler!(email, password);
    }
  }

  @override
  Future<void> updateNotificationId() async {}

  @override
  UserExt? getCurrentUser() => const UserExt(
    email: 'parent@givt.app',
    guid: 'parent-guid',
    amountLimit: 499,
  );
}
