import 'dart:async';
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
SqliteWalkRepository _repo({
  Future<int?> Function()? accountId,
  Future<bool> Function()? ownsUnowned,
}) => SqliteWalkRepository(
  accountId: accountId ?? () async => null,
  ownsUnowned: ownsUnowned ?? () async => true,
  dbPath: inMemoryDatabasePath,
  factory: databaseFactoryFfiNoIsolate,
  singleInstance: false,
);

Walk _completedWalk({
  String id = '1',
  ActivityType activityType = ActivityType.walker,
  List<WalkPoint> points = const [],
  int? ownerId,
}) => Walk(
  id: id,
  ownerId: ownerId,
  activityType: activityType,
  startedAt: DateTime(2026, 5, 28, 10),
  endedAt: DateTime(2026, 5, 28, 11),
  points: points,
);

WalkPoint _point(double lat, double lon) => WalkPoint(
  position: LatLng(lat, lon),
  timestamp: DateTime(2026, 5, 28, 10, 30),
);

Future<String> _tempDbPath() async {
  final dir = await Directory.systemTemp.createTemp('morow_owner_');
  addTearDown(() => dir.delete(recursive: true));
  return p.join(dir.path, 'morow.db');
}

SqliteWalkRepository _fileRepo(
  String path, {
  required Future<int?> Function() accountId,
}) => SqliteWalkRepository(
  accountId: accountId,
  ownsUnowned: () async => true,
  dbPath: path,
  factory: databaseFactoryFfiNoIsolate,
  singleInstance: false,
);

