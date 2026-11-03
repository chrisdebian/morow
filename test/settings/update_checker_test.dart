import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:morow/settings/update_checker.dart';

class _MockClient extends Mock implements http.Client {}

String _release(String tag, {bool apk = true}) {
  final assets = apk ? '[{"name":"morow-${tag.substring(1)}.apk"}]' : '[]';
  return '{"tag_name":"$tag","name":"MOROW $tag","assets":$assets}';
}

String _releasesJson(String tag) => '[${_release(tag)}]';

void main() {
  late _MockClient client;
  late UpdateChecker checker;

  setUp(() {
    client = _MockClient();
    checker = UpdateChecker(client: client);
    registerFallbackValue(Uri.parse('https://example.com'));
  });

  group('UpdateChecker.checkForUpdate', () {
    test('returns new version when remote is strictly newer', () async {
      when(
        () => client.get(any()),
      ).thenAnswer((_) async => http.Response(_releasesJson('v0.5.0'), 200));

      final result = await checker.checkForUpdate('0.4.1');
      expect(result, '0.5.0');
    });

    test('returns null when already on latest', () async {
      when(
        () => client.get(any()),
      ).thenAnswer((_) async => http.Response(_releasesJson('v0.4.1'), 200));

      final result = await checker.checkForUpdate('0.4.1');
      expect(result, isNull);
    });

    test('returns null when local version is ahead', () async {
      when(
        () => client.get(any()),
      ).thenAnswer((_) async => http.Response(_releasesJson('v0.4.0'), 200));

      final result = await checker.checkForUpdate('0.4.1');
      expect(result, isNull);
    });

    test('returns null on non-200 response', () async {
      when(
        () => client.get(any()),
      ).thenAnswer((_) async => http.Response('', 500));

      final result = await checker.checkForUpdate('0.4.1');
      expect(result, isNull);
    });

    test('returns null when releases list is empty', () async {
      when(
        () => client.get(any()),
      ).thenAnswer((_) async => http.Response('[]', 200));

      final result = await checker.checkForUpdate('0.4.1');
      expect(result, isNull);
    });

    test('returns null when request throws', () async {
      when(
        () => client.get(any()),
      ).thenThrow(Exception('network error'));

      final result = await checker.checkForUpdate('0.4.1');
      expect(result, isNull);
    });

    test('skips the newest release when it has no APK yet', () async {
      final body = '[${_release('v0.6.0', apk: false)},${_release('v0.5.0')}]';
      when(
        () => client.get(any()),
      ).thenAnswer((_) async => http.Response(body, 200));

      final result = await checker.checkForUpdate('0.4.1');
      expect(result, '0.5.0');
    });

    test('returns null when no release has an APK', () async {
      final body = '[${_release('v0.6.0', apk: false)}]';
      when(
        () => client.get(any()),
      ).thenAnswer((_) async => http.Response(body, 200));

      final result = await checker.checkForUpdate('0.4.1');
      expect(result, isNull);
    });

    test('ignores draft releases', () async {
      const body =
          '[{"tag_name":"v0.6.0","draft":true,'
          '"assets":[{"name":"morow-0.6.0.apk"}]}]';
      when(
        () => client.get(any()),
      ).thenAnswer((_) async => http.Response(body, 200));

      final result = await checker.checkForUpdate('0.4.1');
      expect(result, isNull);
    });

    test('detects minor version bump', () async {
      when(
        () => client.get(any()),
      ).thenAnswer((_) async => http.Response(_releasesJson('v0.4.2'), 200));

      final result = await checker.checkForUpdate('0.4.1');
      expect(result, '0.4.2');
    });

    test('detects major version bump', () async {
      when(
        () => client.get(any()),
      ).thenAnswer((_) async => http.Response(_releasesJson('v1.0.0'), 200));

      final result = await checker.checkForUpdate('0.4.1');
      expect(result, '1.0.0');
    });
  });
}
