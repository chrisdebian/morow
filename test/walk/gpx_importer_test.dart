import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/gpx_importer.dart';
import 'package:morow/walk/gpx_reader.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

SqliteWalkRepository _repo() => SqliteWalkRepository(
  accountId: () async => null,
  ownsUnowned: () async => true,
  dbPath: inMemoryDatabasePath,
  factory: databaseFactoryFfiNoIsolate,
  singleInstance: false,
);

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

/// A GPX file whose points have the given UTC times (null = no time).
String _gpx(List<DateTime?> times) {
  String point(int i) {
    final time = times[i];
    final timeTag = time == null
        ? ''
        : '<time>${time.toIso8601String()}</time>';
    return '<trkpt lat="${51.5 + i / 1000}" lon="-2.2">$timeTag</trkpt>';
  }

  final pts = [for (var i = 0; i < times.length; i++) point(i)].join();
  return '<gpx><trk><trkseg>$pts</trkseg></trk></gpx>';
}

final DateTime _nineAm = DateTime.utc(2026, 11, 1, 9);
final String _withTimes = _gpx([
  _nineAm,
  _nineAm.add(const Duration(minutes: 30)),
  _nineAm.add(const Duration(hours: 1)),
]);
final String _noTimes = _gpx([null, null, null]);

Walk _recorded(DateTime start, DateTime? end, {String id = 'rec'}) => Walk(
  id: id,
  activityType: ActivityType.walker,
  startedAt: start,
  endedAt: end,
);