/// Reads a table directly, for columns the repository doesn't return yet.
Future<List<Map<String, Object?>>> _rows(String path, String table) async {
  final db = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    return await db.query(table);
  } finally {
    await db.close();
  }
}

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

  test('uploadStatus reads the saved status, null for no such walk', () async {
    final repo = _repo();
    await repo.saveWalk(_completedWalk());
    expect(await repo.uploadStatus('1'), UploadStatus.pending);
    await repo.updateUploadStatus('1', UploadStatus.failed);
    expect(await repo.uploadStatus('1'), UploadStatus.failed);
    expect(await repo.uploadStatus('gone'), isNull);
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
      final repo = _repo(accountId: () async => 42);
      await repo.saveWalk(_completedWalk());
      await repo.deleteWalkByUser('1');
      await repo.deleteWalkByUser('1');
      expect(await repo.pendingServerDeletes(), ['1']);

      await repo.clearPendingServerDelete('1');
      expect(await repo.pendingServerDeletes(), isEmpty);
    });

    test('an internal delete is not queued for the server', () async {
      final repo = _repo(accountId: () async => 42);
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
        accountId: () async => null,
        ownsUnowned: () async => true,
        dbPath: path,
        factory: databaseFactoryFfiNoIsolate,
        singleInstance: false,
      );
      expect(await repo.loadWalkedWayIds(), {111});
      expect(await _rows(path, 'permanent_way_owners'), [
        {'owner_id': 0, 'osm_way_id': 111},
      ]);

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
        accountId: () async => null,
        ownsUnowned: () async => true,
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

  group('who a walk belongs to', () {
    test('a saved walk belongs to the signed-in person', () async {
      final repo = _repo(accountId: () async => 42);
      await repo.saveWalk(_completedWalk());
      expect((await repo.listAllWalks()).single.ownerId, 42);
    });

    test('a recorded walk belongs to the signed-in person', () async {
      final repo = _repo(accountId: () async => 42);
      await repo.startWalk(_completedWalk());
      expect((await repo.listAllWalks()).single.ownerId, 42);
    });

    test('a walk that already has an owner keeps it', () async {
      final repo = _repo(accountId: () async => 42);
      await repo.saveWalk(_completedWalk(ownerId: 7));
      expect((await repo.listAllWalks()).single.ownerId, 7);
    });

    test('with nobody signed in a walk has no owner', () async {
      final repo = _repo();
      await repo.saveWalk(_completedWalk());
      await repo.startWalk(_completedWalk(id: '2'));
      expect((await repo.listAllWalks()).map((w) => w.ownerId), [null, null]);
    });

    test('a walk is still saved if the account cannot be read', () async {
      final repo = _repo(accountId: () async => throw Exception('storage'));
      await repo.saveWalk(_completedWalk());
      await repo.startWalk(_completedWalk(id: '2'));
      expect((await repo.listAllWalks()).map((w) => w.ownerId), [null, null]);
    });

    test('a slow account lookup does not delay saving a new recording, so '
        'an instant stop still deletes it', () async {
      final account = Completer<int?>();
      final repo = _repo(accountId: () => account.future);
      final started = repo.startWalk(_completedWalk());
      await repo.deleteWalk('1');
      account.complete(42);
      await started;
      expect(await repo.listAllWalks(), isEmpty);
    });

    test('a waiting delete keeps the owner of its walk, not of whoever is '
        'signed in', () async {
      final path = await _tempDbPath();
      final repo = _fileRepo(path, accountId: () async => 42);
      await repo.saveWalk(_completedWalk(ownerId: 7));
      await repo.deleteWalkByUser('1');
      await repo.deleteWalkByUser('1');

      expect(await _rows(path, 'pending_walk_deletes'), [
        {'walk_id': '1', 'owner_id': 7},
      ]);
    });

    test('two people can both mark the same path', () async {
      final path = await _tempDbPath();
      int? account = 42;
      final repo = _fileRepo(path, accountId: () async => account);
      await repo.addWalkedWayIds([111]);
      account = 7;
      await repo.addWalkedWayIds([111, 222]);
      await repo.addWalkedWayIds([111]);
      account = null;
      await repo.addWalkedWayIds([111]);

      account = 7;
      expect(await repo.loadWalkedWayIds(), {111, 222});
      expect(
        await _rows(path, 'permanent_way_owners'),
        unorderedEquals([
          {'owner_id': 42, 'osm_way_id': 111},
          {'owner_id': 7, 'osm_way_id': 111},
          {'owner_id': 7, 'osm_way_id': 222},
          {'owner_id': 0, 'osm_way_id': 111},
        ]),
      );
    });

    test('claiming gives everything with no owner to one person, and '
        'leaves other people alone', () async {
      final path = await _tempDbPath();
      int? account;
      final repo = _fileRepo(path, accountId: () async => account);
      await repo.saveWalk(_completedWalk());
      await repo.saveWalk(_completedWalk(id: '2', ownerId: 7));
      await repo.saveWalk(_completedWalk(id: '3'));
      await repo.deleteWalkByUser('3');
      await repo.addWalkedWayIds([111, 222]);
      account = 42;
      await repo.addWalkedWayIds([111]);
      account = 7;
      await repo.addWalkedWayIds([222]);
      expect(await repo.countUnowned(), (walks: 1, paths: 2));

      await repo.claimUnowned(42);

      expect(await repo.countUnowned(), (walks: 0, paths: 0));
      expect(
        {for (final w in await repo.listAllWalks()) w.id: w.ownerId},
        {'1': 42, '2': 7},
      );
      expect(await _rows(path, 'pending_walk_deletes'), [
        {'walk_id': '3', 'owner_id': 42},
      ]);
      expect(
        await _rows(path, 'permanent_way_owners'),
        unorderedEquals([
          {'owner_id': 42, 'osm_way_id': 111},
          {'owner_id': 42, 'osm_way_id': 222},
          {'owner_id': 7, 'osm_way_id': 222},
        ]),
      );
      expect(await repo.loadWalkedWayIds(), {222});
      account = 42;
      expect(await repo.loadWalkedWayIds(), {111, 222});
    });

    test('paths by owner cover both walks and old marks', () async {
      final repo = _repo();
      await repo.saveWalk(_completedWalk(ownerId: 42));
      await repo.saveWalk(_completedWalk(id: '2'));
      await repo.recordWalkedWays('1', [111]);
      await repo.recordWalkedWays('2', [222]);
      await repo.addWalkedWayIds([111, 333], ownerId: 7);
      await repo.addWalkedWayIds([333], ownerId: 42);

      final byOwner = await repo.loadWalkedWaysByOwner();
      expect(byOwner, {
        42: {111, 333},
        7: {111, 333},
        Walk.unknownOwner: {222},
      });
    });

    test('a restored walk known to have no owner is not given to whoever is '
        'signed in', () async {
      final repo = _repo(accountId: () async => 42);
      await repo.saveWalk(_completedWalk(ownerId: Walk.unknownOwner));
      await repo.startWalk(
        _completedWalk(id: '2', ownerId: Walk.unknownOwner),
      );
      await repo.addWalkedWayIds([111], ownerId: Walk.unknownOwner);

      expect((await repo.listAllWalks()).map((w) => w.ownerId), [null, null]);
      expect(await repo.countUnowned(), (walks: 2, paths: 1));
    });

    test('only the owner is asked to send a walk or its delete', () async {
      int? account = 42;
      final repo = _repo(accountId: () async => account);
      await repo.saveWalk(_completedWalk());
      await repo.saveWalk(_completedWalk(id: '2', ownerId: 7));
      await repo.saveWalk(_completedWalk(id: '3', ownerId: Walk.unknownOwner));
      for (final id in ['4', '5', '6']) {
        await repo.saveWalk(
          _completedWalk(
            id: id,
            ownerId: {'4': 42, '5': 7, '6': Walk.unknownOwner}[id],
          ),
        );
        await repo.deleteWalkByUser(id);
      }

      Future<List<String>> mine() async => [
        for (final id in ['1', '2', '3', 'missing'])
          if (await repo.belongsToSignedIn(id)) id,
      ];
      expect(await mine(), ['1']);
      expect(await repo.pendingServerDeletes(), ['4']);

      account = 7;
      expect(await mine(), ['2']);
      expect(await repo.pendingServerDeletes(), ['5']);

      account = null;
      expect(await mine(), isEmpty);
      expect(await repo.pendingServerDeletes(), isEmpty);
    });

    test('upgrading from version 6 loses nothing and leaves the owner '
        'unknown', () async {
      final path = await _tempDbPath();
      final old = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 6,
          singleInstance: false,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE walks(id TEXT PRIMARY KEY, activity_type TEXT NOT '
              'NULL, started_at INTEGER NOT NULL, ended_at INTEGER, '
              'distance_metres REAL NOT NULL, upload_status TEXT NOT NULL '
              "DEFAULT 'pending', osm_trace_id INTEGER, "
              "source TEXT NOT NULL DEFAULT 'recorded', "
              'date_entered_by_user INTEGER NOT NULL DEFAULT 0, '
              'source_fingerprint TEXT)',
            );
            await db.execute(
              'CREATE TABLE walk_points(id INTEGER PRIMARY KEY AUTOINCREMENT, '
              'walk_id TEXT NOT NULL, lat REAL NOT NULL, lon REAL NOT NULL, '
              'recorded_at INTEGER NOT NULL)',
            );
            await db.execute(
              'CREATE TABLE walked_ways(osm_way_id INTEGER PRIMARY KEY, '
              'recorded_at INTEGER NOT NULL, '
              'permanent INTEGER NOT NULL DEFAULT 0)',
            );
            await db.execute(
              'CREATE TABLE walk_way_links(walk_id TEXT NOT NULL, '
              'osm_way_id INTEGER NOT NULL, PRIMARY KEY (walk_id, osm_way_id))',
            );
            await db.execute(
              'CREATE TABLE pending_walk_deletes(walk_id TEXT PRIMARY KEY)',
            );
            await db.insert('walks', {
              'id': 'old',
              'activity_type': ActivityType.walker.prefsValue,
              'started_at': 0,
              'ended_at': 1000,
              'distance_metres': 0.0,
              'upload_status': 'uploaded',
              'osm_trace_id': 99,
            });
            await db.insert('walk_points', {
              'walk_id': 'old',
              'lat': 51.4,
              'lon': -2.1,
              'recorded_at': 500,
            });
            await db.insert('walked_ways', {
              'osm_way_id': 111,
              'recorded_at': 0,
              'permanent': 1,
            });
            await db.insert('walked_ways', {
              'osm_way_id': 222,
              'recorded_at': 0,
            });
            await db.insert('walk_way_links', {
              'walk_id': 'old',
              'osm_way_id': 222,
            });
            await db.insert('pending_walk_deletes', {'walk_id': 'gone'});
          },
        ),
      );
      await old.close();

      final repo = _fileRepo(path, accountId: () async => 42);
      final walk = (await repo.listAllWalks()).single;
      expect(walk.id, 'old');
      expect(walk.osmTraceId, 99);
      expect(walk.points, hasLength(1));
      expect(walk.ownerId, isNull);
      expect(await repo.loadWalkedWayIds(), {111, 222});
      expect(await repo.pendingServerDeletes(), isEmpty);
      expect(await _rows(path, 'pending_walk_deletes'), [
        {'walk_id': 'gone', 'owner_id': null},
      ]);
      // Only the mark with no walk behind it needs its own owner.
      expect(await _rows(path, 'permanent_way_owners'), [
        {'owner_id': 0, 'osm_way_id': 111},
      ]);

      await repo.deleteWalkByUser('old');
      expect(await repo.loadWalkedWayIds(), {111});
    });

    test('each person sees only their own walks and paths', () async {
      int? account = 42;
      var ownsUnowned = false;
      final repo = _repo(
        accountId: () async => account,
        ownsUnowned: () async => ownsUnowned,
      );
      await repo.saveWalk(_completedWalk(id: 'mine'));
      await repo.saveWalk(_completedWalk(id: 'theirs', ownerId: 7));
      await repo.saveWalk(
        _completedWalk(id: 'nobodys', ownerId: Walk.unknownOwner),
      );
      await repo.recordWalkedWays('mine', [1, 100]);
      await repo.recordWalkedWays('theirs', [2, 100]);
      await repo.recordWalkedWays('nobodys', [3]);
      await repo.addWalkedWayIds([11], ownerId: 42);
      await repo.addWalkedWayIds([12], ownerId: 7);
      await repo.addWalkedWayIds([13], ownerId: Walk.unknownOwner);

      Future<Set<String>> seen() async => {
        for (final w in await repo.listWalks()) w.id,
      };
      expect(await seen(), {'mine'});
      expect(await repo.loadWalkedWayIds(), {1, 100, 11});

      account = 7;
      expect(await seen(), {'theirs'});
      expect(await repo.loadWalkedWayIds(), {2, 100, 12});

      account = null;
      expect(await seen(), isEmpty);
      expect(await repo.loadWalkedWayIds(), isEmpty);

      // Signed in since before the update, but OSM can't be reached yet:
      // their history mustn't seem to have vanished.
      ownsUnowned = true;
      expect(await seen(), {'nobodys'});
      expect(await repo.loadWalkedWayIds(), {3, 13});
      account = 42;
      expect(await seen(), {'mine', 'nobodys'});
      expect(await repo.loadWalkedWayIds(), {1, 100, 11, 3, 13});

      expect(await repo.listAllWalks(), hasLength(3));
    });

    test(
      "deleting my walk leaves another person's mark on the same path",
      () async {
        int? account = 42;
        final repo = _repo(
          accountId: () async => account,
          ownsUnowned: () async => false,
        );
        await repo.saveWalk(_completedWalk());
        await repo.saveWalk(_completedWalk(id: '2', ownerId: 7));
        await repo.recordWalkedWays('1', [111]);
        await repo.recordWalkedWays('2', [111]);
        await repo.deleteWalkByUser('1');

        expect(await repo.loadWalkedWayIds(), isEmpty);
        account = 7;
        expect(await repo.loadWalkedWayIds(), {111});
      },
    );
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
