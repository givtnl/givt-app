import 'package:givt_app/core/network/network.dart';
import 'package:givt_app/shared/models/organisation_goals.dart';

mixin OrganisationGoalsRepository {
  Future<OrganisationGoalsSummary> fetchGoalsSummary(
    String collectGroupId, {
    bool forceRefresh = false,
  });
  Future<OrganisationGoalsResponse> fetchGoals(
    String collectGroupId, {
    bool forceRefresh = false,
  });

  void clearCache();
}

class OrganisationGoalsRepositoryImpl with OrganisationGoalsRepository {
  OrganisationGoalsRepositoryImpl(
    this._apiService, {
    this.cacheTtl = const Duration(minutes: 5),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final APIService _apiService;
  final Duration cacheTtl;
  final DateTime Function() _now;
  final Map<String, ({OrganisationGoalsResponse response, DateTime fetchedAt})>
  _goalsCache = {};

  @override
  Future<OrganisationGoalsSummary> fetchGoalsSummary(
    String collectGroupId, {
    bool forceRefresh = false,
  }) async {
    final goals = await fetchGoals(
      collectGroupId,
      forceRefresh: forceRefresh,
    );
    return goals.toSummary();
  }

  @override
  Future<OrganisationGoalsResponse> fetchGoals(
    String collectGroupId, {
    bool forceRefresh = false,
  }) async {
    final cached = _goalsCache[collectGroupId];
    if (!forceRefresh &&
        cached != null &&
        _now().difference(cached.fetchedAt) < cacheTtl) {
      return cached.response;
    }

    final response = await _apiService.fetchOrganisationGoals(collectGroupId);
    final list = _extractList(response);
    final first = list.isEmpty
        ? const OrganisationGoalsResponse()
        : _filterQrCodesWithoutName(
            OrganisationGoalsResponse.fromJson(list.first),
          );

    _goalsCache[collectGroupId] = (response: first, fetchedAt: _now());
    return first;
  }

  List<Map<String, dynamic>> _extractList(Map<String, dynamic> response) {
    final items = response['items'];
    if (items is List<dynamic>) {
      return items.whereType<Map<String, dynamic>>().toList();
    }

    final item = response['item'];
    if (item is List<dynamic>) {
      return item.whereType<Map<String, dynamic>>().toList();
    }
    if (item is Map<String, dynamic>) {
      return [item];
    }

    final result = response['result'];
    if (result is List<dynamic>) {
      return result.whereType<Map<String, dynamic>>().toList();
    }
    if (result is Map<String, dynamic>) {
      return [result];
    }

    return const [];
  }

  /// Drops general goals (QR codes) with no display name so UI and counts stay
  /// consistent.
  OrganisationGoalsResponse _filterQrCodesWithoutName(
    OrganisationGoalsResponse response,
  ) {
    final namedQrCodes = response.qrCodes
        .where((q) => q.allocationName.trim().isNotEmpty)
        .toList();
    return OrganisationGoalsResponse(
      allocations: response.allocations,
      qrCodes: namedQrCodes,
    );
  }

  @override
  void clearCache() {
    _goalsCache.clear();
  }
}
