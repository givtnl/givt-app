import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/app/injection/injection.dart';
import 'package:givt_app/app/routes/pages.dart';
import 'package:givt_app/core/config/app_config.dart';
import 'package:givt_app/core/enums/collect_group_type.dart';
import 'package:givt_app/features/family/features/qr_scanner/cubit/camera_cubit.dart';
import 'package:givt_app/features/give/models/for_you_flow_context.dart';
import 'package:givt_app/features/give/pages/for_you_qr_discovery_page.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';
import 'package:givt_app/shared/models/collect_group.dart';
import 'package:givt_app/shared/models/qr_code.dart';
import 'package:givt_app/shared/repositories/collect_group_repository.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

class _NoOpCameraCubit extends CameraCubit {
  @override
  Future<void> checkCameraPermission() async {}
}

class _FakeCollectGroupRepository with CollectGroupRepository {
  _FakeCollectGroupRepository(this._groups);

  final List<CollectGroup> _groups;

  @override
  Future<List<CollectGroup>> fetchCollectGroupList() async => _groups;

  @override
  Future<List<CollectGroup>> getCollectGroupList() async => _groups;
}

void main() {
  const collectGroup = CollectGroup(
    nameSpace: '61f7ed014e4c0620d000',
    orgName: 'Test church',
    hasCelebration: false,
    type: CollectGroupType.church,
  );

  const scannedInstance = '61f7ed014e4c0620d000.c00000000004';

  group('ForYouQrDiscoveryPage inactive QR continue', () {
    test(
      'Yes please navigates with namespace-only list giving context',
      () {
        const flowContext = ForYouFlowContext(
          source: ForYouEntrySource.qrCode,
          entryMediumId: scannedInstance,
        );

        final extra = flowContext
            .forGiveViaListAfterInactiveQr(collectGroup)
            .toMap();
        final navigated = ForYouFlowContext.fromMap(extra);

        expect(navigated.entryMediumId, collectGroup.nameSpace);
        expect(navigated.entryMediumId, isNot(equals(scannedInstance)));
        expect(navigated.giveViaListOnly, isTrue);
        expect(navigated.restrictToEntryQrGoal, isFalse);
        expect(
          navigated.selectedOrganisation?.nameSpace,
          collectGroup.nameSpace,
        );
      },
    );
  });

  group('ForYouQrDiscoveryPage.extractPledgeUri', () {
    test('returns parsed Uri for prod and dev pledge HTTPS/HTTP URLs', () {
      const prodUrl = 'https://pledge.givtapp.net/campaign/123?utm=qr#top';
      const devUrl = 'https://dev-pledge.givtapp.net/campaign/123';
      const httpProdUrl = 'http://pledge.givtapp.net/foo';
      const httpDevUrl = 'http://dev-pledge.givtapp.net/foo';

      expect(
        ForYouQrDiscoveryPage.extractPledgeUri(const [
          Barcode(rawValue: prodUrl),
        ]),
        Uri.parse(prodUrl),
      );
      expect(
        ForYouQrDiscoveryPage.extractPledgeUri(const [
          Barcode(rawValue: devUrl),
        ]),
        Uri.parse(devUrl),
      );
      expect(
        ForYouQrDiscoveryPage.extractPledgeUri(const [
          Barcode(rawValue: httpProdUrl),
        ]),
        Uri.parse(httpProdUrl),
      );
      expect(
        ForYouQrDiscoveryPage.extractPledgeUri(const [
          Barcode(rawValue: httpDevUrl),
        ]),
        Uri.parse(httpDevUrl),
      );
    });

    test(
      'handles uppercase scheme/host, whitespace, and ?code= query param',
      () {
        const uppercaseUrl =
            '  HTTPS://PLEDGE.GIVTAPP.NET/path?code=notbase64  ';

        final uri = ForYouQrDiscoveryPage.extractPledgeUri(const [
          Barcode(rawValue: uppercaseUrl),
        ]);

        expect(
          uri,
          Uri.parse('HTTPS://PLEDGE.GIVTAPP.NET/path?code=notbase64'),
        );
        expect(uri?.queryParameters['code'], 'notbase64');
      },
    );

    test('skips non-matching barcodes and returns first pledge match', () {
      const devUrl = 'https://dev-pledge.givtapp.net/give/42';

      final uri = ForYouQrDiscoveryPage.extractPledgeUri(const [
        Barcode(),
        Barcode(rawValue: 'https://example.com'),
        Barcode(rawValue: devUrl),
      ]);

      expect(uri, Uri.parse(devUrl));
    });

    test('rejects out-of-scope, lookalike, and spoofed hosts', () {
      const rejected = [
        'https://online.givtapp.net/foo',
        'https://example.com/foo',
        'https://evil-pledge.givtapp.net/x',
        'https://sub.pledge.givtapp.net/x',
        'https://pledge.givtapp.net.evil.com/x',
        'https://dev-pledge.givtapp.net.evil.com/x',
        'https://pledge.givtapp.net@evil.com/x',
      ];

      for (final url in rejected) {
        expect(
          ForYouQrDiscoveryPage.extractPledgeUri([Barcode(rawValue: url)]),
          isNull,
          reason: 'Expected $url to be rejected',
        );
      }
    });

    test(
      'rejects non-HTTP(S) schemes, schemeless, empty, and malformed inputs',
      () {
        const rejected = [
          'givt://pledge.givtapp.net/x',
          'javascript://pledge.givtapp.net/x',
          'ftp://pledge.givtapp.net/x',
          'pledge.givtapp.net/x',
          '',
          '   ',
          'http://[::1',
        ];

        expect(ForYouQrDiscoveryPage.extractPledgeUri(const []), isNull);
        expect(
          ForYouQrDiscoveryPage.extractPledgeUri(const [Barcode()]),
          isNull,
        );
        for (final raw in rejected) {
          expect(
            ForYouQrDiscoveryPage.extractPledgeUri([Barcode(rawValue: raw)]),
            isNull,
            reason: 'Expected "$raw" to be rejected',
          );
        }
      },
    );
  });

  group('ForYouQrDiscoveryPage barcode handling', () {
    late _NoOpCameraCubit cameraCubit;

    void ensureAppConfigRegistered() {
      if (!getIt.isRegistered<AppConfig>()) {
        getIt.registerSingleton(AppConfig());
      }
    }

    setUp(() async {
      try {
        await getIt.reset();
      } on Object catch (_) {}
      ensureAppConfigRegistered();

      cameraCubit = _NoOpCameraCubit();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('posthog_flutter'),
            (methodCall) async => null,
          );
    });

    tearDown(() async {
      await cameraCubit.close();
      try {
        await getIt.reset();
      } on Object catch (_) {}
      ensureAppConfigRegistered();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('posthog_flutter'),
            null,
          );
    });

    Future<void Function(BarcodeCapture)> pumpScanner(
      WidgetTester tester, {
      Future<bool> Function(Uri uri, {required LaunchMode mode})?
      launchExternalUrl,
      Future<void> Function()? stopScanner,
      Future<void> Function()? startScanner,
      void Function(Object? extra)? onConfirmExtra,
    }) async {
      late void Function(BarcodeCapture) onDetectCallback;

      final router = GoRouter(
        initialLocation: '/qr',
        routes: [
          GoRoute(
            path: '/qr',
            name: Pages.forYouByQrCode.name,
            builder: (_, _) => ForYouQrDiscoveryPage(
              flowContext: const ForYouFlowContext(
                source: ForYouEntrySource.emptyState,
              ),
              cameraCubit: cameraCubit,
              launchExternalUrl: launchExternalUrl,
              stopScanner: stopScanner,
              startScanner: startScanner,
              scannerBuilder: (_, onDetect) {
                onDetectCallback = onDetect;
                return const SizedBox.expand();
              },
            ),
          ),
          GoRoute(
            path: '/confirm',
            name: Pages.forYouOrganisationConfirm.name,
            builder: (_, state) {
              onConfirmExtra?.call(state.extra);
              return const Scaffold(body: Text('ORG_CONFIRM'));
            },
          ),
          GoRoute(
            path: '/list',
            name: Pages.forYouList.name,
            builder: (_, _) => const Scaffold(body: Text('FOR_YOU_LIST')),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      );
      await tester.pump();

      return onDetectCallback;
    }

    testWidgets(
      'prod pledge QR opens exact URL in external browser',
      (tester) async {
        final launches = <(Uri uri, LaunchMode mode)>[];
        var stopCalls = 0;
        var startCalls = 0;

        final onDetect = await pumpScanner(
          tester,
          launchExternalUrl: (uri, {required mode}) async {
            launches.add((uri, mode));
            return true;
          },
          stopScanner: () async => stopCalls++,
          startScanner: () async => startCalls++,
        );

        const rawUrl = 'https://pledge.givtapp.net/give/abc?x=1';
        onDetect(
          const BarcodeCapture(
            barcodes: [Barcode(rawValue: rawUrl)],
          ),
        );
        await tester.pump();

        expect(launches, [(Uri.parse(rawUrl), LaunchMode.externalApplication)]);
        expect(stopCalls, 1);
        expect(startCalls, 0);
        expect(find.text('Not a Givt QR code'), findsNothing);
        expect(find.text('Whoops, something went wrong.'), findsNothing);
        expect(find.text('ORG_CONFIRM'), findsNothing);
      },
    );

    testWidgets(
      'prod pledge QR with ?code= opens in external browser',
      (tester) async {
        final launches = <(Uri uri, LaunchMode mode)>[];

        final onDetect = await pumpScanner(
          tester,
          launchExternalUrl: (uri, {required mode}) async {
            launches.add((uri, mode));
            return true;
          },
          stopScanner: () async {},
          startScanner: () async {},
        );

        const rawUrl = 'https://pledge.givtapp.net/give?code=not-base64';
        onDetect(
          const BarcodeCapture(
            barcodes: [Barcode(rawValue: rawUrl)],
          ),
        );
        await tester.pump();

        expect(launches, [(Uri.parse(rawUrl), LaunchMode.externalApplication)]);
        expect(find.text('Not a Givt QR code'), findsNothing);
        expect(find.text('Whoops, something went wrong.'), findsNothing);
      },
    );

    testWidgets(
      'dev pledge QR opens exact URL in external browser without error dialogs',
      (tester) async {
        final launches = <(Uri uri, LaunchMode mode)>[];
        var stopCalls = 0;

        final onDetect = await pumpScanner(
          tester,
          launchExternalUrl: (uri, {required mode}) async {
            launches.add((uri, mode));
            return true;
          },
          stopScanner: () async => stopCalls++,
          startScanner: () async {},
        );

        const rawUrl = 'https://dev-pledge.givtapp.net/give/abc';
        onDetect(
          const BarcodeCapture(
            barcodes: [Barcode(rawValue: rawUrl)],
          ),
        );
        await tester.pump();

        expect(launches, [(Uri.parse(rawUrl), LaunchMode.externalApplication)]);
        expect(stopCalls, 1);
        expect(find.text('Not a Givt QR code'), findsNothing);
        expect(find.text('Whoops, something went wrong.'), findsNothing);
      },
    );

    testWidgets(
      'existing Givt QR decodes code and navigates to organisation confirm',
      (tester) async {
        final activeGroup = CollectGroup(
          nameSpace: '61f7ed014e4c0620d000',
          orgName: 'Test church',
          hasCelebration: false,
          type: CollectGroupType.church,
          qrCodes: [
            QrCode(
              name: '',
              instance: scannedInstance,
              isActive: true,
            ),
          ],
        );
        getIt.registerLazySingleton<CollectGroupRepository>(
          () => _FakeCollectGroupRepository([activeGroup]),
        );

        final launches = <Uri>[];
        var stopCalls = 0;
        Object? confirmedExtra;

        final onDetect = await pumpScanner(
          tester,
          launchExternalUrl: (uri, {required mode}) async {
            launches.add(uri);
            return true;
          },
          stopScanner: () async => stopCalls++,
          startScanner: () async {},
          onConfirmExtra: (extra) => confirmedExtra = extra,
        );

        final encoded = base64Encode(utf8.encode(scannedInstance));
        onDetect(
          BarcodeCapture(
            barcodes: [
              Barcode(
                rawValue: 'https://www.givtapp.net/download?code=$encoded',
              ),
            ],
          ),
        );
        await tester.pump();
        await tester.pumpAndSettle();

        expect(launches, isEmpty);
        expect(stopCalls, 1);
        expect(find.text('ORG_CONFIRM'), findsOneWidget);

        final context = ForYouFlowContext.fromMap(
          confirmedExtra! as Map<String, dynamic>,
        );
        expect(context.selectedOrganisation?.nameSpace, activeGroup.nameSpace);
        expect(context.entryMediumId, scannedInstance);
        expect(context.restrictToEntryQrGoal, isFalse);
      },
    );

    testWidgets(
      'out-of-scope Givt and third-party URLs show non-Givt QR dialog',
      (tester) async {
        for (final url in const [
          'https://online.givtapp.net/give',
          'https://example.com/other',
        ]) {
          final launches = <Uri>[];
          var stopCalls = 0;
          var startCalls = 0;

          final onDetect = await pumpScanner(
            tester,
            launchExternalUrl: (uri, {required mode}) async {
              launches.add(uri);
              return true;
            },
            stopScanner: () async => stopCalls++,
            startScanner: () async => startCalls++,
          );

          onDetect(BarcodeCapture(barcodes: [Barcode(rawValue: url)]));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));

          expect(launches, isEmpty, reason: 'No launch expected for $url');
          expect(stopCalls, 1);
          expect(find.text('Not a Givt QR code'), findsOneWidget);

          await tester.tap(find.text('Try again'));
          await tester.pumpAndSettle();
          expect(startCalls, 1);
        }
      },
    );

    testWidgets(
      'launches once across repeated frames and resumes scanner on app return',
      (tester) async {
        final firstLaunchCompleter = Completer<bool>();
        final launches = <Uri>[];
        var stopCalls = 0;
        var startCalls = 0;
        var launchAttempt = 0;

        final onDetect = await pumpScanner(
          tester,
          launchExternalUrl: (uri, {required mode}) {
            launches.add(uri);
            launchAttempt++;
            if (launchAttempt == 1) {
              return firstLaunchCompleter.future;
            }
            return Future.value(true);
          },
          stopScanner: () async => stopCalls++,
          startScanner: () async => startCalls++,
        );

        const firstUrl = 'https://pledge.givtapp.net/abc';
        const secondUrl = 'https://dev-pledge.givtapp.net/next';

        onDetect(const BarcodeCapture(barcodes: [Barcode(rawValue: firstUrl)]));
        await tester.pump();
        onDetect(const BarcodeCapture(barcodes: [Barcode(rawValue: firstUrl)]));
        onDetect(const BarcodeCapture(barcodes: [Barcode(rawValue: firstUrl)]));
        await tester.pump();

        expect(launches, [Uri.parse(firstUrl)]);
        expect(stopCalls, 1);
        expect(startCalls, 0);

        firstLaunchCompleter.complete(true);
        await tester.pump();

        onDetect(const BarcodeCapture(barcodes: [Barcode(rawValue: firstUrl)]));
        await tester.pump();
        expect(launches, [Uri.parse(firstUrl)]);
        expect(startCalls, 0);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();

        expect(startCalls, 1);
        expect(find.byKey(const ValueKey('Splash-Loader')), findsNothing);

        onDetect(
          const BarcodeCapture(barcodes: [Barcode(rawValue: secondUrl)]),
        );
        await tester.pump();
        expect(launches, [Uri.parse(firstUrl), Uri.parse(secondUrl)]);
        expect(stopCalls, 2);
      },
    );

    testWidgets(
      'does not relaunch the same pledge QR still in frame after returning',
      (tester) async {
        final launches = <Uri>[];
        var startCalls = 0;

        final onDetect = await pumpScanner(
          tester,
          launchExternalUrl: (uri, {required mode}) async {
            launches.add(uri);
            return true;
          },
          stopScanner: () async {},
          startScanner: () async => startCalls++,
        );

        const url = 'https://pledge.givtapp.net/still-in-frame';
        const capture = BarcodeCapture(
          barcodes: [Barcode(rawValue: url)],
        );

        onDetect(capture);
        await tester.pump();
        expect(launches, [Uri.parse(url)]);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(startCalls, 1);

        onDetect(capture);
        await tester.pump(const Duration(milliseconds: 400));
        onDetect(capture);
        await tester.pump(const Duration(milliseconds: 400));
        onDetect(capture);
        await tester.pump();

        expect(launches, [Uri.parse(url)]);
        expect(startCalls, 1);

        await tester.pump(const Duration(milliseconds: 750));
        onDetect(capture);
        await tester.pump();

        expect(launches, [Uri.parse(url), Uri.parse(url)]);
      },
    );

    testWidgets(
      'resumes scanner immediately when launchUrl returns false',
      (tester) async {
        var stopCalls = 0;
        var startCalls = 0;
        var attempt = 0;

        final onDetect = await pumpScanner(
          tester,
          launchExternalUrl: (uri, {required mode}) async {
            attempt++;
            return attempt > 1;
          },
          stopScanner: () async => stopCalls++,
          startScanner: () async => startCalls++,
        );

        onDetect(
          const BarcodeCapture(
            barcodes: [Barcode(rawValue: 'https://pledge.givtapp.net/fail')],
          ),
        );
        await tester.pump();

        expect(stopCalls, 1);
        expect(startCalls, 1);
        expect(find.byKey(const ValueKey('Splash-Loader')), findsNothing);

        onDetect(
          const BarcodeCapture(
            barcodes: [Barcode(rawValue: 'https://pledge.givtapp.net/retry')],
          ),
        );
        await tester.pump();

        expect(attempt, 2);
        expect(stopCalls, 2);
      },
    );

    testWidgets(
      'resumes scanner immediately when launchUrl throws an exception',
      (tester) async {
        var stopCalls = 0;
        var startCalls = 0;

        final onDetect = await pumpScanner(
          tester,
          launchExternalUrl: (uri, {required mode}) async {
            throw Exception('launch failed');
          },
          stopScanner: () async => stopCalls++,
          startScanner: () async => startCalls++,
        );

        onDetect(
          const BarcodeCapture(
            barcodes: [Barcode(rawValue: 'https://pledge.givtapp.net/error')],
          ),
        );
        await tester.pump();

        expect(stopCalls, 1);
        expect(startCalls, 1);
        expect(find.byKey(const ValueKey('Splash-Loader')), findsNothing);
      },
    );

    testWidgets(
      'resumes scanner if app resumes while launchExternalUrl is in flight',
      (tester) async {
        final launchCompleter = Completer<bool>();
        var startCalls = 0;

        final onDetect = await pumpScanner(
          tester,
          launchExternalUrl: (uri, {required mode}) => launchCompleter.future,
          stopScanner: () async {},
          startScanner: () async => startCalls++,
        );

        onDetect(
          const BarcodeCapture(
            barcodes: [Barcode(rawValue: 'https://pledge.givtapp.net/race')],
          ),
        );
        await tester.pump();

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(startCalls, 0);

        launchCompleter.complete(true);
        await tester.pump();

        expect(startCalls, 1);
        expect(find.byKey(const ValueKey('Splash-Loader')), findsNothing);
      },
    );

    testWidgets(
      'ignores empty or null-rawValue barcode captures',
      (tester) async {
        final launches = <Uri>[];
        var stopCalls = 0;

        final onDetect = await pumpScanner(
          tester,
          launchExternalUrl: (uri, {required mode}) async {
            launches.add(uri);
            return true;
          },
          stopScanner: () async => stopCalls++,
          startScanner: () async {},
        );

        onDetect(const BarcodeCapture());
        onDetect(const BarcodeCapture(barcodes: [Barcode()]));
        await tester.pump();

        expect(launches, isEmpty);
        expect(stopCalls, 0);
        expect(find.text('Not a Givt QR code'), findsNothing);
      },
    );
  });
}
