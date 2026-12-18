import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:givt_app/app/routes/routes.dart';
import 'package:givt_app/core/auth/password_save_service.dart';
import 'package:givt_app/core/enums/enums.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/auth/widgets/widgets.dart';
import 'package:givt_app/features/family/shared/widgets/dialogs/fun_dialog.dart';
import 'package:givt_app/features/family/shared/widgets/dialogs/models/fun_dialog_uimodel.dart';
import 'package:givt_app/features/family/shared/widgets/texts/texts.dart';
import 'package:givt_app/features/registration/analytics/registration_analytics.dart';
import 'package:givt_app/features/registration/bloc/registration_bloc.dart';
import 'package:givt_app/features/registration/utils/personal_info_validator.dart';
import 'package:givt_app/features/registration/widgets/widgets.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';
import 'package:givt_app/l10n/l10n.dart';
import 'package:givt_app/shared/design_system/design_system.dart';
import 'package:givt_app/shared/widgets/fun_scaffold.dart';
import 'package:givt_app/shared/widgets/uppercase_text_formatter.dart';
import 'package:givt_app/utils/util.dart';
import 'package:go_router/go_router.dart';

class PersonalInfoPage extends StatefulWidget {
  const PersonalInfoPage({
    super.key,
  });

  @override
  State<PersonalInfoPage> createState() => _PersonalInfoPageState();
}

class _PersonalInfoPageState extends State<PersonalInfoPage> {
  final _formKey = GlobalKey<FormState>();
  final _address = TextEditingController();
  final _houseNumber = TextEditingController();
  final _city = TextEditingController();
  final _postalCode = TextEditingController();
  final _phone = TextEditingController();
  final bankAccount = TextEditingController();
  final sortCode = TextEditingController();
  final ibanNumber = TextEditingController();
  final _postalCodeFocus = FocusNode();
  final _phoneFocus = FocusNode();
  final _sortCodeFocus = FocusNode();
  final _bankAccountFocus = FocusNode();
  final _ibanNumberFocus = FocusNode();
  final _validationErrorTracker = FieldValidationErrorTracker();
  final Set<RegistrationValidationField> _dirtyFields = {};
  String _lastSortCode = '';
  String _lastBankAccount = '';
  String _lastIban = '';
  late final Map<RegistrationValidationField, FocusNode> _fieldFocusNodes = {
    RegistrationValidationField.postcode: _postalCodeFocus,
    RegistrationValidationField.phone: _phoneFocus,
    RegistrationValidationField.sortCode: _sortCodeFocus,
    RegistrationValidationField.accountNumber: _bankAccountFocus,
    RegistrationValidationField.iban: _ibanNumberFocus,
  };
  Country _selectedCountry = Country.sortedCountries().first;
  Country _selectedPhoneCountry = Country.sortedCountries().first;
  bool isLoading = false;
  bool _navigatedToPaymentConfirm = false;
  bool _hasCommittedAutofill = false;

  bool get _isUk =>
      Country.unitedKingdomCodes().contains(_selectedCountry.countryCode);

  bool get _isUs => _selectedCountry == Country.us;

