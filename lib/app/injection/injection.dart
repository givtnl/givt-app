import 'dart:convert';
import 'dart:developer';

import 'package:get_it/get_it.dart';
import 'package:givt_app/core/auth/password_save_service.dart';
import 'package:givt_app/core/config/app_config.dart';
import 'package:givt_app/core/enums/enums.dart';
import 'package:givt_app/core/network/network.dart';
import 'package:givt_app/core/network/request_helper.dart';
import 'package:givt_app/core/notification/notification.dart';
import 'package:givt_app/features/auth/cubit/auth_cubit.dart';
import 'package:givt_app/features/auth/repositories/auth_repository.dart';
import 'package:givt_app/features/donation_overview/injection.dart';
import 'package:givt_app/features/personal_summary/injection.dart';
import 'package:givt_app/features/email_signup/cubit/email_signup_cubit.dart';
import 'package:givt_app/features/external_donations/injection.dart';
import 'package:givt_app/features/pledges/injection.dart';
import 'package:givt_app/features/family/features/add_member/cubit/add_member_cubit.dart';
import 'package:givt_app/features/family/features/add_member/repository/add_member_repository.dart';
import 'package:givt_app/features/family/features/creditcard_setup/cubit/stripe_cubit.dart';
import 'package:givt_app/features/family/features/edit_child_name/repositories/edit_child_repository.dart';
import 'package:givt_app/features/family/features/edit_parent_profile/repositories/edit_parent_profile_repository.dart';
import 'package:givt_app/features/family/features/family_goal/repositories/create_family_goal_repository.dart';
import 'package:givt_app/features/family/features/family_history/repository/family_history_repository.dart';
import 'package:givt_app/features/family/features/parental_approval/repositories/parental_approval_repository.dart';
import 'package:givt_app/features/give/cubit/for_you_beacon_discovery_cubit.dart';
import 'package:givt_app/features/give/repositories/campaign_repository.dart';
import 'package:givt_app/features/impact_groups_legacy_logic/repo/impact_groups_repository.dart';
import 'package:givt_app/features/platform_contribution/injection/injection.dart';
import 'package:givt_app/features/recurring_donations/cancel/repositories/cancel_recurring_donation_repository.dart';
import 'package:givt_app/features/recurring_donations/create/cubit/step1_select_organization_cubit.dart';
import 'package:givt_app/features/recurring_donations/create/cubit/step2_set_amount_cubit.dart';
import 'package:givt_app/features/recurring_donations/create/cubit/step3_set_duration_cubit.dart';
import 'package:givt_app/features/recurring_donations/create/cubit/step4_confirm_cubit.dart';
import 'package:givt_app/features/recurring_donations/create/repository/recurring_donation_repository.dart';
import 'package:givt_app/features/recurring_donations/detail/injection.dart';
import 'package:givt_app/features/recurring_donations/overview/injection.dart';
import 'package:givt_app/features/review_donations/injection.dart';
import 'package:givt_app/shared/models/user_ext.dart';
import 'package:givt_app/shared/repositories/repositories.dart';
import 'package:givt_app/utils/media_picker_service.dart';
import 'package:image_picker/image_picker.dart';
import 'package:internet_connection_checker_plus/internet_connection_checker_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

final GetIt getIt = GetIt.instance;

Future<void> init() async {
  await _initCoreDependencies();
  await _initRequestHelper();
  await initAPIService();

  /// Init repositories
  initRepositories();

  /// Init feature-specific dependencies
  registerRecurringDonationsOverviewDependencies();
  registerRecurringDonationDetailDependencies();
  registerDonationOverviewDependencies();
  registerPersonalSummaryDependencies();
  registerExternalDonationsDependencies();
  registerPledgesDependencies();
  registerPlatformContributionDependencies();
  registerReviewDonationsDependencies();
}

Future<void> initAPIService() async {
  getIt.allowReassignment = true;
  getIt.registerLazySingleton<APIService>(
    () => APIService(
      getIt<RequestHelper>(),
    ),
  );
}

Future<RequestHelper> _initRequestHelper() async {
  var baseUrl = const String.fromEnvironment('API_URL_EU');
  final country = await _checkCountry();
  if (country == Country.us.countryCode) {
    baseUrl = const String.fromEnvironment('API_URL_US');
  }
  log('Using API URL: $baseUrl');
  final requestHelper = RequestHelper(
    getIt(),
    getIt(),
    apiURL: baseUrl,
  );
  await requestHelper.init();
  getIt.registerSingleton<RequestHelper>(requestHelper);
  return requestHelper;
}

/// Check if there is a user extension set in the shared preferences.
/// If there is, return the country of the user extension.
/// If there is not, return a default country (NL).
Future<String> _checkCountry() async {
  final prefs = await SharedPreferences.getInstance();

  if (prefs.containsKey(UserExt.tag)) {
    final userExtString = prefs.getString(UserExt.tag);
    if (userExtString != null) {
      final user = UserExt.fromJson(
        jsonDecode(userExtString) as Map<String, dynamic>,
      );
      return user.country;
    }
  }

  return Country.nl.countryCode;
}

