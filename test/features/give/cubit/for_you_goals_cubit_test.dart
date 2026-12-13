import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/core/network/network_info.dart';
import 'package:givt_app/features/give/cubit/for_you_goals_cubit.dart';
import 'package:givt_app/shared/models/organisation_goals.dart';
import 'package:givt_app/shared/repositories/organisation_goals_repository.dart';

class _FakeNetworkInfo with NetworkInfo {
  _FakeNetworkInfo({required this.isConnected});

  @override
  bool isConnected;

  final _controller = StreamController<bool>.broadcast();

  @override
  Stream<bool> hasInternetConnectionStream() => _controller.stream;

  void emitConnected({required bool connected}) {
    isConnected = connected;
    _controller.add(connected);
  }

  Future<void> dispose() => _controller.close();
}

class _FakeGoalsRepository with OrganisationGoalsRepository {
  final pending = <String, Completer<OrganisationGoalsSummary>>{};
  final calls = <({String collectGroupId, bool forceRefresh})>[];

  @override
  Future<OrganisationGoalsSummary> fetchGoalsSummary(
    String collectGroupId, {
    bool forceRefresh = false,
  }) {
    calls.add((collectGroupId: collectGroupId, forceRefresh: forceRefresh));
    final completer = Completer<OrganisationGoalsSummary>();
    pending[collectGroupId] = completer;
    return completer.future;
  }

  void complete(String collectGroupId, OrganisationGoalsSummary summary) {
    pending[collectGroupId]!.complete(summary);
  }

  @override
  Future<OrganisationGoalsResponse> fetchGoals(
    String collectGroupId, {
    bool forceRefresh = false,
  }) async {
    return const OrganisationGoalsResponse();
  }

  @override
  void clearCache() {}
}

void main() {
  const firstSummary = OrganisationGoalsSummary(
    allocationsCount: 1,
    qrCodesCount: 2,
  );
  const secondSummary = OrganisationGoalsSummary(
    allocationsCount: 3,
    qrCodesCount: 5,
  );

  group('ForYouGoalsCubit', () {
    late _FakeNetworkInfo networkInfo;
    late _FakeGoalsRepository repository;

    setUp(() {
      networkInfo = _FakeNetworkInfo(isConnected: true);
      repository = _FakeGoalsRepository();
    });

    tearDown(() async {
      await networkInfo.dispose();
    });

    test('fetches with forceRefresh and emits the summary', () async {
      final cubit = ForYouGoalsCubit(repository, networkInfo);

      final load = cubit.loadForFavorites(const ['org-a']);
      await Future<void>.delayed(Duration.zero);

      expect(cubit.state.summariesByCollectGroupId, isEmpty);
      expect(repository.calls, [
        (collectGroupId: 'org-a', forceRefresh: true),
      ]);

      repository.complete('org-a', firstSummary);
      await load;

      expect(cubit.state.summariesByCollectGroupId['org-a'], firstSummary);
      await cubit.close();
    });

    test('does not fetch when offline', () async {
      networkInfo.isConnected = false;
      final cubit = ForYouGoalsCubit(repository, networkInfo);

      await cubit.loadForFavorites(const ['org-a']);

      expect(repository.calls, isEmpty);
      await cubit.close();
    });

    test('does not emit after close while a fetch is pending', () async {
      final cubit = ForYouGoalsCubit(repository, networkInfo);

      final load = cubit.loadForFavorites(const ['org-a']);
      await Future<void>.delayed(Duration.zero);

      await cubit.close();
      repository.complete('org-a', firstSummary);
      await load;

      expect(cubit.state.summariesByCollectGroupId, isEmpty);
    });

    test('keeps the newer load when an older fetch finishes last', () async {
      final cubit = ForYouGoalsCubit(repository, networkInfo);

      final firstLoad = cubit.loadForFavorites(const ['org-a']);
      await Future<void>.delayed(Duration.zero);
      final secondLoad = cubit.loadForFavorites(const ['org-b']);
      await Future<void>.delayed(Duration.zero);

      repository.complete('org-b', secondSummary);
      await secondLoad;

      expect(cubit.state.summariesByCollectGroupId.keys, ['org-b']);
      expect(cubit.state.summariesByCollectGroupId['org-b'], secondSummary);

      repository.complete('org-a', firstSummary);
      await firstLoad;

      expect(cubit.state.summariesByCollectGroupId.keys, ['org-b']);
      expect(
        cubit.state.summariesByCollectGroupId['org-b']?.allocationsCount,
        3,
      );
      expect(cubit.state.summariesByCollectGroupId['org-b']?.qrCodesCount, 5);
      await cubit.close();
    });

    test('prunes summaries for organisations removed from favorites', () async {
      final cubit = ForYouGoalsCubit(repository, networkInfo);

      final firstLoad = cubit.loadForFavorites(const ['org-a', 'org-b']);
      await Future<void>.delayed(Duration.zero);
      repository
        ..complete('org-a', firstSummary)
        ..complete('org-b', secondSummary);
      await firstLoad;
      expect(cubit.state.summariesByCollectGroupId.keys, ['org-a', 'org-b']);

      final secondLoad = cubit.loadForFavorites(const ['org-b']);
      await Future<void>.delayed(Duration.zero);
      repository.complete('org-b', secondSummary);
      await secondLoad;

      expect(cubit.state.summariesByCollectGroupId.keys, ['org-b']);
      await cubit.close();
    });

    test(
      'reloads only on offline-to-online transitions, not online replay',
      () async {
        final cubit = ForYouGoalsCubit(repository, networkInfo);

        final firstLoad = cubit.loadForFavorites(const ['org-a']);
        await Future<void>.delayed(Duration.zero);
        repository.complete('org-a', firstSummary);
        await firstLoad;
        expect(repository.calls, hasLength(1));

        // Initial/duplicate true event while already online should not refetch.
        networkInfo.emitConnected(connected: true);
        await Future<void>.delayed(Duration.zero);
        expect(repository.calls, hasLength(1));

        // Transitioning offline then back online triggers a refresh.
        networkInfo.emitConnected(connected: false);
        await Future<void>.delayed(Duration.zero);
        expect(cubit.state.isOffline, isTrue);

        networkInfo.emitConnected(connected: true);
        await Future<void>.delayed(Duration.zero);
        expect(repository.calls, hasLength(2));

        repository.complete('org-a', secondSummary);
        await Future<void>.delayed(Duration.zero);
        expect(cubit.state.summariesByCollectGroupId['org-a'], secondSummary);
        await cubit.close();
      },
    );
  });
}
