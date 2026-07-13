import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:morow/councildata/council_gap_matcher.dart';
import 'package:morow/councildata/council_way.dart';
import 'package:morow/prow/prow_designation.dart';
import 'package:morow/prow/prow_repository.dart';

void main() {
  CouncilWay councilWay(List<List<LatLng>> points) => CouncilWay(
    council: 'Wiltshire',
    prowRef: 'CHIP108',
    designation: ProwDesignation.byway,
    points: points,
    attribution: 'Wiltshire Council, OGL v3.0',
  );

  group('CouncilGapMatcher.findGaps', () {
    test('flags a council way with no nearby OSM way as a gap', () {
      final way = councilWay([
        [const LatLng(51.4000, -2.1000), const LatLng(51.4010, -2.1000)],
      ]);

      final gaps = CouncilGapMatcher.findGaps(<CouncilWay>[way], <ProwWay>[]);

      expect(gaps, [way]);
    });

    test('does not flag a council way matched by a confirmed OSM way', () {
      final way = councilWay([
        [const LatLng(51.4000, -2.1000), const LatLng(51.4010, -2.1000)],
      ]);
      const osmWay = ProwWay(
        osmId: 1,
        designation: ProwDesignation.byway,
        points: [LatLng(51.4000, -2.1000), LatLng(51.4010, -2.1000)],
      );

      final gaps = CouncilGapMatcher.findGaps(<CouncilWay>[way], [osmWay]);

      expect(gaps, isEmpty);
    });

    test('an unconfirmed OSM way does not rule out a gap', () {
      final way = councilWay([
        [const LatLng(51.4000, -2.1000), const LatLng(51.4010, -2.1000)],
      ]);
      const unconfirmedOsmWay = ProwWay(
        osmId: 2,
        designation: ProwDesignation.byway,
        points: [LatLng(51.4000, -2.1000), LatLng(51.4010, -2.1000)],
        confirmed: false,
      );

      final gaps = CouncilGapMatcher.findGaps(
        <CouncilWay>[way],
        [
          unconfirmedOsmWay,
        ],
      );

      expect(gaps, [way]);
    });

    test('a council way far from any OSM way is still a gap', () {
      final way = councilWay([
        [const LatLng(51.4000, -2.1000), const LatLng(51.4010, -2.1000)],
      ]);
      const farOsmWay = ProwWay(
        osmId: 3,
        designation: ProwDesignation.byway,
        points: [LatLng(52, -3), LatLng(52.01, -3)],
      );

      final gaps = CouncilGapMatcher.findGaps(<CouncilWay>[way], [farOsmWay]);

      expect(gaps, [way]);
    });

    test(
      'checks every path of a multi-part council way, not just the first',
      () {
        final way = councilWay([
          [const LatLng(52, -3), const LatLng(52.01, -3)],
          [const LatLng(51.4000, -2.1000), const LatLng(51.4010, -2.1000)],
        ]);
        const osmWay = ProwWay(
          osmId: 4,
          designation: ProwDesignation.byway,
          points: [LatLng(51.4000, -2.1000), LatLng(51.4010, -2.1000)],
        );

        final gaps = CouncilGapMatcher.findGaps(<CouncilWay>[way], [osmWay]);

        expect(gaps, isEmpty);
      },
    );
  });
}
