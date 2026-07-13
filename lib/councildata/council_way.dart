import 'package:latlong2/latlong.dart';
import 'package:morow/prow/prow_designation.dart';

/// A PRoW way sourced from a council's own Definitive Map GIS data, as
/// opposed to OpenStreetMap. Supplementary to OSM, not a replacement — see
/// the augmentation-layer design in the roadmap.
class CouncilWay {
  const CouncilWay({
    required this.council,
    required this.prowRef,
    required this.designation,
    required this.points,
    required this.attribution,
  });

  final String council;
  final String? prowRef;

  /// `null` if the council's own designation string doesn't map onto any
  /// [ProwDesignation] MOROW recognises - still worth surfacing as a gap,
  /// just without a specific type/colour to show.
  final ProwDesignation? designation;

  /// A council way can be a multi-part geometry - several disconnected
  /// line segments sharing one reference - unlike an OSM way's points,
  /// which are always a single continuous line.
  final List<List<LatLng>> points;

  final String attribution;
}
