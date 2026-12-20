import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:givt_app/core/enums/collect_group_type.dart';
import 'package:givt_app/core/logging/logging_service.dart';
import 'package:givt_app/features/give/cubit/for_you_beacon_discovery_cubit.dart';
import 'package:givt_app/features/give/cubit/for_you_beacon_discovery_custom.dart';
import 'package:givt_app/features/give/cubit/for_you_beacon_discovery_uimodel.dart';
import 'package:givt_app/features/give/models/for_you_flow_context.dart';
import 'package:givt_app/features/give/utils/android_ble_location_access.dart';
import 'package:givt_app/features/give/utils/for_you_beacon_ble_client.dart';
import 'package:givt_app/features/give/utils/for_you_beacon_scan_errors.dart';
import 'package:givt_app/shared/bloc/base_state.dart';
import 'package:givt_app/shared/models/collect_group.dart';
import 'package:givt_app/shared/repositories/collect_group_repository.dart';
import 'package:givt_app/utils/analytics_helper.dart';
import 'package:permission_handler/permission_handler.dart';

class _FakeForYouBeaconBleClient implements ForYouBeaconBleClient {
  _FakeForYouBeaconBleClient({
    bool supported = true,
    BluetoothAdapterState initialAdapterState = BluetoothAdapterState.on,
    bool initialScanning = false,
  }) : _supported = supported,
       adapterStateNow = initialAdapterState,
       isScanningNow = initialScanning;

  final bool _supported;
  final StreamController<BluetoothAdapterState> _adapterController =
      StreamController<BluetoothAdapterState>.broadcast();
  final StreamController<bool> _isScanningController =
      StreamController<bool>.broadcast();
  final StreamController<List<ScanResult>> _scanResultsController =
      StreamController<List<ScanResult>>.broadcast();

  @override
  BluetoothAdapterState adapterStateNow;

  @override
  bool isScanningNow;

  int startScanCalls = 0;
  int stopScanCalls = 0;
  int turnOnCalls = 0;
  Future<void> Function()? onStartScan;
  Future<bool> Function()? onStopScan;
  Future<void> Function()? onTurnOn;

  @override
  Future<bool> isSupported() async => _supported;

  @override
  Stream<BluetoothAdapterState> get adapterState => _adapterController.stream;

  @override
  Stream<bool> get isScanning => _isScanningController.stream;

  @override
  Stream<List<ScanResult>> get scanResults => _scanResultsController.stream;

  @override
  Future<void> startScan({
    required Duration timeout,
    required bool androidUsesFineLocation,
  }) async {
    startScanCalls++;
    final handler = onStartScan;
    if (handler != null) {
      await handler();
      return;
    }
    isScanningNow = true;
    _isScanningController.add(true);
  }

  @override
  Future<bool> stopScanOnPlatform() async {
    stopScanCalls++;
    final handler = onStopScan;
    if (handler != null) {
      return handler();
    }
    isScanningNow = false;
    return true;
  }

  @override
  Future<void> turnOn({required int timeoutSeconds}) async {
    turnOnCalls++;
    final handler = onTurnOn;
    if (handler != null) {
      await handler();
    }
  }

  void emitAdapterState(BluetoothAdapterState state) {
    adapterStateNow = state;
    _adapterController.add(state);
  }

  void emitIsScanning({required bool scanning}) {
    isScanningNow = scanning;
    _isScanningController.add(scanning);
  }

  void emitScanResults(List<ScanResult> results) {
    _scanResultsController.add(results);
  }

  void emitScanError(Object error) {
    _scanResultsController.addError(error);
  }

  Future<void> dispose() async {
    await _adapterController.close();
    await _isScanningController.close();
    await _scanResultsController.close();
  }
}

class _FakeCollectGroupRepository with CollectGroupRepository {
  _FakeCollectGroupRepository(this.groups);

  List<CollectGroup> groups;

  @override
  Future<List<CollectGroup>> fetchCollectGroupList() async => groups;

  @override
  Future<List<CollectGroup>> getCollectGroupList() async => groups;
}

class _FakeLoggingInfo implements LoggingInfo {
  final List<String> debugs = [];
  final List<String> infos = [];
  final List<String> warnings = [];
  final List<String> errors = [];

  @override
  void debug(String message, {String methodName = ''}) {
    debugs.add(message);
  }

  @override
  void error(String message, {String methodName = ''}) {
    errors.add(message);
  }

