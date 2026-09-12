import 'package:morow/settings/release_notes.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kLastSeenVersionKey = 'whats_changed_last_seen_version';

/// Returns [currentVersion] if a What's Changed sheet should be shown for it
/// (i.e. the app was just updated to a version with curated release notes
/// the user hasn't seen yet), or `null` otherwise. Marks [currentVersion] as
/// seen as a side effect, so this must only be called when the caller is
/// actually going to show the sheet on a non-null result.
///
/// A fresh install (no stored version yet) never shows a sheet — there's no
/// prior version to have "updated" from.
Future<String?> nextWhatsNewVersion(String currentVersion) async {
  final prefs = await SharedPreferences.getInstance();
  final lastSeen = prefs.getString(_kLastSeenVersionKey);

  if (lastSeen == currentVersion) return null;

  await prefs.setString(_kLastSeenVersionKey, currentVersion);

  if (lastSeen == null) return null; // fresh install, nothing to diff from
  if (releaseNotesFor(currentVersion) == null) return null;

  return currentVersion;
}
