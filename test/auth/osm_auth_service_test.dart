import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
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
  });
}
