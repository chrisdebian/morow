import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/prow/prow_designation.dart';
import 'package:morow/prow/prow_repository.dart';
import 'package:morow/prow/prow_service.dart';
import 'package:morow/walk/route_path_fetcher.dart';

class _MockProwRepository extends Mock implements ProwRepository {}

ProwWay _way(int id) => ProwWay(
  osmId: id,
  designation: ProwDesignation.publicFootpath,
  points: const [LatLng(51.4, -2.1), LatLng(51.401, -2.1)],
);

/// True if [p] lies inside the fetch box around [centre].
bool _inBox(LatLng p, LatLng centre) =>
    (p.latitude - centre.latitude).abs() <= ProwService.radiusDegrees &&
    (p.longitude - centre.longitude).abs() <= ProwService.radiusDegrees;

void main() {
  setUpAll(() => registerFallbackValue(const LatLng(0, 0)));

  group('RoutePathFetcher.fetchCentres', () {
    test('empty route needs no fetches', () {
      expect(RoutePathFetcher.fetchCentres(const []), isEmpty);
    });

    test('a short walk needs one fetch', () {
      final centres = RoutePathFetcher.fetchCentres(const [
        LatLng(51.4, -2.1),
        LatLng(51.405, -2.105),
      ]);
      expect(centres, hasLength(1));
    });

    test('every point of a long walk lies well inside some fetch box', () {
      // About 12 km east to west, a point every ~70 m.
      final points = [
        for (var i = 0; i <= 170; i++)
          LatLng(51.4 + i * 0.0001, -2.1 + i * 0.001),
      ];
      final centres = RoutePathFetcher.fetchCentres(points);

      expect(centres.length, greaterThan(1));
      for (final p in points) {
        expect(centres.any((c) => _inBox(p, c)), isTrue, reason: '$p');
      }
    });

    test('a straight walk does not fetch the land beside it', () {
      // East to west only: one row of cells, not a filled rectangle.
      final points = [
        for (var i = 0; i <= 100; i++) LatLng(51.4, -2.1 + i * 0.002),
      ];
      final centres = RoutePathFetcher.fetchCentres(points);

      expect(centres.map((c) => c.latitude).toSet(), hasLength(1));
    });
  });

  group('RoutePathFetcher.fetchAlong', () {
    late _MockProwRepository repo;
    late RoutePathFetcher fetcher;

    // Two cells apart, so two fetches.
    const route = [LatLng(51.4, -2.1), LatLng(51.4, -2.04)];

    setUp(() {
      repo = _MockProwRepository();
      fetcher = RoutePathFetcher(prowRepository: repo);
    });

    test('joins the boxes and lists each way once', () async {
      final answers = [
        [_way(1), _way(2)],
        [_way(2), _way(3)],
      ];
      when(
        () => repo.fetchNearby(any()),
      ).thenAnswer((_) async => answers.removeAt(0));

      final ways = await fetcher.fetchAlong(route);

      expect(ways!.map((w) => w.osmId), unorderedEquals([1, 2, 3]));
      verify(() => repo.fetchNearby(any())).called(2);
    });

    test('returns null if any fetch fails', () async {
      final answers = <List<ProwWay>?>[
        [_way(1)],
        null,
      ];
      when(
        () => repo.fetchNearby(any()),
      ).thenAnswer((_) async => answers.removeAt(0));

      expect(await fetcher.fetchAlong(route), isNull);
    });

    test('returns null without fetching if the route needs too many', () async {
      // A long zig-zag across many cells.
      final points = [
        for (var row = 0; row < 8; row++)
          for (var col = 0; col < 8; col++)
            // Spaced a little over one cell apart, clear of rounding at edges.
            LatLng(51 + row * 0.031, -2 + col * 0.031),
      ];

      expect(await fetcher.fetchAlong(points), isNull);
      verifyNever(() => repo.fetchNearby(any()));
    });
  });
}
