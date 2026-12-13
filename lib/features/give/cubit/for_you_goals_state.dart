part of 'for_you_goals_cubit.dart';

class ForYouGoalsState extends Equatable {
  const ForYouGoalsState({
    required this.summariesByCollectGroupId,
    required this.isOffline,
  });

  factory ForYouGoalsState.initial({
    required bool isOffline,
  }) {
    return ForYouGoalsState(
      summariesByCollectGroupId: const {},
      isOffline: isOffline,
    );
  }

  final Map<String, OrganisationGoalsSummary> summariesByCollectGroupId;
  final bool isOffline;

  ForYouGoalsState copyWith({
    Map<String, OrganisationGoalsSummary>? summariesByCollectGroupId,
    bool? isOffline,
  }) {
    return ForYouGoalsState(
      summariesByCollectGroupId:
          summariesByCollectGroupId ?? this.summariesByCollectGroupId,
      isOffline: isOffline ?? this.isOffline,
    );
  }

  @override
  List<Object> get props => [
    summariesByCollectGroupId,
    isOffline,
  ];
}