void main() {
  group('gpxFingerprint', () {
    test('is the same for the same bytes and differs otherwise', () {
      expect(gpxFingerprint(_bytes('a')), gpxFingerprint(_bytes('a')));
      expect(gpxFingerprint(_bytes('a')), isNot(gpxFingerprint(_bytes('b'))));
      expect(gpxFingerprint(_bytes('a')), hasLength(64));
    });
  });

  group('buildImportedWalk', () {
    test('a file with times runs from its first to its last time', () {
      final walk = buildImportedWalk(
        id: 'x',
        gpx: readGpx(_withTimes),
        fingerprint: 'fp',
        activityType: ActivityType.walker,
      );

      expect(walk.startedAt, _nineAm.toLocal());
      expect(walk.endedAt, _nineAm.add(const Duration(hours: 1)).toLocal());
      expect(walk.points, hasLength(3));
      expect(
        walk.points[1].timestamp,
        _nineAm.add(const Duration(minutes: 30)).toLocal(),
      );
      expect(walk.source, WalkSource.imported);
      expect(walk.uploadStatus, UploadStatus.notForOsm);
      expect(walk.dateEnteredByUser, isFalse);
      expect(walk.sourceFingerprint, 'fp');
    });

    test('a file with no times uses the entered date at midnight', () {
      final walk = buildImportedWalk(
        id: 'x',
        gpx: readGpx(_noTimes),
        fingerprint: 'fp',
        activityType: ActivityType.cyclist,
        enteredDate: DateTime(2025, 6, 14, 15, 45),
      );

      expect(walk.startedAt, DateTime(2025, 6, 14));
      expect(walk.endedAt, DateTime(2025, 6, 14));
      expect(walk.dateEnteredByUser, isTrue);
      expect(walk.activityType, ActivityType.cyclist);
      expect(walk.uploadStatus, UploadStatus.notForOsm);
      expect(
        walk.points.every((p) => p.timestamp == DateTime(2025, 6, 14)),
        isTrue,
      );
      expect(walk.distanceMetres, greaterThan(0));
    });

    test('a file with no times needs a date', () {
      expect(
        () => buildImportedWalk(
          id: 'x',
          gpx: readGpx(_noTimes),
          fingerprint: 'fp',
          activityType: ActivityType.walker,
        ),
        throwsArgumentError,
      );
    });
  });

  group('findOverlappingWalk', () {
    final imported = buildImportedWalk(
      id: 'imp',
      gpx: readGpx(_withTimes),
      fingerprint: 'fp',
      activityType: ActivityType.walker,
    );
    final start = imported.startedAt;
    final end = imported.endedAt!;

    test('finds a walk that overlaps', () {
      final other = _recorded(
        start.add(const Duration(minutes: 50)),
        end.add(const Duration(hours: 1)),
      );
      expect(findOverlappingWalk(imported, [other]), same(other));
    });

    test('ignores walks before and after', () {
      final before = _recorded(
        start.subtract(const Duration(hours: 2)),
        start.subtract(const Duration(minutes: 1)),
        id: 'before',
      );
      final after = _recorded(
        end.add(const Duration(minutes: 1)),
        end.add(const Duration(hours: 1)),
        id: 'after',
      );
      expect(findOverlappingWalk(imported, [before, after]), isNull);
    });

    test('never counts walks whose date was entered by the user', () {
      final dated = buildImportedWalk(
        id: 'dated',
        gpx: readGpx(_noTimes),
        fingerprint: 'fp2',
        activityType: ActivityType.walker,
        enteredDate: start,
      );
      final sameDay = _recorded(start, end);
      expect(findOverlappingWalk(dated, [sameDay]), isNull);
      expect(findOverlappingWalk(imported, [dated]), isNull);
    });
  });

  group('GpxImporter', () {
    test('marks paths after saving, without waiting for it', () async {
      final repo = _repo();
      final marking = Completer<void>();
      Walk? markedWalk;
      var savedFirst = false;
      final importer = GpxImporter(
        repository: repo,
        markPaths: (walk) async {
          savedFirst = (await repo.listWalks()).any((w) => w.id == walk.id);
          markedWalk = walk;
          return marking.future;
        },
      );

      final prepared = await importer.prepare(_bytes(_withTimes));
      // Returns although marking never finishes.
      final walk = await importer.importWalk(
        prepared,
        activityType: ActivityType.walker,
      );
      await pumpEventQueue();

      expect(markedWalk?.id, walk.id);
      expect(savedFirst, isTrue);
    });

    test('keeps the import when marking paths fails', () async {
      final repo = _repo();
      final importer = GpxImporter(
        repository: repo,
        markPaths: (_) async => throw Exception('no signal'),
      );

      final prepared = await importer.prepare(_bytes(_withTimes));
      await importer.importWalk(prepared, activityType: ActivityType.walker);
      await pumpEventQueue();

      expect(await repo.listWalks(), hasLength(1));
    });

    test('imports a file with times and saves it', () async {
      final repo = _repo();
      final importer = GpxImporter(repository: repo, newId: () => 'new-id');

      final prepared = await importer.prepare(_bytes(_withTimes));
      expect(prepared.hasTimes, isTrue);
      final walk = await importer.importWalk(
        prepared,
        activityType: ActivityType.walker,
      );

      final saved = (await repo.listWalks()).single;
      expect(saved.id, 'new-id');
      expect(saved.id, walk.id);
      expect(saved.source, WalkSource.imported);
      expect(saved.uploadStatus, UploadStatus.notForOsm);
      expect(saved.points, hasLength(3));
    });

    test('imports a file with no times using the entered date', () async {
      final repo = _repo();
      final importer = GpxImporter(repository: repo);

      final prepared = await importer.prepare(_bytes(_noTimes));
      expect(prepared.hasTimes, isFalse);
      await importer.importWalk(
        prepared,
        activityType: ActivityType.walker,
        enteredDate: DateTime(2025, 6, 14),
      );

      final saved = (await repo.listWalks()).single;
      expect(saved.dateEnteredByUser, isTrue);
      expect(saved.startedAt, DateTime(2025, 6, 14));
    });

    test('accepts a file that starts with a byte-order mark', () async {
      final importer = GpxImporter(repository: _repo());
      final prepared = await importer.prepare(_bytes('﻿$_withTimes'));
      expect(prepared.gpx.points, hasLength(3));
    });

    test('refuses the same file twice', () async {
      final repo = _repo();
      final importer = GpxImporter(repository: repo);
      await importer.importWalk(
        await importer.prepare(_bytes(_noTimes)),
        activityType: ActivityType.walker,
        enteredDate: DateTime(2025, 6, 14),
      );

      await expectLater(
        importer.prepare(_bytes(_noTimes)),
        throwsA(
          isA<GpxImportException>()
              .having(
                (e) => e.message,
                'message',
                "You've already imported this file.",
              )
              .having(
                (e) => e.existingWalk?.source,
                'existingWalk',
                WalkSource.imported,
              ),
        ),
      );
    });

    test('refuses a walk that overlaps one already in MOROW', () async {
      final repo = _repo();
      await repo.saveWalk(
        _recorded(
          _nineAm.toLocal(),
          _nineAm.add(const Duration(minutes: 10)).toLocal(),
        ),
      );
      final importer = GpxImporter(repository: repo);
      final prepared = await importer.prepare(_bytes(_withTimes));

      await expectLater(
        importer.importWalk(prepared, activityType: ActivityType.walker),
        throwsA(
          isA<GpxImportException>()
              .having((e) => e.message, 'message', contains('overlaps'))
              .having((e) => e.existingWalk?.id, 'existingWalk', 'rec'),
        ),
      );
      expect(await repo.listWalks(), hasLength(1));
    });

    test("passes on the reader's message for a file that is not GPX", () async {
      final importer = GpxImporter(repository: _repo());
      await expectLater(
        importer.prepare(_bytes('not a gpx file')),
        throwsA(
          isA<GpxImportException>().having(
            (e) => e.message,
            'message',
            "This file isn't a GPX file, or it's damaged.",
          ),
        ),
      );
    });
  });
}
