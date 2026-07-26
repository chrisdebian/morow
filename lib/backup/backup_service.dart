import 'dart:convert';
import 'dart:typed_data';

import 'package:morow/backup/backup_storage.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local, durable backup of walk history to a user-picked SAF folder — see
/// the roadmap's "App-version-agnostic backup folder" item for the design
/// decisions this implements: SAF user-picked folder, write on app
/// background/pause, offer restore only when the local DB is unexpectedly
/// empty.
///
/// Setup is opt-in via [configureFolder] (a Settings entry), not forced on
/// first run — an app that immediately demands a folder-picker permission
/// before a genuinely new user has done anything would be poor first-run
/// UX, and there'd be nothing to restore for them anyway.
///
/// Important platform constraint: a SAF persisted grant does **not** survive
/// app uninstall (Android revokes it), even though the backup *file* itself
/// does (it lives outside the app's own storage). So after a reinstall,
/// [isConfigured] correctly returns false even if a backup file is still
/// sitting in the folder — there is no way to silently detect that. The
/// manual "Restore from a folder" flow ([readBackupFrom], driven by a fresh
/// [BackupStorage.pickFolder] call) is the real recovery path for that case,
/// not the automatic cold-start check.
class BackupService {
  BackupService({required this._walkRepository, BackupStorage? storage})
    : _storage = storage ?? SafBackupStorage();

  static const _folderUriKey = 'backup_folder_uri';
  static const backupFileName = 'morow_backup.json';
  // Bumped to 2 to add walked_way_ids -- the "which ways have I not done
  // yet" record. Schema 1 backups simply have no such key; _decodeBackup
  // defaults it to empty, so old backups still restore cleanly.
  static const _schemaVersion = 2;

  final WalkRepository _walkRepository;
  final BackupStorage _storage;

