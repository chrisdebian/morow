import 'package:latlong2/latlong.dart';
import 'package:morow/prow/prow_repository.dart';
import 'package:morow/prow/prow_service.dart';

/// Fetches the paths along a walk's whole route, wherever it is.
///
/// Needed for imported walks: the map only holds the paths around where it
/// is showing, but an imported walk can be anywhere in the country, and a
/// long one runs well beyond a single fetch box
/// ([ProwService.radiusDegrees] each side of its centre).
class RoutePathFetcher {
  const RoutePathFetcher({required ProwRepository prowRepository})
    : _prowRepo = prowRepository;

  final ProwRepository _prowRepo;

  /// Grid step between fetch centres. A little under the box width, so
  /// neighbouring boxes overlap by about 200–300 m: a path just over a
  /// cell's edge is still fetched, well beyond WayMatcher's 25 m threshold.
  static const stepDegrees = 0.03;

  /// Most fetches for one route (about 3 km × 2 km each, so far more than
  /// any day's walk needs). Stops a bad file from sending hundreds.
  static const maxFetches = 50;

  /// Fetch centres covering [points]: one per grid cell the route passes
  /// through, so a long, thin walk doesn't fetch the empty land beside it.
  /// Empty if [points] is empty. In the order the route first reaches them.
  static List<LatLng> fetchCentres(List<LatLng> points) {
    if (points.isEmpty) return const [];
    var minLat = points.first.latitude;
    var minLon = points.first.longitude;
    for (final p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.longitude < minLon) minLon = p.longitude;
    }
    final cells = <(int, int)>{};
    for (final p in points) {
      cells.add((
        ((p.latitude - minLat) / stepDegrees).floor(),
        ((p.longitude - minLon) / stepDegrees).floor(),
      ));
    }
    return [
      for (final (row, col) in cells)
        LatLng(
          minLat + (row + 0.5) * stepDegrees,
          minLon + (col + 0.5) * stepDegrees,
        ),
    ];
  }

  /// All paths along [points], each way once.
  ///
  /// Returns `null` if any fetch fails or the route needs more than
  /// [maxFetches]: half the paths would mark only part of the walk.
  /// Fetches one box at a time, to be gentle on the server.
  Future<List<ProwWay>?> fetchAlong(List<LatLng> points) async {
    final centres = fetchCentres(points);
    if (centres.length > maxFetches) return null;
    final byId = <int, ProwWay>{};
    for (final centre in centres) {
      final ways = await _prowRepo.fetchNearby(centre);
      if (ways == null) return null;
      for (final way in ways) {
        byId.putIfAbsent(way.osmId, () => way);
      }
    }
    return byId.values.toList();
  }
}
