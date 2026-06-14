import 'package:latlong2/latlong.dart';
import 'package:morow/prow/prow_designation.dart';

class ProwWay {
  const ProwWay({
    required this.osmId,
    required this.designation,
    required this.points,
  });

  final int osmId;
  final ProwDesignation designation;
  final List<LatLng> points;
}

// Kept as an abstract interface for test injection via mocktail; a
// typedef function would not be mockable.
// ignore: one_member_abstracts
abstract interface class ProwRepository {
  Future<List<ProwWay>> fetchNearby(LatLng centre);
}
