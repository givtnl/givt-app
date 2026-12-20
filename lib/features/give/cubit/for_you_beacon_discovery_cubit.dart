import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:givt_app/core/enums/analytics_event_name.dart';
import 'package:givt_app/core/logging/logging_service.dart';
import 'package:givt_app/features/give/cubit/for_you_beacon_discovery_custom.dart';
import 'package:givt_app/features/give/cubit/for_you_beacon_discovery_uimodel.dart';
import 'package:givt_app/features/give/models/for_you_flow_context.dart';
import 'package:givt_app/features/give/utils/android_ble_location_access.dart';
import 'package:givt_app/features/give/utils/for_you_beacon_ble_client.dart';
import 'package:givt_app/features/give/utils/for_you_beacon_scan_errors.dart';
import 'package:givt_app/features/give/utils/for_you_beacon_scan_start.dart';
import 'package:givt_app/features/give/utils/for_you_discovery_resolvers.dart';
import 'package:givt_app/shared/bloc/base_state.dart';
import 'package:givt_app/shared/bloc/common_cubit.dart';
import 'package:givt_app/shared/repositories/collect_group_repository.dart';
import 'package:givt_app/utils/analytics_helper.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sprintf/sprintf.dart';

enum _BleScanLifecycleState {
  idle,
  starting,
  scanning,
  recovering,
  stopping,
  halted,
}

