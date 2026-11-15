import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:morow/auth/osm_auth_service.dart';

// Kept as an abstract interface for test injection via mocktail — a single
// method is intentional, not an oversight.
// ignore: one_member_abstracts
abstract interface class OsmTraceDeleter {
  /// Deletes the user's own GPS trace [traceId] from OpenStreetMap.
  ///
  /// Returns true when the trace is gone afterwards: deleted now, or already
  /// gone (OSM answers 404 or 410). Returns false when it may still be there:
  /// not logged in, any other answer from OSM, or no connection.
  Future<bool> deleteTrace(int traceId);
}

/// Calls OSM's `DELETE /api/0.6/gpx/{id}`. MOROW's OSM login already has the
/// `write_gpx` permission, which covers deleting the user's own traces.
class OsmApiTraceDeleter implements OsmTraceDeleter {
  OsmApiTraceDeleter({required this.authService, http.Client? client})
    : _client = client ?? http.Client();

  static const _baseUrl = 'https://api.openstreetmap.org/api/0.6/gpx/';

  final OsmAuthService authService;
  final http.Client _client;

  @override
  Future<bool> deleteTrace(int traceId) async {
    final token = await authService.accessToken;
    if (token == null) return false;

    final request = http.Request('DELETE', Uri.parse('$_baseUrl$traceId'))
      ..headers['Authorization'] = 'Bearer $token';
    try {
      final response = await _client.send(request);
      await response.stream.drain<void>();
      final code = response.statusCode;
      if (code == 200 || code == 404 || code == 410) return true;
      debugPrint('OsmApiTraceDeleter: trace $traceId, OSM answered $code');
      return false;
    } on Exception catch (e) {
      debugPrint('OsmApiTraceDeleter: trace $traceId, network error: $e');
      return false;
    }
  }
}
