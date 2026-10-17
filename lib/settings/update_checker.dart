import 'dart:convert';

import 'package:http/http.dart' as http;

/// Asks Codeberg for the newest MOROW release. MOROW is sideload-only, so
/// this is the only way a user hears that a newer APK exists. Ported from
/// PillarPoint's checker; any failure returns null rather than an error.
class UpdateChecker {
  UpdateChecker({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _releasesUrl =
      'https://codeberg.org/api/v1/repos/morow/morow/releases'
      '?limit=1';

  Future<String?> checkForUpdate(String currentVersion) async {
    try {
      final response = await _client.get(Uri.parse(_releasesUrl));
      if (response.statusCode != 200) return null;
      final releases = jsonDecode(response.body) as List<dynamic>;
      if (releases.isEmpty) return null;
      final latest = releases.first as Map<String, dynamic>;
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
