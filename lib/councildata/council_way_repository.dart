import 'package:latlong2/latlong.dart';
import 'package:morow/councildata/council_way.dart';

// Kept as an abstract interface for test injection via mocktail; a
// typedef function would not be mockable.
// ignore: one_member_abstracts
abstract interface class CouncilWayRepository {
  /// Returns `null` on request failure, distinct from an empty list (a
  /// genuinely successful fetch that found no council data covering this
  /// area - either because none exists yet, or the area's council hasn't
  /// released it under an open licence). Unlike the equivalent OSM fetch,
  /// a `null` result here should not surface an error to the user - this is
  /// a supplementary, optional layer, not core map functionality.
  Future<List<CouncilWay>?> fetchNearby(LatLng centre);
}
