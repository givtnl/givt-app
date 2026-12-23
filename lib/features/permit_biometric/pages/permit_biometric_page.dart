import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:givt_app/core/enums/enums.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/family/shared/widgets/loading/custom_progress_indicator.dart';
import 'package:givt_app/features/family/shared/widgets/texts/texts.dart';
import 'package:givt_app/features/permit_biometric/cubit/permit_biometric_cubit.dart';
import 'package:givt_app/features/registration/analytics/registration_analytics.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';
import 'package:givt_app/l10n/l10n.dart';
import 'package:givt_app/shared/design_system/design_system.dart';
import 'package:givt_app/shared/widgets/fun_scaffold.dart';
import 'package:givt_app/utils/utils.dart';
import 'package:go_router/go_router.dart';

class PermitBiometricPage extends StatefulWidget {
  const PermitBiometricPage({
    super.key,
  });

  @override
  State<PermitBiometricPage> createState() => _PermitBiometricPageState();
}

class _PermitBiometricPageState extends State<PermitBiometricPage> {
  bool _wasProposedInRegistration = false;
  bool _hasLoggedCompleted = false;

  @override
  void initState() {
    super.initState();
    _logProposedIfNeeded(context.read<PermitBiometricCubit>().state);
  }

  void _logProposedIfNeeded(PermitBiometricState state) {
    if (_wasProposedInRegistration ||
        !state.permitBiometricRequest.isRegistration ||
        state.status != PermitBiometricStatus.propose) {
      return;
    }
    _wasProposedInRegistration = true;
    unawaited(
      RegistrationAnalytics.logStepViewed(
        step: RegistrationStep.permitBiometric,
        country: context.read<AuthCubit>().state.user.country,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final country = context.read<AuthCubit>().state.user.country;

    return BlocConsumer<PermitBiometricCubit, PermitBiometricState>(
      listener: (context, state) async {
        _logProposedIfNeeded(state);

        if (state.permitBiometricRequest.isRegistration &&
            _wasProposedInRegistration &&
            !_hasLoggedCompleted &&
            (state.status == PermitBiometricStatus.enabled ||
                state.status == PermitBiometricStatus.denied)) {
          _hasLoggedCompleted = true;
          unawaited(
            RegistrationAnalytics.logStepCompleted(
              step: RegistrationStep.permitBiometric,
              country: country,
            ),
          );
        }

        if (state.isCheckCompleted) {
          context.read<AuthCubit>().completeBiometricsCheck();

          if (state.permitBiometricRequest.isRedirect) {
            state.permitBiometricRequest.redirect(context);
          } else {
            context.pop();
          }
        }
      },
      builder: (BuildContext context, PermitBiometricState state) {
        return FunScaffold(
          body: _buildContent(context, state),
        );
      },
    );
  }

  Widget _buildContent(BuildContext context, PermitBiometricState state) {
    if (state.status == PermitBiometricStatus.checking) {
      return const Center(child: CustomCircularProgressIndicator());
    }

    if (state.status != PermitBiometricStatus.propose) {
      return const SizedBox.shrink();
    }

    return _PermitBiometricProposeContent(state: state);
  }
}

class _PermitBiometricProposeContent extends StatelessWidget {
  const _PermitBiometricProposeContent({
    required this.state,
  });

  final PermitBiometricState state;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final biometricLabel = _biometricDisplayName(l10n, state.biometricType);
    final isRegistration = state.permitBiometricRequest.isRegistration;
    final assetPath = state.biometricType == BiometricType.faceId
        ? 'assets/fun/illustrations/face_id_viewfinder.svg'
        : 'assets/images/touch_id_image.svg';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 20, bottom: 24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TitleLargeText(
                          l10n.permitBiometricQuestionWithType(biometricLabel),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        BodyMediumText(
                          l10n.permitBiometricExplanation,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 48),
                        ExcludeSemantics(
                          child: SvgPicture.asset(
                            assetPath,
                            key: const ValueKey('PermitBiometric-Icon'),
                            width: 112,
                            height: 112,
                            colorFilter: ColorFilter.mode(
                              FunTheme.of(context).secondary20,
                              BlendMode.srcIn,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        FunButton(
          key: const ValueKey('PermitBiometric-Enable-Button'),
          semanticsIdentifier: 'PermitBiometric-Enable-Button',
          text: l10n.permitBiometricActivateWithType(biometricLabel),
          analyticsEvent:
              (isRegistration
                      ? AnalyticsEventName.activateBiometricWhenRegistered
                      : AnalyticsEventName.activateBiometricWhenLoggedIn)
                  .toEvent(
                    parameters: {
                      'biometric_type': state.biometricType.name,
                    },
                  ),
          onTap: () => context.read<PermitBiometricCubit>().enableBiometric(),
        ),
        const SizedBox(height: 12),
        FunButton(
          key: const ValueKey('PermitBiometric-Deny-Button'),
          semanticsIdentifier: 'PermitBiometric-Deny-Button',
          variant: FunButtonVariant.secondary,
          text: l10n.permitBiometricSkip,
          analyticsEvent:
              (isRegistration
                      ? AnalyticsEventName.skipBiometricWhenRegistered
                      : AnalyticsEventName.skipBiometricWhenLoggedIn)
                  .toEvent(
                    parameters: {
                      'biometric_type': state.biometricType.name,
                    },
                  ),
          onTap: () => context.read<PermitBiometricCubit>().denyBiometric(),
        ),
      ],
    );
  }
}

String _biometricDisplayName(AppLocalizations l10n, BiometricType type) =>
    switch (type) {
      BiometricType.faceId => l10n.faceId,
      BiometricType.touchId => l10n.touchId,
      BiometricType.fingerprint => l10n.fingerprintTitle,
      BiometricType.none => '',
    };
