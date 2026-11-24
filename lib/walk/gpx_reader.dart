import 'package:latlong2/latlong.dart';
import 'package:xml/xml.dart';

/// One point read from a GPX track.
///
/// [time] is null when the file has no `<time>` for this point (MapMyWalk
/// files, for example, have no times at all).
class GpxPoint {
  const GpxPoint({required this.position, this.time});

  final LatLng position;
  final DateTime? time;
}

/// The track points read from a GPX file, in file order.
class GpxReadResult {
  const GpxReadResult({required this.points, this.name});

  /// All track points from every `<trk>` and `<trkseg>`, joined in order.
  final List<GpxPoint> points;

  /// The first track's `<name>`, if it has one.
  final String? name;

  /// True only when every point has a time. When false, the import screen
  /// must ask the user for the walk's date.
  bool get hasTimes => points.every((p) => p.time != null);
}

/// Thrown when a file can't be imported. [message] is plain British English,
/// ready to show to the user.
class GpxReadException implements Exception {
  const GpxReadException(this.message);

  final String message;

  @override
  String toString() => 'GpxReadException: $message';
}

/// Reads the track points (`<trk>` / `<trkseg>` / `<trkpt>`) from GPX text.
///
/// Points with a missing or impossible latitude/longitude are skipped; a
/// `<time>` that can't be read is treated as no time. Throws
/// [GpxReadException] if the text isn't GPX or has no usable track points.
GpxReadResult readGpx(String content) {
  final XmlDocument document;
  try {
    document = XmlDocument.parse(content);
  } on XmlException {
    throw const GpxReadException(
      "This file isn't a GPX file, or it's damaged.",
    );
  }

  final root = document.rootElement;
  if (root.localName != 'gpx') {
    throw const GpxReadException("This file isn't a GPX file.");
  }

  final tracks = root.childElements.where((e) => e.localName == 'trk');
  final points = <GpxPoint>[];
  String? name;
  for (final track in tracks) {
    name ??= _childText(track, 'name');
    for (final segment in track.childElements) {
      if (segment.localName != 'trkseg') continue;
      for (final pt in segment.childElements) {
        if (pt.localName != 'trkpt') continue;
        final point = _readPoint(pt);
        if (point != null) points.add(point);
      }
    }
  }

  if (points.isEmpty) {
    final hasRoute = root.childElements.any((e) => e.localName == 'rte');
    throw GpxReadException(
      hasRoute
          ? 'This file holds a planned route, not a recorded walk, '
                "so it can't be imported."
          : 'This file has no track points, so there is no walk to import.',
    );
  }

  return GpxReadResult(points: List.unmodifiable(points), name: name);
}

GpxPoint? _readPoint(XmlElement pt) {
  final lat = double.tryParse(pt.getAttribute('lat') ?? '');
  final lon = double.tryParse(pt.getAttribute('lon') ?? '');
  if (lat == null || lon == null) return null;
  if (lat < -90 || lat > 90 || lon < -180 || lon > 180) return null;
  final timeText = _childText(pt, 'time');
  final time = timeText == null ? null : DateTime.tryParse(timeText);
  return GpxPoint(position: LatLng(lat, lon), time: time?.toUtc());
}

String? _childText(XmlElement parent, String localName) {
  for (final child in parent.childElements) {
    if (child.localName == localName) {
      final text = child.innerText.trim();
      return text.isEmpty ? null : text;
    }
  }
  return null;
}
