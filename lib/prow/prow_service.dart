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
  static const _highwayTypes = r'^(footpath|bridleway|cycleway)$';

  // Tier 2 candidate detection (see roadmap "Candidate PRoW detection").
  // Positive signal: fixme/note text mentioning a right of way. Deliberately
  // conservative — bare abbreviations like "FP"/"BW" are too ambiguous to
  // match on their own and are excluded to avoid false positives.
  static final RegExp _prowKeywordRegex = RegExp(
    r'\b(prow|public right of way|public footpath|public bridleway|right of way)\b',
    caseSensitive: false,
  );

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
        // Many genuine UK PRoW in OSM only carry a `prow_ref` (Definitive
        // Map cross-reference) with no `designation` tag at all — catch
        // those too. Also include bare highway=footpath/bridleway/cycleway
        // with neither signal, classified as unconfirmed below, so users can
        // still see (and help tag) paths that may be PRoW but aren't yet
        // confirmed.
        '  way["highway"~"$_highwayTypes"]["prow_ref"]($bbox);\n'
        '  way["highway"~"$_highwayTypes"]($bbox);\n'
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

      final taggedDesignation = ProwDesignation.fromOsmValue(
        tags?['designation'] as String?,
      );
      final hasProwRef = tags?['prow_ref'] != null;
      final confirmed = taggedDesignation != null || hasProwRef;
      final designation =
          taggedDesignation ??
          ProwDesignation.fromHighwayValue(tags?['highway'] as String?);
      if (designation == null) continue;

      final fixme = tags?['fixme'] as String?;
      final note = tags?['note'] as String?;
      final access = tags?['access'] as String?;
      final hasPositiveSignal =
          _prowKeywordRegex.hasMatch(fixme ?? '') ||
          _prowKeywordRegex.hasMatch(note ?? '');
      final hasNegativeSignal = access == 'private' || access == 'no';
      final isCandidate = !confirmed && hasPositiveSignal && !hasNegativeSignal;

      final geometry = e['geometry'] as List<dynamic>?;
      if (geometry == null) continue;
      final points = geometry
          .cast<Map<String, dynamic>>()
          .map((n) => LatLng(n['lat'] as double, n['lon'] as double))
          .toList();
      if (points.length < 2) continue;
      ways.add(
        ProwWay(
          osmId: osmId,
          designation: designation,
          points: points,
          confirmed: confirmed,
          isCandidate: isCandidate,
        ),
      );
    }

    return ways;
  }
}
