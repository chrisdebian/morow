import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:morow/community/community_stats_service.dart';

class MockHttpClient extends Mock implements http.Client {}

const _baseUrl = 'http://localhost:8000';

void main() {
  late MockHttpClient client;
  late CommunityStatsService service;

  setUpAll(() {
    registerFallbackValue(Uri.parse('https://example.com'));
  });

  setUp(() {
    client = MockHttpClient();
    service = CommunityStatsService(client: client, baseUrl: _baseUrl);
  });

  test('parses a successful response into CommunityStats', () async {
    when(() => client.get(any())).thenAnswer(
      (_) async => http.Response(
        jsonEncode({
          'period': '2026-07',
          'total_walks': 12,
          'total_km': 34.5,
          'new_paths_first_walked': 3,
          'active_users': 5,
          'by_activity': {
            'walking': {'km': 30.0, 'users': 4},
            'cycling': {'km': 4.5, 'users': 1},
          },
        }),
        200,
      ),
    );

    final stats = await service.fetchStats('2026-07');

    expect(stats, isNotNull);
    expect(stats!.totalWalks, 12);
    expect(stats.totalKm, 34.5);
    expect(stats.newPathsFirstWalked, 3);
    expect(stats.activeUsers, 5);
    expect(stats.byActivity['walking']!.km, 30.0);
    expect(stats.byActivity['cycling']!.users, 1);
  });

  test('returns null on non-200 response', () async {
    when(() => client.get(any())).thenAnswer(
      (_) async => http.Response('error', 503),
    );

    final stats = await service.fetchStats('2026-07');

    expect(stats, isNull);
  });

  test('returns null on network exception', () async {
    when(() => client.get(any())).thenThrow(Exception('no network'));

    final stats = await service.fetchStats('2026-07');

    expect(stats, isNull);
  });

  test('sends the period as a query parameter', () async {
    when(() => client.get(any())).thenAnswer(
      (_) async => http.Response('error', 503),
    );

    await service.fetchStats('2026-07');

    final captured =
        verify(() => client.get(captureAny())).captured.single as Uri;
    expect(captured.queryParameters['period'], '2026-07');
  });
}
