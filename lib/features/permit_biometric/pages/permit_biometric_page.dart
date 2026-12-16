import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:givt_app/core/enums/enums.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/permit_biometric/cubit/permit_biometric_cubit.dart';
import 'package:givt_app/features/registration/analytics/registration_analytics.dart';
import 'package:givt_app/l10n/l10n.dart';
import 'package:givt_app/shared/widgets/buttons/custom_green_elevated_button.dart';
import 'package:givt_app/shared/widgets/buttons/custom_secondary_border_button.dart';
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
        return Theme(
          data: AppTheme.lightTheme,
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            body: _buildContent(context, state),
          ),
        );
      },
    );
  }

  Widget _buildContent(BuildContext context, PermitBiometricState state) {
    if (state.status == PermitBiometricStatus.checking) {
      return const Center(child: CircularProgressIndicator());
    }

    final size = MediaQuery.sizeOf(context);
    final lightTheme = AppTheme.lightTheme;

    return state.status != PermitBiometricStatus.propose
        ? const SizedBox()
        : SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Container(
                padding: EdgeInsets.only(top: size.height * 0.05, bottom: 10),
                alignment: Alignment.center,
                child: Column(
                  children: [
                    RichText(
                      textAlign: TextAlign.center,
                      text: TextSpan(
                        text: context.l10n.permitBiometricQuestionWithType(
                          state.biometricType.name,
                        ),
                        style: lightTheme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                        children: [
                          const TextSpan(text: '\n'),
                          TextSpan(
                            text: context.l10n.permitBiometricExplanation,
                            style: lightTheme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    SvgPicture.asset(
                      state.biometricType == BiometricType.faceId
                          ? 'assets/images/face_id_image.svg'
                          : 'assets/images/touch_id_image.svg',
                      width: 160,
                    ),
                    const Spacer(),
                    CustomSecondaryBorderButton(
                      key: const ValueKey('PermitBiometric-Deny-Button'),
                      title: context.l10n.permitBiometricSkip,
                      onPressed: () {
                        AnalyticsHelper.logEvent(
                          eventName: state.permitBiometricRequest.isRegistration
                              ? AnalyticsEventName.skipBiometricWhenRegistered
                              : AnalyticsEventName.skipBiometricWhenLoggedIn,
                          eventProperties: {
                            'biometric_type': state.biometricType.name,
                          },
                        );
                        context.read<PermitBiometricCubit>().denyBiometric();
                      },
                    ),
                    CustomElevatedButton(
                      title: context.l10n.permitBiometricActivateWithType(
                        state.biometricType.name,
                      ),
                      onPressed: () {
                        AnalyticsHelper.logEvent(
                          eventName: state.permitBiometricRequest.isRegistration
                              ? AnalyticsEventName
                                    .activateBiometricWhenRegistered
                              : AnalyticsEventName
                                    .activateBiometricWhenLoggedIn,
                          eventProperties: {
                            'biometric_type': state.biometricType.name,
                          },
                        );

                        context.read<PermitBiometricCubit>().enableBiometric();
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
  }
}
