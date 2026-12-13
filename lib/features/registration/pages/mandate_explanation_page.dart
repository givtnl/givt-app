import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:givt_app/app/routes/routes.dart';
import 'package:givt_app/core/enums/enums.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/family/shared/widgets/texts/texts.dart';
import 'package:givt_app/features/registration/analytics/registration_analytics.dart';
import 'package:givt_app/features/registration/bloc/registration_bloc.dart';
import 'package:givt_app/l10n/l10n.dart';
import 'package:givt_app/shared/design_system/design_system.dart';
import 'package:givt_app/shared/widgets/fun_scaffold.dart';
import 'package:go_router/go_router.dart';

class MandateExplanationPage extends StatelessWidget {
  const MandateExplanationPage({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<RegistrationBloc, RegistrationState>(
      builder: (context, state) {
        if (state.status ==
            RegistrationStatus.bacsDirectDebitMandateExplanation) {
          return const BacsExplanationPage();
        }
        if (state.status == RegistrationStatus.sepaMandateExplanation) {
          return const _SepaMandateIntroPage();
        }
        return const Center(
          child: CircularProgressIndicator(),
        );
      },
    );
  }
}

/// EU/SEPA — [Figma](https://www.figma.com/design/dBOnDJTvfqLwJsK5yvXukj/Givt4Kids---Ongoing-Design?node-id=49287-189570&m=dev)
class _SepaMandateIntroPage extends StatelessWidget {
  const _SepaMandateIntroPage();

  @override
  Widget build(BuildContext context) {
    final locals = context.l10n;
    final country = context.read<AuthCubit>().state.user.country;
    return _MandateSetupIntroScaffold(
      step: RegistrationStep.sepaMandateExplanation,
      country: country,
      title: locals.mandateIntroTitleSepa,
      body: locals.mandateIntroBodySepa,
      onContinue: () {
        unawaited(
          RegistrationAnalytics.logStepCompleted(
            step: RegistrationStep.sepaMandateExplanation,
            country: country,
          ),
        );
        context.goNamed(
          Pages.signSepaMandate.name,
          extra: context.read<RegistrationBloc>(),
        );
      },
    );
  }
}

/// UK Direct Debit — [Figma](https://www.figma.com/design/dBOnDJTvfqLwJsK5yvXukj/Givt4Kids---Ongoing-Design?node-id=49287-189463&m=dev)
class BacsExplanationPage extends StatelessWidget {
  const BacsExplanationPage({super.key});

  @override
  Widget build(BuildContext context) {
    final locals = context.l10n;
    final country = context.read<AuthCubit>().state.user.country;
    return _MandateSetupIntroScaffold(
      step: RegistrationStep.bacsMandateExplanation,
      country: country,
      title: locals.mandateIntroTitleUk,
      body: locals.mandateIntroBodyUk,
      onContinue: () {
        unawaited(
          RegistrationAnalytics.logStepCompleted(
            step: RegistrationStep.bacsMandateExplanation,
            country: country,
          ),
        );
        context.goNamed(
          Pages.signBacsMandate.name,
          extra: context.read<RegistrationBloc>(),
        );
      },
    );
  }
}

class _MandateSetupIntroScaffold extends StatefulWidget {
  const _MandateSetupIntroScaffold({
    required this.step,
    required this.country,
    required this.title,
    required this.body,
    required this.onContinue,
  });

  final RegistrationStep step;
  final String country;
  final String title;
  final String body;
  final VoidCallback onContinue;

  @override
  State<_MandateSetupIntroScaffold> createState() =>
      _MandateSetupIntroScaffoldState();
}

class _MandateSetupIntroScaffoldState
    extends State<_MandateSetupIntroScaffold> {
  bool _hasTrackedView = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasTrackedView || ModalRoute.isCurrentOf(context) == false) return;
    _hasTrackedView = true;
    unawaited(
      RegistrationAnalytics.logStepViewed(
        step: widget.step,
        country: widget.country,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FunScaffold(
      appBar: const FunTopAppBar(
        variant: FunTopAppBarVariant.white,
      ),
      body: Column(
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
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        FunIconGivy.phone(),
                        const SizedBox(height: 24),
                        TitleMediumText(
                          widget.title,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: BodyMediumText(
                            widget.body,
                            textAlign: TextAlign.center,
                            color: FunTheme.of(context).primary20,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          FunButton(
            onTap: widget.onContinue,
            text: context.l10n.buttonContinue,
            analyticsEvent: AnalyticsEventName.continueClicked.toEvent(),
          ),
        ],
      ),
    );
  }
}
