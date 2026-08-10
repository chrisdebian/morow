import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/walk/gpx_exporter.dart';
import 'package:morow/walk/walk.dart';

// Kept as an abstract interface for test injection via mocktail — a single
// method is intentional, not an oversight.
// ignore: one_member_abstracts
abstract interface class OsmTraceUploader {
  /// Uploads the walk trace to OSM. Returns the trace ID OSM's API assigns
  /// it on success (its plain-text response body for `gpx/create`), or null
  /// on failure. The ID is proof of a successful upload, independent of
  /// whether the caller's own status bookkeeping for it completes — see
  /// `WalkRepository.markUploaded`.
  Future<int?> uploadTrace(Walk walk);
}

class OsmApiTraceUploader implements OsmTraceUploader {
  OsmApiTraceUploader({required this.authService, http.Client? client})
    : _client = client ?? http.Client();

  static const _url = 'https://api.openstreetmap.org/api/0.6/gpx/create';

  final OsmAuthService authService;
  final http.Client _client;

  @override
  Future<int?> uploadTrace(Walk walk) async {
    if (walk.points.length < 2) return null;

    final token = await authService.accessToken;
    if (token == null) return null;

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
      final body = await response.stream.bytesToString();
      if (response.statusCode != 200) return null;

      // OSM's gpx/create returns the new trace's numeric ID as the entire
      // plain-text response body on success. Parse failure here would mean
      // OSM changed that contract — treat as upload-succeeded-but-unproven
      // rather than silently claiming an ID we don't actually have.
      final traceId = int.tryParse(body.trim());
      if (traceId == null) {
        debugPrint(
          'OsmApiTraceUploader: 200 response but unparseable trace ID '
          'body: "$body"',
        );
      }
      return traceId;
    } on Exception catch (_) {
      return null; // Network failure — walk is already persisted locally.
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
