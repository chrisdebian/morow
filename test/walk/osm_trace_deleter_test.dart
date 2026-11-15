import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/walk/osm_trace_deleter.dart';

class _MockOsmAuthService extends Mock implements OsmAuthService {}

class _MockHttpClient extends Mock implements http.Client {}

http.StreamedResponse _response(int statusCode) =>
    http.StreamedResponse(const Stream.empty(), statusCode);

void main() {
  late _MockOsmAuthService authService;
  late _MockHttpClient client;
  late OsmApiTraceDeleter deleter;

  setUpAll(() {
    registerFallbackValue(
      http.Request('DELETE', Uri.parse('https://example.com')),
    );
  });

  setUp(() {
    authService = _MockOsmAuthService();
    client = _MockHttpClient();
    deleter = OsmApiTraceDeleter(authService: authService, client: client);
    when(() => authService.accessToken).thenAnswer((_) async => 'token');
  });

  test('sends DELETE for the trace with the bearer token', () async {
    when(() => client.send(any())).thenAnswer((_) async => _response(200));

    expect(await deleter.deleteTrace(4242), isTrue);

    final request =
        verify(() => client.send(captureAny())).captured.single
            as http.BaseRequest;
    expect(request.method, 'DELETE');
    expect(
      request.url.toString(),
      'https://api.openstreetmap.org/api/0.6/gpx/4242',
    );
    expect(request.headers['Authorization'], 'Bearer token');
  });

  test('returns false and sends nothing when not logged in', () async {
    when(() => authService.accessToken).thenAnswer((_) async => null);

    expect(await deleter.deleteTrace(1), isFalse);
    verifyNever(() => client.send(any()));
  });

  for (final code in [404, 410]) {
    test('treats $code (already gone) as removed', () async {
      when(() => client.send(any())).thenAnswer((_) async => _response(code));
      expect(await deleter.deleteTrace(1), isTrue);
    });
  }

  for (final code in [401, 403, 500]) {
    test('returns false when OSM answers $code', () async {
      when(() => client.send(any())).thenAnswer((_) async => _response(code));
      expect(await deleter.deleteTrace(1), isFalse);
    });
  }

  test('returns false when there is no connection', () async {
    when(
      () => client.send(any()),
    ).thenThrow(const SocketException('no signal'));
    expect(await deleter.deleteTrace(1), isFalse);
  });
}
