import 'dart:async';
import 'dart:developer';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:givt_app/app/injection/injection.dart';
import 'package:givt_app/core/enums/enums.dart';
import 'package:givt_app/core/failures/failures.dart';
import 'package:givt_app/core/logging/logging.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/auth/repositories/auth_repository.dart';
import 'package:givt_app/features/give/utils/mandate_popup_dismissal_tracker.dart';
import 'package:givt_app/features/registration/analytics/registration_analytics.dart';
import 'package:givt_app/shared/models/temp_user.dart';
import 'package:givt_app/shared/widgets/sort_code_text_formatter.dart';
import 'package:givt_app/utils/utils.dart';

part 'registration_event.dart';
part 'registration_state.dart';

class RegistrationBloc extends Bloc<RegistrationEvent, RegistrationState> {
  RegistrationBloc({
    required this.authRepositoy,
    required this.authCubit,
    Future<String> Function()? getLocalTimezone,
    Duration Function(int trial)? stripePollDelay,
    int maxStripePollTrials = 257,
  }) : _getLocalTimezone =
           getLocalTimezone ??
           (() async => (await FlutterTimezone.getLocalTimezone()).identifier),
       _stripePollDelay =
           stripePollDelay ??
           ((trial) => Duration(seconds: trial > 16 ? 60 : 5)),
       _maxStripePollTrials = maxStripePollTrials,
       super(const RegistrationState()) {
    on<RegistrationPasswordSubmitted>(_onRegistrationPasswordSubmitted);

    on<RegistrationPersonalInfoSubmitted>(_onRegistrationPersonalInfoSubmitted);

    on<RegistrationSignMandate>(_onSignMandate);

    on<RegistrationInit>(_onInit);

    on<RegistrationGiftAidChanged>(_onGiftAidChanged);

    on<RegistrationStripeSuccess>(_onStripeSuccess);

    on<RegistrationReset>(_onReset);

    on<RegistrationMandateErrorDismissed>(_onMandateErrorDismissed);
  }

  final AuthRepository authRepositoy;
  final AuthCubit authCubit;
  final Future<String> Function() _getLocalTimezone;
  final Duration Function(int trial) _stripePollDelay;
  final int _maxStripePollTrials;

  FutureOr<void> _onRegistrationPasswordSubmitted(
    RegistrationPasswordSubmitted event,
    Emitter<RegistrationState> emit,
  ) {
    emit(state.copyWith(status: RegistrationStatus.loading));
    unawaited(
      RegistrationAnalytics.logStepCompleted(
        step: RegistrationStep.signup,
        country: authCubit.state.user.country,
      ),
    );
    emit(
      state.copyWith(
        status: RegistrationStatus.personalInfo,
        email: event.email,
        firstName: event.firstName,
        lastName: event.lastName,
        password: event.password,
      ),
    );
  }

  FutureOr<void> _onRegistrationPersonalInfoSubmitted(
    RegistrationPersonalInfoSubmitted event,
    Emitter<RegistrationState> emit,
  ) async {
    emit(state.copyWith(status: RegistrationStatus.loading));

    final isUs = event.country.toUpperCase() == Country.us.countryCode;

    try {
      // Trim spaces from IBAN and phone number to avoid duplicates - KIDS-2075
      final cleanedIban = event.iban.replaceAll(' ', '');
      final cleanedPhoneNumber = event.phoneNumber.replaceAll(' ', '');

      final tempUser = TempUser(
        email: state.email,
        country: event.country,
        appLanguage: event.appLanguage,
        timeZoneId: await _getLocalTimezone(),
        amountLimit: event.country.toUpperCase() == Country.us.countryCode
            ? 4999
            : 499,
        address: event.address,
        city: event.city,
        firstName: state.firstName,
        iban: cleanedIban,
        lastName: state.lastName,
        password: state.password,
        phoneNumber: cleanedPhoneNumber,
        postalCode: event.postalCode,
        accountNumber: event.accountNumber,
        sortCode: event.sortCode,
        profilePicture: event.profilePicture,
      );

      await authRepositoy.registerUser(
        tempUser: tempUser,
        isNewUser: false,
      );

      await authCubit.refreshUser();
      unawaited(
        RegistrationAnalytics.logStepCompleted(
          step: RegistrationStep.personalInfo,
          country: event.country,
        ),
      );
      if (isUs) {
        emit(
          state.copyWith(
            status: RegistrationStatus.confirmPaymentDetails,
          ),
        );
        return;
      }
      if (cleanedIban.isNotEmpty && cleanedIban != Util.defaultIban) {
        emit(
          state.copyWith(
            status: RegistrationStatus.sepaMandateExplanation,
          ),
        );
        return;
      }
      emit(
        state.copyWith(
          status: RegistrationStatus.bacsDirectDebitMandateExplanation,
        ),
      );
    } catch (e, stackTrace) {
      log(e.toString());
      LoggingInfo.instance.error(
        e.toString(),
        methodName: stackTrace.toString(),
      );
      unawaited(
        RegistrationAnalytics.logValidationError(
          step: RegistrationStep.personalInfo,
          field: RegistrationAnalytics.inferServerErrorField(
            e,
            fallback: RegistrationValidationField.personalInfo,
          ),
          reason: RegistrationAnalytics.formatServerErrorReason(
            e,
            category: 'failure',
          ),
          source: RegistrationValidationSource.server,
          country: event.country,
        ),
      );
      emit(
        state.copyWith(status: RegistrationStatus.failure),
      );
    }
  }

