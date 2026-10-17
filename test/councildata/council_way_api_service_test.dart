import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/councildata/council_way_api_service.dart';
import 'package:morow/prow/prow_designation.dart';

class MockHttpClient extends Mock implements http.Client {}

const _centre = LatLng(51.5, -0.1);
const _baseUrl = 'http://localhost:8000';

Map<String, dynamic> _way({
  String council = 'Wiltshire',
  String? prowRef = 'CHIP108',
  String designation = 'byway_open_to_all_traffic',
  List<List<List<double>>> geometry = const [
    [
      [-0.1, 51.5],
      [-0.099, 51.501],
    ],
  ],
  String attribution = 'Wiltshire Council, OGL v3.0',
}) => {
  'council': council,
  'prow_ref': prowRef,
  'designation': designation,
  'geometry': geometry,
  'attribution': attribution,
};

String _responseBody(List<Map<String, dynamic>> ways) =>
    jsonEncode({'ways': ways});

void main() {
  late MockHttpClient mockClient;
  late CouncilWayApiService service;

  setUpAll(() {
    registerFallbackValue(Uri.parse('https://example.com'));
  });

  setUp(() {
    mockClient = MockHttpClient();
    service = CouncilWayApiService(client: mockClient, baseUrl: _baseUrl);
  });

  test('parses a well-formed response into CouncilWay objects', () async {
    when(
      () => mockClient.get(any()),
    ).thenAnswer((_) async => http.Response(_responseBody([_way()]), 200));

    final result = await service.fetchNearby(_centre);

    expect(result, hasLength(1));
    final way = result!.single;
    expect(way.council, 'Wiltshire');
    expect(way.prowRef, 'CHIP108');
    expect(way.designation, ProwDesignation.byway);
    expect(way.attribution, 'Wiltshire Council, OGL v3.0');
    expect(way.points, hasLength(1));
    // GeoJSON-style [lon, lat] on the wire must come out as LatLng(lat, lon).
    expect(way.points.single.first, const LatLng(51.5, -0.1));
  });

  test(
    'maps an unrecognised designation string to null, not a crash',
    () async {
      when(() => mockClient.get(any())).thenAnswer(
        (_) async => http.Response(
          _responseBody([_way(designation: 'unknown_type')]),
          200,
        ),
      );

      final result = await service.fetchNearby(_centre);

      expect(result!.single.designation, isNull);
    },
  );

  test('handles a null prow_ref', () async {
    when(() => mockClient.get(any())).thenAnswer(
      (_) async => http.Response(_responseBody([_way(prowRef: null)]), 200),
    );

    final result = await service.fetchNearby(_centre);

    expect(result!.single.prowRef, isNull);
  });

  test('returns an empty list when no council data covers the area', () async {
    when(
      () => mockClient.get(any()),
    ).thenAnswer((_) async => http.Response(_responseBody([]), 200));

    final result = await service.fetchNearby(_centre);

    expect(result, isEmpty);
  });

  test('returns null on non-200 response', () async {
    when(
      () => mockClient.get(any()),
    ).thenAnswer((_) async => http.Response('error', 500));

    final result = await service.fetchNearby(_centre);

    expect(result, isNull);
  });

  test('returns null on network exception', () async {
    when(() => mockClient.get(any())).thenThrow(Exception('network error'));

    final result = await service.fetchNearby(_centre);

    expect(result, isNull);
  });

  test('sends the bounding box as query parameters', () async {
    when(
      () => mockClient.get(any()),
    ).thenAnswer((_) async => http.Response(_responseBody([]), 200));

    await service.fetchNearby(_centre);

    final captured = verify(() => mockClient.get(captureAny())).captured;
    final uri = captured.single as Uri;
    expect(uri.path, '/api/v1/council-ways');
    expect(
      double.parse(uri.queryParameters['min_lat']!),
      closeTo(51.482, 0.001),
    );
    expect(
      double.parse(uri.queryParameters['max_lat']!),
      closeTo(51.518, 0.001),
    );
  });

  group('fetchAuthorities', () {
    test(
      'parses a well-formed response into CouncilAuthority objects',
      () async {
        when(() => mockClient.get(any())).thenAnswer(
          (_) async => http.Response(
            jsonEncode({
              'authorities': [
                {
                  'council': 'Wiltshire',
                  'way_count': 14103,
                  'source_updated_at': '2025-07-14T00:00:00Z',
                  'centroid_lon': -1.95,
                  'centroid_lat': 51.35,
                  'size_bytes': 7889400,
                },
              ],
            }),
            200,
          ),
        );

        final result = await service.fetchAuthorities();

        expect(result, hasLength(1));
        final authority = result!.single;
        expect(authority.council, 'Wiltshire');
        expect(authority.wayCount, 14103);
        expect(authority.sourceUpdatedAt, DateTime.utc(2025, 7, 14));
        expect(authority.centroid, const LatLng(51.35, -1.95));
        expect(authority.sizeBytes, 7889400);
      },
    );

    test('handles a null source_updated_at', () async {
      when(() => mockClient.get(any())).thenAnswer(
        (_) async => http.Response(
          jsonEncode({
            'authorities': [
              {
                'council': 'Enfield',
                'way_count': 346,
                'source_updated_at': null,
                'centroid_lon': -0.08,
                'centroid_lat': 51.65,
              },
            ],
          }),
          200,
        ),
      );

      final result = await service.fetchAuthorities();

      expect(result!.single.sourceUpdatedAt, isNull);
      // No size_bytes key at all (an older server): treated as unknown.
      expect(result.single.sizeBytes, isNull);
    });

    test('returns null on non-200 response', () async {
      when(
        () => mockClient.get(any()),
      ).thenAnswer((_) async => http.Response('error', 500));

      final result = await service.fetchAuthorities();

      expect(result, isNull);
    });

    test('returns null on network exception', () async {
      when(() => mockClient.get(any())).thenThrow(Exception('network error'));

      final result = await service.fetchAuthorities();

      expect(result, isNull);
    });

    test('requests the authorities endpoint', () async {
      when(
        () => mockClient.get(any()),
      ).thenAnswer(
        (_) async =>
            http.Response(jsonEncode({'authorities': <dynamic>[]}), 200),
      );

      await service.fetchAuthorities();

      final captured = verify(() => mockClient.get(captureAny())).captured;
      final uri = captured.single as Uri;
      expect(uri.path, '/api/v1/council-ways/authorities');
    });
  });

  group('fetchByAuthority', () {
    test('parses every way for the requested council', () async {
      when(
        () => mockClient.get(any()),
      ).thenAnswer((_) async => http.Response(_responseBody([_way()]), 200));

      final result = await service.fetchByAuthority('Wiltshire');

      expect(result, hasLength(1));
      expect(result!.single.council, 'Wiltshire');
    });

    test('returns null on non-200 response', () async {
      when(
        () => mockClient.get(any()),
      ).thenAnswer((_) async => http.Response('not found', 404));

      final result = await service.fetchByAuthority('Not A Real Council');

      expect(result, isNull);
    });

    test('returns null on network exception', () async {
      when(() => mockClient.get(any())).thenThrow(Exception('network error'));

      final result = await service.fetchByAuthority('Wiltshire');

      expect(result, isNull);
    });

    test('sends the council as a query parameter', () async {
      when(
        () => mockClient.get(any()),
      ).thenAnswer((_) async => http.Response(_responseBody([]), 200));

      await service.fetchByAuthority('Wiltshire');

      final captured = verify(() => mockClient.get(captureAny())).captured;
      final uri = captured.single as Uri;
      expect(uri.path, '/api/v1/council-ways/by-authority');
      expect(uri.queryParameters['council'], 'Wiltshire');
    });
  });
}
