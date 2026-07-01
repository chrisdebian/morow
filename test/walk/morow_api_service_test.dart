import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/walk/morow_api_service.dart';

class MockHttpClient extends Mock implements http.Client {}

class MockOsmAuthService extends Mock implements OsmAuthService {}

class MockFlutterSecureStorage extends Mock implements FlutterSecureStorage {}

const _baseUrl = 'http://localhost:8000';

void main() {
  late MockHttpClient client;
  late MockOsmAuthService authService;
  late MockFlutterSecureStorage storage;
  late MorowApiService service;

  setUpAll(() {
    registerFallbackValue(Uri.parse('https://example.com'));
  });

  setUp(() {
    client = MockHttpClient();
    authService = MockOsmAuthService();
    storage = MockFlutterSecureStorage();
    service = MorowApiService(
      authService: authService,
      storage: storage,
      client: client,
      baseUrl: _baseUrl,
    );

    when(
      () => storage.read(key: any(named: 'key')),
    ).thenAnswer((_) async => null);
    when(
      () => storage.write(
        key: any(named: 'key'),
        value: any(named: 'value'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => storage.delete(key: any(named: 'key')),
    ).thenAnswer((_) async {});
  });

  group('fetchWalkedWayIds', () {
    test('returns empty set when user is not logged in', () async {
      when(() => authService.accessToken).thenAnswer((_) async => null);

      final ids = await service.fetchWalkedWayIds();
      expect(ids, isEmpty);
    });

    test('exchanges OSM token and returns walked way IDs', () async {
      when(() => authService.accessToken).thenAnswer((_) async => 'osm-token');
      when(
        () => client.post(
          Uri.parse('$_baseUrl/api/v1/auth/exchange'),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer(
        (_) async => http.Response(
          jsonEncode({'access_token': 'jwt-token', 'token_type': 'bearer'}),
          200,
        ),
      );
      when(
        () => client.get(
          Uri.parse('$_baseUrl/api/v1/ways/history'),
          headers: any(named: 'headers'),
        ),
      ).thenAnswer(
        (_) async => http.Response(
          jsonEncode({
            'ways': [
              {'osm_way_id': 111, 'walk_count': 1, 'tier': 'pioneer'},
              {'osm_way_id': 222, 'walk_count': 3, 'tier': 'rare'},
            ],
          }),
          200,
        ),
      );

      final ids = await service.fetchWalkedWayIds();
      expect(ids, {111, 222});
    });

    test('returns empty set on auth exchange failure', () async {
      when(() => authService.accessToken).thenAnswer((_) async => 'osm-token');
      when(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => http.Response('error', 500));

      final ids = await service.fetchWalkedWayIds();
      expect(ids, isEmpty);
    });

    test('returns empty set and clears JWT on 401 from ways/history', () async {
      when(() => authService.accessToken).thenAnswer((_) async => 'osm-token');
      when(
        () => client.post(
          Uri.parse('$_baseUrl/api/v1/auth/exchange'),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer(
        (_) async => http.Response(
          jsonEncode({'access_token': 'expired-jwt', 'token_type': 'bearer'}),
          200,
        ),
      );
      when(
        () => client.get(
          Uri.parse('$_baseUrl/api/v1/ways/history'),
          headers: any(named: 'headers'),
        ),
      ).thenAnswer((_) async => http.Response('Unauthorised', 401));

      final ids = await service.fetchWalkedWayIds();
      expect(ids, isEmpty);
      verify(() => storage.delete(key: 'morow_jwt')).called(1);
    });

    test('returns empty set on network exception', () async {
      when(() => authService.accessToken).thenAnswer((_) async => 'osm-token');
      when(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenThrow(Exception('no network'));

      final ids = await service.fetchWalkedWayIds();
      expect(ids, isEmpty);
    });

    test('uses cached JWT without re-exchanging', () async {
      when(
        () => storage.read(key: 'morow_jwt'),
      ).thenAnswer((_) async => 'cached-jwt');
      when(
        () => client.get(
          Uri.parse('$_baseUrl/api/v1/ways/history'),
          headers: any(named: 'headers'),
        ),
      ).thenAnswer(
        (_) async => http.Response(
          jsonEncode({
            'ways': [
              {'osm_way_id': 42, 'walk_count': 1, 'tier': 'pioneer'},
            ],
          }),
          200,
        ),
      );

      final ids = await service.fetchWalkedWayIds();
      expect(ids, {42});
      verifyNever(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      );
    });

    test('returns empty set on non-200 from ways/history', () async {
      when(() => authService.accessToken).thenAnswer((_) async => 'osm-token');
      when(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer(
        (_) async => http.Response(
          jsonEncode({'access_token': 'jwt', 'token_type': 'bearer'}),
          200,
        ),
      );
      when(
        () => client.get(any(), headers: any(named: 'headers')),
      ).thenAnswer((_) async => http.Response('error', 503));

      final ids = await service.fetchWalkedWayIds();
      expect(ids, isEmpty);
    });
  });
}