  Future<String?> _storedFolderUri() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_folderUriKey);
  }

  /// True if a folder was previously configured and the app still holds a
  /// live grant to it (see the class doc for why this can be false even
  /// when a backup file still physically exists — that's the reinstall case).
  Future<bool> isConfigured() async {
    final uri = await _storedFolderUri();
    if (uri == null) return false;
    return _storage.hasConfiguredFolder(uri);
  }

  Future<void> _persistFolderUri(String uri) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_folderUriKey, uri);
  }

  /// Shows the SAF picker and stores the chosen folder for future automatic
  /// writes. Returns true if a folder was picked, false if the user
  /// cancelled the picker.
  Future<bool> configureFolder() async {
    final uri = await _storage.pickFolder();
    if (uri == null) return false;
    await _persistFolderUri(uri);
    return true;
  }

  /// Shows the SAF picker, persists the chosen folder as configured (same as
  /// [configureFolder]), and immediately checks it for an existing backup —
  /// the composite operation behind the Settings "Restore from a folder"
  /// action, the real recovery path after a reinstall (see the class doc).
  ///
  /// `pickedFolder` is false only if the user cancelled the picker — distinct
  /// from a folder being picked but containing no backup file, which the
  /// caller must handle differently in the UI (one is "nothing happened",
  /// the other is "we looked, and there's genuinely nothing there").
  Future<({bool pickedFolder, List<Walk>? walks, Set<int> walkedWayIds})>
  pickFolderAndCheckForBackup() async {
    final uri = await _storage.pickFolder();
    if (uri == null) {
      return (pickedFolder: false, walks: null, walkedWayIds: <int>{});
    }
    await _persistFolderUri(uri);
    final backup = await readBackupFrom(uri);
    return (
      pickedFolder: true,
      walks: backup?.walks,
      walkedWayIds: backup?.walkedWayIds ?? <int>{},
    );
  }

  /// Forgets the configured folder (does not delete the backup file itself —
  /// it's outside the app's control/storage by design).
  Future<void> disconnectFolder() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_folderUriKey);
  }

  Uint8List _encodeBackup(List<Walk> walks, Set<int> walkedWayIds) {
    final json = jsonEncode({
      'schema': _schemaVersion,
      'exported_at': DateTime.now().toIso8601String(),
      'walks': walks.map((w) => w.toJson()).toList(),
      'walked_way_ids': walkedWayIds.toList(),
    });
    return Uint8List.fromList(utf8.encode(json));
  }

  /// Decodes a backup file. `walkedWayIds` defaults to empty for schema-1
  /// backups (written before this field existed) rather than erroring —
  /// see the `_schemaVersion` doc comment.
  ({List<Walk> walks, Set<int> walkedWayIds}) _decodeBackup(
    Uint8List bytes,
  ) {
    final decoded = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final walksJson = decoded['walks'] as List<dynamic>;
    final walks = walksJson
        .map((w) => Walk.fromJson(w as Map<String, dynamic>))
        .toList();
    final walkedWayIdsJson = decoded['walked_way_ids'] as List<dynamic>?;
    final walkedWayIds =
        walkedWayIdsJson?.map((id) => id as int).toSet() ?? <int>{};
    return (walks: walks, walkedWayIds: walkedWayIds);
  }

  /// Writes a fresh backup snapshot to the configured folder. Silently does
  /// nothing if no folder is configured — callers (e.g. the app-background
  /// lifecycle hook) don't need to check [isConfigured] first.
  Future<void> writeBackupIfConfigured() async {
    final uri = await _storedFolderUri();
    if (uri == null) return;
    final walks = await _walkRepository.listWalks();
    final walkedWayIds = await _walkRepository.loadWalkedWayIds();
    await _storage.writeFile(
      uri,
      backupFileName,
      _encodeBackup(walks, walkedWayIds),
    );
  }

  /// Reads whatever backup exists in [folderUri], regardless of whether it's
  /// the currently-configured folder — used by the manual restore flow,
  /// where the user has just picked a folder fresh (e.g. after a reinstall)
  /// rather than relying on a persisted grant. Returns null if no backup
  /// file exists there.
  Future<({List<Walk> walks, Set<int> walkedWayIds})?> readBackupFrom(
    String folderUri,
  ) async {
    final bytes = await _storage.readFile(folderUri, backupFileName);
    if (bytes == null) return null;
    return _decodeBackup(bytes);
  }

  /// Reads whatever backup exists in the currently-configured folder,
  /// without the caller needing to know its URI — used by the cold-start
  /// silent restore-check (see [shouldCheckForRestorableBackup]). Returns
  /// null if no folder is configured at all, or if it is but has no backup
  /// file in it.
  Future<({List<Walk> walks, Set<int> walkedWayIds})?>
  readBackupFromConfiguredFolder() async {
    final uri = await _storedFolderUri();
    if (uri == null) return null;
    return readBackupFrom(uri);
  }

  /// True if it's worth silently checking the configured folder for a
  /// restorable backup — i.e. the local walk database is currently empty.
  /// Doesn't distinguish "genuinely new install" from "data loss": both
  /// look identical locally, which is exactly why this only fires when a
  /// folder grant already exists (see [isConfigured]) — a genuinely new
  /// install has no grant yet, so there's nothing to silently check.
  Future<bool> shouldCheckForRestorableBackup() async {
    final walks = await _walkRepository.listWalks();
    return walks.isEmpty;
  }

  /// Restores [walks] into the local database, and [walkedWayIds] into the
  /// local walked-ways record. Skips any walk whose id already exists
  /// locally rather than erroring, so this is safe to call more than once
  /// (matches PillarPoint's full-backup restore precedent) — and recording
  /// an already-known way ID is a no-op by design (see
  /// [WalkRepository.addWalkedWayIds]), so no existence check is needed for
  /// those. Returns the number of walks actually restored (walked-way count
  /// isn't returned — there's no equivalent "already had this" distinction
  /// worth surfacing to the user for silent, best-effort data).
  Future<int> restoreWalks(
    List<Walk> walks, {
    Set<int> walkedWayIds = const {},
  }) async {
    final existingIds = (await _walkRepository.listWalks())
        .map((w) => w.id)
        .toSet();
    var restored = 0;
    for (final walk in walks) {
      if (existingIds.contains(walk.id)) continue;
      await _walkRepository.saveWalk(walk);
      restored++;
    }
    await _walkRepository.addWalkedWayIds(walkedWayIds);
    return restored;
  }
}
