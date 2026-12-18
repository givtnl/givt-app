import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:givt_app/core/auth/password_save_service.dart';
import 'package:givt_app/core/enums/analytics_event_name.dart';
import 'package:givt_app/features/family/app/injection.dart';
import 'package:givt_app/features/family/features/login/cubit/family_login_cubit.dart';
import 'package:givt_app/features/family/features/login/presentation/models/family_login_sheet_custom.dart';
import 'package:givt_app/features/family/features/reset_password/presentation/pages/reset_password_sheet.dart';
import 'package:givt_app/shared/design_system/design_system.dart';
import 'package:givt_app/features/family/shared/widgets/loading/custom_progress_indicator.dart';
import 'package:givt_app/features/family/shared/widgets/texts/texts.dart';
import 'package:givt_app/l10n/l10n.dart';
import 'package:givt_app/shared/dialogs/dialogs.dart';
import 'package:givt_app/shared/widgets/base/base_state_consumer.dart';
import 'package:givt_app/utils/util.dart';
import 'package:go_router/go_router.dart';

class FamilyLoginSheet extends StatefulWidget {
  const FamilyLoginSheet({
    required this.navigate,
    this.email,
    super.key,
  });

  final String? email;
  final Future<void> Function(BuildContext context) navigate;

  @override
  State<FamilyLoginSheet> createState() => _FamilyLoginSheetState();
}

class _FamilyLoginSheetState extends State<FamilyLoginSheet> {
  final formKey = GlobalKey<FormState>();
  late TextEditingController emailController;
  late TextEditingController passwordController;
  bool obscureText = true;
  String? _lastEmail;

  final FamilyLoginCubit _cubit = getIt<FamilyLoginCubit>();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    _cubit.init(widget.email);
  }

  @override
  void initState() {
    super.initState();
    emailController = TextEditingController();
    passwordController = TextEditingController();
  }

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  Future<void> onLogin(BuildContext context) async {
    if (!formKey.currentState!.validate()) return;

    await _cubit.login(
      emailController.text,
      passwordController.text,
    );
  }

  /// Must not call [FormState.validate] here — it runs during build and would
  /// show errors on empty fields before the user acts.
  bool get isEnabled {
    final email = emailController.text;
    final password = passwordController.text;
    if (email.isEmpty || password.isEmpty) return false;
    if (!Util.emailRegEx.hasMatch(email)) return false;
    if (password.length < 7) return false;
    if (!password.contains(RegExp('[0-9]'))) return false;
    if (!password.contains(RegExp('[A-Z]'))) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: BaseStateConsumer(
        cubit: _cubit,
        onCustom: onCustom,
        onData: (context, data) {
          _lastEmail = data;
          return showLoginForm(data);
        },
        onLoading: (context) {
          if (_lastEmail != null) {
            return showLoginForm(_lastEmail!, isLoading: true);
          }
          return FunBottomSheet(
            title: context.l10n.login,
            icon: const CustomCircularProgressIndicator(),
            content: const BodyMediumText(
              "We're logging you in",
            ),
          );
        },
      ),
    );
  }

  Widget showLoginForm(String email, {bool isLoading = false}) {
    if (emailController.text != email) {
      emailController.text = email;
    }

    return FunBottomSheet(
      title: context.l10n.login,
      closeAction: () => context.pop(),
      content: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            BodyMediumText(
              context.l10n.loginText,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            InputFormField(
              controller: emailController,
              keyboardType: TextInputType.emailAddress,
              readOnly: true,
              autofillHints: credentialAutofillHints(const [
                AutofillHints.username,
                AutofillHints.email,
              ]),
              onChanged: (_) => setState(() {}),
              validator: (value) {
                if (value == null ||
                    value.isEmpty ||
                    !Util.emailRegEx.hasMatch(value)) {
                  return context.l10n.invalidEmail;
                }
                return null;
              },
              hintText: context.l10n.email,
            ),
            const SizedBox(height: 16),
            InputFormField(
              controller: passwordController,
              autofillHints: credentialAutofillHints(const [
                AutofillHints.password,
              ]),
              keyboardType: TextInputType.visiblePassword,
              onChanged: (_) => setState(() {}),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return context.l10n.passwordRule;
                }
                if (value.length < 7) {
                  return context.l10n.passwordRule;
                }
                if (value.contains(RegExp('[0-9]')) == false) {
                  return context.l10n.passwordRule;
                }
                if (value.contains(RegExp('[A-Z]')) == false) {
                  return context.l10n.passwordRule;
                }

                return null;
              },
              obscureText: obscureText,
              textInputAction: TextInputAction.done,
              hintText: context.l10n.password,
              suffixIcon: IconButton(
                icon: Icon(
                  semanticLabel: 'passwordeye',
                  obscureText ? Icons.visibility : Icons.visibility_off,
                ),
                onPressed: () {
                  setState(() {
                    obscureText = !obscureText;
                  });
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Align(
                child: TextButton(
                  onPressed: () => ResetPasswordSheet(
                    initialEmail: emailController.text,
                  ).show(context),
                  child: TitleSmallText(
                    context.l10n.forgotPassword,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      primaryButton: FunButton(
        isDisabled: !isEnabled || isLoading,
        isLoading: isLoading,
        onTap: isEnabled && !isLoading ? () => onLogin(context) : null,
        text: context.l10n.login,
        analyticsEvent: AnalyticsEventName.loginClicked.toEvent(),
      ),
    );
  }

  Future<void> onCustom(
    BuildContext context,
    FamilyLoginSheetCustom state,
  ) async {
    switch (state) {
      case LoginSuccess():
        if (!context.mounted) return;
        TextInput.finishAutofillContext();
        unawaited(
          PasswordSaveService.resolve().savePassword(
            username: emailController.text,
            password: passwordController.text,
          ),
        );
        context.pop();
        await widget.navigate(context);
      case TwoAttemptsLeftDialog():
        await showDialog<void>(
          context: context,
          builder: (context) => WarningDialog(
            title: context.l10n.loginFailure,
            content: context.l10n.wrongCredentials,
            onConfirm: () => context.pop(),
          ),
        );
      case OneAttemptLeftDialog():
        await showDialog<void>(
          context: context,
          builder: (context) => WarningDialog(
            title: context.l10n.loginFailure,
            content: context.l10n.wrongCredentials,
            onConfirm: () => context.pop(),
          ),
        );
      case LockedOutDialog():
        await showDialog<void>(
          context: context,
          builder: (context) => WarningDialog(
            title: context.l10n.loginFailure,
            content: context.l10n.wrongPasswordLockedOut,
            onConfirm: () => context.pop(),
          ),
        );
      case FailureDialog():
        await showDialog<void>(
          context: context,
          builder: (context) => WarningDialog(
            title: context.l10n.loginFailure,
            content: context.l10n.noInternet,
            onConfirm: () => context.pop(),
          ),
        );
    }
  }
}