  bool get _hasRequiredGeneralFields {
    if (_address.text.isEmpty) return false;
    if (_selectedCountry.isNetherlands && _houseNumber.text.isEmpty) {
      return false;
    }
    return _city.text.isNotEmpty;
  }

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthCubit>().state.user;
    _selectedCountry = Country.fromCode(user.country);
    _selectedPhoneCountry = _selectedCountry;
    unawaited(
      RegistrationAnalytics.logStepViewed(
        step: RegistrationStep.personalInfo,
        country: _selectedCountry.countryCode,
      ),
    );
    for (final entry in _fieldFocusNodes.entries) {
      entry.value.addListener(() {
        if (!entry.value.hasFocus) {
          _checkAndLogFieldValidation(
            entry.key,
            includeRequiredIfUntouched: false,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    super.dispose();
    _address.dispose();
    _houseNumber.dispose();
    _city.dispose();
    _postalCode.dispose();
    _phone.dispose();
    bankAccount.dispose();
    sortCode.dispose();
    ibanNumber.dispose();
    for (final focusNode in _fieldFocusNodes.values) {
      focusNode.dispose();
    }
  }

  void _commitAutofillAndSavePassword(RegistrationState state) {
    if (_hasCommittedAutofill) return;
    _hasCommittedAutofill = true;
    TextInput.finishAutofillContext();
    unawaited(
      PasswordSaveService.resolve().savePassword(
        username: state.email,
        password: state.password,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locals = context.l10n;
    final isUk = _isUk;
    final isNl = _selectedCountry.isNetherlands;
    final isUs = _isUs;
    return FunScaffold(
      appBar: FunTopAppBar(
        variant: FunTopAppBarVariant.white,
        title: locals.personalInfo,
        actions: [
          IconButton(
            onPressed: () => FunBottomSheet(
              closeAction: () {
                if (context.mounted) {
                  Navigator.of(context).pop();
                }
              },
              title: locals.personalInfo,
              content: BodyMediumText(
                locals.informationPersonalData,
                textAlign: TextAlign.center,
              ),
              primaryButton: FunButton(
                onTap: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  builder: (_) => TermsAndConditionsDialog(
                    content: locals.policyText,
                  ),
                ),
                text: locals.readPrivacy,
                analyticsEvent: AnalyticsEventName.infoGivingAllowanceClicked
                    .toEvent(),
              ),
            ).show(context),
            icon: const Icon(Icons.info_rounded),
          ),
        ],
      ),
      floatingActionButton: FunButton(
        onTap: isEnabled ? _onNext : null,
        onDisabledTap: isLoading ? null : _reportAllCurrentFieldErrors,
        logDisabledTapAnalytics: false,
        isDisabled: !isEnabled,
        isLoading: isLoading,
        text: locals.next,
        analyticsEvent: AnalyticsEventName.continueClicked.toEvent(),
      ),
      body: BlocListener<RegistrationBloc, RegistrationState>(
        listener: (context, state) {
          if (state.status == RegistrationStatus.failure) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(locals.registrationErrorTitle),
              ),
            );
            setState(() {
              isLoading = false;
            });
          }
          if (state.status == RegistrationStatus.sepaMandateExplanation ||
              state.status ==
                  RegistrationStatus.bacsDirectDebitMandateExplanation) {
            _commitAutofillAndSavePassword(state);
          }
          if (state.status == RegistrationStatus.confirmPaymentDetails &&
              !_navigatedToPaymentConfirm) {
            _navigatedToPaymentConfirm = true;
            _commitAutofillAndSavePassword(state);
            setState(() {
              isLoading = false;
            });
            context.pushReplacementNamed(
              Pages.registrationPaymentConfirm.name,
              extra: context.read<RegistrationBloc>(),
            );
          }
        },
        child: AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Form(
            key: _formKey,
            child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight,
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      children: [
                        // For NL: split into street + house number
                        // For UK: single "Address" field
                        // For others: "Street name and number"
                        if (isNl) ...[
                          _buildTextFormField(
                            hintText: locals.street,
                            controller: _address,
                            onChanged: (_) => _onGeneralFieldChanged(),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return locals.fieldRequired;
                              }
                              return null;
                            },
                            autofillHints: const [
                              AutofillHints.streetAddressLine1,
                            ],
                            keyboardType: TextInputType.streetAddress,
                          ),
                          const SizedBox(height: 16),
                          _buildTextFormField(
                            hintText: locals.houseNumber,
                            controller: _houseNumber,
                            onChanged: (_) => _onGeneralFieldChanged(),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return locals.fieldRequired;
                              }
                              return null;
                            },
                            autofillHints: const [
                              AutofillHints.streetAddressLine2,
                            ],
                            keyboardType: TextInputType.streetAddress,
                          ),
                        ] else ...[
                          _buildTextFormField(
                            hintText: isUk
                                ? locals.address
                                : locals.streetAndHouseNumber,
                            controller: _address,
                            onChanged: (_) => _onGeneralFieldChanged(),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return locals.fieldRequired;
                              }
                              return null;
                            },
                            autofillHints: const [
                              AutofillHints.fullStreetAddress,
                            ],
                            keyboardType: TextInputType.streetAddress,
                          ),
                        ],
                        const SizedBox(height: 16),
                        _buildTextFormField(
                          hintText: locals.postalCode,
                          controller: _postalCode,
                          focusNode: _postalCodeFocus,
                          toUpperCase: isUk,
                          onChanged: (_) => _onFieldUpdated(
                            RegistrationValidationField.postcode,
                          ),
                          validator: (value) {
                            final error = validatePostalCode(
                              value,
                              isUk: isUk,
                            );
                            if (error == PersonalInfoValidationError.required) {
                              return locals.fieldRequired;
                            }
                            if (error ==
                                PersonalInfoValidationError.invalidPostcode) {
                              return locals.enterValidPostcode;
                            }
                            if (isUk) {
                              final formattedPostCode = Util.formatUkPostCode(
                                value,
                              );
                              if (formattedPostCode != null &&
                                  formattedPostCode != _postalCode.text) {
                                _postalCode.text = formattedPostCode;
                              }
                            }
                            return null;
                          },
                          autofillHints: const [AutofillHints.postalCode],
                          keyboardType: TextInputType.streetAddress,
                        ),
                        const SizedBox(height: 16),
                        _buildTextFormField(
                          hintText: locals.city,
                          controller: _city,
                          onChanged: (_) => _onGeneralFieldChanged(),
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return locals.fieldRequired;
                            }
                            return null;
                          },
                          autofillHints: const [AutofillHints.addressCity],
                          keyboardType: TextInputType.streetAddress,
                        ),
                        const SizedBox(height: 16),
                        _buildCountryAndMobileNumber(
                          locals,
                          context,
                        ),
                        // const Spacer(),
                        const SizedBox(height: 32),
                        // Bank details section header for UK and NL
                        if (!isUs && (isUk || isNl)) ...[
                          Align(
                            alignment: Alignment.centerLeft,
                            child: LabelLargeText(locals.bankDetails),
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (!isUs)
                          PaymentSystemTab(
                            isUK: isUk,
                            bankAccount: bankAccount,
                            ibanNumber: ibanNumber,
                            sortCode: sortCode,
                            bankAccountFocus: _bankAccountFocus,
                            ibanNumberFocus: _ibanNumberFocus,
                            sortCodeFocus: _sortCodeFocus,
                            onFieldChanged: (value) {
                              if (isUk) {
                                var updated = false;
                                if (sortCode.text != _lastSortCode) {
                                  _lastSortCode = sortCode.text;
                                  _onFieldUpdated(
                                    RegistrationValidationField.sortCode,
                                  );
                                  updated = true;
                                }
                                if (bankAccount.text != _lastBankAccount) {
                                  _lastBankAccount = bankAccount.text;
                                  _onFieldUpdated(
                                    RegistrationValidationField.accountNumber,
                                  );
                                  updated = true;
                                }
                                if (!updated) {
                                  setState(() {});
                                }
                              } else {
                                if (ibanNumber.text != _lastIban) {
                                  _lastIban = ibanNumber.text;
                                  _onFieldUpdated(
                                    RegistrationValidationField.iban,
                                  );
                                } else {
                                  setState(() {});
                                }
                              }
                            },
                            onPaymentChanged: (value) {
                              if (value == 0) {
                                bankAccount.clear();
                                sortCode.clear();
                                if (isUk) {
                                  _showWarningDialog(
                                    message: locals.alertSepaMessage(
                                      Country.getCountry(
                                        _selectedCountry.countryCode,
                                        locals,
                                      ),
                                    ),
                                  );
                                }
                                setState(() {});
                                return;
                              }
                              if (!isUk) {
                                _showWarningDialog(
                                  message: locals.alertSepaMessage(
                                    Country.getCountry(
                                      _selectedCountry.countryCode,
                                      locals,
                                    ),
                                  ),
                                );
                              }
                              setState(ibanNumber.clear);
                            },
                          ),
                        const SizedBox(
                          height: 80,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        ),
      ),
    );
  }

  Widget _buildCountryAndMobileNumber(
    AppLocalizations locals,
    BuildContext context, {
    bool isVisible = true,
  }) {
    return Visibility(
      visible: isVisible,
      child: Column(
        children: [
          MobileNumberFormField(
            phone: _phone,
            focusNode: _phoneFocus,
            selectedCountryPrefix: _selectedPhoneCountry.prefix,
            hintText: _selectedPhoneCountry != Country.us
                ? locals.phoneNumber
                : locals.mobileNumberUsDigits,
            onPhoneChanged: (String value) =>
                _onFieldUpdated(RegistrationValidationField.phone),
            onPrefixChanged: (String selected) {
              setState(() {
                _selectedPhoneCountry = Country.fromPrefix(
                  selected,
                  fallback: _selectedPhoneCountry,
                );
              });
              if (_phone.text.isNotEmpty) {
                _checkAndLogFieldValidation(
                  RegistrationValidationField.phone,
                  includeRequiredIfUntouched: false,
                );
              }
            },
            formatter: (_selectedPhoneCountry == Country.us)
                ? [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ]
                : null,
            validator: (String? value) {
              return switch (validatePhoneNumber(
                value,
                phoneCountry: _selectedPhoneCountry,
              )) {
                PersonalInfoValidationError.required => locals.fieldRequired,
                PersonalInfoValidationError.invalidPhoneNumber =>
                  locals.enterValidPhoneNumber,
                _ => null,
              };
            },
            autofillHints: const [AutofillHints.telephoneNumber],
          ),
        ],
      ),
    );
  }

  Future<void> _onNext() async {
    if (_formKey.currentState!.validate() == false) {
      _reportAllCurrentFieldErrors();
      return;
    }

    setState(() {
      isLoading = true;
    });

    // For Netherlands, combine street and house number
    final address = _selectedCountry.isNetherlands
        ? '${_address.text} ${_houseNumber.text}'
        : _address.text;

    // Strip dashes from sort code for API submission
    final sortCodeValue = sortCode.text.replaceAll('-', '');

    context.read<RegistrationBloc>().add(
      RegistrationPersonalInfoSubmitted(
        address: address,
        city: _city.text,
        postalCode: _postalCode.text,
        country: _selectedCountry.countryCode,
        phoneNumber: Util.formatPhoneNumberWithPrefix(
          country: _selectedPhoneCountry,
          phoneNumber: _phone.text,
        ),
        iban: _selectedCountry == Country.us
            ? Util.defaultIban
            : ibanNumber.text,
        sortCode: sortCodeValue,
        accountNumber: bankAccount.text,
        appLanguage: Localizations.localeOf(context).languageCode,
        countryCode: _selectedCountry.countryCode,
      ),
    );
  }

  bool get isEnabled {
    if (!_hasRequiredGeneralFields) return false;
    if (validatePostalCode(_postalCode.text, isUk: _isUk) != null) {
      return false;
    }
    if (validatePhoneNumber(
          _phone.text,
          phoneCountry: _selectedPhoneCountry,
        ) !=
        null) {
      return false;
    }

    if (_isUs) {
      return true;
    }

    if (_isUk) {
      if (validateSortCode(sortCode.text) != null) return false;
      if (validateAccountNumber(bankAccount.text) != null) return false;
    } else {
      if (validateIban(ibanNumber.text) != null) return false;
    }

    return true;
  }

  void _onGeneralFieldChanged() {
    if (_hasRequiredGeneralFields) {
      _validationErrorTracker.clearField(
        RegistrationValidationField.personalInfo,
      );
    }
    setState(() {});
  }

  void _onFieldUpdated(RegistrationValidationField field) {
    _dirtyFields.add(field);
    if (_evaluateField(field).error == null) {
      _validationErrorTracker.clearField(field);
    }
    setState(() {});
  }

  bool _isFieldActive(RegistrationValidationField field) {
    return switch (field) {
      RegistrationValidationField.postcode ||
      RegistrationValidationField.phone => true,
      RegistrationValidationField.sortCode ||
      RegistrationValidationField.accountNumber => !_isUs && _isUk,
      RegistrationValidationField.iban => !_isUs && !_isUk,
      RegistrationValidationField.mandate ||
      RegistrationValidationField.personalInfo => false,
    };
  }

  ({PersonalInfoValidationError? error, String value}) _evaluateField(
    RegistrationValidationField field,
  ) {
    return switch (field) {
      RegistrationValidationField.postcode => (
        error: validatePostalCode(_postalCode.text, isUk: _isUk),
        value: _postalCode.text,
      ),
      RegistrationValidationField.phone => (
        error: validatePhoneNumber(
          _phone.text,
          phoneCountry: _selectedPhoneCountry,
        ),
        value: _phone.text,
      ),
      RegistrationValidationField.sortCode => (
        error: validateSortCode(sortCode.text),
        value: sortCode.text,
      ),
      RegistrationValidationField.accountNumber => (
        error: validateAccountNumber(bankAccount.text),
        value: bankAccount.text,
      ),
      RegistrationValidationField.iban => (
        error: validateIban(ibanNumber.text),
        value: ibanNumber.text,
      ),
      RegistrationValidationField.mandate ||
      RegistrationValidationField.personalInfo => (
        error: null,
        value: '',
      ),
    };
  }

  bool _checkAndLogFieldValidation(
    RegistrationValidationField field, {
    required bool includeRequiredIfUntouched,
  }) {
    if (!_isFieldActive(field)) {
      return false;
    }
    final result = _evaluateField(field);
    final error = result.error;
    if (error == null) {
      _validationErrorTracker.clearField(field);
      return false;
    }
    if (!includeRequiredIfUntouched &&
        error == PersonalInfoValidationError.required &&
        !_dirtyFields.contains(field)) {
      return false;
    }
    if (_validationErrorTracker.shouldReport(
      field: field,
      value: result.value,
      reason: error.reason,
    )) {
      unawaited(
        RegistrationAnalytics.logValidationError(
          step: RegistrationStep.personalInfo,
          field: field,
          reason: error.reason,
          source: RegistrationValidationSource.client,
          country: _selectedCountry.countryCode,
        ),
      );
    }
    return true;
  }

  void _reportAllCurrentFieldErrors() {
    var reportedSpecificFieldError = false;
    for (final field in _fieldFocusNodes.keys) {
      if (_checkAndLogFieldValidation(
        field,
        includeRequiredIfUntouched: true,
      )) {
        reportedSpecificFieldError = true;
      }
    }
    if (!reportedSpecificFieldError && !_hasRequiredGeneralFields) {
      const field = RegistrationValidationField.personalInfo;
      const reason = 'required';
      if (_validationErrorTracker.shouldReport(
        field: field,
        value: '',
        reason: reason,
      )) {
        unawaited(
          RegistrationAnalytics.logValidationError(
            step: RegistrationStep.personalInfo,
            field: field,
            reason: reason,
            source: RegistrationValidationSource.client,
            country: _selectedCountry.countryCode,
          ),
        );
      }
    }
  }

  Widget _buildTextFormField({
    required String hintText,
    required TextEditingController controller,
    required String? Function(String?) validator,
    FocusNode? focusNode,
    ValueChanged<String>? onChanged,
    bool toUpperCase = false,
    bool isVisible = true,
    List<String>? autofillHints,
    TextInputType? keyboardType,
  }) {
    return Visibility(
      visible: isVisible,
      child: InputFormField(
        controller: controller,
        focusNode: focusNode,
        hintText: hintText,
        inputFormatters: toUpperCase ? [UpperCaseTextFormatter()] : [],
        onChanged: onChanged ?? (value) => setState(() {}),
        validator: validator,
        autofillHints: autofillHints,
        keyboardType: keyboardType,
      ),
    );
  }

  void _showWarningDialog({required String message}) {
    FunDialog.show(
      context,
      uiModel: FunDialogUIModel(
        title: context.l10n.important,
        description: message,
        primaryButtonText: context.l10n.confirm,
      ),
    );
  }
}
