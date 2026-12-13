import 'dart:async';
import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:givt_app/app/routes/routes.dart';
import 'package:givt_app/core/config/app_config.dart';
import 'package:givt_app/core/network/network_info.dart';
import 'package:givt_app/features/amount_presets/models/models.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/auth/models/session.dart';
import 'package:givt_app/features/auth/repositories/auth_repository.dart';
import 'package:givt_app/features/donation_overview/models/donation_item.dart';
import 'package:givt_app/features/donation_overview/models/donation_status.dart';
import 'package:givt_app/features/donation_overview/repositories/donation_overview_repository.dart';
import 'package:givt_app/features/email_signup/cubit/email_signup_cubit.dart';
import 'package:givt_app/features/email_signup/presentation/pages/email_signup_page.dart';
import 'package:givt_app/features/family/features/auth/data/family_auth_repository.dart';
import 'package:givt_app/features/internet_connection/internet_connection_cubit.dart';
import 'package:givt_app/features/permit_biometric/cubit/permit_biometric_cubit.dart';
import 'package:givt_app/features/permit_biometric/models/permit_biometric_request.dart';
import 'package:givt_app/features/permit_biometric/pages/permit_biometric_page.dart';
import 'package:givt_app/features/registration/bloc/registration_bloc.dart';
import 'package:givt_app/features/registration/cubit/gift_aid_registration_cubit.dart';
import 'package:givt_app/features/registration/pages/gift_aid_registration_page.dart';
import 'package:givt_app/features/registration/pages/mandate_explanation_page.dart';
import 'package:givt_app/features/registration/pages/personal_info_page.dart';
import 'package:givt_app/features/registration/pages/registration_account_setup_page.dart';
import 'package:givt_app/features/registration/pages/registration_completed_page.dart';
import 'package:givt_app/features/registration/pages/registration_payment_confirm_page.dart';
import 'package:givt_app/features/registration/pages/sign_mandate_page.dart';
import 'package:givt_app/features/registration/pages/signup_page.dart';
import 'package:givt_app/features/review_donations/cubit/review_donations_cubit.dart';
import 'package:givt_app/features/review_donations/pages/donations_processed_success_page.dart';
import 'package:givt_app/features/review_donations/pages/review_donations_page.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';
import 'package:givt_app/shared/design_system/design_system.dart';
import 'package:givt_app/shared/models/stripe_response.dart';
import 'package:givt_app/shared/models/temp_user.dart';
import 'package:givt_app/shared/models/user_ext.dart';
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
  late _FakeFamilyAuthRepository familyAuthRepository;
  late _FakeDonationOverviewRepository donationRepository;
  late _FakeNetworkInfo networkInfo;
  late AuthCubit authCubit;
  late RegistrationBloc registrationBloc;
  late List<_CapturedEvent> captured;

  const ukUser = UserExt(
    email: 'uk@givt.app',
    guid: 'uk-guid',
    amountLimit: 499,
    country: 'GB',
    firstName: 'Jane',
    lastName: 'Doe',
    sortCode: '123456',
    accountNumber: '12345678',
  );

  const nlUser = UserExt(
    email: 'nl@givt.app',
    guid: 'nl-guid',
    amountLimit: 499,
    country: 'NL',
    firstName: 'Jan',
    lastName: 'Jansen',
    iban: 'NL8610000000124300013',
  );

  const usUser = UserExt(
    email: 'us@givt.app',
    guid: 'us-guid',
    amountLimit: 4999,
    country: 'US',
    firstName: 'Sam',
    lastName: 'Smith',
    phoneNumber: '+12025550123',
    tempUser: true,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await GetIt.instance.reset();
    final prefs = await SharedPreferences.getInstance();
    GetIt.instance
      ..registerSingleton<SharedPreferences>(prefs)
      ..registerSingleton<AppConfig>(AppConfig());

    captured = [];
    AnalyticsHelper.testCaptureOverride = (name, props) async {
      captured.add(_CapturedEvent(name: name, properties: props));
    };

    authRepository = _FakeAuthRepository();
    familyAuthRepository = _FakeFamilyAuthRepository();
    donationRepository = _FakeDonationOverviewRepository();
    networkInfo = _FakeNetworkInfo();

    GetIt.instance
      ..registerFactory<EmailSignupCubit>(
        () => EmailSignupCubit(familyAuthRepository),
      )
      ..registerFactory<InternetConnectionCubit>(
        () => InternetConnectionCubit(networkInfo),
      )
      ..registerFactory<ReviewDonationsCubit>(
        () => ReviewDonationsCubit(donationRepository),
      );

    authCubit = AuthCubit(authRepository);
    registrationBloc = RegistrationBloc(
      authRepositoy: authRepository,
      authCubit: authCubit,
      getLocalTimezone: () async => 'Europe/London',
    );
  });

  tearDown(() async {
    AnalyticsHelper.testCaptureOverride = null;
    await registrationBloc.close();
    await authCubit.close();
    authRepository.dispose();
    networkInfo.dispose();
    donationRepository.dispose();
    await GetIt.instance.reset();
  });

  void setUser(UserExt user) {
    authCubit.emit(
      authCubit.state.copyWith(
        status: AuthStatus.authenticated,
        user: user,
      ),
    );
  }

  Widget wrapHome(Widget child) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthCubit>.value(value: authCubit),
        BlocProvider<RegistrationBloc>.value(value: registrationBloc),
      ],
      child: MaterialApp(
        theme: const FamilyAppTheme().toThemeData(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: child,
      ),
    );
  }

  Widget wrapRouter(GoRouter router) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthCubit>.value(value: authCubit),
        BlocProvider<RegistrationBloc>.value(value: registrationBloc),
      ],
      child: MaterialApp.router(
        theme: const FamilyAppTheme().toThemeData(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    );
  }

  Finder textFieldByHint(String hint) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.hintText == hint,
  );

  List<_CapturedEvent> eventsNamed(String name) =>
      captured.where((e) => e.name == name).toList();

  void setPhoneViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> tapField(WidgetTester tester, String hint) async {
    final finder = textFieldByHint(hint);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pump();
  }

  testWidgets(
    'nested GoRouter routes only fire registration_step_viewed for the '
    'active top route',
    (tester) async {
      setPhoneViewport(tester);
      setUser(ukUser);
      final router = GoRouter(
        initialLocation:
            '/${Pages.sepaMandateExplanation.path}/'
            '${Pages.bacsMandateExplanation.path}',
        routes: [
          GoRoute(
            path: '/',
            name: Pages.home.name,
            builder: (_, _) => const SizedBox.shrink(),
          ),
          GoRoute(
            path: '/${Pages.sepaMandateExplanation.path}',
            name: Pages.sepaMandateExplanation.name,
            builder: (_, _) => const MandateExplanationPage(),
            routes: [
              GoRoute(
                path: Pages.signSepaMandate.path,
                name: Pages.signSepaMandate.name,
                builder: (_, _) => const SignMandatePage(),
              ),
              GoRoute(
                path: Pages.bacsMandateExplanation.path,
                name: Pages.bacsMandateExplanation.name,
                builder: (_, _) => const BacsExplanationPage(),
                routes: [
                  GoRoute(
                    path: Pages.signBacsMandate.path,
                    name: Pages.signBacsMandate.name,
                    builder: (_, _) => const SignMandatePage(),
                  ),
                  GoRoute(
                    path: Pages.giftAid.path,
                    name: Pages.giftAid.name,
                    builder: (context, _) => GiftAidRegistrationPage(
                      cubit: GiftAidRegistrationCubit(
                        context.read<AuthCubit>(),
                        authRepository,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(wrapRouter(router));
      await tester.pumpAndSettle();

      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'bacs_mandate_explanation',
            'country': 'GB',
          },
        ),
      ]);

      captured.clear();
      router.goNamed(Pages.giftAid.name);
      await tester.pumpAndSettle();

      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'gift_aid',
            'country': 'GB',
          },
        ),
      ]);
    },
  );

  testWidgets(
    'mounting nested child routes directly suppresses obscured parent '
    'registration_step_viewed events',
    (tester) async {
      setPhoneViewport(tester);
      setUser(ukUser);
      registrationBloc.add(const RegistrationInit());

      final giftAidRouter = GoRouter(
        initialLocation:
            '/${Pages.sepaMandateExplanation.path}/'
            '${Pages.bacsMandateExplanation.path}/'
            '${Pages.giftAid.path}',
        routes: [
          GoRoute(
            path: '/',
            name: Pages.home.name,
            builder: (_, _) => const SizedBox.shrink(),
          ),
          GoRoute(
            path: '/${Pages.sepaMandateExplanation.path}',
            name: Pages.sepaMandateExplanation.name,
            builder: (_, _) => const MandateExplanationPage(),
            routes: [
              GoRoute(
                path: Pages.bacsMandateExplanation.path,
                name: Pages.bacsMandateExplanation.name,
                builder: (_, _) => const BacsExplanationPage(),
                routes: [
                  GoRoute(
                    path: Pages.giftAid.path,
                    name: Pages.giftAid.name,
                    builder: (context, _) => GiftAidRegistrationPage(
                      cubit: GiftAidRegistrationCubit(
                        context.read<AuthCubit>(),
                        authRepository,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      addTearDown(giftAidRouter.dispose);

      await tester.pumpWidget(wrapRouter(giftAidRouter));
      await tester.pumpAndSettle();

      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'gift_aid',
            'country': 'GB',
          },
        ),
      ]);

      captured.clear();
      final personalInfoRouter = GoRouter(
        initialLocation:
            '/${Pages.registration.path}/${Pages.personalInfo.path}',
        routes: [
          GoRoute(
            path: '/',
            name: Pages.home.name,
            builder: (_, _) => const SizedBox.shrink(),
          ),
          GoRoute(
            path: '/${Pages.registration.path}',
            name: Pages.registration.name,
            builder: (_, _) => const SignUpPage(email: 'uk@givt.app'),
            routes: [
              GoRoute(
                path: Pages.personalInfo.path,
                name: Pages.personalInfo.name,
                builder: (_, _) => const PersonalInfoPage(),
              ),
            ],
          ),
        ],
      );
      addTearDown(personalInfoRouter.dispose);

      await tester.pumpWidget(wrapRouter(personalInfoRouter));
      await tester.pumpAndSettle();

      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'personal_info',
            'country': 'GB',
          },
        ),
      ]);
    },
  );

  testWidgets(
    'PersonalInfoPage UK logs client validation errors on blur and disabled '
    'continue tap without firing on keystrokes or continue_clicked',
    (tester) async {
      setPhoneViewport(tester);
      setUser(ukUser);

      await tester.pumpWidget(wrapHome(const PersonalInfoPage()));
      await tester.pumpAndSettle();

      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'personal_info',
            'country': 'GB',
          },
        ),
      ]);

      final locals = AppLocalizations.of(
        tester.element(find.byType(PersonalInfoPage)),
      );
      captured.clear();

      // Valid sort code produces no validation errors on typing or blur.
      await tester.enterText(
        textFieldByHint(locals.sortCodePlaceholder),
        '123456',
      );
      await tester.pump();
      await tapField(tester, locals.city);
      expect(eventsNamed('registration_validation_error'), isEmpty);

      // Invalid sort code fires only on blur, never on typing, and dedups.
      await tester.enterText(textFieldByHint(locals.sortCodePlaceholder), '1');
      await tester.pump();
      await tester.enterText(textFieldByHint(locals.sortCodePlaceholder), '12');
      await tester.pump();
      expect(eventsNamed('registration_validation_error'), isEmpty);

      await tapField(tester, locals.bankAccountNumberPlaceholder);
      expect(eventsNamed('registration_validation_error'), const [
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

      // Focusing back and blurring unchanged value emits no duplicate.
      captured.clear();
      await tapField(tester, locals.sortCodePlaceholder);
      await tapField(tester, locals.city);
      expect(eventsNamed('registration_validation_error'), isEmpty);

      // Invalid account number, postcode, and phone log on blur only.
      await tester.enterText(
        textFieldByHint(locals.bankAccountNumberPlaceholder),
        '12',
      );
      await tester.pump();
      await tester.enterText(
        textFieldByHint(locals.bankAccountNumberPlaceholder),
        '1234',
      );
      await tester.pump();
      expect(eventsNamed('registration_validation_error'), isEmpty);

      await tester.enterText(textFieldByHint(locals.postalCode), 'BAD');
      await tester.pump();
      await tester.enterText(textFieldByHint(locals.phoneNumber), '123');
      await tester.pump();

      await tapField(tester, locals.city);
      expect(
        eventsNamed(
          'registration_validation_error',
        ).map((e) => (e.properties['field'], e.properties['reason'])).toList(),
        [
          ('account_number', 'invalid_account_number_length'),
          ('postcode', 'invalid_postcode'),
          ('phone', 'invalid_phone_number'),
        ],
      );

      // Tapping disabled Next reports missing errors without continue_clicked.
      captured.clear();
      await tester.enterText(
        textFieldByHint(locals.sortCodePlaceholder),
        '123456',
      );
      await tester.enterText(
        textFieldByHint(locals.bankAccountNumberPlaceholder),
        '12345678',
      );
      await tester.enterText(textFieldByHint(locals.postalCode), 'SW1A 2AA');
      await tester.enterText(
        textFieldByHint(locals.phoneNumber),
        '07123456789',
      );
      await tester.pump();

      await tester.tap(find.byType(FunButton));
      await tester.pump();

      expect(eventsNamed('continue_clicked'), isEmpty);
      expect(eventsNamed('registration_validation_error'), const [
        _CapturedEvent(
          name: 'registration_validation_error',
          properties: {
            'screen_name': 'personal_info',
            'country': 'GB',
            'field': 'personal_info',
            'reason': 'required',
            'source': 'client',
          },
        ),
      ]);
    },
  );

  testWidgets(
    'PersonalInfoPage NL logs invalid IBAN on blur without firing while typing',
    (tester) async {
      setPhoneViewport(tester);
      setUser(nlUser);

      await tester.pumpWidget(wrapHome(const PersonalInfoPage()));
      await tester.pumpAndSettle();
      final locals = AppLocalizations.of(
        tester.element(find.byType(PersonalInfoPage)),
      );
      captured.clear();

      await tester.enterText(textFieldByHint(locals.ibanPlaceHolder), 'NL00');
      await tester.pump();
      expect(eventsNamed('registration_validation_error'), isEmpty);

      await tapField(tester, locals.city);

      expect(eventsNamed('registration_validation_error'), const [
        _CapturedEvent(
          name: 'registration_validation_error',
          properties: {
            'screen_name': 'personal_info',
            'country': 'NL',
            'field': 'iban',
            'reason': 'invalid_iban',
            'source': 'client',
          },
        ),
      ]);
    },
  );

  testWidgets(
    'EmailSignupPage, SignUpPage, MandateExplanationPage, and SignMandatePage '
    'emit step viewed and explanation completed events',
    (tester) async {
      final prefs = GetIt.instance<SharedPreferences>();
      await prefs.setString(UserExt.tag, jsonEncode(nlUser.toJson()));

      await tester.pumpWidget(wrapHome(const EmailSignupPage()));
      await tester.pumpAndSettle();
      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'email_signup',
            'country': 'NL',
          },
        ),
      ]);

      captured.clear();
      setUser(ukUser);
      await tester.pumpWidget(wrapHome(const SignUpPage(email: 'uk@givt.app')));
      await tester.pumpAndSettle();
      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {'screen_name': 'signup', 'country': 'GB'},
        ),
      ]);

      // MandateExplanationPage -> BACS explanation viewed + completed on tap.
      captured.clear();
      final freshBloc = RegistrationBloc(
        authRepositoy: authRepository,
        authCubit: authCubit,
      )..add(const RegistrationInit());
      addTearDown(freshBloc.close);

      final router = GoRouter(
        initialLocation: '/${Pages.bacsMandateExplanation.path}',
        routes: [
          GoRoute(
            path: '/${Pages.bacsMandateExplanation.path}',
            name: Pages.bacsMandateExplanation.name,
            builder: (_, _) => BlocProvider<RegistrationBloc>.value(
              value: freshBloc,
              child: const BacsExplanationPage(),
            ),
          ),
          GoRoute(
            path: '/${Pages.signBacsMandate.path}',
            name: Pages.signBacsMandate.name,
            builder: (_, _) => BlocProvider<RegistrationBloc>.value(
              value: freshBloc,
              child: const SignMandatePage(),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(wrapRouter(router));
      await tester.pumpAndSettle();
      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'bacs_mandate_explanation',
            'country': 'GB',
          },
        ),
      ]);

      captured.clear();
      await tester.tap(find.byType(FunButton));
      await tester.pumpAndSettle();
      expect(eventsNamed('registration_step_completed'), const [
        _CapturedEvent(
          name: 'registration_step_completed',
          properties: {
            'screen_name': 'bacs_mandate_explanation',
            'country': 'GB',
          },
        ),
      ]);
      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'sign_bacs_mandate',
            'country': 'GB',
          },
        ),
      ]);

      // SignMandatePage SEPA view.
      captured.clear();
      setUser(nlUser);
      await tester.pumpWidget(wrapHome(const SignMandatePage()));
      await tester.pumpAndSettle();
      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'sign_sepa_mandate',
            'country': 'NL',
          },
        ),
      ]);
    },
  );

  testWidgets(
    'US PaymentConfirm and AccountSetup emit viewed and completed events',
    (tester) async {
      setUser(usUser);
      final router = GoRouter(
        initialLocation: '/${Pages.registrationPaymentConfirm.path}',
        routes: [
          GoRoute(
            path: '/${Pages.registrationPaymentConfirm.path}',
            name: Pages.registrationPaymentConfirm.name,
            builder: (_, _) => const RegistrationPaymentConfirmPage(),
          ),
          GoRoute(
            path: '/${Pages.registrationAccountSetup.path}',
            name: Pages.registrationAccountSetup.name,
            builder: (_, _) => const RegistrationAccountSetupPage(),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(wrapRouter(router));
      await tester.pumpAndSettle();
      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'registration_payment_confirm',
            'country': 'US',
          },
        ),
      ]);

      captured.clear();
      registrationBloc.emit(
        registrationBloc.state.copyWith(
          status: RegistrationStatus.finalizingAccount,
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(eventsNamed('registration_step_completed'), const [
        _CapturedEvent(
          name: 'registration_step_completed',
          properties: {
            'screen_name': 'registration_payment_confirm',
            'country': 'US',
          },
        ),
      ]);
      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'registration_account_setup',
            'country': 'US',
          },
        ),
      ]);
    },
  );

  testWidgets(
    'ReviewDonationsPage and DonationsProcessedSuccessPage emit viewed '
    'and completed events',
    (tester) async {
      setUser(nlUser);
      donationRepository.donations = [
        DonationItem(
          id: 1,
          amount: 10,
          organisationName: 'Red Cross',
          organisationTaxDeductible: false,
          isGiftAidEnabled: false,
          status: DonationStatus.statuses[DonationStatusType.created]!,
          timeStamp: DateTime(2026),
          mediumId: 'm1',
          taxYear: 2026,
          donationType: 0,
        ),
      ];

      final router = GoRouter(
        initialLocation: '/${Pages.reviewDonations.path}',
        routes: [
          GoRoute(
            path: '/${Pages.reviewDonations.path}',
            name: Pages.reviewDonations.name,
            builder: (_, _) => const ReviewDonationsPage(),
          ),
          GoRoute(
            path: '/${Pages.donationsProcessedSuccess.path}',
            name: Pages.donationsProcessedSuccess.name,
            builder: (_, _) => const DonationsProcessedSuccessPage(),
          ),
          GoRoute(
            path: '/${Pages.permitBiometric.path}',
            name: Pages.permitBiometric.name,
            builder: (_, _) => const SizedBox.shrink(),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(wrapRouter(router));
      await tester.pumpAndSettle();

      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'review_donations',
            'country': 'NL',
          },
        ),
      ]);

      captured.clear();
      await tester.tap(find.byType(FunButton));
      await tester.pumpAndSettle();

      expect(eventsNamed('registration_step_completed'), const [
        _CapturedEvent(
          name: 'registration_step_completed',
          properties: {
            'screen_name': 'review_donations',
            'country': 'NL',
          },
        ),
      ]);
      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'donations_processed_success',
            'country': 'NL',
          },
        ),
      ]);

      captured.clear();
      await tester.tap(find.byType(FunButton));
      await tester.pumpAndSettle();

      expect(eventsNamed('registration_step_completed'), const [
        _CapturedEvent(
          name: 'registration_step_completed',
          properties: {
            'screen_name': 'donations_processed_success',
            'country': 'NL',
          },
        ),
      ]);
    },
  );

  testWidgets(
    'PermitBiometricPage logs viewed and completed only when proposed in '
    'registration mode',
    (tester) async {
      setUser(nlUser);

      // 1. Registration mode: checking -> proposed -> enabled.
      final enableCubit = _TestPermitBiometricCubit(
        permitBiometricRequest: PermitBiometricRequest.registration(
          redirect: (_) {},
        ),
        checkResult: PermitBiometricStatus.propose,
        enableSucceeds: true,
      );
      addTearDown(enableCubit.close);

      await tester.pumpWidget(
        wrapHome(
          BlocProvider<PermitBiometricCubit>.value(
            value: enableCubit,
            child: const PermitBiometricPage(),
          ),
        ),
      );
      unawaited(enableCubit.checkBiometric());
      await tester.pump();

      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'permit_biometric',
            'country': 'NL',
          },
        ),
      ]);

      await enableCubit.enableBiometric();
      await tester.pump();
      expect(eventsNamed('registration_step_completed'), const [
        _CapturedEvent(
          name: 'registration_step_completed',
          properties: {
            'screen_name': 'permit_biometric',
            'country': 'NL',
          },
        ),
      ]);

      // 2. Registration mode: proposed -> denied (Skip).
      captured.clear();
      final denyCubit = _TestPermitBiometricCubit(
        permitBiometricRequest: PermitBiometricRequest.registration(
          redirect: (_) {},
        ),
        checkResult: PermitBiometricStatus.propose,
      );
      await denyCubit.checkBiometric();
      addTearDown(denyCubit.close);

      await tester.pumpWidget(
        wrapHome(
          BlocProvider<PermitBiometricCubit>.value(
            value: denyCubit,
            child: const PermitBiometricPage(key: ValueKey('biometric-deny')),
          ),
        ),
      );
      await tester.pump();
      await denyCubit.denyBiometric();
      await tester.pump();

      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'permit_biometric',
            'country': 'NL',
          },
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

      // 3. Registration mode: cancelled biometric prompt does not complete.
      captured.clear();
      final cancelledCubit = _TestPermitBiometricCubit(
        permitBiometricRequest: PermitBiometricRequest.registration(
          redirect: (_) {},
        ),
        checkResult: PermitBiometricStatus.propose,
      );
      await cancelledCubit.checkBiometric();
      addTearDown(cancelledCubit.close);

      await tester.pumpWidget(
        wrapHome(
          BlocProvider<PermitBiometricCubit>.value(
            value: cancelledCubit,
            child: const PermitBiometricPage(key: ValueKey('biometric-cancel')),
          ),
        ),
      );
      await tester.pump();
      await cancelledCubit.enableBiometric();
      await tester.pump();

      expect(eventsNamed('registration_step_viewed'), hasLength(1));
      expect(eventsNamed('registration_step_completed'), isEmpty);

      // 4. Registration mode: unavailable auto-skip logs nothing.
      captured.clear();
      final unavailableCubit = _TestPermitBiometricCubit(
        permitBiometricRequest: PermitBiometricRequest.registration(
          redirect: (_) {},
        ),
        checkResult: PermitBiometricStatus.unavailable,
      );
      await unavailableCubit.checkBiometric();
      addTearDown(unavailableCubit.close);

      await tester.pumpWidget(
        wrapHome(
          BlocProvider<PermitBiometricCubit>.value(
            value: unavailableCubit,
            child: const PermitBiometricPage(
              key: ValueKey('biometric-unavailable'),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(eventsNamed('registration_step_viewed'), isEmpty);
      expect(eventsNamed('registration_step_completed'), isEmpty);

      // 5. Login mode: proposed -> enabled logs nothing.
      captured.clear();
      final loginCubit = _TestPermitBiometricCubit(
        permitBiometricRequest: PermitBiometricRequest.login(),
        checkResult: PermitBiometricStatus.propose,
        enableSucceeds: true,
      );
      await loginCubit.checkBiometric();
      addTearDown(loginCubit.close);

      final loginRouter = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const SizedBox.shrink(),
            routes: [
              GoRoute(
                path: Pages.permitBiometric.path,
                name: Pages.permitBiometric.name,
                builder: (_, _) => BlocProvider<PermitBiometricCubit>.value(
                  value: loginCubit,
                  child: const PermitBiometricPage(
                    key: ValueKey('biometric-login'),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
      addTearDown(loginRouter.dispose);

      await tester.pumpWidget(wrapRouter(loginRouter));
      unawaited(loginRouter.pushNamed(Pages.permitBiometric.name));
      await tester.pumpAndSettle();
      await loginCubit.enableBiometric();
      await tester.pumpAndSettle();
      expect(eventsNamed('registration_step_viewed'), isEmpty);
      expect(eventsNamed('registration_step_completed'), isEmpty);
    },
  );

  testWidgets(
    'RegistrationCompletedPage logs viewed, registration_completed, and '
    'completed on Continue',
    (tester) async {
      setUser(usUser);
      final router = GoRouter(
        initialLocation: '/${Pages.registrationSuccess.path}',
        routes: [
          GoRoute(
            path: Pages.registrationSuccess.path.startsWith('/')
                ? Pages.registrationSuccess.path
                : '/${Pages.registrationSuccess.path}',
            name: Pages.registrationSuccess.name,
            builder: (_, _) => const RegistrationCompletedPage(),
          ),
          GoRoute(
            path: Pages.home.path,
            name: Pages.home.name,
            builder: (_, _) => const SizedBox.shrink(),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(wrapRouter(router));
      await tester.pump();

      expect(eventsNamed('registration_step_viewed'), const [
        _CapturedEvent(
          name: 'registration_step_viewed',
          properties: {
            'screen_name': 'registration_success',
            'country': 'US',
          },
        ),
      ]);
      expect(eventsNamed('registration_completed'), const [
        _CapturedEvent(
          name: 'registration_completed',
          properties: {'country': 'US'},
        ),
      ]);

      await tester.tap(find.byType(FunButton));
      await tester.pumpAndSettle();

      expect(eventsNamed('registration_step_completed'), const [
        _CapturedEvent(
          name: 'registration_step_completed',
          properties: {
            'screen_name': 'registration_success',
            'country': 'US',
          },
        ),
      ]);
    },
  );
}

class _TestPermitBiometricCubit extends PermitBiometricCubit {
  _TestPermitBiometricCubit({
    required super.permitBiometricRequest,
    required this.checkResult,
    this.enableSucceeds = false,
  });

  final PermitBiometricStatus checkResult;
  final bool enableSucceeds;

  @override
  Future<void> checkBiometric() async {
    emit(
      state.copyWith(
        status: checkResult,
        biometricType: BiometricType.faceId,
      ),
    );
  }

  @override
  Future<void> enableBiometric() async {
    if (enableSucceeds) {
      emit(state.copyWith(status: PermitBiometricStatus.enabled));
    }
  }
}

class _FakeNetworkInfo with NetworkInfo {
  final _controller = StreamController<bool>.broadcast();

  void dispose() {
    _controller.close();
  }

  @override
  bool get isConnected => true;

  @override
  Stream<bool> hasInternetConnectionStream() => _controller.stream;
}

class _FakeDonationOverviewRepository with DonationOverviewRepository {
  final _controller = StreamController<List<DonationItem>>.broadcast();
  List<DonationItem> donations = [];

  void dispose() {
    _controller.close();
  }

  @override
  Future<bool> deleteDonation(List<int> ids) async => true;

  @override
  Future<bool> downloadYearlyOverview({
    required String fromDate,
    required String toDate,
  }) async => true;

  @override
  List<DonationItem> getDonations() => donations;

  @override
  String? getError() => null;

  @override
  bool isLoading() => false;

  @override
  Future<void> loadDonations({DateTime? startDate, DateTime? endDate}) async {
    _controller.add(donations);
  }

  @override
  Stream<List<DonationItem>> onDonationsChanged() => _controller.stream;
}

class _FakeFamilyAuthRepository implements FamilyAuthRepository {
  @override
  Stream<UserExt?> authenticatedUserStream() => const Stream.empty();

  @override
  Future<String> checkEmail({required String email}) async => '';

  @override
  Future<void> checkUserExt({required String email}) async {}

  @override
  Future<UserExt> fetchUserExtension(String guid) async =>
      const UserExt(email: '', guid: '', amountLimit: 0);

  @override
  UserExt? getCurrentUser() => null;

  @override
  Session getStoredSession() => const Session.empty();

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
  Future<Session> refreshToken() async => const Session.empty();

  @override
  Future<void> refreshUser() async {}

  @override
  Stream<void> refreshTokenFailedStream() => const Stream.empty();

  @override
  Future<void> registerUser({
    required TempUser tempUser,
    required bool isNewUser,
  }) async {}

  @override
  Stream<void> registrationFinishedStream() => const Stream.empty();

  @override
  Future<void> updateEmail(String email) async {}

  @override
  Future<void> updateNotificationId() async {}

  @override
  Future<void> updateNumber(String number) async {}

  @override
  Future<bool> updateUser({
    required String guid,
    required Map<String, dynamic> newUserExt,
  }) async => true;

  @override
  Future<bool> updateUserExt(Map<String, dynamic> newUserExt) async => true;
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
