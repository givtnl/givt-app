import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:givt_app/app/injection/injection.dart';
import 'package:givt_app/app/routes/routes.dart';
import 'package:givt_app/core/enums/analytics_event_name.dart';
import 'package:givt_app/core/enums/collect_group_type.dart';
import 'package:givt_app/features/family/features/qr_scanner/cubit/camera_cubit.dart';
import 'package:givt_app/features/family/shared/widgets/loading/custom_progress_indicator.dart';
import 'package:givt_app/features/give/models/for_you_flow_context.dart';
import 'package:givt_app/features/give/utils/for_you_discovery_resolvers.dart';
import 'package:givt_app/features/give/widgets/camera_permission_eu_dialog.dart';
import 'package:givt_app/features/give/widgets/widgets.dart';
import 'package:givt_app/l10n/l10n.dart';
import 'package:givt_app/shared/models/analytics_event.dart';
import 'package:givt_app/shared/widgets/errors/scanner_error_widget.dart';
import 'package:givt_app/utils/analytics_helper.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

class ForYouQrDiscoveryPage extends StatefulWidget {
  const ForYouQrDiscoveryPage({
    required this.flowContext,
    this.cameraCubit,
    this.launchExternalUrl,
    this.scannerBuilder,
    this.stopScanner,
    this.startScanner,
    super.key,
  });

  final ForYouFlowContext flowContext;
  final CameraCubit? cameraCubit;
  final Future<bool> Function(Uri uri, {required LaunchMode mode})?
  launchExternalUrl;
  final Widget Function(
    BuildContext context,
    void Function(BarcodeCapture capture) onDetect,
  )?
  scannerBuilder;
  final Future<void> Function()? stopScanner;
  final Future<void> Function()? startScanner;

  static const Set<String> _pledgeHosts = {
    'pledge.givtapp.net',
    'dev-pledge.givtapp.net',
  };

  /// Returns the first scanned [Uri] whose scheme is `http` or `https` and
  /// whose host is a supported Givt pledge host, or `null` otherwise.
  static Uri? extractPledgeUri(List<Barcode> barcodes) {
    for (final barcode in barcodes) {
      final rawValue = barcode.rawValue?.trim();
      if (rawValue == null || rawValue.isEmpty) continue;

      final uri = Uri.tryParse(rawValue);
      if (uri == null) continue;

      final scheme = uri.scheme.toLowerCase();
      if (scheme != 'http' && scheme != 'https') continue;

      if (_pledgeHosts.contains(uri.host.toLowerCase())) {
        return uri;
      }
    }

    return null;
  }

  /// Checks if the given barcodes contain a Givt QR code.
  /// Returns the encoded medium id if it is a Givt QR code,
  /// otherwise null.
  static String? isGivtQRCode(List<Barcode> barcodes) {
    for (final barcode in barcodes) {
      final rawValue = barcode.rawValue;
      if (rawValue == null) continue;

      final uri = Uri.tryParse(rawValue);
      if (uri == null) continue;

      final encodedMediumId = uri.queryParameters['code'];
      if (encodedMediumId == null) continue;

      return encodedMediumId;
    }

    return null;
  }

  @override
  State<ForYouQrDiscoveryPage> createState() => _ForYouQrDiscoveryPageState();
}

