import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:givt_app/core/network/network_info.dart';
import 'package:givt_app/shared/models/organisation_goals.dart';
import 'package:givt_app/shared/repositories/organisation_goals_repository.dart';

part 'for_you_goals_state.dart';

class ForYouGoalsCubit extends Cubit<ForYouGoalsState> {
  ForYouGoalsCubit(
    this._organisationGoalsRepository,
    this._networkInfo,
  ) : super(ForYouGoalsState.initial(isOffline: !_networkInfo.isConnected)) {
    _internetSubscription = _networkInfo.hasInternetConnectionStream().listen(
      (isConnected) {
        if (!isConnected) {
          _invalidateInFlightLoads();
          _emitIfOpen(state.copyWith(isOffline: true));
          return;
        }

        final wasOffline = state.isOffline;
        _emitIfOpen(state.copyWith(isOffline: false));
        if (wasOffline && _lastFavoriteIds.isNotEmpty) {
          unawaited(loadForFavorites(_lastFavoriteIds));
        }
      },
    );
  }

  final OrganisationGoalsRepository _organisationGoalsRepository;
  final NetworkInfo _networkInfo;
  late final StreamSubscription<bool> _internetSubscription;

  List<String> _lastFavoriteIds = const [];
  int _loadGeneration = 0;

  Future<void> loadForFavorites(List<String> favoriteIds) async {
    final generation = ++_loadGeneration;
    final favoriteSet = favoriteIds.toSet();
    final deduplicatedFavoriteIds = favoriteSet.toList(growable: false);
    _lastFavoriteIds = deduplicatedFavoriteIds;

    if (deduplicatedFavoriteIds.isEmpty) {
      _emitIfCurrent(
        generation,
        state.copyWith(summariesByCollectGroupId: const {}),
      );
      return;
    }

    final prunedSummaries = Map<String, OrganisationGoalsSummary>.from(
      state.summariesByCollectGroupId,
    )..removeWhere((id, _) => !favoriteSet.contains(id));

    if (!_networkInfo.isConnected) {
      _emitIfCurrent(
        generation,
        state.copyWith(
          summariesByCollectGroupId: prunedSummaries,
          isOffline: true,
        ),
      );
      return;
    }

    final nextSummaries = Map<String, OrganisationGoalsSummary>.from(
      prunedSummaries,
    );

    await Future.wait(
      deduplicatedFavoriteIds.map((collectGroupId) async {
        try {
          final summary = await _organisationGoalsRepository.fetchGoalsSummary(
            collectGroupId,
            forceRefresh: true,
          );
          nextSummaries[collectGroupId] = summary;
        } on Exception {
          // Keep the last loaded summary for this favourite on failure.
        }
      }),
    );

    _emitIfCurrent(
      generation,
      state.copyWith(
        summariesByCollectGroupId: nextSummaries,
        isOffline: false,
      ),
    );
  }

  void _invalidateInFlightLoads() {
    _loadGeneration++;
  }

  bool _isCurrent(int generation) => !isClosed && generation == _loadGeneration;

  void _emitIfCurrent(int generation, ForYouGoalsState next) {
    if (!_isCurrent(generation)) {
      return;
    }
    emit(next);
  }

  void _emitIfOpen(ForYouGoalsState next) {
    if (isClosed) {
      return;
    }
    emit(next);
  }

  @override
  Future<void> close() async {
    _invalidateInFlightLoads();
    await _internetSubscription.cancel();
    return super.close();
  }
}
