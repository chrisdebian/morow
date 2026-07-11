import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:morow/prow/prow_designation.dart';
import 'package:morow/prow/prow_repository.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/way_matcher.dart';

void main() {
  const distance = Distance();

  WalkPoint point(double lat, double lon) =>
      WalkPoint(position: LatLng(lat, lon), timestamp: DateTime(2026, 7, 11));

  group('WayMatcher.match', () {
    test('matches a confirmed way whose vertices are near the walk trace', () {
      const way = ProwWay(
        osmId: 1,
        designation: ProwDesignation.publicFootpath,
        points: [LatLng(51.4000, -2.1000), LatLng(51.4010, -2.1000)],
      );
      final points = [point(51.4000, -2.1000), point(51.4010, -2.1000)];

      final matches = WayMatcher.match(points, [way]);

      expect(matches, hasLength(1));
      expect(matches.single.osmWayId, 1);
      expect(matches.single.designation, ProwDesignation.publicFootpath);
      expect(
        matches.single.distanceM,
        closeTo(distance(points[0].position, points[1].position), 1),
      );
    });

    test('ignores unconfirmed ways', () {
      const way = ProwWay(
        osmId: 2,
        designation: ProwDesignation.publicFootpath,
        points: [LatLng(51.4000, -2.1000), LatLng(51.4010, -2.1000)],
        confirmed: false,
      );
      final points = [point(51.4000, -2.1000), point(51.4010, -2.1000)];

      expect(WayMatcher.match(points, [way]), isEmpty);
    });

    test('does not match a way far from the walk trace', () {
      const way = ProwWay(
        osmId: 3,
        designation: ProwDesignation.publicFootpath,
        points: [LatLng(52, -3), LatLng(52.01, -3)],
      );
      final points = [point(51.4000, -2.1000), point(51.4010, -2.1000)];

      expect(WayMatcher.match(points, [way]), isEmpty);
    });

    test('matches multiple ways independently', () {
      const wayA = ProwWay(
        osmId: 10,
        designation: ProwDesignation.publicFootpath,
        points: [LatLng(51.4000, -2.1000), LatLng(51.4010, -2.1000)],
      );
      const wayB = ProwWay(
        osmId: 11,
        designation: ProwDesignation.publicBridleway,
        points: [LatLng(51.4010, -2.1000), LatLng(51.4020, -2.1000)],
      );
      final points = [
        point(51.4000, -2.1000),
        point(51.4010, -2.1000),
        point(51.4020, -2.1000),
      ];

      final matches = WayMatcher.match(points, [wayA, wayB]);

      expect(matches.map((m) => m.osmWayId), containsAll([10, 11]));
    });

    test('returns empty for a single-point walk', () {
      const way = ProwWay(
        osmId: 4,
        designation: ProwDesignation.publicFootpath,
        points: [LatLng(51.4000, -2.1000)],
      );
      expect(WayMatcher.match([point(51.4000, -2.1000)], [way]), isEmpty);
    });

    test('returns empty for no ways', () {
      final points = [point(51.4000, -2.1000), point(51.4010, -2.1000)];
      expect(WayMatcher.match(points, []), isEmpty);
    });
  });
}