Future<void> _initCoreDependencies() async {
  final sharedPreferences = await SharedPreferences.getInstance();
  getIt
    ..registerSingleton(AppConfig())
    ..registerLazySingleton<PasswordSaveService>(
      MethodChannelPasswordSaveService.new,
    )
    ..registerLazySingleton(InternetConnection.new)
    ..registerLazySingleton(NotificationService.new)
    ..registerLazySingleton(() => sharedPreferences)
    ..registerLazySingleton<NetworkInfo>(
      () => NetworkInfoImpl(
        getIt(),
      ),
    );
}

void initRepositories() {
  getIt.allowReassignment = true;

  getIt
    ..registerLazySingleton<AuthRepository>(
      () => AuthRepositoyImpl(
        getIt(),
        getIt(),
      ),
    )
    ..registerLazySingleton<AuthCubit>(
      () => AuthCubit(
        getIt<AuthRepository>(),
        networkInfo: getIt<NetworkInfo>(),
      ),
    )
    ..registerLazySingleton<ImagePicker>(ImagePicker.new)
    ..registerLazySingleton<MediaPickerService>(
      () => MediaPickerService(getIt()),
    )
    ..registerLazySingleton<CampaignRepository>(
      () => CampaignRepositoryImpl(
        getIt(),
        getIt(),
        getIt(),
      ),
    )
    ..registerLazySingleton<CollectGroupRepository>(
      () => CollectGroupRepositoryImpl(
        getIt(),
        getIt(),
      ),
    )
    ..registerLazySingleton<GivtRepository>(
      () => GivtRepositoryImpl(
        getIt(),
        getIt(),
      ),
    )
    ..registerLazySingleton<GivingGoalRepository>(
      () => GivingGoalRepositoryImpl(
        getIt(),
        getIt(),
      ),
    )
    ..registerLazySingleton<OrganisationGoalsRepository>(
      () => OrganisationGoalsRepositoryImpl(
        getIt(),
      ),
    )
    ..registerLazySingleton<InfraRepository>(
      () => InfraRepositoryImpl(
        getIt(),
      ),
    )
    ..registerLazySingleton<ParentalApprovalRepository>(
      () => ParentalApprovalRepositoryImpl(
        getIt(),
      ),
    )
    ..registerLazySingleton<CancelRecurringDonationRepository>(
      () => CancelRecurringDonationRepositoryImpl(
        getIt(),
      ),
    )
    ..registerLazySingleton<FamilyDonationHistoryRepository>(
      () => FamilyDonationHistoryRepositoryImpl(
        getIt(),
      ),
    )
    ..registerLazySingleton<EditChildRepository>(
      () => EditChildRepositoryImpl(
        getIt(),
      ),
    )
    ..registerLazySingleton<AddMemberRepository>(
      () => AddMemberRepositoryImpl(
        getIt(),
      ),
    )
    ..registerLazySingleton<EditParentProfileRepository>(
      () => EditParentProfileRepositoryImpl(
        getIt(),
      ),
    )
    ..registerLazySingleton<CreateFamilyGoalRepository>(
      () => CreateFamilyGoalRepositoryImpl(
        getIt(),
      ),
    )
    ..registerLazySingleton<ImpactGroupsRepository>(
      () => ImpactGroupsRepositoryImpl(
        getIt(),
        getIt(),
        getIt(),
        getIt(),
        getIt(),
        getIt(),
      ),
    )
    ..registerLazySingleton<AddMemberCubit>(
      () => AddMemberCubit(
        getIt(),
      ),
    )
    ..registerLazySingleton<StripeCubit>(
      () => StripeCubit(
        authRepository: getIt<AuthRepository>(),
      ),
    )
    ..registerFactory<EmailSignupCubit>(
      () => EmailSignupCubit(getIt()),
    )
    ..registerFactory<Step1SelectOrganizationCubit>(
      () => Step1SelectOrganizationCubit(
        getIt<RecurringDonationRepository>(),
      ),
    )
    ..registerFactory<Step2SetAmountCubit>(
      () => Step2SetAmountCubit(getIt<RecurringDonationRepository>()),
    )
    ..registerFactory<Step3SetDurationCubit>(
      () => Step3SetDurationCubit(getIt<RecurringDonationRepository>()),
    )
    ..registerFactory<Step4ConfirmCubit>(
      () => Step4ConfirmCubit(getIt<RecurringDonationRepository>()),
    )
    ..registerFactory<ForYouBeaconDiscoveryCubit>(
      () => ForYouBeaconDiscoveryCubit(
        collectGroupRepository: getIt<CollectGroupRepository>(),
      ),
    )
    ..registerLazySingleton<RecurringDonationRepository>(
      () => RecurringDonationRepository(
        getIt<CollectGroupRepository>(),
        getIt<APIService>(),
      ),
    );
}
