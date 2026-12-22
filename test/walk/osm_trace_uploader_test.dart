import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/osm_trace_uploader.dart';
import 'package:morow/walk/walk.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockOsmAuthService extends Mock implements OsmAuthService {}

class MockHttpClient extends Mock implements http.Client {}

http.StreamedResponse _response(int statusCode, {String body = '123456'}) =>
    http.StreamedResponse(Stream.value(utf8.encode(body)), statusCode);

Walk _walk({
  int pointCount = 2,
  ActivityType activityType = ActivityType.walker,
}) => Walk(
  id: '1',
  activityType: activityType,
  startedAt: DateTime.utc(2026, 5, 28, 10),
  endedAt: DateTime.utc(2026, 5, 28, 11),
  points: List.generate(
    pointCount,
    (i) => WalkPoint(
      position: LatLng(51.5 + i * 0.001, -0.1),
      timestamp: DateTime.utc(2026, 5, 28, 10, i),
    ),
  ),
);

void main() {
  late MockOsmAuthService authService;
  late MockHttpClient client;
  late OsmApiTraceUploader uploader;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    authService = MockOsmAuthService();
    client = MockHttpClient();
    uploader = OsmApiTraceUploader(authService: authService, client: client);
  });

  setUpAll(() {
    registerFallbackValue(
      http.Request('POST', Uri.parse('https://example.com')),
    );
  });

  test(
    'returns null and does not send request when fewer than 2 points',
    () async {
      final result = await uploader.uploadTrace(
        _walk(pointCount: 1),
        trigger: 'test',
      );
      expect(result, isNull);
      verifyNever(() => client.send(any()));
    },
  );

  test('returns null and does not send request when no points', () async {
    final result = await uploader.uploadTrace(
      _walk(pointCount: 0),
      trigger: 'test',
    );
    expect(result, isNull);
    verifyNever(() => client.send(any()));
  });

  test(
    'returns null and does not send request when no access token',
    () async {
      when(() => authService.accessToken).thenAnswer((_) async => null);
      final result = await uploader.uploadTrace(_walk(), trigger: 'test');
      expect(result, isNull);
      verifyNever(() => client.send(any()));
    },
  );

  test('sends POST to OSM Traces API endpoint', () async {
    when(() => authService.accessToken).thenAnswer((_) async => 'tok');
    when(() => client.send(any())).thenAnswer((_) async => _response(200));

    await uploader.uploadTrace(_walk(), trigger: 'test');

    final captured = verify(() => client.send(captureAny())).captured;
    final request = captured.first as http.MultipartRequest;
    expect(request.method, 'POST');
    expect(
      request.url.toString(),
      'https://api.openstreetmap.org/api/0.6/gpx/create',
    );
  });

  test('sends Bearer token in Authorization header', () async {
    when(() => authService.accessToken).thenAnswer((_) async => 'mytoken');
    when(() => client.send(any())).thenAnswer((_) async => _response(200));

    await uploader.uploadTrace(_walk(), trigger: 'test');

    final captured = verify(() => client.send(captureAny())).captured;
    final request = captured.first as http.MultipartRequest;
    expect(request.headers['Authorization'], 'Bearer mytoken');
  });

  test('sets visibility to trackable', () async {
    when(() => authService.accessToken).thenAnswer((_) async => 'tok');
    when(() => client.send(any())).thenAnswer((_) async => _response(200));

    await uploader.uploadTrace(_walk(), trigger: 'test');

    final captured = verify(() => client.send(captureAny())).captured;
    final request = captured.first as http.MultipartRequest;
    expect(request.fields['visibility'], 'trackable');
  });

  test('description includes date from walk startedAt', () async {
    when(() => authService.accessToken).thenAnswer((_) async => 'tok');
    when(() => client.send(any())).thenAnswer((_) async => _response(200));

    await uploader.uploadTrace(_walk(), trigger: 'test');

    final captured = verify(() => client.send(captureAny())).captured;
    final request = captured.first as http.MultipartRequest;
    expect(request.fields['description'], contains('2026'));
    expect(request.fields['description'], contains('MOROW walk'));
  });

  test(
    'description uses the walk activity type, not always "walk"',
    () async {
      when(() => authService.accessToken).thenAnswer((_) async => 'tok');
      when(
        () => client.send(any()),
      ).thenAnswer((_) async => _response(200));

      await uploader.uploadTrace(
        _walk(activityType: ActivityType.fourByFour),
        trigger: 'test',
      );

      final captured = verify(() => client.send(captureAny())).captured;
      final request = captured.first as http.MultipartRequest;
      expect(request.fields['description'], contains('MOROW drive'));
    },
  );

  test('tags field includes morow attribution and activity type', () async {
    when(() => authService.accessToken).thenAnswer((_) async => 'tok');
    when(() => client.send(any())).thenAnswer((_) async => _response(200));

    await uploader.uploadTrace(_walk(), trigger: 'test');

    final captured = verify(() => client.send(captureAny())).captured;
    final request = captured.first as http.MultipartRequest;
    expect(request.fields['tags'], contains('morow'));
    expect(request.fields['tags'], contains(ActivityType.walker.prefsValue));
  });

  test('tags field marks the trace with its walk ID', () async {
    when(() => authService.accessToken).thenAnswer((_) async => 'tok');
    when(() => client.send(any())).thenAnswer((_) async => _response(200));

    await uploader.uploadTrace(_walk(), trigger: 'test');

    final captured = verify(() => client.send(captureAny())).captured;
    final request = captured.first as http.MultipartRequest;
    final tags = request.fields['tags']!.split(',');
    expect(tags, contains('morow-walk-1'));
    expect(tags, contains(osmWalkTag('1')));
  });

  test('includes GPX file part named file', () async {
    when(() => authService.accessToken).thenAnswer((_) async => 'tok');
    when(() => client.send(any())).thenAnswer((_) async => _response(200));

    await uploader.uploadTrace(_walk(), trigger: 'test');

    final captured = verify(() => client.send(captureAny())).captured;
    final request = captured.first as http.MultipartRequest;
    expect(request.files, hasLength(1));
    expect(request.files.first.field, 'file');
    expect(request.files.first.filename, 'trace.gpx');
  });

  test('returns the OSM trace ID parsed from the response body', () async {
    when(() => authService.accessToken).thenAnswer((_) async => 'tok');
    when(
      () => client.send(any()),
    ).thenAnswer((_) async => _response(200, body: '98765'));

    expect(await uploader.uploadTrace(_walk(), trigger: 'test'), 98765);
  });

  test(
    'returns null when the 200 response body is not a parseable trace ID '
    '(evidence of success is required, not just the status code)',
    () async {
      when(() => authService.accessToken).thenAnswer((_) async => 'tok');
      when(
        () => client.send(any()),
      ).thenAnswer((_) async => _response(200, body: 'not-a-number'));

      expect(await uploader.uploadTrace(_walk(), trigger: 'test'), isNull);
    },
  );

  test('returns null on network error', () async {
    when(() => authService.accessToken).thenAnswer((_) async => 'tok');
    when(() => client.send(any())).thenThrow(Exception('network failure'));

    expect(await uploader.uploadTrace(_walk(), trigger: 'test'), isNull);
  });

  test('returns null on non-200 response', () async {
    when(() => authService.accessToken).thenAnswer((_) async => 'tok');
    when(() => client.send(any())).thenAnswer((_) async => _response(500));

    expect(await uploader.uploadTrace(_walk(), trigger: 'test'), isNull);
  });

  group('upload diagnostics', () {
    // The diagnostic write is fire-and-forget (unawaited) so a real upload
    // isn't slowed down by it — flush the event queue before reading it
    // back, matching the pattern used elsewhere for other unawaited writes.
    Future<void> flush() => Future<void>.delayed(Duration.zero);

    test('records a success entry with the walk id and a duration', () async {
      when(() => authService.accessToken).thenAnswer((_) async => 'tok');
      when(
        () => client.send(any()),
      ).thenAnswer((_) async => _response(200, body: '42'));

      final walk = _walk();
      await uploader.uploadTrace(walk, trigger: 'test');
      await flush();

      final entries = await readUploadDiagnostics();
      expect(entries, hasLength(1));
      expect(entries.single.walkId, walk.id);
      expect(entries.single.outcome, 'success');
      expect(entries.single.durationMs, greaterThanOrEqualTo(0));
    });

    test('records the trigger the caller passed in', () async {
      when(() => authService.accessToken).thenAnswer((_) async => 'tok');
      when(
        () => client.send(any()),
      ).thenAnswer((_) async => _response(200, body: '42'));

      await uploader.uploadTrace(_walk(), trigger: 'drive_stop');
      await flush();

      expect((await readUploadDiagnostics()).single.trigger, 'drive_stop');
    });

    test('records network_exception on a thrown exception', () async {
      when(() => authService.accessToken).thenAnswer((_) async => 'tok');
      when(() => client.send(any())).thenThrow(Exception('network failure'));

      await uploader.uploadTrace(_walk(), trigger: 'test');
      await flush();

      final entries = await readUploadDiagnostics();
      expect(entries.single.outcome, 'network_exception');
    });

    test('records http_error on a non-200 response', () async {
      when(() => authService.accessToken).thenAnswer((_) async => 'tok');
      when(() => client.send(any())).thenAnswer((_) async => _response(500));

      await uploader.uploadTrace(_walk(), trigger: 'test');
      await flush();

      final entries = await readUploadDiagnostics();
      expect(entries.single.outcome, 'http_error');
    });

    test('records unparseable on a 200 with a non-numeric body', () async {
      when(() => authService.accessToken).thenAnswer((_) async => 'tok');
      when(
        () => client.send(any()),
      ).thenAnswer((_) async => _response(200, body: 'not-a-number'));

      await uploader.uploadTrace(_walk(), trigger: 'test');
      await flush();

      final entries = await readUploadDiagnostics();
      expect(entries.single.outcome, 'unparseable');
    });

    test('does not record anything when there are too few points', () async {
      await uploader.uploadTrace(_walk(pointCount: 1), trigger: 'test');
      await flush();

      expect(await readUploadDiagnostics(), isEmpty);
    });

    test(
      'reading a pre-2026-09-19 log entry with no trigger key defaults to '
      "'unknown' rather than crashing",
      () async {
        final legacy = <String, dynamic>{
          'walkId': '1',
          'timestamp': DateTime.utc(2026, 9).toIso8601String(),
          'durationMs': 500,
          'outcome': 'success',
        };
        final entry = UploadDiagnostic.fromJson(legacy);
        expect(entry.trigger, 'unknown');
      },
    );

    test('keeps only the most recent 20 entries', () async {
      when(() => authService.accessToken).thenAnswer((_) async => 'tok');
      when(
        () => client.send(any()),
      ).thenAnswer((_) async => _response(200, body: '1'));

      for (var i = 0; i < 25; i++) {
        await uploader.uploadTrace(_walk(), trigger: 'test');
        await flush();
      }

      expect(await readUploadDiagnostics(), hasLength(20));
    });
  });
}
