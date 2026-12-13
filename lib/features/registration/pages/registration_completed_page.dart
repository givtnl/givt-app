import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:givt_app/app/routes/routes.dart';
import 'package:givt_app/core/enums/analytics_event_name.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/family/shared/widgets/texts/texts.dart';
import 'package:givt_app/features/registration/analytics/registration_analytics.dart';
import 'package:givt_app/l10n/l10n.dart';
import 'package:givt_app/shared/design_system/design_system.dart';
import 'package:givt_app/shared/models/analytics_event.dart';
import 'package:givt_app/shared/widgets/fun_scaffold.dart';
import 'package:go_router/go_router.dart';

class RegistrationCompletedPage extends StatefulWidget {
  const RegistrationCompletedPage({
    super.key,
  });

  @override
  State<RegistrationCompletedPage> createState() =>
      _RegistrationCompletedPageState();
}

class _RegistrationCompletedPageState extends State<RegistrationCompletedPage> {
  @override
  void initState() {
    super.initState();
    final country = context.read<AuthCubit>().state.user.country;
    unawaited(
      RegistrationAnalytics.logStepViewed(
        step: RegistrationStep.registrationSuccess,
        country: country,
      ),
    );
    unawaited(
      RegistrationAnalytics.logRegistrationCompleted(country: country),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locals = context.l10n;
    final country = context.read<AuthCubit>().state.user.country;

    return FunScaffold(
      minimumPadding: EdgeInsets.zero,
      withSafeArea: false,
      floatingActionButton: FunButton(
        onTap: () {
          unawaited(
            RegistrationAnalytics.logStepCompleted(
              step: RegistrationStep.registrationSuccess,
              country: country,
            ),
          );
          context.goNamed(Pages.home.name);
        },
        text: locals.buttonContinue,
        analyticsEvent: AnalyticsEvent(
          AnalyticsEventName.continueClicked,
        ),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/images/givt_registration.gif',
              fit: BoxFit.cover,
            ),
          ),
          SafeArea(
            minimum: const EdgeInsets.only(top: 64),
            child: Align(
              alignment: Alignment.topCenter,
              child: TitleLargeText(
                locals.registrationSuccess,
                color: Colors.white,
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
