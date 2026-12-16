import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/app/injection/injection.dart';
import 'package:givt_app/core/config/app_config.dart';
import 'package:givt_app/core/enums/country.dart';
import 'package:givt_app/features/amount_presets/models/user_presets.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/auth/models/session.dart';
import 'package:givt_app/features/auth/repositories/auth_repository.dart';
import 'package:givt_app/features/auth/widgets/terms_and_conditions_dialog.dart';
import 'package:givt_app/features/email_signup/cubit/email_signup_cubit.dart';
import 'package:givt_app/features/family/features/auth/data/family_auth_repository.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';
import 'package:givt_app/shared/bloc/infra/infra_cubit.dart';
import 'package:givt_app/shared/dialogs/faq_bottom_sheet.dart';
import 'package:givt_app/shared/dialogs/fun_faq_bottom_sheet.dart';
import 'package:givt_app/shared/models/models.dart';
import 'package:givt_app/shared/repositories/infra_repository.dart';
import 'package:givt_app/shared/widgets/about_givt_bottom_sheet.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthRepository with AuthRepository {
  final _sessionController = StreamController<bool>.broadcast();

  @override
  Stream<bool> hasSessionStream() => _sessionController.stream;

  Future<void> dispose() => _sessionController.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeInfraRepository with InfraRepository {
  @override
  Future<bool> contactSupport({
    required String guid,
    required String message,
    String? subject,
  }) async => true;

  @override
  Future<AppUpdate?> checkAppUpdate({
    required String buildNumber,
    required String platform,
  }) async => null;
}

class _FakeFamilyAuthRepository implements FamilyAuthRepository {
  @override
  Stream<UserExt?> authenticatedUserStream() => const Stream.empty();

  @override
  Future<String> checkEmail({required String email}) async => '';

  @override
  Future<void> checkUserExt({required String email}) async {}

  @override
  UserExt? getCurrentUser() => null;

  @override
  bool hasUserStartedRegistration() => false;

  @override
  Future<void> initAuth() async {}

  @override
  Future<(UserExt, Session, UserPresets)?> isAuthenticated() async => null;

  @override
  Future<void> login(String email, String password) async {}

  @override
  Future<bool> logout() async => true;

  @override
  void onRegistrationCancelled() {}

  @override
  Future<void> onRegistrationFinished() async {}

  @override
  void onRegistrationStarted() {}

  @override
  Future<void> refreshUser() async {}

  @override
  Stream<void> refreshTokenFailedStream() => const Stream.empty();

  @override
  Future<Session> refreshToken() async => Session(
    email: '',
    userGUID: '',
    accessToken: '',
    refreshToken: '',
    expires: '',
    expiresIn: 0,
    isLoggedIn: false,
  );

  @override
  Future<void> registerUser({
    required TempUser tempUser,
    required bool isNewUser,
  }) async {}

  @override
  Stream<void> registrationFinishedStream() => const Stream.empty();

  @override
  Session getStoredSession() => Session(
    email: '',
    userGUID: '',
    accessToken: '',
    refreshToken: '',
    expires: '',
    expiresIn: 0,
    isLoggedIn: false,
  );

  @override
  Future<bool> updateUser({
    required String guid,
    required Map<String, dynamic> newUserExt,
  }) async => true;

  @override
  Future<bool> updateUserExt(Map<String, dynamic> newUserExt) async => true;

  @override
  Future<void> updateNotificationId() async {}

  @override
  Future<UserExt> fetchUserExtension(String guid) async =>
      const UserExt(email: '', guid: '', amountLimit: 0);

  @override
  Future<void> updateNumber(String number) async {}

  @override
  Future<void> updateEmail(String email) async {}
}

class _TestAuthCubit extends AuthCubit {
  _TestAuthCubit(super.repository);

  void setUserCountry(String countryCode) {
    emit(
      state.copyWith(
        status: AuthStatus.authenticated,
        user: UserExt(
          email: 'user@givt.app',
          guid: 'test-guid',
          amountLimit: 100,
          country: countryCode,
        ),
      ),
    );
  }
}

