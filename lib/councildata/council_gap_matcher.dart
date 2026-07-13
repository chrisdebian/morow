import 'package:latlong2/latlong.dart';
import 'package:morow/councildata/council_way.dart';
import 'package:morow/prow/prow_repository.dart';

/// Finds council-recorded PRoW ways that have no matching, correctly-tagged
/// OSM way nearby - the CHIP108 pattern: a legally recorded right of way
/// that OpenStreetMap doesn't reflect correctly, whether missing entirely
/// or present with the wrong/no designation tag.
///
/// Pure Dart, no I/O - testable without mocks. Matching is deliberately
/// simple, mirroring the walk-to-way matcher used elsewhere: a council way
/// counts as "matched" (not a gap) if any point along its geometry falls
/// within [thresholdMetres] of any vertex of any *confirmed* OSM way. Only
/// confirmed OSM ways count as a match - an unconfirmed way is itself
/// unverified, so it can't be used to rule out a genuine gap.
class CouncilGapMatcher {
  const CouncilGapMatcher._();

  static const thresholdMetres = 25.0;
  static const _distance = Distance();

  /// Returns the subset of [councilWays] with no nearby confirmed OSM way -
  /// i.e. genuine gaps worth highlighting to the user.
  static List<CouncilWay> findGaps(
    List<CouncilWay> councilWays,
    List<ProwWay> osmWays,
  ) {
    final confirmedOsmWays = osmWays.where((w) => w.confirmed).toList();
    return councilWays
        .where((cw) => !_hasNearbyMatch(cw, confirmedOsmWays))
        .toList(growable: false);
  }

  static bool _hasNearbyMatch(
    CouncilWay councilWay,
    List<ProwWay> confirmedOsmWays,
  ) {
    for (final path in councilWay.points) {
      for (final point in path) {
        for (final osmWay in confirmedOsmWays) {
          if (_isNear(point, osmWay.points)) return true;
        }
      }
    }
    return false;
  }

  static bool _isNear(LatLng point, List<LatLng> wayPoints) {
    for (final wp in wayPoints) {
      if (_distance(point, wp) <= thresholdMetres) return true;
    }
    return false;
  }
}
