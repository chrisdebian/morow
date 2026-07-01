import 'package:latlong2/latlong.dart';
import 'package:morow/prow/prow_designation.dart';

class ProwWay {
  const ProwWay({
    required this.osmId,
    required this.designation,
    required this.points,
    this.confirmed = true,
  });

  final int osmId;
  final ProwDesignation designation;
  final List<LatLng> points;

  /// Whether this way's PRoW status is confirmed — it has either a
  /// recognised `designation` tag or a `prow_ref` (Definitive Map
  /// cross-reference), either of which is a legal signal on its own. `false`
  /// means the way only matched on its base `highway=*` tag with neither
  /// signal present — it looks like a path, but MOROW has no evidence it is
  /// actually a public right of way.
  final bool confirmed;
}

// Kept as an abstract interface for test injection via mocktail; a
// typedef function would not be mockable.
// ignore: one_member_abstracts
abstract interface class ProwRepository {
  Future<List<ProwWay>> fetchNearby(LatLng centre);
}
