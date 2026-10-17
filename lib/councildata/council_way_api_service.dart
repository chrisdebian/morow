import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:morow/councildata/council_authority.dart';
import 'package:morow/councildata/council_authority_repository.dart';
import 'package:morow/councildata/council_way.dart';
import 'package:morow/councildata/council_way_repository.dart';
import 'package:morow/prow/prow_designation.dart';

const _requestTimeout = Duration(seconds: 10);

// Region downloads fetch a whole authority's ways in one request (up to
// ~14,000 for the largest, e.g. Wiltshire) rather than a small map-pan bbox
// - the existing 10s timeout above is tuned for the latter.
const _downloadRequestTimeout = Duration(seconds: 30);

class CouncilWayApiService
    implements CouncilWayRepository, CouncilAuthorityRepository {
  CouncilWayApiService({http.Client? client, String? baseUrl})
    : _client = client ?? http.Client(),
      _baseUrl =
          baseUrl ??
          const String.fromEnvironment(
            'MOROW_API_BASE_URL',
            defaultValue: 'http://10.0.2.2:8000',
          );

  final http.Client _client;
  final String _baseUrl;

  // Same fetch radius as ProwService, so both fetches cover the same
  // viewport - gap-matching would be misleading if one source had a wider
  // area covered than the other.
  static const _radiusDegrees = 0.018; // ≈ 2 km

  @override
  Future<List<CouncilWay>?> fetchNearby(LatLng centre) async {
    final south = centre.latitude - _radiusDegrees;
    final north = centre.latitude + _radiusDegrees;
    final west = centre.longitude - _radiusDegrees;
    final east = centre.longitude + _radiusDegrees;

    final uri = Uri.parse('$_baseUrl/api/v1/council-ways').replace(
      queryParameters: {
        'min_lon': west.toString(),
        'min_lat': south.toString(),
        'max_lon': east.toString(),
        'max_lat': north.toString(),
      },
    );

    final http.Response response;
    try {
      response = await _client.get(uri).timeout(_requestTimeout);
    } on Exception catch (e) {
      debugPrint('CouncilWayApiService.fetchNearby: request failed: $e');
      return null;
    }

    if (response.statusCode != 200) {
      debugPrint(
        'CouncilWayApiService.fetchNearby: HTTP ${response.statusCode}: '
        '${response.body}',
      );
      return null;
    }

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final ways = body['ways'] as List<dynamic>;
    return ways
        .cast<Map<String, dynamic>>()
        .map(_parseWay)
        .toList(growable: false);
  }

  @override
  Future<List<CouncilAuthority>?> fetchAuthorities() async {
    final uri = Uri.parse('$_baseUrl/api/v1/council-ways/authorities');

    final http.Response response;
    try {
      response = await _client.get(uri).timeout(_requestTimeout);
    } on Exception catch (e) {
      debugPrint('CouncilWayApiService.fetchAuthorities: request failed: $e');
      return null;
    }

    if (response.statusCode != 200) {
      debugPrint(
        'CouncilWayApiService.fetchAuthorities: HTTP ${response.statusCode}: '
        '${response.body}',
      );
      return null;
    }

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final authorities = body['authorities'] as List<dynamic>;
    return authorities
        .cast<Map<String, dynamic>>()
        .map(_parseAuthority)
        .toList(growable: false);
  }

  CouncilAuthority _parseAuthority(Map<String, dynamic> json) {
    final sourceUpdatedAt = json['source_updated_at'] as String?;
    return CouncilAuthority(
      council: json['council'] as String,
      wayCount: json['way_count'] as int,
      sourceUpdatedAt: sourceUpdatedAt == null
          ? null
          : DateTime.parse(sourceUpdatedAt),
      centroid: LatLng(
        (json['centroid_lat'] as num).toDouble(),
        (json['centroid_lon'] as num).toDouble(),
      ),
      sizeBytes: json['size_bytes'] as int?,
    );
  }

  @override
  Future<List<CouncilWay>?> fetchByAuthority(String council) async {
    final uri = Uri.parse('$_baseUrl/api/v1/council-ways/by-authority').replace(
      queryParameters: {'council': council},
    );

    final http.Response response;
    try {
      response = await _client.get(uri).timeout(_downloadRequestTimeout);
    } on Exception catch (e) {
      debugPrint('CouncilWayApiService.fetchByAuthority: request failed: $e');
      return null;
    }

    if (response.statusCode != 200) {
      debugPrint(
        'CouncilWayApiService.fetchByAuthority: HTTP ${response.statusCode}: '
        '${response.body}',
      );
      return null;
    }

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final ways = body['ways'] as List<dynamic>;
    return ways
        .cast<Map<String, dynamic>>()
        .map(_parseWay)
        .toList(growable: false);
  }

  CouncilWay _parseWay(Map<String, dynamic> json) {
    final geometry = json['geometry'] as List<dynamic>;
    final paths = geometry
        .cast<List<dynamic>>()
        .map(
          (path) => path
              .cast<List<dynamic>>()
              .map(
                (pt) => LatLng(
                  (pt[1] as num).toDouble(),
                  (pt[0] as num).toDouble(),
                ),
              )
              .toList(growable: false),
        )
        .toList(growable: false);

    return CouncilWay(
      council: json['council'] as String,
      prowRef: json['prow_ref'] as String?,
      designation: ProwDesignation.fromOsmValue(json['designation'] as String?),
      points: paths,
      attribution: json['attribution'] as String,
    );
  }
}
