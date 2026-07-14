import 'dart:typed_data';

import 'package:saf_stream/saf_stream.dart';
import 'package:saf_util/saf_util.dart';

/// Low-level durable-folder operations, abstracted behind an interface so
/// `BackupService` (backup_service.dart) is testable without a real Android
/// Storage Access Framework — the platform channels `saf_util`/`saf_stream`
/// wrap have no in-memory test double of their own.
abstract interface class BackupStorage {
  /// True if the app currently holds a persisted read+write grant for
  /// [folderUri]. A persisted SAF grant survives app restarts and updates,
  /// but is revoked by Android when the app is uninstalled — this can
  /// return false even for a folder the user picked in a previous install,
  /// which still holds the actual backup file. See [pickFolder].
  Future<bool> hasConfiguredFolder(String folderUri);

  /// Shows the SAF folder picker and requests a persistable read+write
  /// grant. Returns the picked folder's URI, or null if the user cancelled.
  Future<String?> pickFolder();

  /// Writes [bytes] to `fileName` inside the folder at [folderUri],
  /// overwriting any existing file with that name.
  Future<void> writeFile(String folderUri, String fileName, Uint8List bytes);

  /// Reads `fileName` from inside the folder at [folderUri]. Returns null
  /// if no such file exists there.
  Future<Uint8List?> readFile(String folderUri, String fileName);
}

class SafBackupStorage implements BackupStorage {
  SafBackupStorage({SafUtil? safUtil, SafStream? safStream})
    : _safUtil = safUtil ?? SafUtil(),
      _safStream = safStream ?? SafStream();

  final SafUtil _safUtil;
  final SafStream _safStream;

  @override
  Future<bool> hasConfiguredFolder(String folderUri) =>
      _safUtil.hasPersistedPermission(folderUri, checkWrite: true);

  @override
  Future<String?> pickFolder() async {
    final picked = await _safUtil.pickDirectory(
      writePermission: true,
      persistablePermission: true,
    );
    return picked?.uri;
  }

  @override
  Future<void> writeFile(
    String folderUri,
    String fileName,
    Uint8List bytes,
  ) async {
    await _safStream.writeFileBytes(
      folderUri,
      fileName,
      'application/json',
      bytes,
      overwrite: true,
    );
  }

  @override
  Future<Uint8List?> readFile(String folderUri, String fileName) async {
    final child = await _safUtil.child(folderUri, [fileName]);
    if (child == null) return null;
    return _safStream.readFileBytes(child.uri);
  }
}
