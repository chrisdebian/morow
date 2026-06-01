import 'package:latlong2/latlong.dart';
import 'package:morow/gamification/scoring.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';

enum UploadStatus { pending, uploading, uploaded, failed }

class WalkPoint {
  const WalkPoint({required this.position, required this.timestamp});

  final LatLng position;
  final DateTime timestamp;
}

class Walk {
  Walk({
    required this.id,
    required this.activityType,
    required this.startedAt,
    this.endedAt,
    this.uploadStatus = UploadStatus.pending,
    List<WalkPoint>? points,
  }) : points = points ?? const [];

  final String id;
  final ActivityType activityType;
  final DateTime startedAt;
  final DateTime? endedAt;
  final UploadStatus uploadStatus;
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
}
