import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:morow/prow/prow_designation.dart';
import 'package:morow/prow/prow_repository.dart';

class ProwService implements ProwRepository {
  ProwService({http.Client? client, String? baseUrl})
    : _client = client ?? http.Client(),
      _baseUrl =
          baseUrl ??
          const String.fromEnvironment(
            'MOROW_API_BASE_URL',
            defaultValue: 'http://10.0.2.2:8000',
          );

  final http.Client _client;
  final String _baseUrl;

  // Same fetch radius as CouncilWayApiService, so both fetches cover the
  // same viewport - gap-matching would be misleading if one source had a
  // wider area covered than the other.
  // Public so RoutePathFetcher can tile a long route with boxes this size.
  static const radiusDegrees = 0.018; // ≈ 2 km

  // Tier 2 candidate detection (see roadmap "Candidate PRoW detection").
  // Positive signal: fixme/note text mentioning a right of way. Deliberately
  // conservative — bare abbreviations like "FP"/"BW" are too ambiguous to
  // match on their own and are excluded to avoid false positives.
  static final RegExp _prowKeywordRegex = RegExp(
    r'\b(prow|public right of way|public footpath|public bridleway|right of way)\b',
    caseSensitive: false,
  );

  @override
  Future<List<ProwWay>?> fetchNearby(LatLng centre) async {
    final south = centre.latitude - radiusDegrees;
    final north = centre.latitude + radiusDegrees;
    final west = centre.longitude - radiusDegrees;
    final east = centre.longitude + radiusDegrees;

    // Routed through MOROW's own backend since 2026-09-14 (see roadmap
    // "Critical — Known Bugs") — this used to POST straight to the public
    // overpass-api.de from the phone on every map pan, with no shared
    // connection or caching, a plausible cause of frequent "Couldn't load
    // path data" failures. The backend builds the identical Overpass query
    // server-side and forwards Overpass's own JSON response unchanged, so
    // everything below this point (classification, points, etc.) is
    // untouched from when this parsed Overpass's response directly.
    final uri = Uri.parse('$_baseUrl/api/v1/prow-ways').replace(
      queryParameters: {
        'min_lon': west.toString(),
        'min_lat': south.toString(),
        'max_lon': east.toString(),
        'max_lat': north.toString(),
      },
    );

    final http.Response response;
    try {
      response = await _client.get(uri);
    } on Exception catch (e) {
      debugPrint('ProwService.fetchNearby: request failed: $e');
      return null;
    }

    if (response.statusCode != 200) {
      debugPrint(
        'ProwService.fetchNearby: HTTP ${response.statusCode}: '
        '${response.body}',
      );
      return null;
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final elements = data['elements'] as List<dynamic>;
    debugPrint(
      'ProwService.fetchNearby: Overpass returned ${elements.length} elements',
    );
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

    debugPrint(
      'ProwService.fetchNearby: ${ways.length} ways after classification '
      '(${ways.where((w) => w.confirmed).length} confirmed, '
      '${ways.where((w) => w.isCandidate).length} candidates)',
    );
    return ways;
  }
}
