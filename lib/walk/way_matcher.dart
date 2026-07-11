import 'package:latlong2/latlong.dart';
import 'package:morow/prow/prow_designation.dart';
import 'package:morow/prow/prow_repository.dart';
import 'package:morow/walk/walk.dart';

/// A PRoW way that a completed walk's GPS trace passed near, with an
/// estimated distance covered on that way.
class WayMatch {
  const WayMatch({
    required this.osmWayId,
    required this.distanceM,
    required this.designation,
  });

  final int osmWayId;
  final int distanceM;
  final ProwDesignation designation;
}

/// Matches a completed walk's GPS trace against nearby PRoW ways.
///
/// Pure Dart, no I/O — testable without mocks. Matching is deliberately
/// simple: a walk segment counts as "on" a way if either endpoint falls
/// within [thresholdMetres] of any vertex of that way's polyline (vertex
/// proximity, not point-to-segment projection). OSM way geometries are
/// dense enough at path scale for this to be a reasonable approximation,
/// and a real match beats the previous state of never telling the backend
/// anything at all. Only [ProwWay.confirmed] ways are matched — an
/// unconfirmed way has no evidence of being a real right of way, so a walk
/// passing near it shouldn't be recorded as "walked" on the backend.
class WayMatcher {
  const WayMatcher._();

  static const thresholdMetres = 25.0;
  static const _distance = Distance();

  static List<WayMatch> match(List<WalkPoint> points, List<ProwWay> ways) {
    final matches = <WayMatch>[];
    for (final way in ways.where((w) => w.confirmed)) {
      var walkedMetres = 0.0;
      for (var i = 0; i < points.length - 1; i++) {
        final p1 = points[i].position;
        final p2 = points[i + 1].position;
        if (_isNear(p1, way.points) || _isNear(p2, way.points)) {
          walkedMetres += _distance(p1, p2);
        }
      }
      if (walkedMetres > 0) {
        matches.add(
          WayMatch(
            osmWayId: way.osmId,
            distanceM: walkedMetres.round(),
            designation: way.designation,
          ),
        );
      }
    }
    return matches;
  }

  static bool _isNear(LatLng point, List<LatLng> wayPoints) {
    for (final wp in wayPoints) {
      if (_distance(point, wp) <= thresholdMetres) return true;
    }
    return false;
  }
}