class _ForYouQrDiscoveryPageState extends State<ForYouQrDiscoveryPage>
    with WidgetsBindingObserver {
  MobileScannerController? _controller;
  late final CameraCubit _cameraCubit;

  bool _isProcessing = false;
  bool _isStartingScanner = false;
  bool _awaitingExternalBrowserReturn = false;
  bool _isLaunchingExternalUrl = false;
  bool _resumedDuringExternalLaunch = false;

  /// Pledge link opened in the external browser. Ignored after the user
  /// returns until it leaves the camera, so the same QR still in frame does
  /// not launch again.
  Uri? _suppressedPledgeUri;
  Timer? _pledgeSuppressionTimer;

  /// Longer than [MobileScannerController]'s 250ms detection timeout, so
  /// repeated frames of a pledge QR that is still in view are one scan.
  static const Duration _pledgeRescanGap = Duration(milliseconds: 750);
  double _zoomScale = QrScannerZoom.minScale;
  double _pinchStartZoom = QrScannerZoom.minScale;
  double? _openingZoom;
  bool _ownsZoom = false;
  bool _awaitingOpeningZoom = true;

  double get _restZoom => _openingZoom ?? QrScannerZoom.minScale;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cameraCubit = widget.cameraCubit ?? getIt<CameraCubit>();
    if (widget.scannerBuilder == null) {
      _controller = MobileScannerController()..addListener(_adoptOpeningZoom);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _cameraCubit.checkCameraPermission();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_awaitingExternalBrowserReturn) {
      return;
    }
    if (_isLaunchingExternalUrl) {
      _resumedDuringExternalLaunch = true;
      return;
    }
    unawaited(_resumeAfterExternalBrowser());
  }

  @override
  void dispose() {
    _pledgeSuppressionTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _controller?.removeListener(_adoptOpeningZoom);
    _controller?.dispose();
    super.dispose();
  }

  void _beginOpeningCapture() {
    _openingZoom = null;
    _ownsZoom = false;
    _awaitingOpeningZoom = true;
  }

  /// Stores the first real zoom the camera reports after it starts.
  ///
  /// The controller's zoom stays at [QrScannerZoom.maxScale] until the
  /// platform sends a reading. On iOS that placeholder is 5×, not the view
  /// the camera opened on, so it is ignored.
  void _adoptOpeningZoom() {
    final controller = _controller;
    if (controller == null || !_awaitingOpeningZoom || _ownsZoom) {
      return;
    }
    if (!controller.value.isRunning) {
      return;
    }

    final reported = controller.value.zoomScale;
    if (reported == QrScannerZoom.maxScale) {
      return;
    }

    _awaitingOpeningZoom = false;
    if (!mounted) {
      return;
    }
    setState(() {
      _openingZoom = reported;
      _zoomScale = reported;
    });
  }

  Future<void> _stopScanner() async {
    final stop = widget.stopScanner;
    if (stop != null) {
      await stop();
      return;
    }
    await _controller?.stop();
  }

  Future<void> _restartScannerIfMounted() async {
    if (!mounted || _isStartingScanner) {
      return;
    }
    final start = widget.startScanner;
    final controller = _controller;
    if (start == null && (controller == null || controller.value.isRunning)) {
      return;
    }
    _isStartingScanner = true;
    _beginOpeningCapture();
    try {
      if (start != null) {
        await start();
      } else if (controller != null) {
        await controller.start();
      }
    } on MobileScannerException {
      return;
    } finally {
      _isStartingScanner = false;
    }
  }

  Future<void> _setZoomScale(double next) async {
    final controller = _controller;
    if (controller == null) {
      return;
    }
    final clamped = QrScannerZoom.clamp(next);
    if (!QrScannerZoom.shouldApply(_zoomScale, clamped)) {
      return;
    }
    if (!controller.value.isRunning) {
      return;
    }

    setState(() {
      _zoomScale = clamped;
    });

    try {
      await controller.setZoomScale(clamped);
    } on MobileScannerException {
      return;
    }
  }

  void _onScaleStart(ScaleStartDetails details) {
    _pinchStartZoom = _zoomScale;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (details.pointerCount < 2) {
      return;
    }

    _ownsZoom = true;
    unawaited(
      _setZoomScale(
        QrScannerZoom.fromPinch(
          startScale: _pinchStartZoom,
          gestureScale: details.scale,
        ),
      ),
    );
  }

  void _onZoomToggle() {
    _ownsZoom = true;
    unawaited(
      _setZoomScale(
        QrScannerZoom.toggleTarget(_zoomScale, opening: _restZoom),
      ),
    );
  }

  void _goToForYouList() {
    context.goNamed(
      Pages.forYouList.name,
      extra: widget.flowContext.toMap(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locals = context.l10n;
    final atRest = QrScannerZoom.isAtRest(_zoomScale, opening: _restZoom);
    final scannerBuilder = widget.scannerBuilder;

    return BlocListener<CameraCubit, CameraState>(
      bloc: _cameraCubit,
      listener: (context, state) {
        if (state.status == CameraStatus.permissionPermanentlyDeclined) {
          showDialog<void>(
            context: context,
            builder: (_) => CameraPermissionSettingsEuDialog(
              cameraCubit: _cameraCubit,
              onCancel: () => context.pop(),
            ),
          );
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: const BackButton(),
          title: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(locals.giveDifferentScan),
              Text(
                locals.giveDiffQrText,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
          toolbarHeight: MediaQuery.sizeOf(context).height * 0.1,
        ),
        body: Stack(
          children: [
            GestureDetector(
              onScaleStart: _onScaleStart,
              onScaleUpdate: _onScaleUpdate,
              child: Stack(
                children: [
                  if (scannerBuilder != null)
                    scannerBuilder(
                      context,
                      (capture) => _processBarcode(barcodeCapture: capture),
                    )
                  else
                    MobileScanner(
                      controller: _controller,
                      errorBuilder: (context, error) =>
                          ScannerErrorWidget(error: error),
                      onDetect: (capture) =>
                          _processBarcode(barcodeCapture: capture),
                    ),
                  const Positioned.fill(
                    child: IgnorePointer(child: QrCodeTarget()),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 24 + MediaQuery.paddingOf(context).bottom,
              child: Center(
                child: QrScannerZoomButton(
                  isZoomed: !atRest,
                  semanticsLabel: atRest
                      ? locals.forYouQrZoomIn
                      : locals.forYouQrZoomOut,
                  analyticsEvent: AnalyticsEvent(
                    AnalyticsEventName.forYouQrZoomToggled,
                    parameters: {
                      AnalyticsHelper.toggleStatusKey: atRest
                          ? 'zoomed_in'
                          : 'zoomed_out',
                    },
                  ),
                  onPressed: _onZoomToggle,
                ),
              ),
            ),
            if (_isProcessing)
              const Positioned.fill(
                child: Opacity(
                  opacity: 0.5,
                  child: ModalBarrier(dismissible: false),
                ),
              ),
            if (_isProcessing)
              const Positioned.fill(
                child: Center(
                  child: CustomCircularProgressIndicator(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<bool> _launchExternalUrl(Uri uri) {
    final launcher = widget.launchExternalUrl;
    if (launcher != null) {
      return launcher(uri, mode: LaunchMode.externalApplication);
    }
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _openPledgeUrl(Uri pledgeUri) async {
    setState(() => _isProcessing = true);
    _isLaunchingExternalUrl = true;
    _awaitingExternalBrowserReturn = true;
    _resumedDuringExternalLaunch = false;

    var launched = false;
    try {
      await _stopScanner();
      if (!mounted) return;
      launched = await _launchExternalUrl(pledgeUri);
    } on Object {
      launched = false;
    } finally {
      _isLaunchingExternalUrl = false;
    }

    if (!mounted) return;

    if (launched) {
      _rememberLaunchedPledge(pledgeUri);
    } else {
      _clearPledgeSuppression();
    }

    if (!launched || _resumedDuringExternalLaunch) {
      await _resumeAfterExternalBrowser();
    }
  }

  void _rememberLaunchedPledge(Uri uri) {
    _pledgeSuppressionTimer?.cancel();
    _pledgeSuppressionTimer = null;
    _suppressedPledgeUri = uri;
  }

  void _clearPledgeSuppression() {
    _pledgeSuppressionTimer?.cancel();
    _pledgeSuppressionTimer = null;
    _suppressedPledgeUri = null;
  }

  /// Starts (or restarts) the window after which the suppressed pledge link
  /// may be scanned again.
  ///
  /// The timer starts when the scanner resumes, and each later frame of the
  /// same link pushes it out. It only elapses once detections of that link
  /// stop, which is when the QR has left the camera.
  void _schedulePledgeSuppressionClear() {
    _pledgeSuppressionTimer?.cancel();
    _pledgeSuppressionTimer = Timer(_pledgeRescanGap, () {
      _pledgeSuppressionTimer = null;
      _suppressedPledgeUri = null;
    });
  }

  bool _shouldIgnorePledgeStillInFrame(Uri uri) {
    if (_suppressedPledgeUri != uri) {
      return false;
    }
    _schedulePledgeSuppressionClear();
    return true;
  }

  Future<void> _resumeAfterExternalBrowser() async {
    if (!_awaitingExternalBrowserReturn) {
      return;
    }
    _awaitingExternalBrowserReturn = false;
    _resumedDuringExternalLaunch = false;
    if (!mounted) {
      return;
    }
    if (_suppressedPledgeUri != null) {
      _schedulePledgeSuppressionClear();
    }
    setState(() => _isProcessing = false);
    await _restartScannerIfMounted();
  }

  Future<void> _processBarcode({
    required BarcodeCapture barcodeCapture,
  }) async {
    if (_isProcessing || !mounted) return;
    if (barcodeCapture.barcodes.every((barcode) => barcode.rawValue == null)) {
      return;
    }

    final pledgeUri = ForYouQrDiscoveryPage.extractPledgeUri(
      barcodeCapture.barcodes,
    );
    if (pledgeUri != null) {
      if (_shouldIgnorePledgeStillInFrame(pledgeUri)) {
        return;
      }
      _clearPledgeSuppression();
      await _openPledgeUrl(pledgeUri);
      return;
    }

    if (_suppressedPledgeUri != null) {
      _clearPledgeSuppression();
    }

    final encodedMediumId = ForYouQrDiscoveryPage.isGivtQRCode(
      barcodeCapture.barcodes,
    );
    if (encodedMediumId == null) {
      setState(() => _isProcessing = true);
      await _stopScanner();
      if (!mounted) return;
      final tryAgain = await ForYouQrDiscoveryDialogs.showNonGivtQrDialog(
        context,
      );
      if (!mounted) return;
      setState(() => _isProcessing = false);
      if (tryAgain ?? false) {
        await _restartScannerIfMounted();
      } else {
        _goToForYouList();
      }
      return;
    }

    setState(() => _isProcessing = true);
    await _stopScanner();

    try {
      final mediumId = utf8.decode(base64.decode(encodedMediumId));
      final resolved =
          await ForYouDiscoveryResolvers.resolveCollectGroupAndQrFromQrMediumId(
            mediumId,
          );

      if (!mounted) return;

      if (!resolved.isSuccess) {
        await _handleDiscoveryFailure(resolved);
        return;
      }

      final collectGroup = resolved.collectGroup!;
      final qrCode = resolved.qrCode!;
      final restrictToEntryQrGoal = !qrCode.isGeneric;

      await AnalyticsHelper.logEvent(
        eventName: AnalyticsEventName.forYouOrganisationSelected,
      );

      if (!mounted) return;
      context.goNamed(
        Pages.forYouOrganisationConfirm.name,
        extra: widget.flowContext
            .copyWith(selectedOrganisation: collectGroup)
            .copyWith(
              entryMediumId: mediumId,
              restrictToEntryQrGoal: restrictToEntryQrGoal,
            )
            .toMap(),
      );
    } on Exception {
      if (!mounted) return;
      await _handleDiscoveryFailure(
        const ForYouDiscoveryResult.failure(ForYouDiscoveryFailure.notFound),
      );
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _handleDiscoveryFailure(
    ForYouDiscoveryResult resolved,
  ) async {
    final failure = resolved.failure ?? ForYouDiscoveryFailure.notFound;

    switch (failure) {
      case ForYouDiscoveryFailure.inactiveQrCode:
        final collectGroup = resolved.collectGroup;
        if (collectGroup == null || collectGroup.nameSpace.isEmpty) {
          await ForYouQrDiscoveryDialogs.showNotFoundDialog(context);
          if (!mounted) return;
          _goToForYouList();
          return;
        }
        final choice = await ForYouQrDiscoveryDialogs.showInactiveQrDialog(
          context,
          organisationName: collectGroup.orgName,
          organisationIcon: CollectGroupType.getIconByType(collectGroup.type),
        );
        if (!mounted) return;
        if (choice ?? false) {
          context.goNamed(
            Pages.forYouOrganisationConfirm.name,
            extra: widget.flowContext
                .forGiveViaListAfterInactiveQr(collectGroup)
                .toMap(),
          );
        } else {
          _goToForYouList();
        }
      case ForYouDiscoveryFailure.inactiveCollectGroup:
        await ForYouQrDiscoveryDialogs.showInactiveCollectGroupDialog(context);
        if (!mounted) return;
        _goToForYouList();
      case ForYouDiscoveryFailure.notFound:
        await ForYouQrDiscoveryDialogs.showNotFoundDialog(context);
        if (!mounted) return;
        _goToForYouList();
    }
  }
}
