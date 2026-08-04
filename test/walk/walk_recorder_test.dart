import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/walk_recorder.dart';

void main() {
  late WalkRecorder recorder;

  setUp(() {
    recorder = WalkRecorder();
  });

  test('is not recording initially', () {
    expect(recorder.isRecording, isFalse);
    expect(recorder.currentWalk, isNull);
  });

  test('starts recording after startWalk', () {
    recorder.startWalk(ActivityType.walker);
    expect(recorder.isRecording, isTrue);
    expect(recorder.currentWalk, isNotNull);
    expect(recorder.currentWalk!.activityType, ActivityType.walker);
    expect(recorder.currentWalk!.points, isEmpty);
  });

  test('ignores duplicate startWalk calls', () {
    recorder.startWalk(ActivityType.walker);
    final idBefore = recorder.currentWalk!.id;
    recorder.startWalk(ActivityType.cyclist);
    expect(recorder.currentWalk!.id, idBefore);
    expect(recorder.currentWalk!.activityType, ActivityType.walker);
  });

  test('addPoint appends to track', () {
    recorder
      ..startWalk(ActivityType.walker)
      ..addPoint(const LatLng(51.5, -0.1))
      ..addPoint(const LatLng(51.51, -0.11));
    expect(recorder.currentWalk!.points, hasLength(2));
  });

  test('addPoint returns the created point so callers can persist it', () {
    recorder.startWalk(ActivityType.walker);
    final point = recorder.addPoint(const LatLng(51.5, -0.1));
    expect(point, isNotNull);
    expect(point!.position.latitude, 51.5);
    expect(point.position.longitude, -0.1);
    expect(point, same(recorder.currentWalk!.points.single));
  });

  test('addPoint is ignored when not recording', () {
    final point = recorder.addPoint(const LatLng(51.5, -0.1));
    expect(point, isNull);
    expect(recorder.isRecording, isFalse);
    expect(recorder.currentWalk, isNull);
  });

  test('stopWalk returns completed walk with endedAt set', () {
    recorder
      ..startWalk(ActivityType.cyclist)
      ..addPoint(const LatLng(51.5, -0.1));
    final before = DateTime.now();
    final walk = recorder.stopWalk();
    final after = DateTime.now();

    expect(walk.endedAt, isNotNull);
    expect(walk.endedAt!.isAfter(before) || walk.endedAt == before, isTrue);
    expect(walk.endedAt!.isBefore(after) || walk.endedAt == after, isTrue);
    expect(walk.activityType, ActivityType.cyclist);
    expect(walk.points, hasLength(1));
  });

  test('stopWalk resets recording state', () {
    recorder
      ..startWalk(ActivityType.walker)
      ..stopWalk();
    expect(recorder.isRecording, isFalse);
    expect(recorder.currentWalk, isNull);
  });

  test('currentWalk snapshot is independent of subsequent addPoints', () {
    recorder
      ..startWalk(ActivityType.walker)
      ..addPoint(const LatLng(51.5, -0.1));
    final snapshot = recorder.currentWalk!;
    recorder.addPoint(const LatLng(51.51, -0.11));
    expect(snapshot.points, hasLength(1));
    expect(recorder.currentWalk!.points, hasLength(2));
  });

  test('lastPointTimestamp is null when not recording', () {
    expect(recorder.lastPointTimestamp, isNull);
  });

  test('lastPointTimestamp falls back to start time with no points yet', () {
    recorder.startWalk(ActivityType.walker);
    expect(recorder.lastPointTimestamp, recorder.currentWalk!.startedAt);
  });

  test('lastPointTimestamp tracks the most recently added point', () async {
    recorder.startWalk(ActivityType.walker);
    final startedAt = recorder.lastPointTimestamp;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    recorder.addPoint(const LatLng(51.5, -0.1));
    final afterFirstPoint = recorder.lastPointTimestamp;
    expect(afterFirstPoint!.isAfter(startedAt!), isTrue);

    await Future<void>.delayed(const Duration(milliseconds: 5));
    recorder.addPoint(const LatLng(51.51, -0.11));
    expect(recorder.lastPointTimestamp!.isAfter(afterFirstPoint), isTrue);
  });

  test('lastPointTimestamp is null again after stopWalk', () {
    recorder
      ..startWalk(ActivityType.walker)
      ..addPoint(const LatLng(51.5, -0.1))
      ..stopWalk();
    expect(recorder.lastPointTimestamp, isNull);
  });
}
