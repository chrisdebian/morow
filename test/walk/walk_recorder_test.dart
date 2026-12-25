import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:morow/location/location_service.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/walk_recorder.dart';

LocationFix _fix(double lat, double lon, [DateTime? time]) => LocationFix(
  position: LatLng(lat, lon),
  time: time ?? DateTime.now(),
);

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
      ..addPoint(_fix(51.5, -0.1))
      ..addPoint(_fix(51.51, -0.11));
    expect(recorder.currentWalk!.points, hasLength(2));
  });

  test('addPoint returns the created point so callers can persist it', () {
    recorder.startWalk(ActivityType.walker);
    final point = recorder.addPoint(_fix(51.5, -0.1));
    expect(point, isNotNull);
    expect(point!.position.latitude, 51.5);
    expect(point.position.longitude, -0.1);
    expect(point, same(recorder.currentWalk!.points.single));
  });

  test('addPoint is ignored when not recording', () {
    final point = recorder.addPoint(_fix(51.5, -0.1));
    expect(point, isNull);
    expect(recorder.isRecording, isFalse);
    expect(recorder.currentWalk, isNull);
  });

  test('stopWalk returns completed walk with endedAt set', () {
    recorder
      ..startWalk(ActivityType.cyclist)
      ..addPoint(_fix(51.5, -0.1));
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
      ..addPoint(_fix(51.5, -0.1));
    final snapshot = recorder.currentWalk!;
    recorder.addPoint(_fix(51.51, -0.11));
    expect(snapshot.points, hasLength(1));
    expect(recorder.currentWalk!.points, hasLength(2));
  });

  test('lastFixReceivedAt is null when not recording', () {
    expect(recorder.lastFixReceivedAt, isNull);
  });

  test('lastFixReceivedAt falls back to start time with no points yet', () {
    recorder.startWalk(ActivityType.walker);
    expect(recorder.lastFixReceivedAt, recorder.currentWalk!.startedAt);
  });

  test('lastFixReceivedAt tracks the most recent fix', () async {
    recorder.startWalk(ActivityType.walker);
    final startedAt = recorder.lastFixReceivedAt;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    recorder.addPoint(_fix(51.5, -0.1));
    final afterFirstPoint = recorder.lastFixReceivedAt;
    expect(afterFirstPoint!.isAfter(startedAt!), isTrue);

    await Future<void>.delayed(const Duration(milliseconds: 5));
    recorder.addPoint(_fix(51.51, -0.11));
    expect(recorder.lastFixReceivedAt!.isAfter(afterFirstPoint), isTrue);
  });

  test('lastFixReceivedAt is null again after stopWalk', () {
    recorder
      ..startWalk(ActivityType.walker)
      ..addPoint(_fix(51.5, -0.1))
      ..stopWalk();
    expect(recorder.lastFixReceivedAt, isNull);
  });

  group('point times', () {
    final start = DateTime(2026, 11, 29, 13, 25);
    DateTime at(int seconds) => start.add(Duration(seconds: seconds));
    late DateTime now;

    setUp(() {
      now = start;
      recorder = WalkRecorder(now: () => now)..startWalk(ActivityType.walker);
    });

    List<DateTime> times() =>
        recorder.currentWalk!.points.map((p) => p.timestamp).toList();

    test('fixes delivered late and together keep their own times', () {
      now = at(600);
      recorder
        ..addPoint(_fix(51.5, -2, at(10)))
        ..addPoint(_fix(51.501, -2, at(300)))
        ..addPoint(_fix(51.502, -2, at(599)));
      expect(times(), [at(10), at(300), at(599)]);
    });

    test('late fixes still count as the GPS stream working', () {
      now = at(600);
      recorder.addPoint(_fix(51.5, -2, at(10)));
      expect(recorder.lastFixReceivedAt, at(600));
    });

    test('a fix from before the walk gets its arrival time', () {
      now = at(2);
      recorder.addPoint(_fix(51.5, -2, at(-3600)));
      expect(times(), [at(2)]);
    });

    test('a fix from the future gets its arrival time', () {
      now = at(2);
      recorder.addPoint(_fix(51.5, -2, at(3600)));
      expect(times(), [at(2)]);
    });

    test('with a wrong phone clock, every point is kept', () {
      for (var i = 1; i <= 3; i++) {
        now = at(i);
        recorder.addPoint(_fix(51.5 + i / 1000, -2, at(i - 3600)));
      }
      expect(times(), [at(1), at(2), at(3)]);
    });

    test('times never go backwards, and no point is lost', () {
      now = at(60);
      recorder
        ..addPoint(_fix(51.5, -2, at(50)))
        ..addPoint(_fix(51.501, -2, at(40)));
      expect(times(), [at(50), at(50)]);
    });

    test('each walk starts afresh', () {
      now = at(60);
      recorder
        ..addPoint(_fix(51.5, -2, at(50)))
        ..stopWalk();
      now = at(120);
      recorder.startWalk(ActivityType.walker);
      expect(recorder.lastFixReceivedAt, at(120));
    });
  });
}