/// Orchestrates BLE beacon discovery for the For You flow: scan sessions,
/// permission/adapter handling, org resolution, and navigation side effects.
class ForYouBeaconDiscoveryCubit
    extends
        CommonCubit<ForYouBeaconDiscoveryUIModel, ForYouBeaconDiscoveryCustom> {
  ForYouBeaconDiscoveryCubit({
    required CollectGroupRepository collectGroupRepository,
    AndroidBleLocationAccess? androidBleLocationAccess,
    ForYouBeaconBleClient? bleClient,
    bool Function()? isAndroid,
    Future<bool> Function()? hasAndroidBlePermissions,
    Future<bool> Function()? requestAndroidBlePermissions,
    LoggingInfo? loggingInfo,
  }) : _collectGroupRepository = collectGroupRepository,
       _androidBleLocationAccess =
           androidBleLocationAccess ?? AndroidBleLocationAccess(),
       _bleClient = bleClient ?? const ForYouBeaconBleClient(),
       _isAndroid = isAndroid ?? _defaultIsAndroid,
       _hasAndroidBlePermissionsOverride = hasAndroidBlePermissions,
       _requestAndroidBlePermissionsOverride = requestAndroidBlePermissions,
       _loggingInfo = loggingInfo ?? LoggingInfo.instance,
       super(const BaseState.loading());

  static const Duration _scanTimeout = Duration(seconds: 30);
  static const Duration _baseRestartDelay = Duration.zero;
  static const Duration _scanStoppedDebounceDelay = Duration(milliseconds: 450);
  static const Duration _postStartSettleDelay = Duration(milliseconds: 120);
  static const Duration _scanStabilityDuration = Duration(seconds: 3);
  static const int _maxConsecutiveScanFailures = 5;
  static const int _maxRecoveryBackoffSeconds = 8;

  final CollectGroupRepository _collectGroupRepository;
  final AndroidBleLocationAccess _androidBleLocationAccess;
  final ForYouBeaconBleClient _bleClient;
  final bool Function() _isAndroid;
  final Future<bool> Function()? _hasAndroidBlePermissionsOverride;
  final Future<bool> Function()? _requestAndroidBlePermissionsOverride;
  final LoggingInfo _loggingInfo;

  ForYouFlowContext? _flowContext;
  bool _closing = false;
  bool _isProcessingBeacon = false;
  bool _isBleSupported = true;
  ForYouBeaconDiscoveryPhase _phase = ForYouBeaconDiscoveryPhase.searching;

  StreamSubscription<BluetoothAdapterState>? _adapterSubscription;
  StreamSubscription<List<ScanResult>>? _scanResultsSubscription;
  StreamSubscription<bool>? _isScanningSubscription;
  Timer? _restartTimer;
  Timer? _scanStoppedDebounce;
  Timer? _scanStableTimer;

  _BleScanLifecycleState _scanState = _BleScanLifecycleState.idle;
  int _scanEpoch = 0;
  int _consecutiveScanFailures = 0;
  bool _loggedAlreadyStartedRecoveryWarning = false;

  /// Set when [_ensureScanning] is requested while a start, stop, or recovery
  /// is in flight. Retried after stop returns to idle so adapter/resume
  /// triggers are not dropped.
  bool _pendingScanStart = false;
  bool _retryingPendingScanStart = false;

  /// Prevents overlapping Android BLE/location `.request()` from init,
  /// resume, and the permission-dialog pause/resume cycle.
  bool _permissionsInFlight = false;

  static bool _defaultIsAndroid() => Platform.isAndroid;

  void _logBle(String message) {
    if (kDebugMode) {
      _loggingInfo.debug(
        '[ForYouBeacon] $message',
        methodName: 'ble',
      );
    }
  }

  void _cancelScanTimers() {
    _scanStoppedDebounce?.cancel();
    _scanStoppedDebounce = null;
    _restartTimer?.cancel();
    _restartTimer = null;
    _scanStableTimer?.cancel();
    _scanStableTimer = null;
  }

  void _resetRecoveryState({bool clearHalted = false}) {
    _consecutiveScanFailures = 0;
    _loggedAlreadyStartedRecoveryWarning = false;
    if (clearHalted && _scanState == _BleScanLifecycleState.halted) {
      _scanState = _BleScanLifecycleState.idle;
    }
  }

  Duration _backoffDelayForFailures(int failures) {
    if (failures <= 0) {
      return _baseRestartDelay;
    }
    final seconds = (1 << (failures - 1)).clamp(1, _maxRecoveryBackoffSeconds);
    return Duration(seconds: seconds);
  }

  void _armScanStabilityTimer(int epoch) {
    _scanStableTimer?.cancel();
    _scanStableTimer = Timer(_scanStabilityDuration, () {
      _scanStableTimer = null;
      if (epoch != _scanEpoch || _closing || _isProcessingBeacon) return;
      if (_scanState != _BleScanLifecycleState.scanning) return;
      if (!_bleClient.isScanningNow) return;
      _resetRecoveryState();
    });
  }

  bool _isStaleStart(int epoch) {
    if (epoch != _scanEpoch) {
      return true;
    }
    if (_closing ||
        _isProcessingBeacon ||
        _phase != ForYouBeaconDiscoveryPhase.searching) {
      _scanState = _BleScanLifecycleState.idle;
      _pendingScanStart = false;
      return true;
    }
    return false;
  }

  /// Call once when the page is ready with the current flow context.
  Future<void> init(ForYouFlowContext flowContext) async {
    _flowContext = flowContext;

    final supported = await _bleClient.isSupported();
    if (_closing) return;
    if (!supported) {
      _isBleSupported = false;
      await _emitNavigateToList();
      return;
    }

    if (_isAndroid()) {
      await _requestAndroidPermissionsAndUpdatePhase();
      if (_closing) return;
    }

    _adapterSubscription = _bleClient.adapterState.listen(
      _onAdapterStateChanged,
      onError: (Object e, StackTrace s) {
        _loggingInfo.error(
          'ForYou beacon adapterState error: $e',
          methodName: 'adapterState',
        );
      },
    );

    _isScanningSubscription = _bleClient.isScanning.listen(
      _onIsScanningChanged,
      onError: (Object e, StackTrace s) {
        _loggingInfo.error(
          'ForYou beacon isScanning error: $e',
          methodName: 'isScanning',
        );
      },
    );

    _emitData();
  }

  /// Re-check permissions after returning from system settings (or similar).
  Future<void> onAppResumed() async {
    if (_closing || _isProcessingBeacon || _flowContext == null) return;

    if (_isAndroid()) {
      if (!await _requestAndroidPermissionsAndUpdatePhase()) {
        return;
      }
      if (_closing || _isProcessingBeacon) return;
      final wasNotSearching = _phase != ForYouBeaconDiscoveryPhase.searching;
      _setPhase(ForYouBeaconDiscoveryPhase.searching);
      if (wasNotSearching || _scanState == _BleScanLifecycleState.halted) {
        _resetRecoveryState(clearHalted: true);
      }
      if (_bleClient.adapterStateNow == BluetoothAdapterState.on) {
        _ensureScanResultsSubscription();
        await _ensureScanning(reason: 'app_resumed_android');
      }
      return;
    }

    if (_phase == ForYouBeaconDiscoveryPhase.bluetoothPermissionSettings &&
        _bleClient.adapterStateNow == BluetoothAdapterState.on) {
      _setPhase(ForYouBeaconDiscoveryPhase.searching);
      _resetRecoveryState(clearHalted: true);
      _ensureScanResultsSubscription();
      await _ensureScanning(reason: 'app_resumed_ios');
      return;
    }

    if (_phase == ForYouBeaconDiscoveryPhase.searching &&
        _scanState == _BleScanLifecycleState.halted &&
        _bleClient.adapterStateNow == BluetoothAdapterState.on) {
      _resetRecoveryState(clearHalted: true);
      _ensureScanResultsSubscription();
      await _ensureScanning(reason: 'app_resumed_ios_unhalt');
    }
  }

  /// Opens system settings (Bluetooth / app permissions).
  Future<void> openSystemSettings() => openAppSettings();

  Future<void> _emitNavigateToList() async {
    _closing = true;
    await _teardownBle();
    final flow = _flowContext;
    if (flow != null) {
      emitCustom(ForYouBeaconNavigateToList(flow));
    }
  }

  /// Requests BLE (+ location) in one batched dialog when needed.
  /// Returns false when Bluetooth scan/connect was not granted (and sets
  /// the Bluetooth settings phase) or when location is not ready.
  Future<bool> _requestAndroidPermissionsAndUpdatePhase() async {
    if (_permissionsInFlight) {
      return false;
    }
    _permissionsInFlight = true;
    try {
      final granted = await _requestAndroidBlePermissions();
      if (!granted) {
        _setPhase(ForYouBeaconDiscoveryPhase.bluetoothPermissionSettings);
        return false;
      }
      return await _ensureAndroidLocationReady();
    } finally {
      _permissionsInFlight = false;
    }
  }

  Future<bool> _requestAndroidBlePermissions() async {
    final override = _requestAndroidBlePermissionsOverride;
    if (override != null) {
      return override();
    }
    if (await _hasAndroidBlePermissions()) {
      return true;
    }
    try {
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.location,
      ].request();
      final scan = statuses[Permission.bluetoothScan];
      final connect = statuses[Permission.bluetoothConnect];
      return (scan?.isGranted ?? false) && (connect?.isGranted ?? false);
    } on PlatformException catch (e) {
      _loggingInfo.warning(
        'Android BLE permission request already running: $e',
        methodName: '_requestAndroidBlePermissions',
      );
      return _hasAndroidBlePermissions();
    }
  }

  Future<bool> _hasAndroidBlePermissions() async {
    final override = _hasAndroidBlePermissionsOverride;
    if (override != null) {
      return override();
    }
    if (!_isAndroid()) return true;
    final scan = await Permission.bluetoothScan.status;
    final connect = await Permission.bluetoothConnect.status;
    return scan.isGranted && connect.isGranted;
  }

  /// Returns true when Android location is ready for BLE scanning (or the
  /// platform is not Android). Sets a location UI phase and stops scanning
  /// when services, permission, or fine accuracy are missing.
  Future<bool> _ensureAndroidLocationReady() async {
    final status = await _androidBleLocationAccess.ensureReady();
    switch (status) {
      case AndroidBleLocationStatus.ready:
        return true;
      case AndroidBleLocationStatus.serviceDisabled:
        if (_phase != ForYouBeaconDiscoveryPhase.locationOff) {
          await AnalyticsHelper.logEvent(
            eventName: AnalyticsEventName.forYouLocationServiceOff,
          );
        }
        _setPhase(ForYouBeaconDiscoveryPhase.locationOff);
        await _stopScanSafe();
        return false;
      case AndroidBleLocationStatus.permissionDenied:
      case AndroidBleLocationStatus.reducedAccuracy:
        if (_phase != ForYouBeaconDiscoveryPhase.locationPermissionSettings) {
          await AnalyticsHelper.logEvent(
            eventName: AnalyticsEventName.forYouLocationPermissionDenied,
          );
        }
        _setPhase(ForYouBeaconDiscoveryPhase.locationPermissionSettings);
        await _stopScanSafe();
        return false;
    }
  }

  void _setPhase(ForYouBeaconDiscoveryPhase phase) {
    _phase = phase;
    _emitData();
  }

  void _emitData() {
    emitData(
      ForYouBeaconDiscoveryUIModel(phase: _phase),
    );
  }

  void _ensureScanResultsSubscription() {
    if (_scanResultsSubscription != null) {
      return;
    }
    _scanResultsSubscription = _bleClient.scanResults.listen(
      _onScanResults,
      onError: _onScanResultsError,
    );
  }

  void _onScanResultsError(Object e, StackTrace s) {
    if (_closing || _isProcessingBeacon) return;
    if (_phase != ForYouBeaconDiscoveryPhase.searching) return;

    if (isBleScanAlreadyStartedError(e)) {
      if (_scanState == _BleScanLifecycleState.recovering ||
          _scanState == _BleScanLifecycleState.stopping ||
          _scanState == _BleScanLifecycleState.halted) {
        return;
      }
      unawaited(_handleAlreadyStartedRecovery(source: 'scanResults', error: e));
      return;
    }

    _scanStableTimer?.cancel();
    _scanStableTimer = null;
    _consecutiveScanFailures++;
    _loggingInfo.error(
      'ForYou beacon scanResults error: $e',
      methodName: 'scanResults',
    );
    if (_consecutiveScanFailures >= _maxConsecutiveScanFailures) {
      _scanEpoch++;
      _cancelScanTimers();
      _scanState = _BleScanLifecycleState.halted;
      _pendingScanStart = false;
    }
  }

  Future<void> _handleAlreadyStartedRecovery({
    required String source,
    required Object error,
  }) async {
    final epoch = ++_scanEpoch;
    _scanState = _BleScanLifecycleState.recovering;
    _cancelScanTimers();
    _consecutiveScanFailures++;

    if (!_loggedAlreadyStartedRecoveryWarning) {
      _loggedAlreadyStartedRecoveryWarning = true;
      _loggingInfo.warning(
        'ForYou beacon scan already started ($source); stopping on platform '
        'and backing off',
        methodName: 'scanRecovery',
      );
    } else {
      _logBle(
        'scan already started ($source); failure=$_consecutiveScanFailures',
      );
    }

    var stoppedOnPlatform = false;
    try {
      stoppedOnPlatform = await _bleClient.stopScanOnPlatform();
    } on Object catch (e, s) {
      _loggingInfo
        ..warning(
          'ForYou beacon recovery stopScan failed ($source): $e',
          methodName: 'scanRecovery',
        )
        ..logExceptionForDebug(e, stacktrace: s);
    }

    if (epoch != _scanEpoch ||
        _closing ||
        _isProcessingBeacon ||
        _phase != ForYouBeaconDiscoveryPhase.searching) {
      return;
    }

    if (_consecutiveScanFailures >= _maxConsecutiveScanFailures) {
      _scanState = _BleScanLifecycleState.halted;
      _pendingScanStart = false;
      _loggingInfo.error(
        'ForYou beacon scan recovery exhausted after '
        '$_consecutiveScanFailures attempts ($source): $error',
        methodName: 'scanRecovery',
      );
      return;
    }

    if (_isAndroid() && stoppedOnPlatform) {
      await Future<void>.delayed(forYouBeaconAndroidStopSettleDelay);
    }

    if (epoch != _scanEpoch ||
        _closing ||
        _isProcessingBeacon ||
        _phase != ForYouBeaconDiscoveryPhase.searching) {
      return;
    }

    _scheduleScanRestart(
      reason: '${source}_already_started_recovery',
      expectedEpoch: epoch,
    );
  }

  Future<void> _onAdapterStateChanged(BluetoothAdapterState state) async {
    if (_closing) return;

    _logBle(
      'adapterState=$state phase=$_phase scanState=$_scanState '
      'isScanningNow=${_bleClient.isScanningNow}',
    );

    switch (state) {
      case BluetoothAdapterState.on:
        final wasNotSearching = _phase != ForYouBeaconDiscoveryPhase.searching;
        if (_isAndroid() && !await _hasAndroidBlePermissions()) {
          _setPhase(ForYouBeaconDiscoveryPhase.bluetoothPermissionSettings);
          await _stopScanSafe();
          return;
        }
        // Location must be ready before searching so a location-blocked
        // screen does not flash the searching UI when adapter re-emits on.
        if (!await _ensureAndroidLocationReady()) {
          return;
        }
        if (_closing) return;
        _setPhase(ForYouBeaconDiscoveryPhase.searching);
        if (wasNotSearching) {
          _resetRecoveryState(clearHalted: true);
        }
        _ensureScanResultsSubscription();
        await _ensureScanning(reason: 'adapter_on');
      case BluetoothAdapterState.off:
        await _stopScanSafe();
        if (_closing) return;
        if (_isAndroid()) {
          try {
            await _bleClient.turnOn(timeoutSeconds: 10);
            return;
          } on Object catch (e, s) {
            _loggingInfo
              ..error(
                'ForYou beacon turnOn failed: $e',
                methodName: 'turnOn',
              )
              ..logExceptionForDebug(e, stacktrace: s);
          }
        }
        if (_closing) return;
        await AnalyticsHelper.logEvent(
          eventName: AnalyticsEventName.forYouLocationServiceOff,
        );
        _setPhase(ForYouBeaconDiscoveryPhase.bluetoothOff);
      case BluetoothAdapterState.unauthorized:
        _setPhase(ForYouBeaconDiscoveryPhase.bluetoothPermissionSettings);
        await _stopScanSafe();
      case BluetoothAdapterState.unavailable:
        await AnalyticsHelper.logEvent(
          eventName: AnalyticsEventName.forYouLocationServiceOff,
        );
        _setPhase(ForYouBeaconDiscoveryPhase.bluetoothOff);
        await _stopScanSafe();
      case BluetoothAdapterState.unknown:
      case BluetoothAdapterState.turningOn:
      case BluetoothAdapterState.turningOff:
        break;
    }
  }

  void _onIsScanningChanged(bool isScanning) {
    _logBle(
      'isScanning stream: active=$isScanning '
      'isScanningNow=${_bleClient.isScanningNow} phase=$_phase '
      'scanState=$_scanState processingBeacon=$_isProcessingBeacon',
    );

    if (isScanning) {
      _scanStoppedDebounce?.cancel();
      _scanStoppedDebounce = null;
      if (_scanState != _BleScanLifecycleState.recovering &&
          _restartTimer != null) {
        _restartTimer!.cancel();
        _restartTimer = null;
        _logBle('cancelled pending scan restart (isScanning true again)');
      }
      if (_scanState == _BleScanLifecycleState.scanning &&
          _scanStableTimer == null &&
          _consecutiveScanFailures > 0) {
        _armScanStabilityTimer(_scanEpoch);
      }
      return;
    }

    if (_closing || _isProcessingBeacon) return;
    if (_phase != ForYouBeaconDiscoveryPhase.searching) return;
    if (_scanState != _BleScanLifecycleState.scanning) return;
    if (_bleClient.isScanningNow) return;

    _scanStableTimer?.cancel();
    _scanStableTimer = null;
    _startScanStoppedDebounce(expectedEpoch: _scanEpoch);
  }

  void _startScanStoppedDebounce({required int expectedEpoch}) {
    _scanStoppedDebounce?.cancel();
    _scanStoppedDebounce = Timer(_scanStoppedDebounceDelay, () {
      _scanStoppedDebounce = null;
      if (expectedEpoch != _scanEpoch || _closing || _isProcessingBeacon) {
        return;
      }
      if (_phase != ForYouBeaconDiscoveryPhase.searching) return;
      if (_scanState != _BleScanLifecycleState.scanning) return;
      if (_bleClient.isScanningNow) {
        _logBle(
          'debounced scan-stopped: still scanning after debounce — skip '
          'scheduleRestart',
        );
        return;
      }
      _scanState = _BleScanLifecycleState.idle;
      _scheduleScanRestart(
        reason: 'isScanning_stream_false',
        expectedEpoch: expectedEpoch,
      );
    });
  }

  void _scheduleScanRestart({
    required String reason,
    required int expectedEpoch,
  }) {
    if (_closing || _isProcessingBeacon) return;
    if (_phase != ForYouBeaconDiscoveryPhase.searching) return;
    if (_scanState == _BleScanLifecycleState.halted ||
        _scanState == _BleScanLifecycleState.stopping) {
      return;
    }

    _restartTimer?.cancel();
    final delay = _backoffDelayForFailures(_consecutiveScanFailures);
    _logBle(
      'scheduleRestart in ${delay.inMilliseconds}ms '
      '(failures=$_consecutiveScanFailures) reason=$reason',
    );
    _restartTimer = Timer(delay, () {
      _restartTimer = null;
      if (expectedEpoch != _scanEpoch || _closing || _isProcessingBeacon) {
        return;
      }
      if (_phase != ForYouBeaconDiscoveryPhase.searching) return;
      if (_scanState == _BleScanLifecycleState.halted ||
          _scanState == _BleScanLifecycleState.stopping) {
        return;
      }
      _scanState = _BleScanLifecycleState.idle;
      unawaited(_ensureScanning(reason: 'timer_after_$reason'));
    });
  }

  bool _shouldQueueScanStart(_BleScanLifecycleState state) {
    return state == _BleScanLifecycleState.starting ||
        state == _BleScanLifecycleState.stopping ||
        state == _BleScanLifecycleState.recovering;
  }

  Future<void> _retryPendingScanStart({required String reason}) async {
    if (!_pendingScanStart || _retryingPendingScanStart) return;
    if (_closing ||
        _isProcessingBeacon ||
        _phase != ForYouBeaconDiscoveryPhase.searching) {
      _pendingScanStart = false;
      return;
    }
    if (_scanState != _BleScanLifecycleState.idle) return;

    _retryingPendingScanStart = true;
    try {
      await _ensureScanning(reason: reason);
    } finally {
      _retryingPendingScanStart = false;
    }
  }

  Future<void> _ensureScanning({required String reason}) async {
    if (_closing || _isProcessingBeacon) return;
    if (_phase != ForYouBeaconDiscoveryPhase.searching) return;
    if (_scanState != _BleScanLifecycleState.idle) {
      if (_shouldQueueScanStart(_scanState)) {
        _pendingScanStart = true;
      }
      _logBle('ensureScanning skip: state=$_scanState (reason=$reason)');
      return;
    }

    _pendingScanStart = false;

    if (_bleClient.isScanningNow) {
      _scanState = _BleScanLifecycleState.scanning;
      _logBle('ensureScanning skip: already scanning (reason=$reason)');
      return;
    }

    final epoch = ++_scanEpoch;
    _scanState = _BleScanLifecycleState.starting;
    _cancelScanTimers();

    if (_isAndroid() && !await _hasAndroidBlePermissions()) {
      if (_isStaleStart(epoch)) return;
      _scanState = _BleScanLifecycleState.idle;
      _setPhase(ForYouBeaconDiscoveryPhase.bluetoothPermissionSettings);
      return;
    }
    if (_isStaleStart(epoch)) return;

    if (_bleClient.adapterStateNow != BluetoothAdapterState.on) {
      _scanState = _BleScanLifecycleState.idle;
      _logBle('ensureScanning skip: adapter not on (reason=$reason)');
      return;
    }

    if (!await _ensureAndroidLocationReady()) {
      if (_isStaleStart(epoch)) return;
      _scanState = _BleScanLifecycleState.idle;
      return;
    }
    if (_isStaleStart(epoch)) return;

    if (_bleClient.isScanningNow) {
      _scanState = _BleScanLifecycleState.scanning;
      _logBle(
        'ensureScanning skip: already scanning after checks (reason=$reason)',
      );
      return;
    }

    _logBle('startScan begin reason=$reason');

    try {
      await startForYouBeaconScanWithAlreadyStartedRetry(
        startScan: () => _bleClient.startScan(
          timeout: _scanTimeout,
          androidUsesFineLocation: true,
        ),
        stopOnPlatform: _bleClient.stopScanOnPlatform,
        androidSettleAfterPlatformStop: _isAndroid(),
      );
      _logBle(
        'startScan invoked OK reason=$reason (returns before 30s timeout '
        'elapses; timeout stops scan on native side)',
      );
    } on Object catch (e, s) {
      if (_isStaleStart(epoch)) return;
      if (isBleScanAlreadyStartedError(e)) {
        await _handleAlreadyStartedRecovery(source: 'startScan', error: e);
        return;
      }
      _consecutiveScanFailures++;
      _loggingInfo
        ..error(
          'ForYou beacon startScan failed: $e',
          methodName: 'startScan',
        )
        ..logExceptionForDebug(e, stacktrace: s);
      if (!await _ensureAndroidLocationReady()) {
        if (_isStaleStart(epoch)) return;
        _scanState = _BleScanLifecycleState.idle;
        return;
      }
      if (_isStaleStart(epoch)) return;
      if (_consecutiveScanFailures >= _maxConsecutiveScanFailures) {
        _scanState = _BleScanLifecycleState.halted;
        _pendingScanStart = false;
        return;
      }
      _scanState = _BleScanLifecycleState.recovering;
      _scheduleScanRestart(reason: 'startScan_failed', expectedEpoch: epoch);
      return;
    }

    // Wait briefly so FBP updates isScanning and surfaces immediate async
    // onScanFailed errors before another trigger can call startScan.
    await Future<void>.delayed(_postStartSettleDelay);
    if (_isStaleStart(epoch)) return;

    _scanState = _BleScanLifecycleState.scanning;
    _pendingScanStart = false;
    if (_bleClient.isScanningNow) {
      _armScanStabilityTimer(epoch);
    } else {
      _startScanStoppedDebounce(expectedEpoch: epoch);
    }
  }

  Future<void> _onScanResults(List<ScanResult> results) async {
    if (_closing || _isProcessingBeacon) return;

    if (results.isNotEmpty) {
      _scanStableTimer?.cancel();
      _scanStableTimer = null;
      _resetRecoveryState();
    }

    for (final scanResult in results) {
      if (_closing || _isProcessingBeacon) return;

      if (scanResult.advertisementData.advName.isEmpty) continue;
      if (scanResult.advertisementData.serviceData.isEmpty) continue;
      if (scanResult.advertisementData.serviceUuids.isEmpty) continue;

      final serviceUuid = scanResult.advertisementData.serviceUuids.first;
      if (!scanResult.advertisementData.serviceData.containsKey(serviceUuid)) {
        continue;
      }

      if (scanResult.rssi < -69) continue;

      final hex = StringBuffer();
      for (final b in scanResult.advertisementData.serviceData[serviceUuid]!) {
        hex.write(sprintf('%02x', [b]));
      }
      final beaconData = hex.toString();

      final contains =
          beaconData.contains('61f7ed01') ||
          beaconData.contains('61f7ed02') ||
          beaconData.contains('61f7ed03');
      if (!contains) continue;

      final startIndex = beaconData.indexOf('61f7ed');
      if (startIndex < 0) continue;
      if (startIndex + 32 > beaconData.length) continue;

      final namespace = beaconData.substring(startIndex, startIndex + 20);
      final instance = beaconData.substring(startIndex + 20, startIndex + 32);
      final beaconId = '$namespace.$instance';

      _isProcessingBeacon = true;
      await _stopScanSafe();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (_closing) return;
      await _resolveAndContinueOrNavigate(beaconId);
      return;
    }
  }

  Future<void> _resolveAndContinueOrNavigate(String beaconId) async {
    try {
      final collectGroup =
          await ForYouDiscoveryResolvers.resolveCollectGroupFromBeaconId(
            beaconId,
            collectGroupRepository: _collectGroupRepository,
          );
      if (_closing) return;

      if (collectGroup == null) {
        _isProcessingBeacon = false;
        await _ensureScanning(reason: 'resolver_null_resume');
        return;
      }

      await AnalyticsHelper.logEvent(
        eventName: AnalyticsEventName.forYouOrganisationSelected,
      );
      if (_closing) return;

      _closing = true;
      await _teardownBle();
      final flow = _flowContext;
      if (flow != null) {
        emitCustom(
          ForYouBeaconNavigateToConfirm(
            flow
                .copyWith(selectedOrganisation: collectGroup)
                .copyWith(entryMediumId: beaconId),
          ),
        );
      }
    } on Object catch (e, s) {
      _loggingInfo
        ..error(
          'ForYou beacon resolve failed: $e',
          methodName: 'resolveCollectGroupFromBeaconId',
        )
        ..logExceptionForDebug(e, stacktrace: s);
      if (_closing) return;
      _isProcessingBeacon = false;
      await _ensureScanning(reason: 'resolve_exception_resume');
    }
  }

  Future<void> _stopScanSafe() async {
    final epoch = ++_scanEpoch;
    _cancelScanTimers();
    _scanState = _BleScanLifecycleState.stopping;

    if (!_isBleSupported) {
      if (epoch == _scanEpoch) {
        _scanState = _BleScanLifecycleState.idle;
      }
      return;
    }

    final wasScanning = _bleClient.isScanningNow;
    try {
      await _bleClient.stopScanOnPlatform();
    } on Object catch (e, s) {
      if (wasScanning) {
        _loggingInfo.error(
          'ForYou beacon stopScan: $e',
          methodName: 'stopScan',
        );
      } else {
        _loggingInfo.warning(
          'ForYou beacon speculative stopScan failed: $e',
          methodName: 'stopScan',
        );
      }
      _loggingInfo.logExceptionForDebug(e, stacktrace: s);
    } finally {
      if (epoch == _scanEpoch &&
          _scanState == _BleScanLifecycleState.stopping) {
        _scanState = _BleScanLifecycleState.idle;
      }
    }
    if (epoch == _scanEpoch) {
      await _retryPendingScanStart(reason: 'pending_after_stop');
    }
  }

  Future<void> _teardownBle() async {
    _scanEpoch++;
    _cancelScanTimers();
    await _scanResultsSubscription?.cancel();
    _scanResultsSubscription = null;
    await _adapterSubscription?.cancel();
    _adapterSubscription = null;
    await _isScanningSubscription?.cancel();
    _isScanningSubscription = null;
    await _stopScanSafe();
  }

  @override
  Future<void> close() async {
    _closing = true;
    await _teardownBle();
    return super.close();
  }
}
