import 'dart:convert';

import 'package:http/http.dart' as http;

/// Asks Codeberg for the newest MOROW release. MOROW is sideload-only, so
/// this is the only way a user hears that a newer APK exists. Ported from
/// PillarPoint's checker; any failure returns null rather than an error.
///
/// Only a release with an APK attached counts: while a release is still
/// being built (or if its upload failed) it has no file to download, so
/// offering it as an update would send the user to an empty page.
class UpdateChecker {
  UpdateChecker({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _releasesUrl =
      'https://codeberg.org/api/v1/repos/morow/morow/releases'
      '?limit=10';

  Future<String?> checkForUpdate(String currentVersion) async {
    try {
      final response = await _client.get(Uri.parse(_releasesUrl));
      if (response.statusCode != 200) return null;
      final releases = jsonDecode(response.body) as List<dynamic>;
      final latest = releases
          .cast<Map<String, dynamic>>()
          .where(_hasApk)
          .firstOrNull;
      if (latest == null) return null;
      final tag = (latest['tag_name'] as String?)?.replaceFirst(
        RegExp('^v'),
        '',
      );
      if (tag == null) return null;
      return _isNewer(tag, currentVersion) ? tag : null;
    } on Object catch (_) {
      return null;
    }
  }

  static bool _hasApk(Map<String, dynamic> release) {
    if (release['draft'] == true) return false;
    final assets = release['assets'];
    if (assets is! List) return false;
    return assets.any(
      (a) => a is Map && ((a['name'] as String?)?.endsWith('.apk') ?? false),
    );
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
