import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:givt_app/core/auth/password_save_service.dart';
import 'package:givt_app/core/enums/enums.dart';
import 'package:givt_app/features/family/app/family_pages.dart';
import 'package:givt_app/features/family/app/injection.dart';
import 'package:givt_app/features/family/features/avatars/cubit/avatars_cubit.dart';
import 'package:givt_app/features/family/features/registration/cubit/us_signup_cubit.dart';
import 'package:givt_app/features/family/features/registration/cubit/us_signup_custom.dart';
import 'package:givt_app/features/family/features/registration/widgets/accept_policy_row_us.dart';
import 'package:givt_app/features/family/features/registration/widgets/avatar_selection_bottomsheet.dart';
import 'package:givt_app/features/family/features/registration/widgets/random_avatar.dart';
import 'package:givt_app/features/family/features/registration/widgets/us_mobile_number_form_field.dart';
import 'package:givt_app/features/family/helpers/logout_helper.dart';
import 'package:givt_app/shared/design_system/design_system.dart';
import 'package:givt_app/features/family/shared/widgets/buttons/givt_back_button_flat.dart';
import 'package:givt_app/features/family/shared/widgets/loading/custom_progress_indicator.dart';
import 'package:givt_app/features/permit_biometric/models/permit_biometric_request.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';
import 'package:givt_app/l10n/l10n.dart';
import 'package:givt_app/shared/models/user_ext.dart';
import 'package:givt_app/shared/widgets/base/base_state_consumer.dart';
import 'package:givt_app/shared/widgets/fun_scaffold.dart';
import 'package:givt_app/features/registration/widgets/password_requirements_checklist.dart';
import 'package:givt_app/utils/add_member_util.dart';
import 'package:givt_app/utils/analytics_helper.dart';
import 'package:givt_app/utils/util.dart';
import 'package:go_router/go_router.dart';

class UsSignUpPage extends StatefulWidget {
  const UsSignUpPage({
    super.key,
    this.email = '',
  });

  final String email;

  @override
  State<UsSignUpPage> createState() => _UsSignUpPageState();
}

