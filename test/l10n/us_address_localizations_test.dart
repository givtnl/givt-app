import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';

void main() {
  const newAddress = '3807 S Peoria Ave Suite B PMB 1001, Tulsa, OK 74105';
  const legacyTermsPrefix = '3343';
  const legacyAddressTokens = <String>['12 N Cheyenne', '74103', 'Woodward'];

  const fullUsTermsLocales = <Locale>[
    Locale('en'),
    Locale('en', 'US'),
    Locale('es'),
    Locale('es', '419'),
  ];

  const stubUsTermsLocales = <Locale>[Locale('de'), Locale('nl')];

  group('US address localizations', () {
    test(
      'informationAboutUsUs uses the Peoria address across all 6 locales',
      () {
        for (final locale in AppLocalizations.supportedLocales) {
          final locals = lookupAppLocalizations(locale);
          final about = locals.informationAboutUsUs;

          expect(about, contains('$newAddress.'), reason: '$locale');
          expect(about, contains('+1 918-615-9611'), reason: '$locale');
          expect(about, contains('support@givt.app'), reason: '$locale');
          for (final legacy in legacyAddressTokens) {
            expect(about, isNot(contains(legacy)), reason: '$locale');
          }
        }
      },
    );

    test(
      'termsTextUs §13.7 uses the Peoria address in en, en_US, es, es_419',
      () {
        for (final locale in fullUsTermsLocales) {
          final locals = lookupAppLocalizations(locale);
          final terms = locals.termsTextUs;

          expect(
            terms,
            contains('Givt Inc. located at\n $newAddress.'),
            reason: '$locale',
          );
          expect(terms, isNot(contains(legacyTermsPrefix)), reason: '$locale');
          for (final legacy in legacyAddressTokens) {
            expect(terms, isNot(contains(legacy)), reason: '$locale');
          }
        }
      },
    );

    test('termsTextUs keeps the v1.0 stub untouched in de and nl', () {
      for (final locale in stubUsTermsLocales) {
        final locals = lookupAppLocalizations(locale);
        final terms = locals.termsTextUs;

        expect(terms, contains('Version: 1.0'), reason: '$locale');
        expect(terms, isNot(contains('13.7.')), reason: '$locale');
        expect(terms, isNot(contains(newAddress)), reason: '$locale');
        for (final legacy in legacyAddressTokens) {
          expect(terms, isNot(contains(legacy)), reason: '$locale');
        }
      }
    });

    test('directNoticeText uses the Peoria address across all 6 locales', () {
      for (final locale in AppLocalizations.supportedLocales) {
        final locals = lookupAppLocalizations(locale);
        final notice = locals.directNoticeText;

        expect(
          notice,
          contains('by mail at $newAddress, or by phone at +1 918-615-9611.'),
          reason: '$locale',
        );
        for (final legacy in legacyAddressTokens) {
          expect(notice, isNot(contains(legacy)), reason: '$locale');
        }
      }
    });

    test('EU and UK informationAboutUs copy remains unchanged', () {
      for (final locale in AppLocalizations.supportedLocales) {
        final locals = lookupAppLocalizations(locale);

        expect(
          locals.informationAboutUs,
          contains('Lelystad'),
          reason: '$locale',
        );
        expect(
          locals.informationAboutUsGb,
          contains('Birmingham'),
          reason: '$locale',
        );
      }
    });
  });
}
