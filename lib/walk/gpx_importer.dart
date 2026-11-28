// Named parameters can't be private, so GpxImporter can't use initialising
// formals for its private fields.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/gpx_reader.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_repository.dart';
import 'package:uuid/uuid.dart';

/// Thrown when a file can't be imported. [message] is plain British English,
/// ready to show to the user. [existingWalk] is the walk already in MOROW
/// that caused a refusal, when there is one.
class GpxImportException implements Exception {
  const GpxImportException(this.message, {this.existingWalk});

  final String message;
  final Walk? existingWalk;

  @override
  String toString() => 'GpxImportException: $message';
}

/// A GPX file that has been read and checked, ready for the preview.
class PreparedImport {
  const PreparedImport({required this.gpx, required this.fingerprint});

  final GpxReadResult gpx;

  /// SHA-256 of the file's bytes (see [gpxFingerprint]).
  final String fingerprint;

  /// False when the file has no times: the user must enter the date.
  bool get hasTimes => gpx.hasTimes;
}

/// SHA-256 of a file's bytes, as lower-case hex. The same file always gives
/// the same fingerprint, so importing it twice can be refused.
String gpxFingerprint(Uint8List bytes) => sha256.convert(bytes).toString();

/// Turns GPX files into imported walks (GPX import plan, step 4).
///
/// Imported walks are saved as [WalkSource.imported] with
/// [UploadStatus.notForOsm], so the automatic upload retry never sends them
/// to OSM (plan fact 4; decision 3).
///
/// `markPaths`, when given, runs after each walk is saved to mark the paths
/// it covered (plan step 5). It runs in the background: the import doesn't
/// wait for it, and a failure there never undoes the import.
class GpxImporter {
  GpxImporter({
    required WalkRepository repository,
    String Function()? newId,
    Future<void> Function(Walk walk)? markPaths,
  }) : _repository = repository,
       _newId = newId ?? (() => const Uuid().v4()),
       _markPaths = markPaths;

  final WalkRepository _repository;
  final String Function() _newId;
  final Future<void> Function(Walk walk)? _markPaths;

  /// Reads [bytes] as GPX and refuses a file that was imported before.
  ///
  /// Throws [GpxImportException] if the file can't be read or is a
  /// duplicate.
  Future<PreparedImport> prepare(Uint8List bytes) async {
    var text = utf8.decode(bytes, allowMalformed: true);
    // A byte-order mark before `<?xml` stops the XML parser.
    if (text.startsWith('﻿')) text = text.substring(1);

    final GpxReadResult gpx;
    try {
      gpx = readGpx(text);
    } on GpxReadException catch (e) {
      throw GpxImportException(e.message);
    }

    final fingerprint = gpxFingerprint(bytes);
    for (final walk in await _repository.listWalks()) {
      if (walk.sourceFingerprint == fingerprint) {
        throw GpxImportException(
          "You've already imported this file.",
          existingWalk: walk,
        );
      }
    }
    return PreparedImport(gpx: gpx, fingerprint: fingerprint);
  }

  /// Builds the walk from [prepared], checks it doesn't overlap a walk
  /// already in MOROW, saves it and returns it.
  ///
  /// [enteredDate] is required when the file has no times (decision 1) and
  /// ignored when it has them.
  Future<Walk> importWalk(
    PreparedImport prepared, {
    required ActivityType activityType,
    DateTime? enteredDate,
  }) async {
    final walk = buildImportedWalk(
      id: _newId(),
      gpx: prepared.gpx,
      fingerprint: prepared.fingerprint,
      activityType: activityType,
      enteredDate: enteredDate,
    );

    final clash = findOverlappingWalk(walk, await _repository.listWalks());
    if (clash != null) {
      throw GpxImportException(
        "This walk overlaps one already in MOROW, so it hasn't been imported.",
        existingWalk: clash,
      );
    }

    await _repository.saveWalk(walk);
    final markPaths = _markPaths;
    if (markPaths != null) {
      unawaited(
        Future(() => markPaths(walk)).catchError((Object e) {
          debugPrint('GpxImporter: marking paths for ${walk.id} failed: $e');
        }),
      );
    }
    return walk;
  }
}

/// Builds an imported [Walk] from a read GPX file.
///
/// With times: the walk runs from the earliest to the latest time.
/// Without times: [enteredDate] (required) becomes the walk's date at
/// midnight; every point gets that time, the walk has no length of time,
/// and [Walk.dateEnteredByUser] is set.
Walk buildImportedWalk({
  required String id,
  required GpxReadResult gpx,
  required String fingerprint,
  required ActivityType activityType,
  DateTime? enteredDate,
}) {
  if (gpx.hasTimes) {
    final times = gpx.points.map((p) => p.time!.toLocal()).toList();
    final start = times.reduce((a, b) => a.isBefore(b) ? a : b);
    final end = times.reduce((a, b) => a.isAfter(b) ? a : b);
    return Walk(
      id: id,
      activityType: activityType,
      startedAt: start,
      endedAt: end,
      uploadStatus: UploadStatus.notForOsm,
      source: WalkSource.imported,
      sourceFingerprint: fingerprint,
      points: [
        for (var i = 0; i < gpx.points.length; i++)
          WalkPoint(position: gpx.points[i].position, timestamp: times[i]),
      ],
    );
  }

  if (enteredDate == null) {
    throw ArgumentError.notNull('enteredDate');
  }
  final day = DateTime(enteredDate.year, enteredDate.month, enteredDate.day);
  return Walk(
    id: id,
    activityType: activityType,
    startedAt: day,
    endedAt: day,
    uploadStatus: UploadStatus.notForOsm,
    source: WalkSource.imported,
    dateEnteredByUser: true,
    sourceFingerprint: fingerprint,
    points: [
      for (final p in gpx.points)
        WalkPoint(position: p.position, timestamp: day),
    ],
  );
}

/// Returns a walk in [existing] whose time overlaps [walk], or null.
///
/// Walks whose date was entered by the user have no real times, so they are
/// never counted as overlapping (two walks on one day is normal).
Walk? findOverlappingWalk(Walk walk, Iterable<Walk> existing) {
  if (walk.dateEnteredByUser) return null;
  final start = walk.startedAt;
  final end = walk.endedAt ?? walk.startedAt;
  for (final other in existing) {
    if (other.dateEnteredByUser || other.id == walk.id) continue;
    final otherEnd = other.endedAt ?? other.startedAt;
    if (!start.isAfter(otherEnd) && !other.startedAt.isAfter(end)) {
      return other;
    }
  }
  return null;
}
