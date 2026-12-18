import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:givt_app/core/auth/password_save_service.dart';
import 'package:givt_app/core/enums/analytics_event_name.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/family/features/reset_password/presentation/pages/reset_password_sheet.dart';
import 'package:givt_app/shared/design_system/design_system.dart';
import 'package:givt_app/features/family/shared/widgets/texts/texts.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';
import 'package:givt_app/l10n/l10n.dart';
import 'package:givt_app/shared/dialogs/dialogs.dart';
import 'package:givt_app/utils/utils.dart';
import 'package:go_router/go_router.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({
    required this.email,
    required this.isEmailEditable,
    this.navigate,
    super.key,
  });

  final String email;
  final bool isEmailEditable;
  final Future<void> Function(BuildContext context)? navigate;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final formKey = GlobalKey<FormState>();
  late TextEditingController emailController;
  late TextEditingController passwordController;
  bool obscureText = true;

  @override
  void initState() {
    super.initState();
    emailController = TextEditingController(text: widget.email);
    passwordController = TextEditingController();
  }

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  Future<void> onLogin(BuildContext context) async {
    if (formKey.currentState!.validate()) {
      var credentialsVerified = false;
      try {
        await context
            .read<AuthCubit>()
            .login(
              email: emailController.text,
              password: passwordController.text,
              navigate: widget.navigate,
              onCredentialsVerified: () {
                credentialsVerified = true;
                if (mounted) {
                  TextInput.finishAutofillContext();
                  unawaited(
                    PasswordSaveService.resolve().savePassword(
                      username: emailController.text,
                      password: passwordController.text,
                    ),
                  );
                }
              },
            )
            .whenComplete(() {
          if (!context.mounted) return;
          if (credentialsVerified) {
            context.pop(true);
          }
        });
      } catch (e) {
        if (!context.mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
          ),
        );
      }
    }
  }

  /// Whether login can be attempted — must not call [FormState.validate],
  /// or every rebuild would show validation errors on untouched fields.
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
    final locals = context.l10n;

    return BlocListener<AuthCubit, AuthState>(
      listener: (context, state) {
        if (state.status == AuthStatus.failure) {
          showDialog<void>(
            context: context,
            builder: (context) => WarningDialog(
              title: locals.loginFailure,
              content: locals.noInternet,
              onConfirm: () => context.pop(),
            ),
          );
        }
        if (state.status == AuthStatus.noInternet) {
          showDialog<void>(
            context: context,
            builder: (context) => WarningDialog(
              title: locals.noInternetConnectionTitle,
              content: locals.noInternet,
              onConfirm: () => context.pop(),
            ),
          );
        }
        if (state.status == AuthStatus.twoAttemptsLeft) {
          showDialog<void>(
            context: context,
            builder: (context) => WarningDialog(
              title: locals.loginFailure,
              content: locals.wrongCredentials,
              onConfirm: () => context.pop(),
            ),
          );
        }
        if (state.status == AuthStatus.oneAttemptLeft) {
          showDialog<void>(
            context: context,
            builder: (context) => WarningDialog(
              title: locals.loginFailure,
              content: locals.wrongCredentials,
              onConfirm: () => context.pop(),
            ),
          );
        }
        if (state.status == AuthStatus.lockedOut) {
          showDialog<void>(
            context: context,
            builder: (context) => WarningDialog(
              title: locals.loginFailure,
              content: locals.wrongPasswordLockedOut,
              onConfirm: () => context.pop(),
            ),
          );
        }
        if (state.status == AuthStatus.accountDisabled) {
          showDialog<void>(
            context: context,
            builder: (context) => WarningDialog(
              title: locals.loginFailure,
              content: locals.accountDisabled,
              onConfirm: () => context.pop(),
            ),
          );
        }
      },
      child: _buildLoginForm(context, locals),
    );
  }

  Widget _buildLoginForm(BuildContext context, AppLocalizations locals) {
    final isLoading =
        context.watch<AuthCubit>().state.status == AuthStatus.loading;

    return FunBottomSheet(
      title: locals.login,
      closeAction: () => context.pop(),
      content: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Form(
          key: formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 24),
              BodyMediumText(
                locals.loginText,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              InputFormField(
                controller: emailController,
                keyboardType: TextInputType.emailAddress,
                readOnly: !widget.isEmailEditable,
                showEmailTypoHint: true,
                autofillHints: credentialAutofillHints(const [
                  AutofillHints.username,
                  AutofillHints.email,
                ]),
                onChanged: (_) => setState(() {}),
                validator: (value) {
                  if (value == null ||
                      value.isEmpty ||
                      !Util.emailRegEx.hasMatch(value)) {
                    return locals.invalidEmail;
                  }
                  return null;
                },
                hintText: locals.email,
              ),
              const SizedBox(height: 16),
              Semantics(
                identifier: 'Login-Bottomsheet-Password-Input',
                textField: true,
                child: InputFormField(
                  controller: passwordController,
                  autofillHints: credentialAutofillHints(const [
                    AutofillHints.password,
                  ]),
                  keyboardType: TextInputType.visiblePassword,
                  onChanged: (_) => setState(() {}),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return locals.passwordRule;
                    }
                    if (value.length < 7) {
                      return locals.passwordRule;
                    }
                    if (value.contains(RegExp('[0-9]')) == false) {
                      return locals.passwordRule;
                    }
                    if (value.contains(RegExp('[A-Z]')) == false) {
                      return locals.passwordRule;
                    }

                    return null;
                  },
                  obscureText: obscureText,
                  textInputAction: TextInputAction.done,
                  hintText: locals.password,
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
              ),
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Align(
                  child: TextButton(
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      builder: (context) => ResetPasswordSheet(
                        initialEmail: emailController.text,
                      ),
                    ),
                    child: TitleSmallText(
                      locals.forgotPassword,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      primaryButton: FunButton(
        semanticsIdentifier: 'Login-Bottomsheet-Submit-Button',
        isDisabled: !isEnabled || isLoading,
        onTap: isEnabled && !isLoading ? () => onLogin(context) : null,
        text: locals.login,
        isLoading: isLoading,
        analyticsEvent: AnalyticsEventName.loginClicked.toEvent(),
      ),
    );
  }
}
