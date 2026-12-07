import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:morow/settings/update_checker.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockClient extends Mock implements http.Client {}

/// Built-in fallback: GitHub.
const _fallbackApi = 'https://api.github.com/repos/chrisdebian/morow/releases';
const _fallbackPage = 'https://github.com/chrisdebian/morow/releases';

/// Somewhere else the pointer file can send the app (here: Codeberg).
const _pointerApi = 'https://codeberg.org/api/v1/repos/morow/morow/releases';
const _pointerPage = 'https://codeberg.org/morow/morow/releases';

String _release(
  String tag, {
  bool draft = false,
  bool prerelease = true,
  List<String> assets = const ['morow-0.0.0.apk'],
}) => jsonEncode({
  'tag_name': tag,
  'draft': draft,
  'prerelease': prerelease,
  'assets': [
    for (final a in assets) {'name': a},
  ],
});

String _releasesJson(String tag) => '[${_release(tag)}]';

String _pointer(String api, String page) =>
    jsonEncode({'releases_api': api, 'release_page': page});

void main() {
  late _MockClient client;
  late UpdateChecker checker;

  /// Answers the pointer file with [pointer] (or an error status when null)
  /// and the releases API, whichever host it is on, with [releases].
  void stub({String? pointer, int pointerStatus = 200, String? releases}) {
    when(() => client.get(any())).thenAnswer((inv) async {
      final uri = inv.positionalArguments.first as Uri;
      if (uri.toString() == UpdateChecker.pointerUrl) {
        return pointer == null
            ? http.Response('', 404)
            : http.Response(pointer, pointerStatus);
      }
      return http.Response(releases ?? '[]', 200);
    });
  }

  Uri lastReleasesCall() {
    final calls = verify(() => client.get(captureAny())).captured;
    return calls.cast<Uri>().lastWhere(
      (u) => u.toString() != UpdateChecker.pointerUrl,
    );
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    client = _MockClient();
    checker = UpdateChecker(client: client);
    registerFallbackValue(Uri.parse('https://example.com'));
  });

  group('UpdateChecker.checkForUpdate: versions', () {
    test('returns new version when remote is strictly newer', () async {
      stub(releases: _releasesJson('v0.5.0'));
      final result = await checker.checkForUpdate('0.4.1');
      expect(result?.version, '0.5.0');
    });

    test('returns null when already on latest', () async {
      stub(releases: _releasesJson('v0.4.1'));
      expect(await checker.checkForUpdate('0.4.1'), isNull);
    });

    test('returns null when local version is ahead', () async {
      stub(releases: _releasesJson('v0.4.0'));
      expect(await checker.checkForUpdate('0.4.1'), isNull);
    });

    test('returns null on non-200 releases response', () async {
      when(() => client.get(any())).thenAnswer(
        (_) async => http.Response('', 500),
      );
      expect(await checker.checkForUpdate('0.4.1'), isNull);
    });

    test('returns null when releases list is empty', () async {
      stub(releases: '[]');
      expect(await checker.checkForUpdate('0.4.1'), isNull);
    });

    test('returns null when every request throws', () async {
      when(() => client.get(any())).thenThrow(Exception('network error'));
      expect(await checker.checkForUpdate('0.4.1'), isNull);
    });

    test('detects minor and major version bumps', () async {
      stub(releases: _releasesJson('v0.4.2'));
      expect((await checker.checkForUpdate('0.4.1'))?.version, '0.4.2');
      stub(releases: _releasesJson('v1.0.0'));
      expect((await checker.checkForUpdate('0.4.1'))?.version, '1.0.0');
    });
  });

  group('UpdateChecker.checkForUpdate: which release counts', () {
    test('pre-releases count (every 0.x release is one)', () async {
      stub(releases: '[${_release('v0.9.0')}]');
      expect((await checker.checkForUpdate('0.8.20'))?.version, '0.9.0');
    });

    test('skips drafts and releases with no APK', () async {
      stub(
        releases:
            '[${_release('v0.9.2', draft: true)},'
            '${_release('v0.9.1', assets: ['notes.txt'])},'
            '${_release('v0.9.0')}]',
      );
      expect((await checker.checkForUpdate('0.8.20'))?.version, '0.9.0');
    });

    test('returns null when no release has an APK', () async {
      stub(releases: '[${_release('v0.9.0', assets: [])}]');
      expect(await checker.checkForUpdate('0.8.20'), isNull);
    });

    test('asks for the newest 10 releases', () async {
      stub(releases: _releasesJson('v0.9.0'));
      await checker.checkForUpdate('0.8.20');
      expect(
        lastReleasesCall().toString(),
        '$_fallbackApi?limit=10&per_page=10',
      );
    });
  });

  group('UpdateChecker.checkForUpdate: pointer file', () {
    test('uses the pointer file and saves it', () async {
      stub(
        pointer: _pointer(_pointerApi, _pointerPage),
        releases: _releasesJson('v0.9.0'),
      );
      final result = await checker.checkForUpdate('0.8.20');

      expect(
        lastReleasesCall().toString(),
        '$_pointerApi?limit=10&per_page=10',
      );
      expect(result?.releasePage.toString(), '$_pointerPage/tag/v0.9.0');
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(UpdateChecker.savedPointerKey),
        contains('codeberg'),
      );
    });

    test('uses the saved pointer when the pointer file is down', () async {
      SharedPreferences.setMockInitialValues({
        UpdateChecker.savedPointerKey: _pointer(_pointerApi, _pointerPage),
      });
      stub(releases: _releasesJson('v0.9.0'));
      final result = await checker.checkForUpdate('0.8.20');

      expect(
        lastReleasesCall().toString(),
        '$_pointerApi?limit=10&per_page=10',
      );
      expect(result?.releasePage.toString(), '$_pointerPage/tag/v0.9.0');
    });

    test('falls back to GitHub with no pointer and nothing saved', () async {
      stub(releases: _releasesJson('v0.9.0'));
      final result = await checker.checkForUpdate('0.8.20');

      expect(
        lastReleasesCall().toString(),
        '$_fallbackApi?limit=10&per_page=10',
      );
      expect(
        result?.releasePage.toString(),
        '$_fallbackPage/tag/v0.9.0',
      );
    });

    test('ignores a pointer with a non-https address', () async {
      stub(
        pointer: _pointer('http://evil.example/api', _pointerPage),
        releases: _releasesJson('v0.9.0'),
      );
      await checker.checkForUpdate('0.8.20');
      expect(
        lastReleasesCall().toString(),
        '$_fallbackApi?limit=10&per_page=10',
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(UpdateChecker.savedPointerKey), isNull);
    });

    test('ignores a pointer that is not valid JSON', () async {
      stub(pointer: 'not json', releases: _releasesJson('v0.9.0'));
      await checker.checkForUpdate('0.8.20');
      expect(
        lastReleasesCall().toString(),
        '$_fallbackApi?limit=10&per_page=10',
      );
    });

    test('ignores a pointer with a missing key', () async {
      stub(
        pointer: jsonEncode({'releases_api': _pointerApi}),
        releases: _releasesJson('v0.9.0'),
      );
      await checker.checkForUpdate('0.8.20');
      expect(
        lastReleasesCall().toString(),
        '$_fallbackApi?limit=10&per_page=10',
      );
    });

    test('a failed pointer read does not overwrite the saved copy', () async {
      SharedPreferences.setMockInitialValues({
        UpdateChecker.savedPointerKey: _pointer(_pointerApi, _pointerPage),
      });
      stub(pointerStatus: 503, pointer: '', releases: '[]');
      await checker.checkForUpdate('0.8.20');
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(UpdateChecker.savedPointerKey),
        contains('codeberg'),
      );
    });
  });
}
