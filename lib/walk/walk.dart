import 'package:latlong2/latlong.dart';
import 'package:morow/gamification/scoring.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';

/// Where a walk's upload to OSM stands. [notForOsm] is for walks that must
/// never be uploaded automatically (imported walks: GPX import plan fact 4),
/// so the retry scan, which only picks up pending, failed and uploading
/// walks, leaves them alone.
enum UploadStatus { pending, uploading, uploaded, failed, notForOsm }

/// How a walk got into MOROW: recorded on this phone, or imported from a GPX
/// file made by another app.
enum WalkSource { recorded, imported }

class WalkPoint {
  const WalkPoint({required this.position, required this.timestamp});

  factory WalkPoint.fromJson(Map<String, dynamic> json) => WalkPoint(
    position: LatLng(
      (json['lat'] as num).toDouble(),
      (json['lon'] as num).toDouble(),
    ),
    timestamp: DateTime.fromMillisecondsSinceEpoch(json['recorded_at'] as int),
  );

  final LatLng position;
  final DateTime timestamp;

  Map<String, dynamic> toJson() => {
    'lat': position.latitude,
    'lon': position.longitude,
    'recorded_at': timestamp.millisecondsSinceEpoch,
  };
}

class Walk {
  Walk({
    required this.id,
    required this.activityType,
    required this.startedAt,
    this.endedAt,
    this.uploadStatus = UploadStatus.pending,
    this.osmTraceId,
    this.source = WalkSource.recorded,
    this.dateEnteredByUser = false,
    this.sourceFingerprint,
    this.ownerId,
    List<WalkPoint>? points,
  }) : points = points ?? const [];

  /// Reconstructs a [Walk] from backup JSON. [distanceMetres] is deliberately
  /// not read back — it's a derived getter from [points], not a stored field,
  /// same as `SqliteWalkRepository` treats it (stored redundantly there only
  /// because SQL has no computed columns; the backup format doesn't need to
  /// carry that redundancy forward).
  factory Walk.fromJson(Map<String, dynamic> json) => Walk(
    id: json['id'] as String,
    activityType:
        ActivityType.fromPrefs(json['activity_type'] as String?) ??
        (throw FormatException(
          'Unknown activity_type in backup: ${json['activity_type']}',
        )),
    startedAt: DateTime.fromMillisecondsSinceEpoch(json['started_at'] as int),
    endedAt: json['ended_at'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(json['ended_at'] as int),
    uploadStatus: UploadStatus.values.byName(json['upload_status'] as String),
    osmTraceId: json['osm_trace_id'] as int?,
    // Backups made before GPX import have none of these three keys.
    source: WalkSource.values.byName(
      json['source'] as String? ?? WalkSource.recorded.name,
    ),
    dateEnteredByUser: json['date_entered_by_user'] as bool? ?? false,
    sourceFingerprint: json['source_fingerprint'] as String?,
    // Backups made before walks had owners don't have this key.
    ownerId: json['owner_id'] as int?,
    points: (json['points'] as List<dynamic>)
        .map((p) => WalkPoint.fromJson(p as Map<String, dynamic>))
        .toList(),
  );

  final String id;
  final ActivityType activityType;
  final DateTime startedAt;
  final DateTime? endedAt;
  final UploadStatus uploadStatus;

  /// The trace ID OSM's API returned when this walk's GPX file was accepted
  /// — proof the upload genuinely succeeded server-side, independent of
  /// whether the local [uploadStatus] write that should follow it actually
  /// completed. Null until a successful upload records it. See
  /// `WalkRepository.markUploaded` and roadmap 2026-08-10 field finding
  /// (a walk uploaded twice because a stuck `uploading` status was blindly
  /// retried with no way to tell it had already succeeded).
  final int? osmTraceId;

  /// Recorded on this phone or imported from a GPX file.
  final WalkSource source;

  /// True when an imported file had no times, so the user typed in the date
  /// (shown as "Imported, date entered by you"). Start time and duration are
  /// then unknown: every point carries [startedAt] as its time.
  final bool dateEnteredByUser;

  /// SHA-256 of the imported file's bytes, used to refuse importing the same
  /// file twice. Null for recorded walks.
  final String? sourceFingerprint;

  /// OSM account number of the person this walk belongs to, or null if that
  /// isn't known (recorded while signed out, or before owners were stored).
  final int? ownerId;

  /// An [ownerId] saying the owner is known to be unknown, so the walk must
  /// not be given to whoever is signed in when it's saved. Only walks read
  /// from a backup have it: a null there means the backup is too old to say.
  static const unknownOwner = 0;

  final List<WalkPoint> points;

  /// Total distance in metres, summed across consecutive track points.
  double get distanceMetres {
    if (points.length < 2) return 0;
    const d = Distance();
    var total = 0.0;
    for (var i = 0; i < points.length - 1; i++) {
      total += d(points[i].position, points[i + 1].position);
    }
    return total;
  }

  /// Elapsed time; uses [endedAt] if set, otherwise [DateTime.now].
  Duration get duration {
    final end = endedAt ?? DateTime.now();
    return end.difference(startedAt);
  }

  /// Points earned for this walk — base rate only.
  /// Rarity multiplier is added in Phase 3 once backend data is available.
  int get score => Scoring.basePoints(distanceMetres);

  /// True for walks too short to be real — an accidental start/stop tap
  /// rather than an intentional recording. Both distance and duration must
  /// be negligible; a long stationary pause or a short-but-real distance
  /// shouldn't be discarded just because one of the two looks small.
  bool get isNegligible =>
      duration < const Duration(seconds: 5) && distanceMetres < 10;

  Map<String, dynamic> toJson() => {
    'id': id,
    'activity_type': activityType.prefsValue,
    'started_at': startedAt.millisecondsSinceEpoch,
    'ended_at': endedAt?.millisecondsSinceEpoch,
    'upload_status': uploadStatus.name,
    'osm_trace_id': osmTraceId,
    'source': source.name,
    'date_entered_by_user': dateEnteredByUser,
    'source_fingerprint': sourceFingerprint,
    'owner_id': ownerId ?? unknownOwner,
    'points': points.map((p) => p.toJson()).toList(),
  };
}