void main() {
  const newAddress = '3807 S Peoria Ave Suite B PMB 1001, Tulsa, OK 74105';
  const expectedTermsSection = 'Givt Inc. located at\n $newAddress.';
  const legacyAddressTokens = <String>['12 N Cheyenne', '74103', 'Woodward'];
  const fullUsTermsLocales = <Locale>[
    Locale('en'),
    Locale('en', 'US'),
    Locale('es'),
    Locale('es', '419'),
  ];

  late _FakeAuthRepository authRepository;
  late _TestAuthCubit authCubit;
  late InfraCubit infraCubit;
  final createdEmailSignupCubits = <EmailSignupCubit>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    getIt<AppConfig>().packageInfo = await PackageInfo.fromPlatform();

    authRepository = _FakeAuthRepository();
    authCubit = _TestAuthCubit(authRepository);
    infraCubit = InfraCubit(_FakeInfraRepository(), getIt<AppConfig>());

    if (getIt.isRegistered<EmailSignupCubit>()) {
      await getIt.unregister<EmailSignupCubit>();
    }
    getIt.registerFactory<EmailSignupCubit>(() {
      final cubit = EmailSignupCubit(_FakeFamilyAuthRepository());
      createdEmailSignupCubits.add(cubit);
      return cubit;
    });
  });

  tearDown(() async {
    if (getIt.isRegistered<EmailSignupCubit>()) {
      await getIt.unregister<EmailSignupCubit>();
    }
    for (final cubit in createdEmailSignupCubits) {
      await cubit.close();
    }
    createdEmailSignupCubits.clear();
    await infraCubit.close();
    await authCubit.close();
    await authRepository.dispose();
  });

  Future<void> pumpSheet(
    WidgetTester tester, {
    required Locale locale,
    required Widget child,
  }) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AuthCubit>.value(value: authCubit),
          BlocProvider<InfraCubit>.value(value: infraCubit),
        ],
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> renderedStrings(WidgetTester tester) {
    return tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data)
        .whereType<String>()
        .toList();
  }

  void expectNoLegacyAddresses(List<String> texts, {bool check3343 = false}) {
    for (final text in texts) {
      for (final legacy in legacyAddressTokens) {
        expect(text, isNot(contains(legacy)));
      }
      if (check3343) {
        expect(text, isNot(contains('3343')));
      }
    }
  }

  group('AboutGivtBottomSheet', () {
    testWidgets(
      'displays the Peoria address for US users across all 6 locales',
      (tester) async {
        authCubit.setUserCountry(Country.us.countryCode);

        for (final locale in AppLocalizations.supportedLocales) {
          await pumpSheet(
            tester,
            locale: locale,
            child: AboutGivtBottomSheet(key: ValueKey('about-us-$locale')),
          );

          final texts = renderedStrings(tester);
          expect(
            texts.any((text) => text.contains(newAddress)),
            isTrue,
            reason: 'Expected Peoria address for $locale',
          );
          expectNoLegacyAddresses(texts);
        }
      },
    );

    testWidgets(
      'renders EU and UK addresses instead of US address for NL and GB users',
      (tester) async {
        authCubit.setUserCountry(Country.nl.countryCode);
        await pumpSheet(
          tester,
          locale: const Locale('en'),
          child: const AboutGivtBottomSheet(key: ValueKey('about-nl')),
        );
        var texts = renderedStrings(tester);
        expect(texts.any((text) => text.contains('Lelystad')), isTrue);
        expect(texts.any((text) => text.contains(newAddress)), isFalse);

        authCubit.setUserCountry(Country.gb.countryCode);
        await pumpSheet(
          tester,
          locale: const Locale('en'),
          child: const AboutGivtBottomSheet(key: ValueKey('about-gb')),
        );
        texts = renderedStrings(tester);
        expect(texts.any((text) => text.contains('Birmingham')), isTrue);
        expect(texts.any((text) => text.contains(newAddress)), isFalse);
      },
    );
  });

  group('FAQBottomSheet', () {
    testWidgets(
      'displays US Terms §13.7 Peoria address in en, en_US, es, and es_419',
      (tester) async {
        authCubit.setUserCountry(Country.us.countryCode);

        for (final locale in fullUsTermsLocales) {
          final locals = lookupAppLocalizations(locale);
          await pumpSheet(
            tester,
            locale: locale,
            child: FAQBottomSheet(key: ValueKey('faq-us-$locale')),
          );

          final termsTile = find.text(locals.termsTitle);
          await tester.ensureVisible(termsTile);
          await tester.tap(termsTile);
          await tester.pumpAndSettle();

          final texts = renderedStrings(tester);
          expect(
            texts.any((text) => text.contains(expectedTermsSection)),
            isTrue,
            reason: 'Expected updated §13.7 in FAQBottomSheet for $locale',
          );
          expectNoLegacyAddresses(texts, check3343: true);
        }
      },
    );
  });

  group('FunFAQBottomSheet', () {
    testWidgets(
      'displays US Terms §13.7 Peoria address in en, en_US, es, and es_419',
      (tester) async {
        authCubit.setUserCountry(Country.us.countryCode);

        for (final locale in fullUsTermsLocales) {
          final locals = lookupAppLocalizations(locale);
          await pumpSheet(
            tester,
            locale: locale,
            child: FunFAQBottomSheet(key: ValueKey('fun-faq-us-$locale')),
          );

          final termsTile = find.text(locals.termsTitle);
          await tester.ensureVisible(termsTile);
          await tester.tap(termsTile);
          await tester.pumpAndSettle();

          final texts = renderedStrings(tester);
          expect(
            texts.any((text) => text.contains(expectedTermsSection)),
            isTrue,
            reason: 'Expected updated §13.7 in FunFAQBottomSheet for $locale',
          );
          expectNoLegacyAddresses(texts, check3343: true);
        }
      },
    );
  });

  group('TermsAndConditionsDialog', () {
    testWidgets(
      'displays US Terms §13.7 Peoria address in en, en_US, es, and es_419',
      (tester) async {
        for (final locale in fullUsTermsLocales) {
          final locals = lookupAppLocalizations(locale);
          await pumpSheet(
            tester,
            locale: locale,
            child: TermsAndConditionsDialog(
              key: ValueKey('terms-us-$locale'),
              content: locals.termsText,
              overrideCountryIso: Country.us.countryCode,
            ),
          );

          final texts = renderedStrings(tester);
          expect(
            texts.any((text) => text.contains(expectedTermsSection)),
            isTrue,
            reason:
                'Expected updated §13.7 in TermsAndConditionsDialog '
                'for $locale',
          );
          expectNoLegacyAddresses(texts, check3343: true);
        }
      },
    );

    testWidgets('keeps EU terms when overrideCountryIso is NL', (tester) async {
      final locals = lookupAppLocalizations(const Locale('en'));
      await pumpSheet(
        tester,
        locale: const Locale('en'),
        child: TermsAndConditionsDialog(
          content: locals.termsText,
          overrideCountryIso: Country.nl.countryCode,
        ),
      );

      final texts = renderedStrings(tester);
      expect(texts.any((text) => text.contains('Givt B.V.')), isTrue);
      expect(texts.any((text) => text.contains(newAddress)), isFalse);
    });
  });
}
