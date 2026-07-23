import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;

/// Handles OSM OAuth 2.0 PKCE authentication and secure token storage.
///
/// Registered at https://www.openstreetmap.org/oauth2/applications as "MOROW",
/// with redirect URI `org.morow.morow://oauth-callback`.
class OsmAuthService {
  OsmAuthService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  /// OSM OAuth 2.0 client ID for the registered "MOROW" application.
  /// This is a public PKCE client identifier, not a secret — safe to commit.
  static const clientId = 'O4-5BM2C7wwT4Q4MaQHEEeiLidElICSF12b1Pis7qZo';

  static const _redirectUri = 'org.morow.morow://oauth-callback';
  static const _authorizationEndpoint =
      'https://www.openstreetmap.org/oauth2/authorize';
  static const _tokenEndpoint = 'https://www.openstreetmap.org/oauth2/token';
  static const _scopes = 'read_prefs write_gpx';
  static const _storageKey = 'osm_access_token';

  // Without this, flutter_web_auth_2 opens whatever the OS default browser
  // is, and on devices where that's Firefox the callback never returns to
  // the app (same bug PillarPoint hit with T:UK sign-in — see
  // tuk_auth_service.dart). Preferring Chrome/Edge avoids it.
  static const _customTabsPackageOrder = [
    'com.android.chrome',
    'com.chrome.beta',
    'com.chrome.dev',
    'com.microsoft.emmx',
    'org.mozilla.firefox',
    'com.sec.android.app.sbrowser',
  ];

  final FlutterSecureStorage _storage;

  /// Returns true if an access token is stored on this device.
  Future<bool> get isLoggedIn async {
    final token = await _storage.read(key: _storageKey);
    return token != null;
  }

  /// Returns the stored OSM access token, or null if the user is not signed in.
  Future<String?> get accessToken => _storage.read(key: _storageKey);

  /// Opens the OSM OAuth 2.0 browser flow and stores the resulting token.
  Future<void> login() async {
    final verifier = _codeVerifier();
    final challenge = _codeChallenge(verifier);

    final authUri = Uri.parse(_authorizationEndpoint).replace(
      queryParameters: {
        'response_type': 'code',
        'client_id': clientId,
        'redirect_uri': _redirectUri,
        'scope': _scopes,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
      },
    );

    final result = await FlutterWebAuth2.authenticate(
      url: authUri.toString(),
      callbackUrlScheme: 'org.morow.morow',
      options: const FlutterWebAuth2Options(
        customTabsPackageOrder: _customTabsPackageOrder,
      ),
    );

    final code = Uri.parse(result).queryParameters['code'];
    if (code == null) throw Exception('No authorisation code in callback URL');

    await _exchangeCode(code, verifier);
  }

  /// Deletes the stored access token, effectively signing the user out.
  Future<void> logout() => _storage.delete(key: _storageKey);

  Future<void> _exchangeCode(String code, String verifier) async {
    final response = await http.post(
      Uri.parse(_tokenEndpoint),
      body: {
        'grant_type': 'authorization_code',
        'client_id': clientId,
        'redirect_uri': _redirectUri,
        'code': code,
        'code_verifier': verifier,
      },
    );

    if (response.statusCode != 200) {
      throw Exception('Token exchange failed (HTTP ${response.statusCode})');
    }

    final body = jsonDecode(response.body);
    if (body is! Map<String, dynamic>) {
      throw Exception('Unexpected token response format');
    }
    final token = body['access_token'];
    if (token is! String) throw Exception('Missing access_token in response');

    await _storage.write(key: _storageKey, value: token);
  }

  static String _codeVerifier() {
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  static String _codeChallenge(String verifier) {
    final digest = sha256.convert(utf8.encode(verifier));
    return base64Url.encode(digest.bytes).replaceAll('=', '');
  }
}
