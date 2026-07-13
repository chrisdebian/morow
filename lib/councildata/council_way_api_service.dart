import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:morow/councildata/council_way.dart';
import 'package:morow/councildata/council_way_repository.dart';
import 'package:morow/prow/prow_designation.dart';

const _requestTimeout = Duration(seconds: 10);

class CouncilWayApiService implements CouncilWayRepository {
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
