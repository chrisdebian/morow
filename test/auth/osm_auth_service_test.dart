import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/auth/osm_auth_service.dart';

class _MockStorage extends Mock implements FlutterSecureStorage {}

void main() {
  late _MockStorage storage;
  late OsmAuthService service;

  setUp(() {
    storage = _MockStorage();
    service = OsmAuthService(storage: storage);
  });

  group('OsmAuthService.redirectUriFor', () {
    test('derives the redirect URI from the given package name', () {
      expect(
        OsmAuthService.redirectUriFor('org.morow.morow'),
        'org.morow.morow://oauth-callback',
      );
    });

    test('release and debug package names give distinct redirect URIs', () {
      final release = OsmAuthService.redirectUriFor('org.morow.morow');
      final debug = OsmAuthService.redirectUriFor('org.morow.morow.debug');
      expect(release, isNot(equals(debug)));
      expect(debug, 'org.morow.morow.debug://oauth-callback');
    });
  });

  group('OsmAuthService', () {
    test('isLoggedIn is false when no token is stored', () async {
      when(
        () => storage.read(key: any(named: 'key')),
      ).thenAnswer((_) async => null);
      expect(await service.isLoggedIn, isFalse);
    });

    test('isLoggedIn is true when a token is stored', () async {
      when(
        () => storage.read(key: any(named: 'key')),
      ).thenAnswer((_) async => 'osm_token_abc123');
      expect(await service.isLoggedIn, isTrue);
    });

    test('accessToken returns the stored token', () async {
      when(
        () => storage.read(key: any(named: 'key')),
      ).thenAnswer((_) async => 'osm_token_abc123');
      expect(await service.accessToken, 'osm_token_abc123');
    });

    test('accessToken returns null when not logged in', () async {
      when(
        () => storage.read(key: any(named: 'key')),
      ).thenAnswer((_) async => null);
      expect(await service.accessToken, isNull);
    });

    test('logout deletes the stored token', () async {
      when(
        () => storage.delete(key: any(named: 'key')),
      ).thenAnswer((_) async {});
      await service.logout();
      verify(() => storage.delete(key: 'osm_access_token')).called(1);
    });

    test('logout deletes the MOROW server login too', () async {
      when(
        () => storage.delete(key: any(named: 'key')),
      ).thenAnswer((_) async {});
      await service.logout();
      verify(() => storage.delete(key: 'morow_jwt')).called(1);
    });

    test('logout deletes the stored account number too', () async {
      when(
        () => storage.delete(key: any(named: 'key')),
      ).thenAnswer((_) async {});
      await service.logout();
      verify(() => storage.delete(key: 'osm_account_id')).called(1);
    });
  });

  group('OsmAuthService.accountId', () {
    var requests = 0;
    String? authHeader;

    OsmAuthService serviceAnswering(int status, String body) {
      requests = 0;
      authHeader = null;
      return OsmAuthService(
        storage: storage,
        httpClient: MockClient((request) async {
          requests++;
          authHeader = request.headers['Authorization'];
          return http.Response(body, status);
        }),
      );
    }

    void stubStorage({String? token, String? accountId}) {
      when(
        () => storage.read(key: 'osm_access_token'),
      ).thenAnswer((_) async => token);
      when(
        () => storage.read(key: 'osm_account_id'),
      ).thenAnswer((_) async => accountId);
      when(
        () => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenAnswer((_) async {});
    }

    test('returns the stored number without asking OSM', () async {
      stubStorage(token: 'tok', accountId: '4242');
      final s = serviceAnswering(500, '');
      expect(await s.accountId, 4242);
      expect(requests, 0);
    });

    test('returns null and asks nobody when not signed in', () async {
      stubStorage();
      final s = serviceAnswering(200, '{"user":{"id":1}}');
      expect(await s.accountId, isNull);
      expect(requests, 0);
    });

    test('asks OSM when no number is stored, then saves it', () async {
      stubStorage(token: 'tok');
      final s = serviceAnswering(
        200,
        '{"user":{"id":98765,"display_name":"A"}}',
      );
      expect(await s.accountId, 98765);
      expect(authHeader, 'Bearer tok');
      verify(
        () => storage.write(key: 'osm_account_id', value: '98765'),
      ).called(1);
    });

    test('returns null and saves nothing when OSM refuses', () async {
      stubStorage(token: 'tok');
      final s = serviceAnswering(401, '');
      expect(await s.accountId, isNull);
      verifyNever(
        () => storage.write(
          key: 'osm_account_id',
          value: any(named: 'value'),
        ),
      );
    });

    test('returns null when OSM answers with something unexpected', () async {
      stubStorage(token: 'tok');
      for (final body in [
        'not json',
        '[]',
        '{"user":{}}',
        '{"user":{"id":"7"}}',
      ]) {
        final s = serviceAnswering(200, body);
        expect(await s.accountId, isNull, reason: body);
      }
    });

    test('returns null when OSM cannot be reached', () async {
      stubStorage(token: 'tok');
      final s = OsmAuthService(
        storage: storage,
        httpClient: MockClient(
          (_) async => throw http.ClientException('offline'),
        ),
      );
      expect(await s.accountId, isNull);
    });

    test('drops the answer if the person logged out while OSM was '
        'answering', () async {
      stubStorage(token: 'tok');
      final s = OsmAuthService(
        storage: storage,
        httpClient: MockClient((_) async {
          stubStorage();
          return http.Response('{"user":{"id":98765}}', 200);
        }),
      );
      expect(await s.accountId, isNull);
      verifyNever(
        () => storage.write(
          key: 'osm_account_id',
          value: any(named: 'value'),
        ),
      );
    });

    test('storedAccountId never asks OSM', () async {
      final s = serviceAnswering(200, '{"user":{"id":1}}');
      stubStorage(token: 'tok');
      expect(await s.storedAccountId, isNull);
      stubStorage(token: 'tok', accountId: '4242');
      expect(await s.storedAccountId, 4242);
      stubStorage(accountId: '4242');
      expect(await s.storedAccountId, isNull, reason: 'signed out');
      expect(requests, 0);
    });
  });

  group('OsmAuthService.oldWalks', () {
    late Map<String, String> stored;

    setUp(() {
      stored = {};
      when(() => storage.read(key: any(named: 'key'))).thenAnswer(
        (i) async => stored[i.namedArguments[#key]],
      );
      when(
        () => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenAnswer((i) async {
        stored[i.namedArguments[#key] as String] =
            i.namedArguments[#value] as String;
      });
      when(() => storage.delete(key: any(named: 'key'))).thenAnswer(
        (i) async => stored.remove(i.namedArguments[#key]),
      );
    });

    test('a login from before the update claims them', () async {
      stored['osm_access_token'] = 'tok';
      expect(await service.oldWalks, OldWalks.claim);
      expect(await service.ownsOldWalks, isTrue);
      await service.markOldWalksSettled();
      expect(await service.oldWalks, OldWalks.settled);
    });

    test('every new sign-in asks, even after logging out before the old '
        'walks were claimed', () async {
      stored['osm_access_token'] = 'tok';
      stored['osm_account_id'] = '7';
      await service.logout();
      expect(await service.ownsOldWalks, isFalse, reason: 'signed out');
      await service.saveLogin('tok2');
      expect(await service.oldWalks, OldWalks.ask);
      expect(await service.ownsOldWalks, isFalse);
      expect(stored['osm_access_token'], 'tok2');
      expect(stored, isNot(contains('osm_account_id')));

      await service.markOldWalksSettled();
      await service.logout();
      await service.saveLogin('tok3');
      expect(await service.oldWalks, OldWalks.ask);
    });

    test('a login from before the update needs the new permission', () async {
      expect(await service.needsNewPermission, isFalse, reason: 'signed out');
      stored['osm_access_token'] = 'tok';
      expect(await service.needsNewPermission, isTrue);
    });

    test('a new sign-in has it, and logging out forgets that', () async {
      stored['osm_access_token'] = 'tok';
      await service.saveLogin('tok2');
      expect(await service.needsNewPermission, isFalse);
      await service.logout();
      expect(stored, isNot(contains('osm_scopes')));
    });

    test('goes by what OSM granted', () async {
      await service.saveLogin('tok', scopes: 'read_prefs write_gpx');
      expect(await service.needsNewPermission, isTrue);
      await service.saveLogin('tok', scopes: 'read_gpx read_prefs write_gpx');
      expect(await service.needsNewPermission, isFalse);
    });

    test('the login is stored before its permissions', () async {
      // If the app is killed in between, they are asked again. The other way
      // round, the old login would wrongly be taken to have them.
      await service.saveLogin('tok');
      expect(stored.keys.toList(), [
        'old_walks',
        'osm_access_token',
        'osm_scopes',
      ]);
    });
  });
}
