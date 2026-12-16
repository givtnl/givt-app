import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:givt_app/app/routes/routes.dart';
import 'package:givt_app/core/enums/enums.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/registration/analytics/registration_analytics.dart';
import 'package:givt_app/features/registration/bloc/registration_bloc.dart';
import 'package:givt_app/features/registration/widgets/accept_policy_row.dart';
import 'package:givt_app/features/registration/widgets/password_requirements_checklist.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';
import 'package:givt_app/l10n/l10n.dart';
import 'package:givt_app/shared/design_system/design_system.dart';
import 'package:givt_app/shared/dialogs/fun_faq_bottom_sheet.dart';
import 'package:givt_app/shared/widgets/email_typo_field.dart';
import 'package:givt_app/shared/widgets/fun_scaffold.dart';
import 'package:givt_app/utils/analytics_helper.dart';
import 'package:givt_app/utils/util.dart';
import 'package:go_router/go_router.dart';

class SignUpPage extends StatefulWidget {
  const SignUpPage({
    super.key,
    this.email = '',
  });

  final String email;

  @override
  State<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends State<SignUpPage> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _emailController;
  late TextEditingController _passwordController;
  late TextEditingController _firstNameController;
  late TextEditingController _lastNameController;

  bool _acceptPolicy = false;
  bool isLoading = false;
  bool _obscureText = true;
  bool _hasTrackedView = false;
  Country _selectedCountry = Country.sortedCountries().first;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.email);
    _passwordController = TextEditingController();
    _firstNameController = TextEditingController();
    _lastNameController = TextEditingController();
    final user = context.read<AuthCubit>().state.user;
    _selectedCountry = Country.fromCode(user.country);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasTrackedView || ModalRoute.isCurrentOf(context) == false) return;
    _hasTrackedView = true;
    final userCountry = context.read<AuthCubit>().state.user.country;
    unawaited(
      RegistrationAnalytics.logStepViewed(
        step: RegistrationStep.signup,
        country: userCountry.isNotEmpty
            ? userCountry
            : _selectedCountry.countryCode,
      ),
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _firstNameController.dispose();
    _lastNameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locals = AppLocalizations.of(context);

    return BlocConsumer<RegistrationBloc, RegistrationState>(
      listener: (context, state) {
        if (state.status == RegistrationStatus.personalInfo) {
          context.goNamed(
            Pages.personalInfo.name,
            extra: context.read<RegistrationBloc>(),
          );
        }

        if (state.status == RegistrationStatus.sepaMandateExplanation) {
          context.goNamed(
            Pages.sepaMandateExplanation.name,
            extra: context.read<RegistrationBloc>(),
          );
        }

        if (state.status ==
            RegistrationStatus.bacsDirectDebitMandateExplanation) {
          context.goNamed(
            Pages.bacsMandateExplanation.name,
            extra: context.read<RegistrationBloc>(),
          );
        }
      },
      builder: (context, state) {
        return FunScaffold(
          appBar: FunTopAppBar(
            variant: FunTopAppBarVariant.white,
            title: locals.personalInfo,
            actions: [
              IconButton(
                onPressed: () => const FunFAQBottomSheet().show(context),
                icon: const Icon(
                  Icons.info_rounded,
                  size: 26,
                ),
              ),
            ],
          ),
          floatingActionButton: FunButton(
            onTap: _isEnabled ? _register : null,
            isDisabled: !_isEnabled,
            isLoading: isLoading,
            text: locals.next,
            analyticsEvent: AnalyticsEventName.continueClicked.toEvent(),
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight,
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      children: [
                        _buildSignUpForm(locals),
                        const Spacer(),
                        const SizedBox(height: 16),
                        AcceptPolicyRow(
                          onTap: (value) {
                            setState(() {
                              _acceptPolicy = value!;
                            });
                          },
                          checkBoxValue: _acceptPolicy,
                        ),
                        const SizedBox(height: 80),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _register() async {
    TextInput.finishAutofillContext();
    setState(() {
      isLoading = true;
    });
    if (_formKey.currentState!.validate() == false &&
        _selectedCountry != Country.us) {
      setState(() {
        isLoading = false;
      });
      return;
    }
    unawaited(
      AnalyticsHelper.logEvent(
        eventName:
            AnalyticsEventName.registrationFilledInPersonalInfoSheetFilled,
        eventProperties: {
          'id': context.read<AuthCubit>().state.user.guid,
          'profile_country': _selectedCountry.countryCode,
        },
      ),
    );
    context.read<RegistrationBloc>().add(
      RegistrationPasswordSubmitted(
        email: _emailController.text,
        password: _passwordController.text,
        firstName: _firstNameController.text,
        lastName: _lastNameController.text,
      ),
    );
    setState(() {
      isLoading = false;
    });
  }

  bool get _isEnabled {
    if (isLoading) return false;
    if (_acceptPolicy != true) return false;

    final firstName = _firstNameController.text;
    final lastName = _lastNameController.text;
    final email = _emailController.text;
    final password = _passwordController.text;

    if (firstName.isEmpty || !Util.nameFieldsRegEx.hasMatch(firstName)) {
      return false;
    }
    if (lastName.isEmpty || !Util.nameFieldsRegEx.hasMatch(lastName)) {
      return false;
    }
    if (email.isEmpty || !Util.emailRegEx.hasMatch(email)) {
      return false;
    }
    if (password.isEmpty ||
        password.length < 7 ||
        !password.contains(RegExp('[0-9]')) ||
        !password.contains(RegExp('[A-Z]'))) {
      return false;
    }

    return true;
  }

  Widget _buildSignUpForm(AppLocalizations locals) {
    return Form(
      key: _formKey,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InputFormField(
              controller: _firstNameController,
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return context.l10n.fieldRequired;
                }
                return null;
              },
              onChanged: (value) => setState(() {}),
              autofillHints: const [AutofillHints.givenName],
              hintText: locals.firstName,
              keyboardType: TextInputType.name,
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 16),
            InputFormField(
              controller: _lastNameController,
              onChanged: (value) => setState(() {}),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return context.l10n.fieldRequired;
                }
                return null;
              },
              autofillHints: const [AutofillHints.familyName],
              hintText: locals.surname,
              keyboardType: TextInputType.name,
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 16),
            EmailTypoField(
              controller: _emailController,
              screen: 'registration',
              countryCode: _selectedCountry.countryCode,
              readOnly: widget.email.isNotEmpty,
              onApplied: (_) => setState(() {}),
              fieldBuilder: (context, focusNode) {
                return InputFormField(
                  focusNode: focusNode,
                  enabled: widget.email.isEmpty,
                  readOnly: widget.email.isNotEmpty,
                  controller: _emailController,
                  onChanged: (value) => setState(() {}),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return context.l10n.invalidEmail;
                    }
                    if (!Util.emailRegEx.hasMatch(value)) {
                      return context.l10n.invalidEmail;
                    }
                    return null;
                  },
                  autofillHints: const [
                    AutofillHints.email,
                    AutofillHints.username,
                  ],
                  hintText: context.l10n.email,
                  keyboardType: TextInputType.emailAddress,
                );
              },
            ),
            const SizedBox(height: 16),
            InputFormField(
              controller: _passwordController,
              scrollPadding: const EdgeInsets.only(bottom: 150),
              onChanged: (value) => setState(() {}),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return locals.fieldRequired;
                }
                if (value.length < 7 ||
                    !value.contains(RegExp('[0-9]')) ||
                    !value.contains(RegExp('[A-Z]'))) {
                  return locals.passwordDoesntMeetRequirements;
                }
                return null;
              },
              autofillHints: const [
                AutofillHints.newPassword,
              ],
              obscureText: _obscureText,
              hintText: locals.password,
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureText ? Icons.visibility : Icons.visibility_off,
                  color: FunTheme.of(context).primary30,
                ),
                onPressed: () {
                  setState(() {
                    _obscureText = !_obscureText;
                  });
                },
              ),
              keyboardType: TextInputType.visiblePassword,
            ),
            const SizedBox(height: 16),
            PasswordRequirementsChecklist(
              password: _passwordController.text,
            ),
          ],
        ),
      ),
    );
  }
}
