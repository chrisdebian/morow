import 'package:latlong2/latlong.dart';
import 'package:morow/prow/prow_designation.dart';

class ProwWay {
  const ProwWay({
    required this.osmId,
    required this.designation,
    required this.points,
    this.confirmed = true,
    this.isCandidate = false,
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

  /// Tier 2 candidate detection (see roadmap "Candidate PRoW detection"):
  /// only meaningful when [confirmed] is `false`. `true` means at least one
  /// proxy signal supports this being an unconfirmed PRoW candidate — a
  /// `fixme`/`note` tag mentioning PRoW/right of way, with no `access=private`
  /// or `access=no` tag ruling it out. Never implies legal confirmation; it
  /// is a detection hint only, always rendered distinctly from confirmed
  /// ways.
  final bool isCandidate;
}

// Kept as an abstract interface for test injection via mocktail; a
// typedef function would not be mockable.
// ignore: one_member_abstracts
abstract interface class ProwRepository {
  /// Returns `null` on request failure (network error or non-200 response),
  /// distinct from an empty list (a genuinely successful fetch that found no
  /// nearby ways) — callers should keep showing previously-loaded data and
  /// surface an error on `null`, not clear the map to look like "nothing
  /// here."
  Future<List<ProwWay>?> fetchNearby(LatLng centre);
}
