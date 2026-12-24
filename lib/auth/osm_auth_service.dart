import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

/// What to do about walks on this phone that have no known owner.
enum OldWalks {
  /// This login is from before walks had owners, so they are this person's.
  claim,

  /// This is a newer login, perhaps a different person's, so ask them.
  ask,

  /// Already dealt with for this login.
  settled,
}

/// Handles OSM OAuth 2.0 PKCE authentication and secure token storage.
///
/// Registered at https://www.openstreetmap.org/oauth2/applications as "MOROW",
/// with redirect URI `org.morow.morow://oauth-callback`. The redirect scheme
/// is derived from the running app's own package name at runtime (not a
/// hardcoded literal) so debug builds (`org.morow.morow.debug`, via
/// `applicationIdSuffix`) get their own distinct callback scheme instead of
/// colliding with the release build's — see AndroidManifest.xml's matching
/// `android:scheme="${applicationId}"`. **The debug redirect URI
/// (`org.morow.morow.debug://oauth-callback`) must also be registered on the
/// OSM OAuth application itself** (osm.org/oauth2/applications) or the debug
/// build's token exchange will be rejected as an unregistered redirect_uri —
/// a manual step, not something this code can do.
class OsmAuthService {
  OsmAuthService({FlutterSecureStorage? storage, this._httpClient})
    : _storage = storage ?? const FlutterSecureStorage();

  /// OSM OAuth 2.0 client ID for the registered "MOROW" application.
  /// This is a public PKCE client identifier, not a secret — safe to commit.
  static const clientId = 'O4-5BM2C7wwT4Q4MaQHEEeiLidElICSF12b1Pis7qZo';

  /// Builds the OAuth redirect URI for a given Android package name, so
  /// release and debug builds (different applicationId) each get their own
  /// distinct callback scheme. Pure and unit-testable without a platform
  /// channel.
  static String redirectUriFor(String packageName) =>
      '$packageName://oauth-callback';

  static const _authorizationEndpoint =
      'https://www.openstreetmap.org/oauth2/authorize';
  static const _tokenEndpoint = 'https://www.openstreetmap.org/oauth2/token';

  /// `read_gpx` lets MOROW look at the person's own list of traces, to see
  /// whether a walk is already on OSM before sending it again.
  ///
  /// OSM refuses the whole sign-in if any of these isn't also ticked on the
  /// MOROW application's own page (osm.org/oauth2/applications).
  static const _readTracesScope = 'read_gpx';
  static const _scopes = 'read_prefs write_gpx $_readTracesScope';
  static const _storageKey = 'osm_access_token';

  /// Where the login for MOROW's own server is stored (see
  /// `MorowApiService`). Kept here so [logout] can delete it too.
  static const serverLoginKey = 'morow_jwt';

  /// Where the signed-in person's OSM account number is stored. Walks on
  /// the phone are tied to this number, so one person's walks never go to
  /// another person's account. Unlike the login itself, it stays the same
  /// each time the same person signs in.
  static const accountIdKey = 'osm_account_id';

  /// Holds an [OldWalks] name. Every sign-in writes it, so a login with no
  /// value here was made before the app had this.
  static const _oldWalksKey = 'old_walks';

  /// The permissions the stored login has. Logins from before MOROW asked
  /// for `read_gpx` have no value here.
  static const _grantedScopesKey = 'osm_scopes';

  static const _userDetailsEndpoint =
      'https://api.openstreetmap.org/api/0.6/user/details.json';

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
  final http.Client? _httpClient;

  /// Returns true if an access token is stored on this device.
  Future<bool> get isLoggedIn async {
    final token = await _storage.read(key: _storageKey);
    return token != null;
  }

  /// Whether the stored login is from before MOROW asked to read the
  /// person's traces, so they need to sign in once more. The login still
  /// works for everything else until they do.
  Future<bool> get needsNewPermission async {
    if (!await isLoggedIn) return false;
    final granted = await _storage.read(key: _grantedScopesKey) ?? '';
    return !granted.split(' ').contains(_readTracesScope);
  }

  /// Returns the stored OSM access token, or null if the user is not signed in.
  Future<String?> get accessToken => _storage.read(key: _storageKey);

  /// Returns the signed-in person's OSM account number, or null if nobody
  /// is signed in or OSM can't be reached.
  ///
  /// If the number isn't stored yet (someone who signed in before this
  /// was added), it is asked from OSM once and saved.
  Future<int?> get accountId async {
    final stored = int.tryParse(await _storage.read(key: accountIdKey) ?? '');
    if (stored != null) return stored;
    final token = await accessToken;
    if (token == null) return null;
    final fetched = await _fetchAccountId(token);
    // Someone may have logged out, or signed in as another person, while
    // OSM was answering: the number is then not theirs.
    if (await accessToken != token) return null;
    if (fetched != null) {
      await _storage.write(key: accountIdKey, value: '$fetched');
    }
    return fetched;
  }

