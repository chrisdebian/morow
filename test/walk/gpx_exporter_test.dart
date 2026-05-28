import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/gpx_exporter.dart';
import 'package:morow/walk/walk.dart';

Walk _walk({List<WalkPoint> points = const []}) => Walk(
  id: '1',
  activityType: ActivityType.walker,
  startedAt: DateTime.utc(2026, 5, 28, 10),
  endedAt: DateTime.utc(2026, 5, 28, 11),
  points: points,
);

WalkPoint _point(
  double lat,
  double lon, {
  DateTime? timestamp,
}) => WalkPoint(
  position: LatLng(lat, lon),
  timestamp: timestamp ?? DateTime.utc(2026, 5, 28, 10, 30),
);

void main() {
  test('output starts with XML declaration', () {
    expect(walkToGpx(_walk()), startsWith('<?xml version="1.0"'));
  });

  test('output has GPX 1.1 root with required namespaces', () {
    final gpx = walkToGpx(_walk());
    expect(gpx, contains('version="1.1"'));
    expect(gpx, contains('creator="MOROW"'));
    expect(gpx, contains('xmlns="http://www.topografix.com/GPX/1/1"'));
    expect(gpx, contains('xsi:schemaLocation='));
  });

  test('metadata contains walk startedAt in UTC', () {
    final gpx = walkToGpx(_walk());
    expect(gpx, contains('<time>2026-05-28T10:00:00.000Z</time>'));
  });

  test('empty walk produces valid GPX with empty trkseg', () {
    final gpx = walkToGpx(_walk());
    expect(gpx, contains('<trkseg>'));
    expect(gpx, contains('</trkseg>'));
    expect(gpx, isNot(contains('<trkpt')));
  });

  test('single point appears with correct lat and lon attributes', () {
    final gpx = walkToGpx(_walk(points: [_point(51.5, -0.1)]));
    expect(gpx, contains('lat="51.500000"'));
    expect(gpx, contains('lon="-0.100000"'));
  });

  test('point timestamp appears as UTC ISO 8601 inside trkpt', () {
    final gpx = walkToGpx(_walk(points: [_point(51.5, -0.1)]));
    expect(gpx, contains('<time>2026-05-28T10:30:00.000Z</time>'));
  });

  test('local timestamps are converted to UTC in output', () {
    final local = _point(51.5, -0.1, timestamp: DateTime(2026, 5, 28, 11, 30));
    final gpx = walkToGpx(_walk(points: [local]));
    expect(
      RegExp('<trkpt[^>]*>.*?<time>[^<]+Z</time>', dotAll: true).hasMatch(gpx),
      isTrue,
    );
  });

  test('multiple points all appear in document order', () {
    final gpx = walkToGpx(
      _walk(
        points: [
          _point(51.5, -0.1),
          _point(51.51, -0.11),
          _point(51.52, -0.12),
        ],
      ),
    );
    expect(RegExp('<trkpt').allMatches(gpx), hasLength(3));
    expect(
      gpx.indexOf('51.500000'),
      lessThan(gpx.indexOf('51.510000')),
    );
    expect(
      gpx.indexOf('51.510000'),
      lessThan(gpx.indexOf('51.520000')),
    );
  });

  test('lat and lon are formatted to exactly 6 decimal places', () {
    final gpx = walkToGpx(_walk(points: [_point(51.123456789, -0.987654321)]));
    expect(gpx, contains('lat="51.123457"'));
    expect(gpx, contains('lon="-0.987654"'));
  });

  test('output ends with closing gpx tag and trailing newline', () {
    final gpx = walkToGpx(_walk());
    expect(gpx, endsWith('</gpx>\n'));
  });
}
