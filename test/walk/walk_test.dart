import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/walk.dart';

Walk _walk({List<WalkPoint>? points, DateTime? endedAt}) => Walk(
  id: '1',
  activityType: ActivityType.walker,
  startedAt: DateTime(2026),
  endedAt: endedAt,
  points: points,
);

WalkPoint _point(double lat, double lon) => WalkPoint(
  position: LatLng(lat, lon),
  timestamp: DateTime(2026),
);

void main() {
  group('UploadStatus', () {
    test('Walk defaults to pending', () {
      expect(_walk().uploadStatus, UploadStatus.pending);
    });

    test('Walk defaults to a recorded walk', () {
      final walk = _walk();
      expect(walk.source, WalkSource.recorded);
      expect(walk.dateEnteredByUser, isFalse);
      expect(walk.sourceFingerprint, isNull);
    });

    test('Walk accepts explicit uploadStatus', () {
      final w = Walk(
        id: '1',
        activityType: ActivityType.walker,
        startedAt: DateTime(2026),
        uploadStatus: UploadStatus.uploaded,
      );
      expect(w.uploadStatus, UploadStatus.uploaded);
    });
  });

  group('Walk.distanceMetres', () {
    test('returns 0 for no points', () {
      expect(_walk().distanceMetres, 0);
    });

    test('returns 0 for one point', () {
      expect(_walk(points: [_point(51.5, -0.1)]).distanceMetres, 0);
    });

    test('calculates distance between two points', () {
      // Approximately 1.57 km between these two points.
      final w = _walk(
        points: [_point(51.5, -0.1), _point(51.514, -0.1)],
      );
      expect(w.distanceMetres, greaterThan(1500));
      expect(w.distanceMetres, lessThan(1600));
    });

    test('sums distance across three points', () {
      final twoPoint = _walk(
        points: [_point(51.5, -0.1), _point(51.514, -0.1)],
      );
      final threePoint = _walk(
        points: [
          _point(51.5, -0.1),
          _point(51.514, -0.1),
          _point(51.528, -0.1),
        ],
      );
      expect(
        threePoint.distanceMetres,
        closeTo(twoPoint.distanceMetres * 2, 10),
      );
    });
  });

  group('Walk.score', () {
    test('returns 0 for walk with no track points', () {
      expect(_walk().score, 0);
    });

    test('returns 1 for short walk under 100 m', () {
      final w = _walk(
        points: [_point(51.5, -0.1), _point(51.5005, -0.1)],
      );
      expect(w.score, 1);
    });

    test('returns 10 for walk of approximately 1 km', () {
      final w = _walk(
        points: [_point(51.5, -0.1), _point(51.509, -0.1)],
      );
      expect(w.score, 10);
    });
  });

  group('Walk JSON round-trip', () {
    test('toJson/fromJson preserves every field, including points', () {
      final original = Walk(
        id: 'abc-123',
        activityType: ActivityType.cyclist,
        startedAt: DateTime(2026, 5, 28, 9),
        endedAt: DateTime(2026, 5, 28, 10, 30),
        uploadStatus: UploadStatus.uploaded,
        points: [_point(51.5, -0.1), _point(51.514, -0.1)],
      );

      final restored = Walk.fromJson(original.toJson());

      expect(restored.id, original.id);
      expect(restored.activityType, original.activityType);
      expect(restored.startedAt, original.startedAt);
      expect(restored.endedAt, original.endedAt);
      expect(restored.uploadStatus, original.uploadStatus);
      expect(restored.points.length, original.points.length);
      expect(
        restored.points[0].position.latitude,
        original.points[0].position.latitude,
      );
      expect(
        restored.points[0].timestamp,
        original.points[0].timestamp,
      );
      // distanceMetres/score are derived from points, not stored fields —
      // proving they still come out right is proof points round-tripped
      // correctly, not just that the raw JSON looked plausible.
      expect(restored.distanceMetres, original.distanceMetres);
    });

    test('toJson/fromJson preserves the GPX import fields', () {
      final original = Walk(
        id: 'imp-1',
        activityType: ActivityType.walker,
        startedAt: DateTime(2026, 11),
        endedAt: DateTime(2026, 11),
        uploadStatus: UploadStatus.notForOsm,
        source: WalkSource.imported,
        dateEnteredByUser: true,
        sourceFingerprint: 'abc123',
        points: [_point(51.5, -0.1)],
      );

      final restored = Walk.fromJson(original.toJson());

      expect(restored.uploadStatus, UploadStatus.notForOsm);
      expect(restored.source, WalkSource.imported);
      expect(restored.dateEnteredByUser, isTrue);
      expect(restored.sourceFingerprint, 'abc123');
    });

    test('fromJson reads a backup made before GPX import', () {
      final json = _walk().toJson()
        ..remove('source')
        ..remove('date_entered_by_user')
        ..remove('source_fingerprint');

      final restored = Walk.fromJson(json);

      expect(restored.source, WalkSource.recorded);
      expect(restored.dateEnteredByUser, isFalse);
      expect(restored.sourceFingerprint, isNull);
    });

    test('fromJson handles a null endedAt (an in-progress walk)', () {
      final original = _walk();
      final restored = Walk.fromJson(original.toJson());
      expect(restored.endedAt, isNull);
    });

    test('fromJson throws a clear error for an unrecognised activity_type', () {
      final json = _walk().toJson();
      json['activity_type'] = 'unicyclist';
      expect(() => Walk.fromJson(json), throwsFormatException);
    });
  });

  group('Walk.duration', () {
    test('uses endedAt when set', () {
      final w = _walk(
        endedAt: DateTime(2026, 1, 1, 1, 30),
      );
      expect(w.duration, const Duration(hours: 1, minutes: 30));
    });

    test('uses DateTime.now when endedAt is null', () {
      final before = DateTime.now();
      final w = _walk();
      final after = DateTime.now();
      expect(
        w.duration.inSeconds,
        greaterThanOrEqualTo(before.difference(DateTime(2026)).inSeconds),
      );
      expect(
        w.duration.inSeconds,
        lessThanOrEqualTo(after.difference(DateTime(2026)).inSeconds),
      );
    });
  });

  group('Walk.isNegligible', () {
    test('true for a zero-distance, sub-5s walk', () {
      final w = _walk(endedAt: DateTime(2026, 1, 1, 0, 0, 1));
      expect(w.isNegligible, isTrue);
    });

    test('false when duration is 5s or more, even with no distance', () {
      final w = _walk(endedAt: DateTime(2026, 1, 1, 0, 0, 5));
      expect(w.isNegligible, isFalse);
    });

    test('false when distance is 10m or more, even if brief', () {
      final w = _walk(
        points: [_point(51.5, -0.1), _point(51.514, -0.1)],
        endedAt: DateTime(2026, 1, 1, 0, 0, 1),
      );
      expect(w.distanceMetres, greaterThan(10));
      expect(w.isNegligible, isFalse);
    });

    test('false for a genuine walk (real distance and duration)', () {
      final w = _walk(
        points: [_point(51.5, -0.1), _point(51.514, -0.1)],
        endedAt: DateTime(2026, 1, 1, 0, 30),
      );
      expect(w.isNegligible, isFalse);
    });
  });
}
