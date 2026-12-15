import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/core/network/api_service.dart';
import 'package:givt_app/core/network/network_info.dart';
import 'package:givt_app/core/network/request_helper.dart';
import 'package:givt_app/shared/models/organisation_goals.dart';
import 'package:givt_app/shared/repositories/organisation_goals_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeNetworkInfo with NetworkInfo {
  @override
  bool isConnected = true;

  @override
  Stream<bool> hasInternetConnectionStream() => const Stream.empty();
}

class _FakeApiService extends APIService {
  _FakeApiService(super.requestHelper);

  final calls = <String>[];
  final responses = <String, Map<String, dynamic>>{};

  @override
  Future<Map<String, dynamic>> fetchOrganisationGoals(
    String collectGroupId,
  ) async {
    calls.add(collectGroupId);
    return responses[collectGroupId]!;
  }
}

Map<String, dynamic> _goalsBody(String collectGroupId, int allocationsCount) {
  return {
    'items': [
      {
        'allocations': [
          for (var index = 1; index <= allocationsCount; index++)
            {
              'collectId': '$index',
              'allocationName': 'Goal $index',
              'collectGroupId': collectGroupId,
            },
        ],
        'qrCodes': <Map<String, dynamic>>[],
      },
    ],
  };
}

void main() {
  Future<_FakeApiService> createApi() async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    return _FakeApiService(
      RequestHelper(
        _FakeNetworkInfo(),
        preferences,
        apiURL: 'api.example.com',
      ),
    );
  }

  test(
    'forceRefresh updates shared goals cache without extra fetchGoals call',
    () async {
      final api = await createApi();
      api.responses['org-a'] = _goalsBody('org-a', 1);
      api.responses['org-b'] = _goalsBody('org-b', 1);
      final repository = OrganisationGoalsRepositoryImpl(api);

      final first = await repository.fetchGoalsSummary('org-a');
      final cached = await repository.fetchGoalsSummary('org-a');
      final cachedGoals = await repository.fetchGoals('org-a');

      expect(first.allocationsCount, 1);
      expect(cached.allocationsCount, 1);
      expect(cachedGoals.allocations.length, 1);
      expect(api.calls, ['org-a']);

      await repository.fetchGoals('org-b');
      expect(api.calls, ['org-a', 'org-b']);

      api.responses['org-a'] = _goalsBody('org-a', 2);
      final refreshed = await repository.fetchGoalsSummary(
        'org-a',
        forceRefresh: true,
      );

      expect(refreshed.allocationsCount, 2);
      expect(api.calls, ['org-a', 'org-b', 'org-a']);

      final refreshedGoals = await repository.fetchGoals('org-a');
      expect(refreshedGoals.allocations.length, 2);
      expect(api.calls, ['org-a', 'org-b', 'org-a']);

      final cachedOtherGoals = await repository.fetchGoals('org-b');
      expect(api.calls, ['org-a', 'org-b', 'org-a']);
      expect(cachedOtherGoals.allocations.length, 1);
    },
  );

  test('refetches after the cache TTL expires', () async {
    final api = await createApi();
    var currentTime = DateTime(2026, 11, 18, 10);
    api.responses['org-a'] = _goalsBody('org-a', 1);
    final repository = OrganisationGoalsRepositoryImpl(
      api,
      now: () => currentTime,
    );

    final initial = await repository.fetchGoals('org-a');
    expect(initial.allocations.length, 1);
    expect(api.calls, ['org-a']);

    api.responses['org-a'] = _goalsBody('org-a', 2);
    currentTime = currentTime.add(const Duration(minutes: 4, seconds: 59));
    final stillCached = await repository.fetchGoals('org-a');
    expect(stillCached.allocations.length, 1);
    expect(api.calls, ['org-a']);

    currentTime = currentTime.add(const Duration(seconds: 1));
    final expired = await repository.fetchGoals('org-a');
    expect(expired.allocations.length, 2);
    expect(api.calls, ['org-a', 'org-a']);
  });

  test(
    'indexedAllocations and toSummary deduplicate and cap slots at 1..3',
    () {
      const response = OrganisationGoalsResponse(
        allocations: [
          OrganisationAllocation(
            collectId: '2',
            allocationName: 'Second',
            collectGroupId: 'org-a',
          ),
          OrganisationAllocation(
            collectId: '2',
            allocationName: 'Duplicate second',
            collectGroupId: 'org-a',
          ),
          OrganisationAllocation(
            collectId: '1',
            allocationName: 'First',
            collectGroupId: 'org-a',
          ),
          OrganisationAllocation(
            collectId: '4',
            allocationName: 'Overflow slot',
            collectGroupId: 'org-a',
          ),
        ],
      );

      expect(
        response.indexedAllocations.map(
          (e) => (e.goalIndex, e.allocation.allocationName),
        ),
        [(1, 'First'), (2, 'Second')],
      );
      expect(response.toSummary().allocationsCount, 2);
    },
  );
}
