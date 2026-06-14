import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:morow/prow/prow_designation.dart';
import 'package:morow/prow/prow_repository.dart';

class ProwService implements ProwRepository {
  ProwService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _overpassUrl = 'https://overpass-api.de/api/interpreter';
  static const _radiusDegrees = 0.018; // ≈ 2 km

  @override
  Future<List<ProwWay>> fetchNearby(LatLng centre) async {
    final south = centre.latitude - _radiusDegrees;
    final north = centre.latitude + _radiusDegrees;
    final west = centre.longitude - _radiusDegrees;
    final east = centre.longitude + _radiusDegrees;
    final bbox = '$south,$west,$north,$east';

    final query =
        '[out:json][timeout:25];\n'
        '(\n'
        '  way["designation"="public_footpath"]($bbox);\n'
        '  way["designation"="public_bridleway"]($bbox);\n'
        '  way["designation"="byway_open_to_all_traffic"]($bbox);\n'
        '  way["designation"="restricted_byway"]($bbox);\n'
        '  way["designation"="public_cycleway"]($bbox);\n'
        ');\n'
        'out geom;\n';

    final http.Response response;
    try {
      response = await _client.post(
        Uri.parse(_overpassUrl),
        body: query,
      );
    } on Exception {
      return [];
    }

    if (response.statusCode != 200) return [];

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final elements = data['elements'] as List<dynamic>;
    final ways = <ProwWay>[];

    for (final element in elements) {
      final e = element as Map<String, dynamic>;
      if (e['type'] != 'way') continue;
      final osmId = e['id'] as int;
      final tags = e['tags'] as Map<String, dynamic>?;
      final designation = ProwDesignation.fromOsmValue(
        tags?['designation'] as String?,
      );
      if (designation == null) continue;
      final geometry = e['geometry'] as List<dynamic>?;
      if (geometry == null) continue;
      final points = geometry
          .cast<Map<String, dynamic>>()
          .map((n) => LatLng(n['lat'] as double, n['lon'] as double))
          .toList();
      if (points.length < 2) continue;
      ways.add(ProwWay(osmId: osmId, designation: designation, points: points));
    }

    return ways;
  }
}