  /// Like [accountId], but never asks OSM: null if the number isn't stored
  /// yet. For saving a walk, which mustn't wait for the network.
  Future<int?> get storedAccountId async {
    if (await accessToken == null) return null;
    return int.tryParse(await _storage.read(key: accountIdKey) ?? '');
  }

  /// What to do about walks with no known owner, for the current login.
  Future<OldWalks> get oldWalks async {
    final stored = await _storage.read(key: _oldWalksKey);
    return OldWalks.values.asNameMap()[stored] ?? OldWalks.claim;
  }

  /// Whether walks with no known owner are the signed-in person's, though
  /// not yet marked as theirs (OSM couldn't be reached to ask who they are).
  Future<bool> get ownsOldWalks async =>
      await isLoggedIn && await oldWalks == OldWalks.claim;

  /// Walks with no known owner have been dealt with, until the next sign-in.
  Future<void> markOldWalksSettled() =>
      _storage.write(key: _oldWalksKey, value: OldWalks.settled.name);

  /// Opens the OSM OAuth 2.0 browser flow and stores the resulting token.
  Future<void> login() async {
    final packageName = (await PackageInfo.fromPlatform()).packageName;
    final redirectUri = redirectUriFor(packageName);

    final verifier = _codeVerifier();
    final challenge = _codeChallenge(verifier);

    final authUri = Uri.parse(_authorizationEndpoint).replace(
      queryParameters: {
        'response_type': 'code',
        'client_id': clientId,
        'redirect_uri': redirectUri,
        'scope': _scopes,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
      },
    );

    final result = await FlutterWebAuth2.authenticate(
      url: authUri.toString(),
      callbackUrlScheme: packageName,
      options: const FlutterWebAuth2Options(
        customTabsPackageOrder: _customTabsPackageOrder,
      ),
    );

    final code = Uri.parse(result).queryParameters['code'];
    if (code == null) throw Exception('No authorisation code in callback URL');

    await _exchangeCode(code, verifier, redirectUri);
  }

  /// Signs the user out of OSM and of MOROW's own server by deleting both
  /// stored logins and the details stored with them.
  Future<void> logout() async {
    await _storage.delete(key: _storageKey);
    await _storage.delete(key: serverLoginKey);
    await _storage.delete(key: accountIdKey);
    await _storage.delete(key: _grantedScopesKey);
  }

  /// Asks OSM whose login [token] is. Returns null on any failure: the
  /// caller tries again next time [accountId] is read.
  Future<int?> _fetchAccountId(String token) async {
    final client = _httpClient ?? http.Client();
    try {
      final response = await client
          .get(
            Uri.parse(_userDetailsEndpoint),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body);
      if (body is! Map<String, dynamic>) return null;
      final user = body['user'];
      if (user is! Map<String, dynamic>) return null;
      final id = user['id'];
      return id is int ? id : null;
    } on Exception {
      return null;
    } finally {
      if (_httpClient == null) client.close();
    }
  }

  Future<void> _exchangeCode(
    String code,
    String verifier,
    String redirectUri,
  ) async {
    final response = await http.post(
      Uri.parse(_tokenEndpoint),
      body: {
        'grant_type': 'authorization_code',
        'client_id': clientId,
        'redirect_uri': redirectUri,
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

    // OAuth lets the server leave this out when it grants what was asked for.
    final granted = body['scope'];
    await saveLogin(token, scopes: granted is String ? granted : _scopes);
    // If OSM can't be reached now, [accountId] asks again later.
    await accountId;
  }

  /// Stores a new login. It may be a different person's, so the old account
  /// number is forgotten, and walks with no owner aren't assumed to be
  /// theirs. The login goes after those: if the app is killed part-way, it
  /// can't be left next to the previous person's details. Its permissions go
  /// last, so an older login can't be taken to have the new ones.
  @visibleForTesting
  Future<void> saveLogin(String token, {String scopes = _scopes}) async {
    await _storage.write(key: _oldWalksKey, value: OldWalks.ask.name);
    await _storage.delete(key: accountIdKey);
    await _storage.delete(key: _grantedScopesKey);
    await _storage.write(key: _storageKey, value: token);
    await _storage.write(key: _grantedScopesKey, value: scopes);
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
