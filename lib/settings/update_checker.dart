import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// A newer release that the user can be told about.
class UpdateInfo {
  const UpdateInfo({required this.version, required this.releasePage});

  /// Version without the leading "v", e.g. `0.8.21`.
  final String version;

  /// Web page for this release (opens in the browser; nothing is installed).
  final Uri releasePage;
}

/// Where releases are published: read from the pointer file on our own
/// domain, so a move to another host needs no app update.
class ReleaseLocation {
  const ReleaseLocation({required this.releasesApi, required this.releasePage});

  /// Built-in fallback, used when neither the pointer file nor a saved copy
  /// of it can be read.
  static const github = ReleaseLocation(
    releasesApi: 'https://api.github.com/repos/chrisdebian/morow/releases',
    releasePage: 'https://github.com/chrisdebian/morow/releases',
  );

  final String releasesApi;
  final String releasePage;

  /// Parses the pointer file. Returns null unless both addresses are https.
  static ReleaseLocation? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final api = json['releases_api'];
    final page = json['release_page'];
    if (api is! String || page is! String) return null;
    if (!_isHttps(api) || !_isHttps(page)) return null;
    return ReleaseLocation(releasesApi: api, releasePage: page);
  }

  Map<String, String> toJson() => {
    'releases_api': releasesApi,
    'release_page': releasePage,
  };

  static bool _isHttps(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
  }
}

class UpdateChecker {
  UpdateChecker({
    http.Client? client,
    Future<SharedPreferences> Function()? prefs,
  }) : _client = client ?? http.Client(),
       _prefs = prefs ?? SharedPreferences.getInstance;

  final http.Client _client;
  final Future<SharedPreferences> Function() _prefs;

  static const pointerUrl = 'https://updates.2e0fru.uk/morow.json';
  static const savedPointerKey = 'update_pointer';
  static const _timeout = Duration(seconds: 5);

  /// Looks for a published release newer than [currentVersion].
  /// Returns null when there is none, or when anything goes wrong.
  Future<UpdateInfo?> checkForUpdate(String currentVersion) async {
    try {
      final location = await _resolveLocation();
      final response = await _client
          .get(Uri.parse('${location.releasesApi}?limit=10&per_page=10'))
          .timeout(_timeout);
      if (response.statusCode != 200) return null;
      final releases = jsonDecode(response.body);
      if (releases is! List) return null;
      final tag = _newestUsableTag(releases);
      if (tag == null) return null;
      final version = tag.replaceFirst(RegExp('^v'), '');
      if (!_isNewer(version, currentVersion)) return null;
      return UpdateInfo(
        version: version,
        releasePage: Uri.parse('${location.releasePage}/tag/$tag'),
      );
    } on Object catch (_) {
      return null;
    }
  }

  /// Pointer file → last pointer read successfully → built-in GitHub.
  Future<ReleaseLocation> _resolveLocation() async {
    final fresh = await _fetchPointer();
    if (fresh != null) {
      await _save(fresh);
      return fresh;
    }
    return await _loadSaved() ?? ReleaseLocation.github;
  }

  Future<ReleaseLocation?> _fetchPointer() async {
    try {
      final response = await _client
          .get(Uri.parse(pointerUrl))
          .timeout(_timeout);
      if (response.statusCode != 200) return null;
      return ReleaseLocation.fromJson(jsonDecode(response.body));
    } on Object catch (_) {
      return null;
    }
  }

  Future<void> _save(ReleaseLocation location) async {
    try {
      final prefs = await _prefs();
      await prefs.setString(savedPointerKey, jsonEncode(location.toJson()));
    } on Object catch (_) {
      // Saving is a nice-to-have; the check itself still goes ahead.
    }
  }

  Future<ReleaseLocation?> _loadSaved() async {
    try {
      final prefs = await _prefs();
      final raw = prefs.getString(savedPointerKey);
      if (raw == null) return null;
      return ReleaseLocation.fromJson(jsonDecode(raw));
    } on Object catch (_) {
      return null;
    }
  }

  /// First release (newest first) that is not a draft and has an APK.
  /// Pre-releases count: every 0.x release is marked as one.
  static String? _newestUsableTag(List<dynamic> releases) {
    for (final release in releases) {
      if (release is! Map<String, dynamic>) continue;
      if (release['draft'] == true) continue;
      final assets = release['assets'];
      final hasApk =
          assets is List &&
          assets.any(
            (a) =>
                a is Map<String, dynamic> &&
                a['name'] is String &&
                (a['name'] as String).toLowerCase().endsWith('.apk'),
          );
      if (!hasApk) continue;
      final tag = release['tag_name'];
      if (tag is String) return tag;
    }
    return null;
  }

  static bool _isNewer(String candidate, String current) {
    final c = _parseSemver(candidate);
    final cur = _parseSemver(current);
    if (c == null || cur == null) return false;
    for (var i = 0; i < 3; i++) {
      if (c[i] > cur[i]) return true;
      if (c[i] < cur[i]) return false;
    }
    return false;
  }

  static List<int>? _parseSemver(String version) {
    final parts = version.split('.');
    if (parts.length != 3) return null;
    try {
      return parts.map(int.parse).toList();
    } on FormatException catch (_) {
      return null;
    }
  }
}