  FutureOr<void> _onSignMandate(
    RegistrationSignMandate event,
    Emitter<RegistrationState> emit,
  ) async {
    emit(state.copyWith(status: RegistrationStatus.loading, errorMessage: ''));

    final userBeforeSign = authCubit.state.user;
    final isUk = Country.unitedKingdomCodes().contains(userBeforeSign.country);
    final step = isUk
        ? RegistrationStep.signBacsMandate
        : RegistrationStep.signSepaMandate;
    final country = userBeforeSign.country;

    try {
      if (isUk) {
        await authRepositoy.updatePendingBacsBankDetails(
          guid: event.guid,
          sortCode: SortCodeTextFormatter.stripDashes(userBeforeSign.sortCode),
          accountNumber: userBeforeSign.accountNumber.replaceAll(
            RegExp(r'[\s-]'),
            '',
          ),
        );
      }

      final response = await authRepositoy.signSepaMandate(
        appLanguage: event.appLanguage,
        guid: event.guid,
      );
      log(response);

      await authCubit.refreshUser();
      await authCubit.refreshSession();
      final user = authCubit.state.user;

      // Reset mandate popup dismissal tracker when mandate is signed
      final mandatePopupDismissalTracker = MandatePopupDismissalTracker(
        getIt(),
      );
      await mandatePopupDismissalTracker.reset();

      unawaited(
        RegistrationAnalytics.logStepCompleted(
          step: step,
          country: country,
        ),
      );

      if (user.sortCode.isNotEmpty && user.accountNumber.isNotEmpty) {
        emit(
          state.copyWith(
            status: RegistrationStatus.bacsDirectDebitMandateSigned,
          ),
        );
        return;
      }
      emit(
        state.copyWith(
          status: RegistrationStatus.success,
        ),
      );
    } on GivtServerFailure catch (e, stackTrace) {
      final statusCode = e.statusCode;
      final body = e.body;
      log(body.toString());
      LoggingInfo.instance.error(
        body.toString(),
        methodName: stackTrace.toString(),
      );
      if (e.isMandateAlreadySigned) {
        await authCubit.refreshUser();
        unawaited(
          RegistrationAnalytics.logStepCompleted(
            step: step,
            country: country,
          ),
        );
        emit(
          state.copyWith(
            status: RegistrationStatus.bacsDirectDebitMandateSigned,
          ),
        );
        return;
      }
      if (statusCode == 409) {
        unawaited(
          RegistrationAnalytics.logValidationError(
            step: step,
            field: RegistrationAnalytics.inferServerErrorField(
              e,
              fallback: RegistrationValidationField.mandate,
            ),
            reason: RegistrationAnalytics.formatServerErrorReason(
              e,
              category: 'conflict',
            ),
            source: RegistrationValidationSource.server,
            country: country,
          ),
        );
        emit(
          state.copyWith(
            status: RegistrationStatus.conflict,
            errorMessage: e.userFacingMessage ?? '',
          ),
        );
        return;
      }
      if (statusCode == 400 || statusCode == 422) {
        unawaited(
          RegistrationAnalytics.logValidationError(
            step: step,
            field: RegistrationAnalytics.inferServerErrorField(
              e,
              fallback: RegistrationValidationField.mandate,
            ),
            reason: RegistrationAnalytics.formatServerErrorReason(
              e,
              category: isUk ? 'bacs_details_wrong' : 'bad_request',
            ),
            source: RegistrationValidationSource.server,
            country: country,
          ),
        );
        emit(
          state.copyWith(
            status: isUk
                ? RegistrationStatus.bacsDetailsWrong
                : RegistrationStatus.badRequest,
            errorMessage: e.userFacingMessage ?? '',
          ),
        );
        return;
      }
      unawaited(
        RegistrationAnalytics.logValidationError(
          step: step,
          field: RegistrationAnalytics.inferServerErrorField(
            e,
            fallback: RegistrationValidationField.mandate,
          ),
          reason: RegistrationAnalytics.formatServerErrorReason(
            e,
            category: 'failure',
          ),
          source: RegistrationValidationSource.server,
          country: country,
        ),
      );
      emit(
        state.copyWith(
          status: RegistrationStatus.failure,
          errorMessage: e.userFacingMessage ?? '',
        ),
      );
    } catch (e, stackTrace) {
      log(e.toString());
      LoggingInfo.instance.error(
        e.toString(),
        methodName: stackTrace.toString(),
      );
      unawaited(
        RegistrationAnalytics.logValidationError(
          step: step,
          field: RegistrationValidationField.mandate,
          reason: RegistrationAnalytics.formatServerErrorReason(
            e,
            category: 'failure',
          ),
          source: RegistrationValidationSource.server,
          country: country,
        ),
      );
      emit(
        state.copyWith(status: RegistrationStatus.failure),
      );
    }
  }

