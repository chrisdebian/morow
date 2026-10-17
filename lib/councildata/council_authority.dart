import 'package:latlong2/latlong.dart';

/// One authority's summary row from `GET /api/v1/council-ways/authorities` —
/// the region-download picker list's own shape, not full way geometry. See
/// `CouncilAuthorityRepository.fetchByAuthority` for the actual download.
class CouncilAuthority {
  const CouncilAuthority({
    required this.council,
    required this.wayCount,
    required this.sourceUpdatedAt,
    required this.centroid,
    this.sizeBytes,
  });

  final String council;
  final int wayCount;

  /// `null` for the handful of authorities ingested before Rowmaps (their
  /// bespoke attribution wording carries no parseable date) - not an error.
  final DateTime? sourceUpdatedAt;

  /// The authority's own overall bounding-box centre, for client-side
  /// proximity sorting - not a separately-maintained location dataset.
  final LatLng centroid;

  /// Approximate download size in bytes, or `null` when the server hasn't
  /// worked it out yet (it does so in the background after a restart).
  final int? sizeBytes;
}
