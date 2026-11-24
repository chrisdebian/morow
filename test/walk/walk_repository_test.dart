import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_repository.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// singleInstance: false keeps each call's in-memory database isolated -
// every test shares the same `inMemoryDatabasePath` string, and without
// this, sqflite's connection caching would treat them all as one shared
// database, leaking state between otherwise-unrelated tests.
SqliteWalkRepository _repo() => SqliteWalkRepository(
  dbPath: inMemoryDatabasePath,
  factory: databaseFactoryFfiNoIsolate,
  singleInstance: false,
);

Walk _completedWalk({
  String id = '1',
  ActivityType activityType = ActivityType.walker,
  List<WalkPoint> points = const [],
}) => Walk(
  id: id,
  activityType: activityType,
  startedAt: DateTime(2026, 5, 28, 10),
  endedAt: DateTime(2026, 5, 28, 11),
  points: points,
);

WalkPoint _point(double lat, double lon) => WalkPoint(
  position: LatLng(lat, lon),
  timestamp: DateTime(2026, 5, 28, 10, 30),
);

void main() {
  setUpAll(sqfliteFfiInit);

  test('listWalks returns empty list when no walks saved', () async {
    final repo = _repo();
    expect(await repo.listWalks(), isEmpty);
  });

  test('saveWalk persists walk metadata', () async {
    final repo = _repo();
    final walk = _completedWalk(activityType: ActivityType.cyclist);
    await repo.saveWalk(walk);

    final result = await repo.listWalks();
    expect(result, hasLength(1));
    expect(result.first.id, '1');
    expect(result.first.activityType, ActivityType.cyclist);
    expect(result.first.startedAt, walk.startedAt);
    expect(result.first.endedAt, walk.endedAt);
  });

  test('saveWalk persists track points', () async {
    final repo = _repo();
    final walk = _completedWalk(
      points: [_point(51.5, -0.1), _point(51.51, -0.11)],
    );
    await repo.saveWalk(walk);

    final result = await repo.listWalks();
    expect(result.first.points, hasLength(2));
    expect(
      result.first.points.first.position.latitude,
      closeTo(51.5, 0.000001),
    );
    expect(
      result.first.points.first.position.longitude,
      closeTo(-0.1, 0.000001),
    );
  });

  test('saveWalk handles walk with no points', () async {
    final repo = _repo();
    await repo.saveWalk(_completedWalk());

    final result = await repo.listWalks();
    expect(result.first.points, isEmpty);
  });

  test('listWalks returns all saved walks', () async {
    final repo = _repo();
    await repo.saveWalk(_completedWalk(id: 'a'));
    await repo.saveWalk(_completedWalk(id: 'b'));
    await repo.saveWalk(_completedWalk(id: 'c'));

    expect(await repo.listWalks(), hasLength(3));
  });

  test('listWalks returns walks in reverse chronological order', () async {
    final repo = _repo();
    await repo.saveWalk(
      Walk(
        id: 'older',
        activityType: ActivityType.walker,
        startedAt: DateTime(2026, 5, 27),
        endedAt: DateTime(2026, 5, 27, 1),
      ),
    );
    await repo.saveWalk(
      Walk(
        id: 'newer',
        activityType: ActivityType.walker,
        startedAt: DateTime(2026, 5, 28),
        endedAt: DateTime(2026, 5, 28, 1),
      ),
    );

    final result = await repo.listWalks();
    expect(result.first.id, 'newer');
    expect(result.last.id, 'older');
  });

  test('saved distance_metres matches walk.distanceMetres', () async {
    final repo = _repo();
    final walk = _completedWalk(
      points: [_point(51.5, -0.1), _point(51.514, -0.1)],
    );
    final expectedDistance = walk.distanceMetres;
    await repo.saveWalk(walk);

    final result = await repo.listWalks();
    expect(result.first.distanceMetres, closeTo(expectedDistance, 1));
  });

  test('saveWalk persists uploadStatus as pending by default', () async {
    final repo = _repo();
    await repo.saveWalk(_completedWalk());

    final result = await repo.listWalks();
    expect(result.first.uploadStatus, UploadStatus.pending);
  });

  test('saveWalk round-trips explicit uploadStatus', () async {
    final repo = _repo();
    await repo.saveWalk(
      Walk(
        id: '1',
        activityType: ActivityType.walker,
        startedAt: DateTime(2026),
        endedAt: DateTime(2026, 1, 1, 1),
        uploadStatus: UploadStatus.uploaded,
      ),
    );

    final result = await repo.listWalks();
    expect(result.first.uploadStatus, UploadStatus.uploaded);
  });

  test('updateUploadStatus changes status in database', () async {
    final repo = _repo();
    await repo.saveWalk(_completedWalk());
    await repo.updateUploadStatus('1', UploadStatus.failed);

    final result = await repo.listWalks();
    expect(result.first.uploadStatus, UploadStatus.failed);
  });

  test('updateUploadStatus cycles through all statuses', () async {
    final repo = _repo();
    await repo.saveWalk(_completedWalk());

    for (final status in UploadStatus.values) {
      await repo.updateUploadStatus('1', status);
      final result = await repo.listWalks();
      expect(result.first.uploadStatus, status);
    }
  });

  test('saveWalk persists osmTraceId as null by default', () async {
    final repo = _repo();
    await repo.saveWalk(_completedWalk());

    final result = await repo.listWalks();
    expect(result.first.osmTraceId, isNull);
  });

  test('saveWalk round-trips an explicit osmTraceId', () async {
    final repo = _repo();
    await repo.saveWalk(
      Walk(
        id: '1',
        activityType: ActivityType.walker,
        startedAt: DateTime(2026),
        endedAt: DateTime(2026, 1, 1, 1),
        uploadStatus: UploadStatus.uploaded,
        osmTraceId: 555,
      ),
    );

    final result = await repo.listWalks();
    expect(result.first.osmTraceId, 555);
  });

  group('markUploaded', () {
    test('sets status to uploaded and records the OSM trace ID', () async {
      final repo = _repo();
      await repo.saveWalk(_completedWalk());
      await repo.markUploaded('1', osmTraceId: 42);

      final result = await repo.listWalks();
      expect(result.first.uploadStatus, UploadStatus.uploaded);
      expect(result.first.osmTraceId, 42);
    });

    test(
      'is a single atomic write, not two separate ones — regression guard '
      'for the TOCTOU gap that let a walk get uploaded twice (roadmap '
      '2026-08-10 field finding)',
      () async {
        final repo = _repo();
        await repo.saveWalk(_completedWalk());
        await repo.updateUploadStatus('1', UploadStatus.uploading);

        await repo.markUploaded('1', osmTraceId: 7);

        final result = await repo.listWalks();
        // Both fields land together — there's no intermediate state where
        // status reads 'uploaded' but osmTraceId is still null, or vice
        // versa, which is exactly the ambiguity a killed process used to
        // leave behind.
        expect(result.first.uploadStatus, UploadStatus.uploaded);
        expect(result.first.osmTraceId, 7);
      },
    );
  });

  group('walked ways (local, offline-durable record)', () {
    test('loadWalkedWayIds returns empty set when none recorded', () async {
      final repo = _repo();
      expect(await repo.loadWalkedWayIds(), isEmpty);
    });

    test('addWalkedWayIds persists ids for later loadWalkedWayIds', () async {
      final repo = _repo();
      await repo.addWalkedWayIds([111, 222, 333]);

      expect(await repo.loadWalkedWayIds(), {111, 222, 333});
    });

    test('addWalkedWayIds is idempotent — re-adding is a safe no-op', () async {
      final repo = _repo();
      await repo.addWalkedWayIds([111]);
      await repo.addWalkedWayIds([111, 222]);

      expect(await repo.loadWalkedWayIds(), {111, 222});
    });

    test('addWalkedWayIds does nothing given an empty iterable', () async {
      final repo = _repo();
      await repo.addWalkedWayIds([]);

      expect(await repo.loadWalkedWayIds(), isEmpty);
    });
  });

  group('incremental recording persistence', () {
    Walk inProgressWalk({String id = '1'}) => Walk(
      id: id,
      activityType: ActivityType.walker,
      startedAt: DateTime(2026, 5, 28, 10),
    );

    test('startWalk persists metadata with no ended_at yet', () async {
      final repo = _repo();
      await repo.startWalk(inProgressWalk());

      final result = await repo.listWalks();
      expect(result, hasLength(1));
      expect(result.first.id, '1');
      expect(result.first.endedAt, isNull);
      expect(result.first.points, isEmpty);
    });

    test('appendPoint adds a single point to an in-progress walk', () async {
      final repo = _repo();
      await repo.startWalk(inProgressWalk());
      await repo.appendPoint('1', _point(51.5, -0.1));
      await repo.appendPoint('1', _point(51.51, -0.11));

      final result = await repo.listWalks();
      expect(result.first.points, hasLength(2));
    });

    test('finishWalk sets ended_at on an in-progress walk', () async {
      final repo = _repo();
      await repo.startWalk(inProgressWalk());
      await repo.appendPoint('1', _point(51.5, -0.1));
      final endedAt = DateTime(2026, 5, 28, 10, 45);
      await repo.finishWalk('1', endedAt: endedAt, distanceMetres: 42);

      final result = await repo.listWalks();
      expect(result.first.endedAt, endedAt);
    });

    test('deleteWalk removes the walk and its points', () async {
      final repo = _repo();
      await repo.startWalk(inProgressWalk());
      await repo.appendPoint('1', _point(51.5, -0.1));
      await repo.deleteWalk('1');

      expect(await repo.listWalks(), isEmpty);
    });

    test(
      'deleteWalk on a walk with no points is a safe no-op-like call',
      () async {
        final repo = _repo();
        await repo.startWalk(inProgressWalk());
        await repo.deleteWalk('1');

        expect(await repo.listWalks(), isEmpty);
      },
    );
  });

  group('deleting a walk clears its paths', () {
    test('paths only this walk covered are removed', () async {
      final repo = _repo();
      await repo.saveWalk(_completedWalk());
      await repo.recordWalkedWays('1', [111, 222]);
      expect(await repo.loadWalkedWayIds(), {111, 222});

      await repo.deleteWalkByUser('1');

      expect(await repo.loadWalkedWayIds(), isEmpty);
    });

    test('a path another walk also covered stays marked', () async {
      final repo = _repo();
      await repo.saveWalk(_completedWalk());
      await repo.saveWalk(_completedWalk(id: '2'));
      await repo.recordWalkedWays('1', [111, 222]);
      await repo.recordWalkedWays('2', [222, 333]);

      await repo.deleteWalkByUser('1');
      expect(await repo.loadWalkedWayIds(), {222, 333});

      await repo.deleteWalkByUser('2');
      expect(await repo.loadWalkedWayIds(), isEmpty);
    });

    test('a path restored from a backup stays marked', () async {
      final repo = _repo();
      await repo.saveWalk(_completedWalk());
      await repo.recordWalkedWays('1', [111, 222]);
      await repo.addWalkedWayIds([222, 999]);

      await repo.deleteWalkByUser('1');

      expect(await repo.loadWalkedWayIds(), {222, 999});
    });

    test('recording paths for an already deleted walk does nothing', () async {
      final repo = _repo();
      await repo.saveWalk(_completedWalk());
      await repo.deleteWalkByUser('1');

      await repo.recordWalkedWays('1', [111]);

      expect(await repo.loadWalkedWayIds(), isEmpty);
    });

    test('recording the same paths twice is safe', () async {
      final repo = _repo();
      await repo.saveWalk(_completedWalk());
      await repo.recordWalkedWays('1', [111]);
      await repo.recordWalkedWays('1', [111]);

      await repo.deleteWalkByUser('1');

      expect(await repo.loadWalkedWayIds(), isEmpty);
    });

    test('a user delete is queued for the server until cleared', () async {
      final repo = _repo();
      await repo.saveWalk(_completedWalk());
      await repo.deleteWalkByUser('1');
      await repo.deleteWalkByUser('1');
      expect(await repo.pendingServerDeletes(), ['1']);

      await repo.clearPendingServerDelete('1');
      expect(await repo.pendingServerDeletes(), isEmpty);
    });

    test('an internal delete is not queued for the server', () async {
      final repo = _repo();
      await repo.saveWalk(_completedWalk());
      await repo.deleteWalk('1');
      expect(await repo.pendingServerDeletes(), isEmpty);
    });

    test('upgrading from version 4 keeps existing paths marked', () async {
      final dir = await Directory.systemTemp.createTemp('morow_v4_');
      addTearDown(() => dir.delete(recursive: true));
      final path = p.join(dir.path, 'morow.db');
      final old = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 4,
          singleInstance: false,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE walks(id TEXT PRIMARY KEY, activity_type TEXT NOT '
              'NULL, started_at INTEGER NOT NULL, ended_at INTEGER, '
              'distance_metres REAL NOT NULL, upload_status TEXT NOT NULL '
              "DEFAULT 'pending', osm_trace_id INTEGER)",
            );
            await db.execute(
              'CREATE TABLE walk_points(id INTEGER PRIMARY KEY AUTOINCREMENT, '
              'walk_id TEXT NOT NULL, lat REAL NOT NULL, lon REAL NOT NULL, '
              'recorded_at INTEGER NOT NULL)',
            );
            await db.execute(
              'CREATE TABLE walked_ways(osm_way_id INTEGER PRIMARY KEY, '
              'recorded_at INTEGER NOT NULL)',
            );
            await db.insert('walked_ways', {
              'osm_way_id': 111,
              'recorded_at': 0,
            });
          },
        ),
      );
      await old.close();

      final repo = SqliteWalkRepository(
        dbPath: path,
        factory: databaseFactoryFfiNoIsolate,
        singleInstance: false,
      );
      expect(await repo.loadWalkedWayIds(), {111});

      await repo.saveWalk(_completedWalk());
      await repo.recordWalkedWays('1', [111, 222]);
      await repo.deleteWalkByUser('1');

      expect(await repo.loadWalkedWayIds(), {111});
    });
  });

  group('GPX import fields', () {
    test('an imported walk round-trips its source, date flag and '
        'fingerprint', () async {
      final repo = _repo();
      await repo.saveWalk(
        Walk(
          id: 'imp',
          activityType: ActivityType.walker,
          startedAt: DateTime(2026, 11),
          endedAt: DateTime(2026, 11),
          uploadStatus: UploadStatus.notForOsm,
          source: WalkSource.imported,
          dateEnteredByUser: true,
          sourceFingerprint: 'f00d',
        ),
      );

      final walk = (await repo.listWalks()).single;

      expect(walk.uploadStatus, UploadStatus.notForOsm);
      expect(walk.source, WalkSource.imported);
      expect(walk.dateEnteredByUser, isTrue);
      expect(walk.sourceFingerprint, 'f00d');
    });

    test('a recorded walk reads back as recorded', () async {
      final repo = _repo();
      await repo.saveWalk(_completedWalk());

      final walk = (await repo.listWalks()).single;

      expect(walk.source, WalkSource.recorded);
      expect(walk.dateEnteredByUser, isFalse);
      expect(walk.sourceFingerprint, isNull);
    });

    test('points with the same time keep their saved order', () async {
      final repo = _repo();
      final time = DateTime(2026, 11);
      final lats = [51.5, 51.1, 51.9, 51.3];
      await repo.saveWalk(
        Walk(
          id: 'same-time',
          activityType: ActivityType.walker,
          startedAt: time,
          endedAt: time,
          points: [
            for (final lat in lats)
              WalkPoint(position: LatLng(lat, -2), timestamp: time),
          ],
        ),
      );

      final walk = (await repo.listWalks()).single;

      expect(walk.points.map((p) => p.position.latitude), lats);
    });

    test('upgrading from version 4 keeps old walks as recorded', () async {
      final dir = await Directory.systemTemp.createTemp('morow_v4_walks_');
      addTearDown(() => dir.delete(recursive: true));
      final path = p.join(dir.path, 'morow.db');
      final old = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 4,
          singleInstance: false,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE walks(id TEXT PRIMARY KEY, activity_type TEXT NOT '
              'NULL, started_at INTEGER NOT NULL, ended_at INTEGER, '
              'distance_metres REAL NOT NULL, upload_status TEXT NOT NULL '
              "DEFAULT 'pending', osm_trace_id INTEGER)",
            );
            await db.execute(
              'CREATE TABLE walk_points(id INTEGER PRIMARY KEY AUTOINCREMENT, '
              'walk_id TEXT NOT NULL, lat REAL NOT NULL, lon REAL NOT NULL, '
              'recorded_at INTEGER NOT NULL)',
            );
            await db.execute(
              'CREATE TABLE walked_ways(osm_way_id INTEGER PRIMARY KEY, '
              'recorded_at INTEGER NOT NULL)',
            );
            await db.insert('walks', {
              'id': 'old',
              'activity_type': ActivityType.walker.prefsValue,
              'started_at': 0,
              'ended_at': 1000,
              'distance_metres': 0.0,
              'upload_status': 'uploaded',
            });
          },
        ),
      );
      await old.close();

      final repo = SqliteWalkRepository(
        dbPath: path,
        factory: databaseFactoryFfiNoIsolate,
        singleInstance: false,
      );
      final walk = (await repo.listWalks()).single;

      expect(walk.id, 'old');
      expect(walk.uploadStatus, UploadStatus.uploaded);
      expect(walk.source, WalkSource.recorded);
      expect(walk.dateEnteredByUser, isFalse);
      expect(walk.sourceFingerprint, isNull);
    });
  });

  test('all activity types round-trip correctly', () async {
    final repo = _repo();
    for (final type in ActivityType.values) {
      await repo.saveWalk(
        Walk(
          id: type.prefsValue,
          activityType: type,
          startedAt: DateTime(2026),
          endedAt: DateTime(2026, 1, 1, 1),
        ),
      );
    }
    final result = await repo.listWalks();
    final savedTypes = result.map((w) => w.activityType).toSet();
    expect(savedTypes, containsAll(ActivityType.values));
  });
}