  FutureOr<void> _onInit(
    RegistrationInit event,
    Emitter<RegistrationState> emit,
  ) async {
    LoggingInfo.instance.info(
      'Registration Init',
      methodName: StackTrace.current.toString(),
    );
    emit(state.copyWith(status: RegistrationStatus.loading));

    final user = authCubit.state.user;
    if (user.accountNumber.isNotEmpty && user.sortCode.isNotEmpty) {
      emit(
        state.copyWith(
          status: RegistrationStatus.bacsDirectDebitMandateExplanation,
        ),
      );
      return;
    }
    emit(
      state.copyWith(
        status: RegistrationStatus.sepaMandateExplanation,
      ),
    );
  }

  Future<void> _onStripeSuccess(
    RegistrationStripeSuccess event,
    Emitter<RegistrationState> emit,
  ) async {
    emit(state.copyWith(status: RegistrationStatus.finalizingAccount));

    var user = authCubit.state.user;

    var trials = 1;

    while (user.tempUser && trials < _maxStripePollTrials) {
      //get current state of user in givt system
      ///and update it in the app
      await authCubit.refreshUser(emitAuthentication: event.emitAuthenticated);
      user = authCubit.state.user;
      final delay = _stripePollDelay(trials);
      log(
        'trial number $trials, delay time is ${delay.inSeconds}s,\n   '
        'user is temporary: ${user.tempUser}',
      );

      trials++;
      if (!user.tempUser || trials >= _maxStripePollTrials) {
        break;
      }
      await Future<void>.delayed(delay);
    }

    if (user.tempUser == false) {
      await authCubit.refreshSession(
        emitAuthentication: event.emitAuthenticated,
      );
      unawaited(
        RegistrationAnalytics.logStepCompleted(
          step: RegistrationStep.registrationAccountSetup,
          country: user.country,
        ),
      );
      emit(state.copyWith(status: RegistrationStatus.success));
    } else {
      emit(state.copyWith(status: RegistrationStatus.failure));
    }
  }

  FutureOr<void> _onGiftAidChanged(
    RegistrationGiftAidChanged event,
    Emitter<RegistrationState> emit,
  ) async {
    final guid = authCubit.state.user.guid;
    emit(state.copyWith(status: RegistrationStatus.loading));

    try {
      final response = await authRepositoy.changeGiftAid(
        guid: guid,
        giftAid: event.isGiftAidEnabled,
      );
      log(response.toString());

      await authCubit.refreshUser();
      emit(
        state.copyWith(
          status: RegistrationStatus.giftAidChanged,
        ),
      );
    } catch (e, stackTrace) {
      log(e.toString());
      LoggingInfo.instance.error(
        e.toString(),
        methodName: stackTrace.toString(),
      );
      emit(
        state.copyWith(status: RegistrationStatus.failure),
      );
    }
  }

  FutureOr<void> _onReset(
    RegistrationReset event,
    Emitter<RegistrationState> emit,
  ) {
    emit(const RegistrationState());
  }

  FutureOr<void> _onMandateErrorDismissed(
    RegistrationMandateErrorDismissed event,
    Emitter<RegistrationState> emit,
  ) {
    final user = authCubit.state.user;
    if (Country.unitedKingdomCodes().contains(user.country)) {
      emit(
        state.copyWith(
          status: RegistrationStatus.bacsDirectDebitMandate,
          errorMessage: '',
        ),
      );
    } else {
      emit(
        state.copyWith(
          status: RegistrationStatus.sepaMandate,
          errorMessage: '',
        ),
      );
    }
  }
}
