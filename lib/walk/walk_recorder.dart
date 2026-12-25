import 'package:morow/location/location_service.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/walk.dart';
import 'package:uuid/uuid.dart';

/// Accumulates GPS positions during an active walk.
///
/// GPS subscription is managed by the caller; call [addPoint] for each
/// incoming position. The recorder holds no I/O dependencies and is
/// testable without mocks.
class WalkRecorder {
  /// `now` is the phone's clock; tests pass their own.
  WalkRecorder({this._now = DateTime.now});

  final DateTime Function() _now;
  String? _id;
  ActivityType? _activityType;
  DateTime? _startedAt;
  DateTime? _lastFixReceivedAt;
  final _points = <WalkPoint>[];

  bool get isRecording => _startedAt != null;

  /// When the most recent fix reached the app, or the walk's start time if
  /// none has yet. Null when not recording. Used to detect a GPS stream that
  /// has silently stopped emitting mid-walk, so it is the arrival time, not
  /// the fix's own: old fixes arriving now show that the stream works.
  DateTime? get lastFixReceivedAt => _lastFixReceivedAt ?? _startedAt;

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
    _startedAt = _now();
    _points.clear();
  }

  /// Appends a GPS fix to the current walk. Ignored when not recording.
  ///
  /// Returns the created point so the caller can persist it incrementally
  /// (see `MapScreen._subscribeToGps`) — this class deliberately holds no
  /// I/O dependencies itself, so it can't save the point on its own.
  WalkPoint? addPoint(LocationFix fix) {
    if (!isRecording) return null;
    final receivedAt = _now();
    _lastFixReceivedAt = receivedAt;
    final point = WalkPoint(
      position: fix.position,
      timestamp: _pointTime(fix.time, receivedAt),
    );
    _points.add(point);
    return point;
  }

  /// The time to record for a fix: its own, so fixes delivered late and
  /// together keep the times they were measured at.
  ///
  /// A time outside the walk so far (an old position the phone had saved, or
  /// a phone clock that is wrong) can't be right, so the arrival time is used
  /// instead. Times never go backwards: saved points are read back in time
  /// order, which would otherwise change the route.
  DateTime _pointTime(DateTime fixTime, DateTime receivedAt) {
    final outsideWalk =
        fixTime.isBefore(_startedAt!) || fixTime.isAfter(receivedAt);
    final time = outsideWalk ? receivedAt : fixTime;
    if (_points.isEmpty) return time;
    final previous = _points.last.timestamp;
    return time.isBefore(previous) ? previous : time;
  }

  /// Finalises the walk and returns it. Throws if not recording.
  Walk stopWalk() {
    assert(isRecording, 'stopWalk called when not recording');
    final walk = Walk(
      id: _id!,
      activityType: _activityType!,
      startedAt: _startedAt!,
      endedAt: _now(),
      points: List.unmodifiable(_points),
    );
    _id = null;
    _activityType = null;
    _startedAt = null;
    _lastFixReceivedAt = null;
    _points.clear();
    return walk;
  }
}
