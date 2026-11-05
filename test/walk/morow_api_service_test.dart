import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/prow/prow_designation.dart';
import 'package:morow/walk/morow_api_service.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/way_matcher.dart';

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

  group('deleteWalk', () {
    Future<bool> deleteWithStatus(int status) async {
      when(
        () => storage.read(key: 'morow_jwt'),
      ).thenAnswer((_) async => 'jwt');
      when(
        () => client.delete(any(), headers: any(named: 'headers')),
      ).thenAnswer((_) async => http.Response('', status));
      return service.deleteWalk('walk-1');
    }

    test('204 means deleted', () async {
      expect(await deleteWithStatus(204), isTrue);
      final uri =
          verify(
                () => client.delete(
                  captureAny(),
                  headers: any(named: 'headers'),
                ),
              ).captured.single
              as Uri;
      expect(uri.path, '/api/v1/walks/walk-1');
    });

    test('404 means nothing left to retry', () async {
      expect(await deleteWithStatus(404), isTrue);
    });

    test('a server error is retried later', () async {
      expect(await deleteWithStatus(500), isFalse);
    });

    test('405 from a server not yet updated is retried later', () async {
      expect(await deleteWithStatus(405), isFalse);
    });

    test('no signal is retried later', () async {
      when(
        () => storage.read(key: 'morow_jwt'),
      ).thenAnswer((_) async => 'jwt');
      when(
        () => client.delete(any(), headers: any(named: 'headers')),
      ).thenThrow(const SocketException('no signal'));
      expect(await service.deleteWalk('walk-1'), isFalse);
    });

    test('401 clears the stored token and is retried later', () async {
      when(() => storage.delete(key: 'morow_jwt')).thenAnswer((_) async {});
      expect(await deleteWithStatus(401), isFalse);
      verify(() => storage.delete(key: 'morow_jwt')).called(1);
    });
  });

  group('submitWalk', () {
    final walk = Walk(
      id: 'walk-1',
      activityType: ActivityType.walker,
      startedAt: DateTime.utc(2026, 7, 11, 10),
      endedAt: DateTime.utc(2026, 7, 11, 11),
    );
    final matches = [
      const WayMatch(
        osmWayId: 42,
        distanceM: 500,
        designation: ProwDesignation.publicFootpath,
      ),
    ];

    test('returns true without a request when matches is empty', () async {
      final result = await service.submitWalk(walk, const []);
      expect(result, isTrue);
      verifyNever(
        () => client.post(any(), headers: any(named: 'headers')),
      );
    });

    test('returns false when user is not logged in', () async {
      when(() => authService.accessToken).thenAnswer((_) async => null);

      final result = await service.submitWalk(walk, matches);
      expect(result, isFalse);
    });

    test('posts the walk and returns true on 201', () async {
      when(
        () => storage.read(key: 'morow_jwt'),
      ).thenAnswer((_) async => 'cached-jwt');
      when(
        () => client.post(
          Uri.parse('$_baseUrl/api/v1/walks'),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => http.Response('{}', 201));

      final result = await service.submitWalk(walk, matches);

      expect(result, isTrue);
      final captured =
          verify(
                () => client.post(
                  Uri.parse('$_baseUrl/api/v1/walks'),
                  headers: any(named: 'headers'),
                  body: captureAny(named: 'body'),
                ),
              ).captured.single
              as String;
      final body = jsonDecode(captured) as Map<String, dynamic>;
      expect(body['walk_id'], 'walk-1');
      expect(body['activity'], 'walking');
      expect(body['distance_m'], 0);
      final ways = body['ways'] as List<dynamic>;
      expect(ways, hasLength(1));
      expect((ways.single as Map<String, dynamic>)['osm_way_id'], 42);
      expect(
        (ways.single as Map<String, dynamic>)['designation'],
        'public_footpath',
      );
    });

    test('returns false and clears JWT on 401', () async {
      when(
        () => storage.read(key: 'morow_jwt'),
      ).thenAnswer((_) async => 'expired-jwt');
      when(
        () => client.post(
          Uri.parse('$_baseUrl/api/v1/walks'),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => http.Response('Unauthorised', 401));

      final result = await service.submitWalk(walk, matches);

      expect(result, isFalse);
      verify(() => storage.delete(key: 'morow_jwt')).called(1);
    });

    test('returns false on non-201 response', () async {
      when(
        () => storage.read(key: 'morow_jwt'),
      ).thenAnswer((_) async => 'cached-jwt');
      when(
        () => client.post(
          Uri.parse('$_baseUrl/api/v1/walks'),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => http.Response('error', 500));

      final result = await service.submitWalk(walk, matches);
      expect(result, isFalse);
    });

    test('returns false on network exception', () async {
      when(
        () => storage.read(key: 'morow_jwt'),
      ).thenAnswer((_) async => 'cached-jwt');
      when(
        () => client.post(
          Uri.parse('$_baseUrl/api/v1/walks'),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenThrow(Exception('no network'));

      final result = await service.submitWalk(walk, matches);
      expect(result, isFalse);
    });
  });
}
