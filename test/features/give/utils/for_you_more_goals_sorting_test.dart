import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/features/give/utils/for_you_more_goals_sorting.dart';
import 'package:givt_app/shared/models/organisation_goals.dart';

OrganisationQrCode _qr(String allocationName, String mediumId) {
  return OrganisationQrCode(
    mediumId: mediumId,
    allocationName: allocationName,
    collectGroupId: 'org-1',
  );
}

void main() {
  group('selectAndSortAvailableMoreGoals', () {
    test('sorts goals alphabetically case- and accent-insensitively', () {
      final input = [
        _qr('Koffiegeld', 'ns.4'),
        _qr('Kaarsengeld', 'ns.3'),
        _qr('één', 'ns.2'),
        _qr('Apple', 'ns.1'),
      ];

      final result = selectAndSortAvailableMoreGoals(
        qrCodes: input,
        addedMediumIds: const {},
      );

      expect(
        result.map((q) => q.allocationName).toList(),
        ['Apple', 'één', 'Kaarsengeld', 'Koffiegeld'],
      );
    });

    test('trims whitespace and folds common Western European accents', () {
      final input = [
        _qr('Über', 'ns.7'),
        _qr('Ñoño', 'ns.6'),
        _qr('Één', 'ns.5'),
        _qr('Çava', 'ns.4'),
        _qr('banaan', 'ns.3'),
        _qr('  Apple  ', 'ns.2'),
        _qr('aardbei', 'ns.1'),
      ];

      final result = selectAndSortAvailableMoreGoals(
        qrCodes: input,
        addedMediumIds: const {},
      );

      expect(
        result.map((q) => q.allocationName).toList(),
        ['aardbei', '  Apple  ', 'banaan', 'Çava', 'Één', 'Ñoño', 'Über'],
      );
    });

    test('breaks ties deterministically by case-insensitive mediumId', () {
      final input = [
        _qr('CAFE', 'ns.C'),
        _qr('Cafe', 'ns.B'),
        _qr('café', 'ns.a'),
      ];

      final result = selectAndSortAvailableMoreGoals(
        qrCodes: input,
        addedMediumIds: const {},
      );

      expect(
        result.map((q) => q.mediumId).toList(),
        ['ns.a', 'ns.B', 'ns.C'],
      );
    });

    test('breaks case-only mediumId collisions deterministically', () {
      final first = selectAndSortAvailableMoreGoals(
        qrCodes: [_qr('Cafe', 'ns.a'), _qr('Cafe', 'ns.A')],
        addedMediumIds: const {},
      );
      final reversed = selectAndSortAvailableMoreGoals(
        qrCodes: [_qr('Cafe', 'ns.A'), _qr('Cafe', 'ns.a')],
        addedMediumIds: const {},
      );

      expect(first.map((q) => q.mediumId).toList(), ['ns.A', 'ns.a']);
      expect(reversed.map((q) => q.mediumId).toList(), ['ns.A', 'ns.a']);
    });

    test('filters blank names, blank mediumIds, and already-added goals', () {
      final input = [
        _qr('', 'ns.empty-name'),
        _qr('   ', 'ns.whitespace-name'),
        _qr('No Medium', ''),
        _qr('Whitespace Medium', '   '),
        _qr('Already Added', 'ns.added'),
        _qr('Koffiegeld', 'ns.2'),
        _qr('Apple', 'ns.1'),
      ];

      final result = selectAndSortAvailableMoreGoals(
        qrCodes: input,
        addedMediumIds: const {'ns.added'},
      );

      expect(
        result.map((q) => q.allocationName).toList(),
        ['Apple', 'Koffiegeld'],
      );
    });

    test('does not mutate the caller list', () {
      final input = [
        _qr('Koffiegeld', 'ns.2'),
        _qr('Apple', 'ns.1'),
      ];

      final result = selectAndSortAvailableMoreGoals(
        qrCodes: input,
        addedMediumIds: const {},
      );

      expect(input.map((q) => q.allocationName).toList(), [
        'Koffiegeld',
        'Apple',
      ]);
      expect(result.map((q) => q.allocationName).toList(), [
        'Apple',
        'Koffiegeld',
      ]);
    });
  });

  group('hasAvailableMoreGoals', () {
    test('returns false for empty, invalid-only, or all-added lists', () {
      expect(
        hasAvailableMoreGoals(
          qrCodes: const [],
          addedMediumIds: const {},
        ),
        isFalse,
      );
      expect(
        hasAvailableMoreGoals(
          qrCodes: [
            _qr('', 'ns.1'),
            _qr('   ', 'ns.2'),
            _qr('No Medium', ''),
            _qr('Blank Medium', '   '),
          ],
          addedMediumIds: const {},
        ),
        isFalse,
      );
      expect(
        hasAvailableMoreGoals(
          qrCodes: [_qr('Apple', 'ns.1')],
          addedMediumIds: const {'ns.1'},
        ),
        isFalse,
      );
    });

    test('returns true when at least one eligible unadded goal exists', () {
      expect(
        hasAvailableMoreGoals(
          qrCodes: [
            _qr('   ', 'ns.invalid'),
            _qr('Added', 'ns.added'),
            _qr('Apple', 'ns.1'),
          ],
          addedMediumIds: const {'ns.added'},
        ),
        isTrue,
      );
    });
  });
}