class _UsSignUpPageState extends State<UsSignUpPage> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _emailController;
  late TextEditingController _passwordController;
  late TextEditingController _firstNameController;
  late TextEditingController _lastNameController;
  late TextEditingController _phoneNumberController;

  bool _acceptPolicy = false;
  bool _obscureText = true;
  Country _selectedCountry = Country.us;
  UserExt? _lastUser;

  final UsSignupCubit _cubit = getIt<UsSignupCubit>();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _cubit.init();
  }

  @override
  void initState() {
    super.initState();

    _emailController = TextEditingController(text: widget.email);
    _passwordController = TextEditingController();
    _firstNameController = TextEditingController();
    _lastNameController = TextEditingController();
    _phoneNumberController = TextEditingController();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _firstNameController.dispose();
    _lastNameController.dispose();
    _phoneNumberController.dispose();
    getIt<AvatarsCubit>().clear();
    _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: BaseStateConsumer(
        cubit: _cubit,
        onLoading: (context) => _lastUser != null
            ? registrationForm(context, _lastUser!, isLoading: true)
            : const Scaffold(
                body: Center(child: CustomCircularProgressIndicator()),
              ),
        onData: (context, user) {
          _lastUser = user;
          return registrationForm(context, user);
        },
        onCustom: handleCustom,
      ),
    );
  }

  Widget registrationForm(
    BuildContext context,
    UserExt user, {
    bool isLoading = false,
  }) {
    final locals = AppLocalizations.of(context);
    // Show the form
    return FunScaffold(
      minimumPadding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      safeAreaBottom: false,
      canPop: false,
      appBar: FunTopAppBar(
        variant: FunTopAppBarVariant.primary99,
        leading: GivtBackButtonFlat(
          onPressedExt: () async {
            logout(context, fromLogoutBtn: true);
          },
        ),
        title: context.l10n.signUpPageTitle,
      ),
      body: CustomScrollView(
        slivers: <Widget>[
          SliverFillRemaining(
            hasScrollBody: false,
            child: Column(
              children: [
                const SizedBox(height: 16),
                RandomAvatar(
                  id: user.guid,
                  profileType: 1,
                  onClick: () {
                    AvatarSelectionBottomsheet.show(
                      context,
                      user.guid,
                    );
                  },
                ),
                const SizedBox(height: 16),
                _buildSignUpForm(locals),
                const Spacer(),
                _buildBottomWidgetGroup(locals, user, isLoading: isLoading),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void handleCustom(BuildContext context, UsSignupCustom custom) {
    switch (custom) {
      case UsSignupRedirectToAddMembers():
        TextInput.finishAutofillContext();
        unawaited(
          PasswordSaveService.resolve().savePassword(
            username: _emailController.text,
            password: _passwordController.text,
          ),
        );
        context.pushReplacementNamed(
          FamilyPages.permitUSBiometric.name,
          extra: PermitBiometricRequest.registration(
            redirect: AddMemberUtil.addFamilyPushPages,
          ),
        );
      case UsSignupRedirectToHome():
        TextInput.finishAutofillContext();
        unawaited(
          PasswordSaveService.resolve().savePassword(
            username: _emailController.text,
            password: _passwordController.text,
          ),
        );
        context.pushReplacementNamed(
          FamilyPages.permitUSBiometric.name,
          extra: PermitBiometricRequest.registration(
            redirect: (context) {
              context.goNamed(FamilyPages.profileSelection.name);
            },
          ),
        );
    }
  }

  Future<void> _register(UserExt user) async {
    unawaited(
      AnalyticsHelper.logEvent(
        eventName: AnalyticsEventName.registrationFilledInPersonalInfoSheetFilled,
        eventProperties: {
          'id': user.guid,
          'profile_country': _selectedCountry.countryCode,
        },
      ),
    );

    final avatar = getIt<AvatarsCubit>().state.getAvatarByKey(
          user.guid,
        );

    await _cubit.savePersonalInfo(
      email: _emailController.text,
      password: _passwordController.text,
      firstName: _firstNameController.text,
      lastName: _lastNameController.text,
      country: _selectedCountry.countryCode,
      phoneNumber: _phoneNumberController.text,
      appLanguage: Localizations.localeOf(context).languageCode,
      countryCode: _selectedCountry.countryCode,
      profilePicture: avatar.fileName,
    );
  }

  bool get _isEnabled {
    final firstName = _firstNameController.text;
    final lastName = _lastNameController.text;
    final email = _emailController.text;
    final password = _passwordController.text;
    final phone = _phoneNumberController.text;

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

    if (phone.isEmpty ||
        !Util.usPhoneNumberRegEx.hasMatch(Util.formatPhoneNrUs(phone))) {
      return false;
    }

    return _acceptPolicy;
  }

  Widget _buildBottomWidgetGroup(
    AppLocalizations locals,
    UserExt user, {
    bool isLoading = false,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AcceptPolicyRowUs(
          onTap: (value) {
            setState(() {
              _acceptPolicy = value!;
            });
          },
          checkBoxValue: _acceptPolicy,
        ),
        const SizedBox(height: 12),
        FunButton(
          isDisabled: !_isEnabled || isLoading,
          isLoading: isLoading,
          onTap: _isEnabled && !isLoading ? () => _register(user) : null,
          text: context.l10n.buttonContinue,
          analyticsEvent: AnalyticsEventName
              .registrationContinueAfterPersonalInfoClicked
              .toEvent(),
        ),
      ],
    );
  }

  Widget _buildSignUpForm(AppLocalizations locals) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InputFormField(
            controller: _firstNameController,
            validator: (value) {
              if (value == null || value.isEmpty) {
                return locals.fieldRequired;
              }
              if (!Util.nameFieldsRegEx.hasMatch(value)) {
                return locals.fieldRequired;
              }
              return null;
            },
            onChanged: (value) => setState(() {}),
            autofillHints: const [AutofillHints.givenName],
            hintText: context.l10n.registrationParentFirstName,
            keyboardType: TextInputType.text,
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: 16),
          InputFormField(
            controller: _lastNameController,
            onChanged: (value) => setState(() {}),
            validator: (value) {
              if (value == null || value.isEmpty) {
                return locals.fieldRequired;
              }
              if (!Util.nameFieldsRegEx.hasMatch(value)) {
                return locals.fieldRequired;
              }
              return null;
            },
            autofillHints: const [AutofillHints.familyName],
            hintText: context.l10n.registrationParentLastName,
            keyboardType: TextInputType.text,
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: 16),
          MobileNumberFormFieldUs(
            phone: _phoneNumberController,
            selectedCountryPrefix: _selectedCountry.prefix,
            hintText: context.l10n.phoneNumber,
            onPhoneChanged: (String value) => setState(() {}),
            onPrefixChanged: (String selected) {
              setState(() {
                _selectedCountry = Country.fromPrefix(
                  selected,
                  fallback: _selectedCountry,
                );
              });
            },
            formatter: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
            validator: (String? value) {
              if (value == null || value.isEmpty) {
                return locals.fieldRequired;
              }

              if (Country.us == _selectedCountry) {
                if (!Util.usPhoneNumberRegEx
                    .hasMatch(Util.formatPhoneNrUs(value))) {
                  return locals.fieldRequired;
                }
              }

              return null;
            },
          ),
          const SizedBox(height: 32),
          InputFormField(
            controller: _emailController,
            enabled: widget.email.isEmpty,
            readOnly: widget.email.isNotEmpty,
            showEmailTypoHint: true,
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
            autofillHints: credentialAutofillHints(const [
              AutofillHints.username,
              AutofillHints.email,
            ]),
            hintText: context.l10n.email,
            keyboardType: TextInputType.emailAddress,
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
            autofillHints: credentialAutofillHints(const [
              AutofillHints.newPassword,
            ]),
            obscureText: _obscureText,
            hintText: AppLocalizations.of(context).password,
            suffixIcon: IconButton(
              icon: FaIcon(
                _obscureText
                    ? FontAwesomeIcons.solidEye
                    : FontAwesomeIcons.solidEyeSlash,
              ),
              onPressed: () {
                setState(() {
                  _obscureText = !_obscureText;
                });
              },
            ),
            keyboardType: TextInputType.visiblePassword,
          ),
          const SizedBox(height: 8),
          PasswordRequirementsChecklist(
            password: _passwordController.text,
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
