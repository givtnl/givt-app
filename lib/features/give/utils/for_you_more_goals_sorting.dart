import 'package:diacritic/diacritic.dart';
import 'package:givt_app/shared/models/organisation_goals.dart';

bool hasAvailableMoreGoals({
  required Iterable<OrganisationQrCode> qrCodes,
  required Set<String> addedMediumIds,
}) {
  return qrCodes.any(
    (qr) => _isEligibleMoreGoal(qr, addedMediumIds: addedMediumIds),
  );
}

List<OrganisationQrCode> selectAndSortAvailableMoreGoals({
  required Iterable<OrganisationQrCode> qrCodes,
  required Set<String> addedMediumIds,
}) {
  return qrCodes
      .where((qr) => _isEligibleMoreGoal(qr, addedMediumIds: addedMediumIds))
      .toList()
    ..sort(compareOrganisationQrCodesByName);
}

int compareOrganisationQrCodesByName(
  OrganisationQrCode a,
  OrganisationQrCode b,
) {
  final nameComparison = _normalizeGoalName(
    a.allocationName,
  ).compareTo(_normalizeGoalName(b.allocationName));
  if (nameComparison != 0) {
    return nameComparison;
  }

  final mediumIdComparison = a.mediumId.toLowerCase().compareTo(
    b.mediumId.toLowerCase(),
  );
  if (mediumIdComparison != 0) {
    return mediumIdComparison;
  }

  return a.mediumId.compareTo(b.mediumId);
}

bool _isEligibleMoreGoal(
  OrganisationQrCode qr, {
  required Set<String> addedMediumIds,
}) {
  return qr.mediumId.trim().isNotEmpty &&
      qr.allocationName.trim().isNotEmpty &&
      !addedMediumIds.contains(qr.mediumId);
}

String _normalizeGoalName(String value) =>
    removeDiacritics(value.trim()).toLowerCase();
