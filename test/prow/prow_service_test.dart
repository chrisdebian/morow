import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/prow/prow_designation.dart';
import 'package:morow/prow/prow_service.dart';

class MockHttpClient extends Mock implements http.Client {}

const _centre = LatLng(51.5, -0.1);

Map<String, dynamic> _element({
  required String designation,
  required List<Map<String, double>> geometry,
  int id = 1,
}) => {
  'type': 'way',
  'id': id,
  'tags': {'designation': designation},
  'geometry': geometry,
};

Map<String, dynamic> _elementWithTags({
  required Map<String, String> tags,
  required List<Map<String, double>> geometry,
  int id = 1,
}) => {
  'type': 'way',
  'id': id,
  'tags': tags,
  'geometry': geometry,
};

Map<String, double> _node(double lat, double lon) => {'lat': lat, 'lon': lon};

String _overpassBody(List<Map<String, dynamic>> elements) =>
    jsonEncode({'elements': elements});

void main() {
  late MockHttpClient mockClient;
  late ProwService service;

  setUpAll(() {
    registerFallbackValue(Uri.parse('https://example.com'));
  });

  setUp(() {
    mockClient = MockHttpClient();
    service = ProwService(client: mockClient);
  });

  test('returns empty list on network exception', () async {
    when(
      () => mockClient.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    ).thenThrow(Exception('no network'));

    final ways = await service.fetchNearby(_centre);
    expect(ways, isEmpty);
  });

  test('returns empty list on non-200 status', () async {
    when(
      () => mockClient.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => http.Response('error', 503));

    final ways = await service.fetchNearby(_centre);
    expect(ways, isEmpty);
  });

  test('parses a valid footpath way', () async {
    final body = _overpassBody([
      _element(
        designation: 'public_footpath',
        geometry: [_node(51.5, -0.1), _node(51.51, -0.11)],
      ),
    ]);
    when(
      () => mockClient.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => http.Response(body, 200));

    final ways = await service.fetchNearby(_centre);
    expect(ways, hasLength(1));
    expect(ways.first.osmId, 1);
    expect(ways.first.designation, ProwDesignation.publicFootpath);
    expect(ways.first.points, hasLength(2));
    expect(ways.first.points.first.latitude, closeTo(51.5, 0.0001));
  });

  test('parses multiple ways with different designations', () async {
    final body = _overpassBody([
      _element(
        designation: 'public_footpath',
        geometry: [_node(51.5, -0.1), _node(51.51, -0.11)],
      ),
      _element(
        designation: 'public_bridleway',
        geometry: [
          _node(51.52, -0.12),
          _node(51.53, -0.13),
          _node(51.54, -0.14),
        ],
      ),
    ]);
    when(
      () => mockClient.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => http.Response(body, 200));

    final ways = await service.fetchNearby(_centre);
    expect(ways, hasLength(2));
    expect(ways[1].designation, ProwDesignation.publicBridleway);
    expect(ways[1].points, hasLength(3));
  });

  test('skips ways with unknown designation', () async {
    final body = _overpassBody([
      _element(
        designation: 'unknown_type',
        geometry: [_node(51.5, -0.1), _node(51.51, -0.11)],
      ),
    ]);
    when(
      () => mockClient.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => http.Response(body, 200));

    final ways = await service.fetchNearby(_centre);
    expect(ways, isEmpty);
  });

  test('a way with a designation tag is confirmed', () async {
    final body = _overpassBody([
      _element(
        designation: 'public_footpath',
        geometry: [_node(51.5, -0.1), _node(51.51, -0.11)],
      ),
    ]);
    when(
      () => mockClient.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => http.Response(body, 200));

    final ways = await service.fetchNearby(_centre);
    expect(ways.single.confirmed, isTrue);
  });

  test(
    'a way with prow_ref but no designation is confirmed, designation '
    'inferred from highway tag',
    () async {
      final body = _overpassBody([
        _elementWithTags(
          tags: {'highway': 'footpath', 'prow_ref': 'CORM117'},
          geometry: [_node(51.5, -0.1), _node(51.51, -0.11)],
        ),
      ]);
      when(
        () => mockClient.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => http.Response(body, 200));

      final ways = await service.fetchNearby(_centre);
      expect(ways, hasLength(1));
      expect(ways.single.confirmed, isTrue);
      expect(ways.single.designation, ProwDesignation.publicFootpath);
    },
  );

  test(
    'a way with highway=footway and prow_ref is confirmed (real-world '
    'CORM117 case, confirmed via Overpass 2026-07-03 — footway is the '
    'OSM-standard tag, footpath is a rare synonym)',
    () async {
      final body = _overpassBody([
        _elementWithTags(
          tags: {'highway': 'footway', 'prow_ref': 'CORM117'},
          geometry: [_node(51.5, -0.1), _node(51.51, -0.11)],
        ),
      ]);
      when(
        () => mockClient.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => http.Response(body, 200));

      final ways = await service.fetchNearby(_centre);
      expect(ways, hasLength(1));
      expect(ways.single.confirmed, isTrue);
      expect(ways.single.designation, ProwDesignation.publicFootpath);
    },
  );

  test(
    'a bare highway=footpath way with neither designation nor prow_ref '
    'is unconfirmed but still surfaced',
    () async {
      final body = _overpassBody([
        _elementWithTags(
          tags: {'highway': 'footpath'},
          geometry: [_node(51.5, -0.1), _node(51.51, -0.11)],
        ),
      ]);
      when(
        () => mockClient.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => http.Response(body, 200));

      final ways = await service.fetchNearby(_centre);
      expect(ways, hasLength(1));
      expect(ways.single.confirmed, isFalse);
      expect(ways.single.designation, ProwDesignation.publicFootpath);
    },
  );

  test(
    'a bare highway=track way (ambiguous, no fallback mapping) is skipped',
    () async {
      final body = _overpassBody([
        _elementWithTags(
          tags: {'highway': 'track'},
          geometry: [_node(51.5, -0.1), _node(51.51, -0.11)],
        ),
      ]);
      when(
        () => mockClient.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => http.Response(body, 200));

      final ways = await service.fetchNearby(_centre);
      expect(ways, isEmpty);
    },
  );

  test('skips ways with fewer than two points', () async {
    final body = _overpassBody([
      _element(
        designation: 'public_footpath',
        geometry: [_node(51.5, -0.1)],
      ),
    ]);
    when(
      () => mockClient.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => http.Response(body, 200));

    final ways = await service.fetchNearby(_centre);
    expect(ways, isEmpty);
  });

  test(
    'a bare footpath with a fixme mentioning PRoW is an unconfirmed '
    'candidate',
    () async {
      final body = _overpassBody([
        _elementWithTags(
          tags: {
            'highway': 'footpath',
            'fixme': 'possible PRoW, needs surveying',
          },
          geometry: [_node(51.5, -0.1), _node(51.51, -0.11)],
        ),
      ]);
      when(
        () => mockClient.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => http.Response(body, 200));

      final ways = await service.fetchNearby(_centre);
      expect(ways.single.confirmed, isFalse);
      expect(ways.single.isCandidate, isTrue);
    },
  );

  test(
    'a bare footpath with a note mentioning "public right of way" is a '
    'candidate',
    () async {
      final body = _overpassBody([
        _elementWithTags(
          tags: {
            'highway': 'footpath',
            'note': 'Locals say this is a public right of way',
          },
          geometry: [_node(51.5, -0.1), _node(51.51, -0.11)],
        ),
      ]);
      when(
        () => mockClient.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => http.Response(body, 200));

      final ways = await service.fetchNearby(_centre);
      expect(ways.single.isCandidate, isTrue);
    },
  );

  test(
    'a bare footpath with an unrelated fixme is not a candidate',
    () async {
      final body = _overpassBody([
        _elementWithTags(
          tags: {'highway': 'footpath', 'fixme': 'surface needs resurvey'},
          geometry: [_node(51.5, -0.1), _node(51.51, -0.11)],
        ),
      ]);
      when(
        () => mockClient.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => http.Response(body, 200));

      final ways = await service.fetchNearby(_centre);
      expect(ways.single.isCandidate, isFalse);
    },
  );

  test(
    'access=private overrides a positive fixme signal — not a candidate',
    () async {
      final body = _overpassBody([
        _elementWithTags(
          tags: {
            'highway': 'footpath',
            'fixme': 'possible PRoW',
            'access': 'private',
          },
          geometry: [_node(51.5, -0.1), _node(51.51, -0.11)],
        ),
      ]);
      when(
        () => mockClient.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => http.Response(body, 200));

      final ways = await service.fetchNearby(_centre);
      expect(ways.single.isCandidate, isFalse);
    },
  );

  test(
    'access=no overrides a positive note signal — not a candidate',
    () async {
      final body = _overpassBody([
        _elementWithTags(
          tags: {
            'highway': 'footpath',
            'note': 'PRoW per local knowledge',
            'access': 'no',
          },
          geometry: [_node(51.5, -0.1), _node(51.51, -0.11)],
        ),
      ]);
      when(
        () => mockClient.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => http.Response(body, 200));

      final ways = await service.fetchNearby(_centre);
      expect(ways.single.isCandidate, isFalse);
    },
  );

  test(
    'a confirmed way is never marked as a Tier 2 candidate, even with a '
    'matching fixme',
    () async {
      final body = _overpassBody([
        _elementWithTags(
          tags: {
            'designation': 'public_footpath',
            'highway': 'footpath',
            'fixme': 'PRoW ref needs checking',
          },
          geometry: [_node(51.5, -0.1), _node(51.51, -0.11)],
        ),
      ]);
      when(
        () => mockClient.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => http.Response(body, 200));

      final ways = await service.fetchNearby(_centre);
      expect(ways.single.confirmed, isTrue);
      expect(ways.single.isCandidate, isFalse);
    },
  );

  test('skips non-way elements', () async {
    final body = jsonEncode({
      'elements': [
        {
          'type': 'node',
          'id': 99,
          'tags': {'designation': 'public_footpath'},
        },
      ],
    });
    when(
      () => mockClient.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => http.Response(body, 200));

    final ways = await service.fetchNearby(_centre);
    expect(ways, isEmpty);
  });
}
