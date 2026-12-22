import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walked_ways_repository.dart';
import 'package:morow/walk/way_matcher.dart';

const _requestTimeout = Duration(seconds: 10);

class MorowApiService implements WalkedWaysRepository {
  MorowApiService({
    OsmAuthService? authService,
    FlutterSecureStorage? storage,
    http.Client? client,
    String? baseUrl,
  }) : _authService = authService ?? OsmAuthService(),
       _storage = storage ?? const FlutterSecureStorage(),
       _client = client ?? http.Client(),
       _baseUrl =
           baseUrl ??
           const String.fromEnvironment(
             'MOROW_API_BASE_URL',
             defaultValue: 'http://10.0.2.2:8000',
           );

  static const _privacyNoticeVersion = 1;

  final OsmAuthService _authService;
  final FlutterSecureStorage _storage;
  final http.Client _client;
  final String _baseUrl;

  /// Returns a login for MOROW's server belonging to whoever is signed in to
  /// OSM now, or null if nobody is.
  ///
  /// The saved login records which OSM login it was made for and is ignored
  /// if that has changed, so on a shared phone one person is never treated as
  /// another. Clearing it on logout isn't enough on its own: a slow request
  /// can save the old login again afterwards.
  Future<String?> _getJwt() async {
    final osmToken = await _authService.accessToken;
    if (osmToken == null) return null;

    final madeFor = sha256.convert(utf8.encode(osmToken)).toString();
    final saved = _savedJwtFor(
      madeFor,
      await _storage.read(key: OsmAuthService.serverLoginKey),
    );
    if (saved != null) return saved;

    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('$_baseUrl/api/v1/auth/exchange'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'osm_access_token': osmToken,
              'consent_accepted': true,
              'privacy_notice_version': _privacyNoticeVersion,
            }),
          )
          .timeout(_requestTimeout);
    } on Exception {
      return null;
    }

    if (response.statusCode != 200) return null;

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final jwt = body['access_token'] as String?;
    if (jwt != null) {
      await _storage.write(
        key: OsmAuthService.serverLoginKey,
        value: jsonEncode({'jwt': jwt, 'made_for': madeFor}),
      );
    }
    return jwt;
  }

  /// The server login in [saved], or null if it wasn't made for [madeFor].
  /// v0.8.29 and earlier saved the bare login, with no sign of whose it was,
  /// so those are never used.
  static String? _savedJwtFor(String madeFor, String? saved) {
    if (saved == null) return null;
    try {
      final decoded = jsonDecode(saved);
      if (decoded case {
        'jwt': final String jwt,
        'made_for': final String owner,
      } when owner == madeFor) {
        return jwt;
      }
    } on FormatException {
      // A bare login from an older version.
    }
    return null;
  }

  Future<void> _clearJwt() =>
      _storage.delete(key: OsmAuthService.serverLoginKey);

  @override
  Future<Set<int>> fetchWalkedWayIds() async {
    try {
      final jwt = await _getJwt();
      if (jwt == null) return {};

      final response = await _client
          .get(
            Uri.parse('$_baseUrl/api/v1/ways/history'),
            headers: {'Authorization': 'Bearer $jwt'},
          )
          .timeout(_requestTimeout);

      if (response.statusCode == 401) {
        await _clearJwt();
        return {};
      }
      if (response.statusCode != 200) return {};

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final data = body['ways'] as List<dynamic>;
      return data
          .cast<Map<String, dynamic>>()
          .map((e) => e['osm_way_id'] as int)
          .toSet();
    } on Exception {
      return {};
    }
  }

  @override
  Future<bool> submitWalk(Walk walk, List<WayMatch> matches) async {
    if (matches.isEmpty) return true;

    try {
      final jwt = await _getJwt();
      if (jwt == null) return false;

      final response = await _client
          .post(
            Uri.parse('$_baseUrl/api/v1/walks'),
            headers: {
              'Authorization': 'Bearer $jwt',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'walk_id': walk.id,
              'activity': walk.activityType.backendValue,
              'started_at': walk.startedAt.toUtc().toIso8601String(),
              'ended_at': (walk.endedAt ?? DateTime.now())
                  .toUtc()
                  .toIso8601String(),
              'distance_m': walk.distanceMetres.round(),
              'ways': [
                for (final m in matches)
                  {
                    'osm_way_id': m.osmWayId,
                    'distance_m': m.distanceM,
                    'designation': m.designation.osmValue,
                  },
              ],
            }),
          )
          .timeout(_requestTimeout);

      if (response.statusCode == 401) {
        await _clearJwt();
        return false;
      }
      return response.statusCode == 201;
    } on Exception {
      return false;
    }
  }

  @override
  Future<bool> deleteWalk(String walkId) async {
    try {
      final jwt = await _getJwt();
      if (jwt == null) return false;

      final response = await _client
          .delete(
            Uri.parse('$_baseUrl/api/v1/walks/$walkId'),
            headers: {'Authorization': 'Bearer $jwt'},
          )
          .timeout(_requestTimeout);

      if (response.statusCode == 401) {
        await _clearJwt();
        return false;
      }
      // 404: most walks never reached the server (no paths matched, say).
      return response.statusCode == 204 || response.statusCode == 404;
    } on Exception {
      return false;
    }
  }
}
