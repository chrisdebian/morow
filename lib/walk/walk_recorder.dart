import 'package:latlong2/latlong.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/walk.dart';
import 'package:uuid/uuid.dart';

/// Accumulates GPS positions during an active walk.
///
/// GPS subscription is managed by the caller; call [addPoint] for each
/// incoming position. The recorder holds no I/O dependencies and is
/// testable without mocks.
class WalkRecorder {
  String? _id;
  ActivityType? _activityType;
  DateTime? _startedAt;
  final _points = <WalkPoint>[];

  bool get isRecording => _startedAt != null;

  /// Timestamp of the most recently recorded point, or the walk's start time
  /// if no point has arrived yet. Null when not recording. Used to detect a
  /// GPS stream that has silently stopped emitting mid-walk.
  DateTime? get lastPointTimestamp {
    if (_startedAt == null) return null;
    return _points.isEmpty ? _startedAt : _points.last.timestamp;
  }

  /// Live snapshot of the current walk, or null when not recording.
  Walk? get currentWalk {
    if (_startedAt == null) return null;
    return Walk(
      id: _id!,
      activityType: _activityType!,
      startedAt: _startedAt!,
      points: List.unmodifiable(_points),
    );
  }

  /// Begins a new walk. Does nothing if already recording.
  void startWalk(ActivityType activityType) {
    if (isRecording) return;
    _id = const Uuid().v4();
    _activityType = activityType;
    _startedAt = DateTime.now();
    _points.clear();
  }

  /// Appends a GPS position to the current walk. Ignored when not recording.
  void addPoint(LatLng position) {
    if (!isRecording) return;
    _points.add(
      WalkPoint(position: position, timestamp: DateTime.now()),
    );
  }

  /// Finalises the walk and returns it. Throws if not recording.
  Walk stopWalk() {
    assert(isRecording, 'stopWalk called when not recording');
    final walk = Walk(
      id: _id!,
      activityType: _activityType!,
      startedAt: _startedAt!,
      endedAt: DateTime.now(),
      points: List.unmodifiable(_points),
    );
    _id = null;
    _activityType = null;
    _startedAt = null;
    _points.clear();
    return walk;
  }
}
