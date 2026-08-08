import 'package:http/http.dart' as http;
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/walk/gpx_exporter.dart';
import 'package:morow/walk/walk.dart';

// Kept as an abstract interface for test injection via mocktail — a single
// method is intentional, not an oversight.
// ignore: one_member_abstracts
abstract interface class OsmTraceUploader {
  /// Uploads the walk trace to OSM. Returns true on success, false on failure.
  Future<bool> uploadTrace(Walk walk);
}

class OsmApiTraceUploader implements OsmTraceUploader {
  OsmApiTraceUploader({required this.authService, http.Client? client})
    : _client = client ?? http.Client();

  static const _url = 'https://api.openstreetmap.org/api/0.6/gpx/create';

  final OsmAuthService authService;
  final http.Client _client;

  @override
  Future<bool> uploadTrace(Walk walk) async {
    if (walk.points.length < 2) return false;

    final token = await authService.accessToken;
    if (token == null) return false;

    final request = http.MultipartRequest('POST', Uri.parse(_url))
      ..headers['Authorization'] = 'Bearer $token'
      ..fields['description'] = _description(walk)
      ..fields['visibility'] = 'trackable'
      ..fields['tags'] = 'morow,${walk.activityType.prefsValue}'
      ..files.add(
        http.MultipartFile.fromString(
          'file',
          walkToGpx(walk),
          filename: 'trace.gpx',
        ),
      );

    try {
      final response = await _client.send(request);
      await response.stream.drain<void>();
      return response.statusCode == 200;
    } on Exception catch (_) {
      return false; // Network failure — walk is already persisted locally.
    }
  }

  static String _description(Walk walk) {
    final d = walk.startedAt.toLocal();
    final month = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    final verb = walk.activityType.recordingVerb;
    return 'MOROW $verb ${d.year}-$month-$day';
  }
}
