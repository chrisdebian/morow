import 'package:morow/walk/walk.dart';

/// Converts [walk] to a GPX 1.1 string suitable for OSM trace upload.
///
/// Each [WalkPoint] becomes a `<trkpt>` with a `<time>` element in UTC ISO
/// 8601 format, as required by the OSM Traces API.
String walkToGpx(Walk walk) {
  final buf = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8"?>\n')
    ..write('<gpx version="1.1" creator="MOROW"\n')
    ..write('     xmlns="http://www.topografix.com/GPX/1/1"\n')
    ..write('     xmlns:xsi=')
    ..write('"http://www.w3.org/2001/XMLSchema-instance"\n')
    ..write('     xsi:schemaLocation=')
    ..write('"http://www.topografix.com/GPX/1/1')
    ..write(' http://www.topografix.com/GPX/1/1/gpx.xsd">\n')
    ..write('  <metadata>\n')
    ..write('    <time>')
    ..write(walk.startedAt.toUtc().toIso8601String())
    ..write('</time>\n')
    ..write('  </metadata>\n')
    ..write('  <trk>\n')
    ..write('    <trkseg>\n');
  for (final point in walk.points) {
    final lat = point.position.latitude.toStringAsFixed(6);
    final lon = point.position.longitude.toStringAsFixed(6);
    final time = point.timestamp.toUtc().toIso8601String();
    buf
      ..write('      <trkpt lat="$lat" lon="$lon">\n')
      ..write('        <time>$time</time>\n')
      ..write('      </trkpt>\n');
  }
  buf
    ..write('    </trkseg>\n')
    ..write('  </trk>\n')
    ..write('</gpx>\n');
  return buf.toString();
}
