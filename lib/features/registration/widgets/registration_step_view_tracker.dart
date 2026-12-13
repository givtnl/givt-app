import 'dart:async';

import 'package:flutter/material.dart';
import 'package:givt_app/features/registration/analytics/registration_analytics.dart';

/// Fires `registration_step_viewed` once when the enclosing route is active.
///
/// Nested GoRouter routes (such as `bacs_mandate_explanation` and `gift_aid`
/// under `sepa_mandate_explanation`) also build their parent widgets while
/// obscured, so checking `ModalRoute.of(context)?.isCurrent` suppresses
/// duplicate parent-route view events.
class RegistrationStepViewTracker extends StatefulWidget {
  const RegistrationStepViewTracker({
    required this.step,
    required this.child,
    this.country,
    this.enabled = true,
    this.onFirstViewed,
    super.key,
  });

  final RegistrationStep step;
  final String? country;
  final bool enabled;
  final VoidCallback? onFirstViewed;
  final Widget child;

  @override
  State<RegistrationStepViewTracker> createState() =>
      _RegistrationStepViewTrackerState();
}

class _RegistrationStepViewTrackerState
    extends State<RegistrationStepViewTracker> {
  bool _hasTracked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeTrack();
  }

  @override
  void didUpdateWidget(covariant RegistrationStepViewTracker oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeTrack();
  }

  void _maybeTrack() {
    if (_hasTracked || !widget.enabled) {
      return;
    }
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      return;
    }
    _hasTracked = true;
    unawaited(
      RegistrationAnalytics.logStepViewed(
        step: widget.step,
        country: widget.country,
      ),
    );
    widget.onFirstViewed?.call();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
