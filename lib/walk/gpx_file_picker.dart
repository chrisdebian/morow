import 'dart:typed_data';

import 'package:saf_stream/saf_stream.dart';
import 'package:saf_util/saf_util.dart';

/// A file the user picked: its name and contents.
class PickedFile {
  const PickedFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// Lets the user pick one file to import. An interface so widget tests can
/// stand in for Android's file picker.
// One-method interface kept on purpose, so tests can fake the picker.
// ignore: one_member_abstracts
abstract class GpxFilePicker {
  /// Returns the picked file, or null if the user cancelled.
  Future<PickedFile?> pickFile();
}

/// Android's own file picker (Storage Access Framework), the same channels
/// the backup feature uses.
class SafGpxFilePicker implements GpxFilePicker {
  SafGpxFilePicker({SafUtil? safUtil, SafStream? safStream})
    : _safUtil = safUtil ?? SafUtil(),
      _safStream = safStream ?? SafStream();

  final SafUtil _safUtil;
  final SafStream _safStream;

  @override
  Future<PickedFile?> pickFile() async {
    // No type filter: phones label .gpx files inconsistently (often as
    // application/octet-stream), and the reader refuses non-GPX files with
    // a plain message anyway.
    final picked = await _safUtil.pickFile();
    if (picked == null) return null;
    final bytes = await _safStream.readFileBytes(picked.uri);
    return PickedFile(name: picked.name, bytes: bytes);
  }
}
