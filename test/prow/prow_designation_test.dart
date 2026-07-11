import 'package:flutter_test/flutter_test.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/prow/prow_designation.dart';

void main() {
  group('ProwDesignation.fromOsmValue', () {
    test('maps all known OSM values', () {
      expect(
        ProwDesignation.fromOsmValue('public_footpath'),
        ProwDesignation.publicFootpath,
      );
      expect(
        ProwDesignation.fromOsmValue('public_bridleway'),
        ProwDesignation.publicBridleway,
      );
      expect(
        ProwDesignation.fromOsmValue('byway_open_to_all_traffic'),
        ProwDesignation.byway,
      );
      expect(
        ProwDesignation.fromOsmValue('restricted_byway'),
        ProwDesignation.restrictedByway,
      );
      expect(
        ProwDesignation.fromOsmValue('public_cycleway'),
        ProwDesignation.publicCycleway,
      );
    });

    test('returns null for unknown value', () {
      expect(ProwDesignation.fromOsmValue('unknown'), isNull);
    });

    test('returns null for null input', () {
      expect(ProwDesignation.fromOsmValue(null), isNull);
    });
  });

  group('ProwDesignation.fromHighwayValue', () {
    test('maps footway, footpath, bridleway, and cycleway', () {
      expect(
        ProwDesignation.fromHighwayValue('footway'),
        ProwDesignation.publicFootpath,
      );
      expect(
        ProwDesignation.fromHighwayValue('footpath'),
        ProwDesignation.publicFootpath,
      );
      expect(
        ProwDesignation.fromHighwayValue('bridleway'),
        ProwDesignation.publicBridleway,
      );
      expect(
        ProwDesignation.fromHighwayValue('cycleway'),
        ProwDesignation.publicCycleway,
      );
    });

    test('returns null for ambiguous or unknown values', () {
      expect(ProwDesignation.fromHighwayValue('track'), isNull);
      expect(ProwDesignation.fromHighwayValue('path'), isNull);
      expect(ProwDesignation.fromHighwayValue(null), isNull);
    });
  });

  group('ProwDesignation.isAllowedFor — walker', () {
    test('can use footpath', () {
      expect(
        ProwDesignation.publicFootpath.isAllowedFor(ActivityType.walker),
        isTrue,
      );
    });

    test('can use bridleway', () {
      expect(
        ProwDesignation.publicBridleway.isAllowedFor(ActivityType.walker),
        isTrue,
      );
    });

    test('can use byway', () {
      expect(
        ProwDesignation.byway.isAllowedFor(ActivityType.walker),
        isTrue,
      );
    });

    test('can use restricted byway', () {
      expect(
        ProwDesignation.restrictedByway.isAllowedFor(ActivityType.walker),
        isTrue,
      );
    });

    test('cannot use cycleway', () {
      expect(
        ProwDesignation.publicCycleway.isAllowedFor(ActivityType.walker),
        isFalse,
      );
    });
  });

  group('ProwDesignation.isAllowedFor — cyclist', () {
    test('cannot use footpath', () {
      expect(
        ProwDesignation.publicFootpath.isAllowedFor(ActivityType.cyclist),
        isFalse,
      );
    });

    test('can use bridleway', () {
      expect(
        ProwDesignation.publicBridleway.isAllowedFor(ActivityType.cyclist),
        isTrue,
      );
    });

    test('can use byway', () {
      expect(
        ProwDesignation.byway.isAllowedFor(ActivityType.cyclist),
        isTrue,
      );
    });

    test('can use restricted byway', () {
      expect(
        ProwDesignation.restrictedByway.isAllowedFor(ActivityType.cyclist),
        isTrue,
      );
    });

    test('can use cycleway', () {
      expect(
        ProwDesignation.publicCycleway.isAllowedFor(ActivityType.cyclist),
        isTrue,
      );
    });
  });

  group('ProwDesignation.isAllowedFor — horse rider', () {
    test('cannot use footpath', () {
      expect(
        ProwDesignation.publicFootpath.isAllowedFor(ActivityType.horseRider),
        isFalse,
      );
    });

    test('can use bridleway', () {
      expect(
        ProwDesignation.publicBridleway.isAllowedFor(ActivityType.horseRider),
        isTrue,
      );
    });

    test('can use byway', () {
      expect(
        ProwDesignation.byway.isAllowedFor(ActivityType.horseRider),
        isTrue,
      );
    });

    test('can use restricted byway', () {
      expect(
        ProwDesignation.restrictedByway.isAllowedFor(ActivityType.horseRider),
        isTrue,
      );
    });

    test('cannot use cycleway', () {
      expect(
        ProwDesignation.publicCycleway.isAllowedFor(ActivityType.horseRider),
        isFalse,
      );
    });
  });

  group('ProwDesignation.isAllowedFor — 4×4', () {
    test('cannot use footpath', () {
      expect(
        ProwDesignation.publicFootpath.isAllowedFor(ActivityType.fourByFour),
        isFalse,
      );
    });

    test('cannot use bridleway', () {
      expect(
        ProwDesignation.publicBridleway.isAllowedFor(ActivityType.fourByFour),
        isFalse,
      );
    });

    test('can use byway', () {
      expect(
        ProwDesignation.byway.isAllowedFor(ActivityType.fourByFour),
        isTrue,
      );
    });

    test('cannot use restricted byway', () {
      expect(
        ProwDesignation.restrictedByway.isAllowedFor(ActivityType.fourByFour),
        isFalse,
      );
    });

    test('cannot use cycleway', () {
      expect(
        ProwDesignation.publicCycleway.isAllowedFor(ActivityType.fourByFour),
        isFalse,
      );
    });
  });

  group('ProwDesignation.osmValue', () {
    test('round-trips through fromOsmValue for every designation', () {
      for (final d in ProwDesignation.values) {
        expect(ProwDesignation.fromOsmValue(d.osmValue), d);
      }
    });

    test('matches the exact OSM tag values', () {
      expect(ProwDesignation.publicFootpath.osmValue, 'public_footpath');
      expect(ProwDesignation.publicBridleway.osmValue, 'public_bridleway');
      expect(ProwDesignation.byway.osmValue, 'byway_open_to_all_traffic');
      expect(ProwDesignation.restrictedByway.osmValue, 'restricted_byway');
      expect(ProwDesignation.publicCycleway.osmValue, 'public_cycleway');
    });
  });

  group('ProwDesignation.colour', () {
    test('each designation has a distinct colour', () {
      final colours = ProwDesignation.values.map((d) => d.colour).toSet();
      expect(colours, hasLength(ProwDesignation.values.length));
    });
  });
}