  @override
  void info(String message, {String methodName = ''}) {
    infos.add(message);
  }

  @override
  void warning(String message, {String methodName = ''}) {
    warnings.add(message);
  }

  @override
  void logExceptionForDebug(Object e, {StackTrace? stacktrace}) {}

  @override
  Future<void> logRequest(
    String method,
    String url,
    String correlationId,
  ) async {}
}

FlutterBluePlusException _alreadyStartedError({String function = 'scan'}) {
  return FlutterBluePlusException(
    ErrorPlatform.android,
    function,
    androidScanFailedAlreadyStartedCode,
    'SCAN_FAILED_ALREADY_STARTED',
  );
}

ScanResult _eddystoneResult({
  String namespaceHex = '61f7ed01000000000001',
  String instanceHex = '000000000002',
  int rssi = -65,
}) {
  final hex = '$namespaceHex$instanceHex';
  final bytes = <int>[
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ];
  final uuid = Guid('0000feaa-0000-1000-8000-00805f9b34fb');
  return ScanResult(
    device: BluetoothDevice.fromId('AA:BB:CC:DD:EE:FF'),
    advertisementData: AdvertisementData(
      advName: 'GivtBeacon',
      txPowerLevel: null,
      appearance: null,
      connectable: false,
      manufacturerData: const {},
      serviceData: {uuid: bytes},
      serviceUuids: [uuid],
    ),
    rssi: rssi,
    timeStamp: DateTime(2026),
  );
}

const _flowContext = ForYouFlowContext(source: ForYouEntrySource.location);

const _testGroup = CollectGroup(
  nameSpace: '61f7ed01000000000001',
  orgName: 'Test Church',
  hasCelebration: false,
  type: CollectGroupType.church,
);

AndroidBleLocationAccess _locationAccess({
  required bool isAndroid,
  bool Function()? isServiceEnabled,
  PermissionStatus permissionStatus = PermissionStatus.granted,
  LocationAccuracyStatus accuracy = LocationAccuracyStatus.precise,
}) {
  return AndroidBleLocationAccess(
    isAndroid: () => isAndroid,
    isLocationServiceEnabled: () async => isServiceEnabled?.call() ?? true,
    locationPermissionStatus: () async => permissionStatus,
    requestLocationPermission: () async => permissionStatus,
    locationAccuracy: () async => accuracy,
  );
}

