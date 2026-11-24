import 'package:flutter_test/flutter_test.dart';
import 'package:morow/walk/gpx_reader.dart';

// Small hand-written sample files. Real files from testers stay private and
// are only tried locally.

const _withTimes = '''
<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="Test" xmlns="http://www.topografix.com/GPX/1/1">
  <trk>
    <name>Morning walk</name>
    <trkseg>
      <trkpt lat="51.458000" lon="-2.209000">
        <ele>90.0</ele>
        <time>2026-11-01T09:00:00Z</time>
      </trkpt>
      <trkpt lat="51.458500" lon="-2.209500">
        <time>2026-11-01T09:00:10Z</time>
      </trkpt>
    </trkseg>
    <trkseg>
      <trkpt lat="51.459000" lon="-2.210000">
        <time>2026-11-01T09:05:00Z</time>
      </trkpt>
    </trkseg>
  </trk>
</gpx>
''';

// Like a MapMyWalk export: GPX 1.0 namespace, no times anywhere.
const _noTimes = '''
<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.0" creator="Other app" xmlns="http://www.topografix.com/GPX/1/0">
  <trk>
    <trkseg>
      <trkpt lat="51.600000" lon="-3.300000"/>
      <trkpt lat="51.600100" lon="-3.300100"/>
    </trkseg>
  </trk>
</gpx>
''';

/// Wraps track points in a minimal GPX file (no namespace).
String _track(List<String> trkpts) =>
    '<gpx><trk><trkseg>${trkpts.join()}</trkseg></trk></gpx>';

void main() {
  group('readGpx', () {
    test('reads points, times and name from every segment in order', () {
      final result = readGpx(_withTimes);

      expect(result.points, hasLength(3));
      expect(result.name, 'Morning walk');
      expect(result.hasTimes, isTrue);
      expect(result.points.first.position.latitude, 51.458);
      expect(result.points.first.position.longitude, -2.209);
      expect(result.points.first.time, DateTime.utc(2026, 11, 1, 9));
      expect(result.points.last.position.latitude, 51.459);
      expect(result.points.last.time, DateTime.utc(2026, 11, 1, 9, 5));
    });

    test('accepts a file with no times (date must be asked for)', () {
      final result = readGpx(_noTimes);

      expect(result.points, hasLength(2));
      expect(result.hasTimes, isFalse);
      expect(result.points.every((p) => p.time == null), isTrue);
      expect(result.name, isNull);
    });

    test('works without a namespace', () {
      final result = readGpx(
        '<gpx><trk><trkseg><trkpt lat="1" lon="2"/></trkseg></trk></gpx>',
      );

      expect(result.points, hasLength(1));
    });

    test('hasTimes is false when only some points have times', () {
      final result = readGpx(
        _track([
          '<trkpt lat="1" lon="2"><time>2026-11-01T09:00:00Z</time></trkpt>',
          '<trkpt lat="1.1" lon="2.1"/>',
        ]),
      );

      expect(result.hasTimes, isFalse);
    });

    test('converts times with an offset to UTC', () {
      final result = readGpx(
        _track([
          '<trkpt lat="1" lon="2"><time>2026-07-01T10:00:00+01:00</time></trkpt>',
        ]),
      );

      final time = result.points.single.time!;
      expect(time.isUtc, isTrue);
      expect(time, DateTime.utc(2026, 7, 1, 9));
    });

    test('treats an unreadable time as no time', () {
      final result = readGpx(
        _track(['<trkpt lat="1" lon="2"><time>yesterday</time></trkpt>']),
      );

      expect(result.points.single.time, isNull);
    });

    test('skips points with missing or impossible coordinates', () {
      final result = readGpx(
        _track([
          '<trkpt lon="2"/>',
          '<trkpt lat="abc" lon="2"/>',
          '<trkpt lat="91" lon="2"/>',
          '<trkpt lat="1" lon="-181"/>',
          '<trkpt lat="1" lon="2"/>',
        ]),
      );

      expect(result.points, hasLength(1));
    });

    test('refuses text that is not XML', () {
      expect(
        () => readGpx('this is not a GPX file'),
        throwsA(
          isA<GpxReadException>().having(
            (e) => e.message,
            'message',
            "This file isn't a GPX file, or it's damaged.",
          ),
        ),
      );
    });

    test('refuses XML that is not GPX', () {
      expect(
        () => readGpx('<kml><Document/></kml>'),
        throwsA(
          isA<GpxReadException>().having(
            (e) => e.message,
            'message',
            "This file isn't a GPX file.",
          ),
        ),
      );
    });

    test('refuses a GPX file with no track points', () {
      expect(
        () => readGpx('<gpx><trk><trkseg/></trk></gpx>'),
        throwsA(
          isA<GpxReadException>().having(
            (e) => e.message,
            'message',
            'This file has no track points, so there is no walk to import.',
          ),
        ),
      );
    });

    test('refuses a planned route with a clear message', () {
      expect(
        () => readGpx('<gpx><rte><rtept lat="1" lon="2"/></rte></gpx>'),
        throwsA(
          isA<GpxReadException>().having(
            (e) => e.message,
            'message',
            contains('planned route'),
          ),
        ),
      );
    });

    test('refuses a file where every point is unusable', () {
      expect(
        () => readGpx(
          '<gpx><trk><trkseg><trkpt lat="x" lon="y"/></trkseg></trk></gpx>',
        ),
        throwsA(isA<GpxReadException>()),
      );
    });
  });
}