void main() {
  late _FakeForYouBeaconBleClient bleClient;
  late _FakeCollectGroupRepository repository;
  late _FakeLoggingInfo logger;

  setUp(() {
    bleClient = _FakeForYouBeaconBleClient();
    repository = _FakeCollectGroupRepository([_testGroup]);
    logger = _FakeLoggingInfo();
    AnalyticsHelper.testCaptureOverride = (_, _) async {};
  });

  tearDown(() async {
    AnalyticsHelper.testCaptureOverride = null;
    await bleClient.dispose();
  });

  ForYouBeaconDiscoveryCubit createCubit({
    bool isAndroid = true,
    bool blePermissionGranted = true,
    bool Function()? isLocationServiceEnabled,
  }) {
    return ForYouBeaconDiscoveryCubit(
      collectGroupRepository: repository,
      androidBleLocationAccess: _locationAccess(
        isAndroid: isAndroid,
        isServiceEnabled: isLocationServiceEnabled,
      ),
      bleClient: bleClient,
      isAndroid: () => isAndroid,
      hasAndroidBlePermissions: () async => blePermissionGranted,
      requestAndroidBlePermissions: () async => blePermissionGranted,
      loggingInfo: logger,
    );
  }

  Future<void> startAndroidScan(
    WidgetTester tester,
    ForYouBeaconDiscoveryCubit cubit,
  ) async {
    await cubit.init(_flowContext);
    await tester.pump();
    bleClient.emitAdapterState(BluetoothAdapterState.on);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
  }

  Future<void> closeCubit(
    WidgetTester tester,
    ForYouBeaconDiscoveryCubit cubit,
  ) async {
    await tester.runAsync(cubit.close);
    await tester.pump();
  }

  group('single-flight and active-scan guard', () {
    testWidgets(
      'ignores duplicate triggers while startScan is in flight',
      (tester) async {
        final startCompleter = Completer<void>();
        bleClient.onStartScan = () => startCompleter.future;

        final cubit = createCubit();
        await cubit.init(_flowContext);
        await tester.pump();

        bleClient
          ..emitAdapterState(BluetoothAdapterState.on)
          ..emitAdapterState(BluetoothAdapterState.on);
        unawaited(cubit.onAppResumed());
        await tester.pump();

        expect(bleClient.startScanCalls, 1);

        bleClient.isScanningNow = true;
        startCompleter.complete();
        await tester.pump(const Duration(milliseconds: 120));
        await closeCubit(tester, cubit);
      },
    );

    testWidgets(
      'ignores duplicate triggers while scan is active',
      (tester) async {
        final cubit = createCubit();
        await startAndroidScan(tester, cubit);
        expect(bleClient.startScanCalls, 1);

        bleClient.emitAdapterState(BluetoothAdapterState.on);
        unawaited(cubit.onAppResumed());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(bleClient.startScanCalls, 1);
        await closeCubit(tester, cubit);
      },
    );

    testWidgets(
      'skips restart when isScanning drops and recovers within 450ms',
      (tester) async {
        final cubit = createCubit();
        await startAndroidScan(tester, cubit);
        expect(bleClient.startScanCalls, 1);

        bleClient.emitIsScanning(scanning: false);
        await tester.pump(const Duration(milliseconds: 300));
        bleClient.emitIsScanning(scanning: true);
        await tester.pump(const Duration(milliseconds: 500));

        expect(bleClient.startScanCalls, 1);
        await closeCubit(tester, cubit);
      },
    );

    testWidgets(
      'retries scan after Bluetooth off/on while stop is in flight',
      (tester) async {
        final stopCompleter = Completer<bool>();
        bleClient.onStopScan = () => stopCompleter.future;

        final cubit = createCubit();
        await startAndroidScan(tester, cubit);
        expect(bleClient.startScanCalls, 1);

        bleClient.emitAdapterState(BluetoothAdapterState.off);
        await tester.pump();
        expect(bleClient.stopScanCalls, 1);

        bleClient.emitAdapterState(BluetoothAdapterState.on);
        await tester.pump();
        expect(bleClient.startScanCalls, 1);

        bleClient
          ..onStopScan = null
          ..isScanningNow = false;
        stopCompleter.complete(true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(bleClient.startScanCalls, 2);
        await closeCubit(tester, cubit);
      },
    );

    testWidgets(
      'retries scan when app resumes while stop is in flight',
      (tester) async {
        final stopCompleter = Completer<bool>();
        bleClient.onStopScan = () => stopCompleter.future;

        final cubit = createCubit();
        await startAndroidScan(tester, cubit);
        expect(bleClient.startScanCalls, 1);

        bleClient.emitAdapterState(BluetoothAdapterState.off);
        await tester.pump();
        expect(bleClient.stopScanCalls, 1);

        bleClient.emitAdapterState(BluetoothAdapterState.on);
        unawaited(cubit.onAppResumed());
        await tester.pump();
        expect(bleClient.startScanCalls, 1);

        bleClient
          ..onStopScan = null
          ..isScanningNow = false;
        stopCompleter.complete(true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(bleClient.startScanCalls, 2);
        await closeCubit(tester, cubit);
      },
    );

    testWidgets(
      'retries scan after Bluetooth off/on during already-started recovery',
      (tester) async {
        final cubit = createCubit();
        await startAndroidScan(tester, cubit);
        expect(bleClient.startScanCalls, 1);

        final stopCompleter = Completer<bool>();
        bleClient
          ..onStopScan = (() => stopCompleter.future)
          ..emitScanError(_alreadyStartedError())
          ..emitIsScanning(scanning: false);
        await tester.pump();
        expect(bleClient.stopScanCalls, 1);

        bleClient.emitAdapterState(BluetoothAdapterState.off);
        await tester.pump();
        bleClient.emitAdapterState(BluetoothAdapterState.on);
        await tester.pump();
        expect(bleClient.startScanCalls, 1);

        bleClient
          ..onStopScan = null
          ..isScanningNow = false;
        stopCompleter.complete(true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(bleClient.startScanCalls, greaterThanOrEqualTo(2));
        await closeCubit(tester, cubit);
      },
    );
  });

  group('async SCAN_FAILED_ALREADY_STARTED recovery', () {
    testWidgets(
      'stops on platform, waits settle plus backoff, and avoids tight loop',
      (tester) async {
        final cubit = createCubit();
        await startAndroidScan(tester, cubit);
        expect(bleClient.startScanCalls, 1);

        bleClient
          ..emitScanError(_alreadyStartedError())
          ..emitIsScanning(scanning: false)
          ..emitScanResults(const []);
        await tester.pump();

        expect(bleClient.stopScanCalls, 1);

        await tester.pump(const Duration(milliseconds: 500));
        expect(bleClient.startScanCalls, 1);

        await tester.pump(const Duration(milliseconds: 649));
        expect(bleClient.startScanCalls, 1);

        await tester.pump(const Duration(milliseconds: 1));
        expect(bleClient.startScanCalls, 2);

        await tester.pump(const Duration(milliseconds: 120));
        await closeCubit(tester, cubit);
      },
    );

    testWidgets(
      'recovers when async error arrives during the 120ms post-start settle',
      (tester) async {
        final cubit = createCubit();
        await cubit.init(_flowContext);
        await tester.pump();
        bleClient.emitAdapterState(BluetoothAdapterState.on);
        await tester.pump(const Duration(milliseconds: 50));

        bleClient
          ..emitScanError(_alreadyStartedError())
          ..emitIsScanning(scanning: false);
        await tester.pump();

        expect(bleClient.stopScanCalls, 1);
        await tester.pump(const Duration(milliseconds: 1149));
        expect(bleClient.startScanCalls, 1);

        await tester.pump(const Duration(milliseconds: 1));
        expect(bleClient.startScanCalls, 2);

        await tester.pump(const Duration(milliseconds: 120));
        await closeCubit(tester, cubit);
      },
    );

    testWidgets(
      'recovers when isScanning(false) arrives before scanResults error',
      (tester) async {
        final cubit = createCubit();
        await startAndroidScan(tester, cubit);

        bleClient.emitIsScanning(scanning: false);
        await tester.pump(const Duration(milliseconds: 100));
        bleClient.emitScanError(_alreadyStartedError());
        await tester.pump();

        expect(bleClient.stopScanCalls, 1);

        await tester.pump(const Duration(milliseconds: 500));
        expect(bleClient.startScanCalls, 1);

        await tester.pump(const Duration(milliseconds: 650));
        expect(bleClient.startScanCalls, 2);

        await tester.pump(const Duration(milliseconds: 120));
        await closeCubit(tester, cubit);
      },
    );

    testWidgets(
      'resets backoff after 3s of error-free scanning',
      (tester) async {
        final cubit = createCubit();
        await startAndroidScan(tester, cubit);

        bleClient
          ..emitScanError(_alreadyStartedError())
          ..emitIsScanning(scanning: false);
        await tester.pump(const Duration(milliseconds: 1150));
        expect(bleClient.startScanCalls, 2);

        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(seconds: 3));

        bleClient.emitIsScanning(scanning: false);
        await tester.pump(const Duration(milliseconds: 450));
        expect(bleClient.startScanCalls, 3);

        await tester.pump(const Duration(milliseconds: 120));
        await closeCubit(tester, cubit);
      },
    );

    testWidgets(
      'resets backoff after non-empty scan results',
      (tester) async {
        final cubit = createCubit();
        await startAndroidScan(tester, cubit);

        bleClient
          ..emitScanError(_alreadyStartedError())
          ..emitIsScanning(scanning: false);
        await tester.pump(const Duration(milliseconds: 1150));
        expect(bleClient.startScanCalls, 2);

        await tester.pump(const Duration(milliseconds: 120));
        bleClient.emitScanResults([_eddystoneResult(rssi: -80)]);
        await tester.pump();

        bleClient.emitIsScanning(scanning: false);
        await tester.pump(const Duration(milliseconds: 450));
        expect(bleClient.startScanCalls, 3);

        await tester.pump(const Duration(milliseconds: 120));
        await closeCubit(tester, cubit);
      },
    );
  });

  group('backoff, halt, logging, and thrown already-started errors', () {
    testWidgets(
      'backs off 1s, 2s, 4s, 8s, deduplicates warning, halts on 5th, '
      'and un-halts on resume',
      (tester) async {
        final cubit = createCubit();
        await startAndroidScan(tester, cubit);

        final expectedBackoffs = [
          const Duration(seconds: 1),
          const Duration(seconds: 2),
          const Duration(seconds: 4),
          const Duration(seconds: 8),
        ];

        for (var i = 0; i < expectedBackoffs.length; i++) {
          final expectedCalls = i + 2;
          bleClient
            ..emitScanError(_alreadyStartedError())
            ..emitIsScanning(scanning: false);
          await tester.pump();

          expect(logger.errors, isEmpty);
          expect(logger.warnings, hasLength(1));

          final wait = const Duration(milliseconds: 150) + expectedBackoffs[i];
          await tester.pump(wait - const Duration(milliseconds: 1));
          expect(bleClient.startScanCalls, expectedCalls - 1);

          await tester.pump(const Duration(milliseconds: 1));
          expect(bleClient.startScanCalls, expectedCalls);

          await tester.pump(const Duration(milliseconds: 120));
        }

        bleClient
          ..emitScanError(_alreadyStartedError())
          ..emitIsScanning(scanning: false);
        await tester.pump();

        expect(bleClient.stopScanCalls, 5);
        expect(logger.errors, hasLength(1));
        expect(logger.warnings, hasLength(1));

        await tester.pump(const Duration(seconds: 60));
        expect(bleClient.startScanCalls, 5);

        bleClient.emitAdapterState(BluetoothAdapterState.on);
        await tester.pump(const Duration(seconds: 5));
        expect(bleClient.startScanCalls, 5);

        unawaited(cubit.onAppResumed());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(bleClient.startScanCalls, 6);

        await closeCubit(tester, cubit);
      },
    );

    testWidgets(
      'succeeds silently when thrown ALREADY_STARTED clears on ENG-2622 retry',
      (tester) async {
        var attempts = 0;
        bleClient.onStartScan = () async {
          attempts++;
          if (attempts == 1) {
            throw _alreadyStartedError(function: 'startScan');
          }
          bleClient.emitIsScanning(scanning: true);
        };

        final cubit = createCubit();
        await cubit.init(_flowContext);
        await tester.pump();
        bleClient.emitAdapterState(BluetoothAdapterState.on);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pump(const Duration(milliseconds: 120));

        expect(attempts, 2);
        expect(bleClient.stopScanCalls, 1);
        expect(logger.errors, isEmpty);

        await closeCubit(tester, cubit);
      },
    );

    testWidgets(
      'enters non-fatal recovery when thrown ALREADY_STARTED fails twice',
      (tester) async {
        var attempts = 0;
        bleClient.onStartScan = () async {
          attempts++;
          if (attempts <= 2) {
            throw _alreadyStartedError(function: 'startScan');
          }
          bleClient.emitIsScanning(scanning: true);
        };

        final cubit = createCubit();
        await cubit.init(_flowContext);
        await tester.pump();
        bleClient.emitAdapterState(BluetoothAdapterState.on);
        await tester.pump(const Duration(milliseconds: 150));

        expect(attempts, 2);
        expect(logger.errors, isEmpty);
        expect(logger.warnings, hasLength(1));

        await tester.pump(const Duration(milliseconds: 1150));
        expect(attempts, 3);

        await tester.pump(const Duration(milliseconds: 120));
        await closeCubit(tester, cubit);
      },
    );
  });

  group('authoritative Android stop when Dart reports not scanning', () {
    testWidgets(
      'stops on platform during close, BT off, unauthorized, and location loss',
      (tester) async {
        var locationEnabled = true;
        final closeTargetCubit = createCubit(
          isLocationServiceEnabled: () => locationEnabled,
        );
        await closeTargetCubit.init(_flowContext);
        await tester.pump();
        bleClient.isScanningNow = false;

        await closeCubit(tester, closeTargetCubit);
        expect(bleClient.stopScanCalls, 1);

        final btOffCubit = createCubit();
        await btOffCubit.init(_flowContext);
        await tester.pump();
        bleClient
          ..stopScanCalls = 0
          ..isScanningNow = false
          ..emitAdapterState(BluetoothAdapterState.off);
        await tester.pump();
        expect(bleClient.stopScanCalls, 1);
        expect(bleClient.turnOnCalls, 1);
        await closeCubit(tester, btOffCubit);

        final unauthCubit = createCubit();
        await unauthCubit.init(_flowContext);
        await tester.pump();
        bleClient
          ..stopScanCalls = 0
          ..isScanningNow = false
          ..emitAdapterState(BluetoothAdapterState.unauthorized);
        await tester.pump();
        expect(bleClient.stopScanCalls, 1);
        await closeCubit(tester, unauthCubit);

        final locationCubit = createCubit(
          isLocationServiceEnabled: () => locationEnabled,
        );
        await locationCubit.init(_flowContext);
        await tester.pump();
        bleClient
          ..stopScanCalls = 0
          ..isScanningNow = false;
        locationEnabled = false;
        bleClient.emitAdapterState(BluetoothAdapterState.on);
        await tester.pump();
        expect(bleClient.stopScanCalls, 1);
        await closeCubit(tester, locationCubit);
      },
    );

    testWidgets(
      'logs warning instead of error when speculative stop throws',
      (tester) async {
        bleClient.onStopScan = () async {
          throw Exception('SecurityException');
        };

        final cubit = createCubit();
        await cubit.init(_flowContext);
        await tester.pump();
        bleClient.isScanningNow = false;

        await closeCubit(tester, cubit);

        expect(bleClient.stopScanCalls, 1);
        expect(logger.errors, isEmpty);
        expect(logger.warnings, hasLength(1));
      },
    );
  });

  group('normal Android and iOS lifecycle parity', () {
    testWidgets(
      'resolves matching Eddystone beacon and ignores resume while processing',
      (tester) async {
        final cubit = createCubit();
        final emittedCustom = <ForYouBeaconDiscoveryCustom>[];
        final sub = cubit.stream.listen((state) {
          if (state case CustomState<
            ForYouBeaconDiscoveryUIModel,
            ForYouBeaconDiscoveryCustom
          >(
            :final custom,
          )) {
            emittedCustom.add(custom);
          }
        });

        await startAndroidScan(tester, cubit);
        bleClient.emitScanResults([_eddystoneResult()]);
        await tester.pump();
        expect(bleClient.stopScanCalls, 1);

        unawaited(cubit.onAppResumed());
        await tester.pump(const Duration(milliseconds: 200));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();

        expect(bleClient.startScanCalls, 1);
        expect(logger.errors, isEmpty);
        expect(emittedCustom, hasLength(1));
        final nav = emittedCustom.single as ForYouBeaconNavigateToConfirm;
        expect(nav.flowContext.selectedOrganisation, _testGroup);
        expect(
          nav.flowContext.entryMediumId,
          '61f7ed01000000000001.000000000002',
        );

        await tester.runAsync(sub.cancel);
        await closeCubit(tester, cubit);
      },
    );

    testWidgets(
      'ignores weak RSSI and resumes scanning when org does not resolve',
      (tester) async {
        repository.groups = const [];
        final cubit = createCubit();
        await startAndroidScan(tester, cubit);
        expect(bleClient.startScanCalls, 1);

        bleClient.emitScanResults([_eddystoneResult(rssi: -75)]);
        await tester.pump(const Duration(milliseconds: 300));
        expect(bleClient.stopScanCalls, 0);

        bleClient.emitScanResults([_eddystoneResult()]);
        await tester.pump();
        expect(bleClient.stopScanCalls, 1);

        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 120));
        expect(bleClient.startScanCalls, 2);

        await closeCubit(tester, cubit);
      },
    );

    testWidgets(
      'restarts after 450ms debounce on clean 30s timeout',
      (tester) async {
        final cubit = createCubit();
        await startAndroidScan(tester, cubit);
        expect(bleClient.startScanCalls, 1);

        bleClient.emitIsScanning(scanning: false);
        await tester.pump(const Duration(milliseconds: 449));
        expect(bleClient.startScanCalls, 1);

        await tester.pump(const Duration(milliseconds: 1));
        expect(bleClient.startScanCalls, 2);

        await tester.pump(const Duration(milliseconds: 120));
        await closeCubit(tester, cubit);
      },
    );

    testWidgets(
      'preserves iOS permission-settings resume without location checks',
      (tester) async {
        final cubit = createCubit(
          isAndroid: false,
          isLocationServiceEnabled: () => false,
        );
        await cubit.init(_flowContext);
        await tester.pump();

        bleClient
          ..emitAdapterState(BluetoothAdapterState.unauthorized)
          ..adapterStateNow = BluetoothAdapterState.on;
        await tester.pump();

        unawaited(cubit.onAppResumed());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(bleClient.startScanCalls, 1);
        final state = cubit.state;
        expect(
          state,
          isA<
            DataState<ForYouBeaconDiscoveryUIModel, ForYouBeaconDiscoveryCustom>
          >(),
        );
        final data =
            (state
                    as DataState<
                      ForYouBeaconDiscoveryUIModel,
                      ForYouBeaconDiscoveryCustom
                    >)
                .data;
        expect(data.phase, ForYouBeaconDiscoveryPhase.searching);

        await closeCubit(tester, cubit);
      },
    );
  });
}
