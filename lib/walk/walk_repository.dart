import 'package:latlong2/latlong.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/walk.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

abstract interface class WalkRepository {
  Future<void> saveWalk(Walk walk);
  Future<List<Walk>> listWalks();
  Future<void> updateUploadStatus(String walkId, UploadStatus status);

  /// Records a walk as successfully uploaded, together with the OSM trace
  /// ID that proves it — in a single atomic write, unlike calling
  /// [updateUploadStatus] alone. The ID is what lets a future retry
  /// distinguish "genuinely never uploaded" from "uploaded, but the app
  /// died before this write landed" (which [updateUploadStatus] alone
  /// can't tell apart) — see roadmap 2026-08-10 field finding for the
  /// real-world duplicate-upload this closes.
  Future<void> markUploaded(String walkId, {required int osmTraceId});

  /// Persists a walk's metadata the moment recording starts, with no points
  /// yet and `endedAt` left unset. Together with [appendPoint] and
  /// [finishWalk], this lets an in-progress walk survive the app process
  /// being killed mid-walk (e.g. by Android under memory pressure) — the
  /// previous design held every point in memory until a normal stop
  /// completed, so a kill at any point lost the walk entirely, with no
  /// partial trace. See roadmap Technical Debt / 2026-08-04 field test.
  Future<void> startWalk(Walk walk);

  /// Appends a single point to [walkId] as it arrives, rather than waiting
  /// for the walk to finish. Safe to call frequently (one call per GPS fix).
  Future<void> appendPoint(String walkId, WalkPoint point);

  /// Marks [walkId] as finished, recording [endedAt] and the final
  /// [distanceMetres] — the points themselves are already persisted via
  /// prior [appendPoint] calls, so this only updates the `walks` row.
  Future<void> finishWalk(
    String walkId, {
    required DateTime endedAt,
    required double distanceMetres,
  });

  /// Removes a walk and its points entirely — used both for a negligible
  /// walk (accidental start/stop tap, matching the pre-existing "don't save
  /// negligible walks" behaviour) and for an orphaned walk recovered on
  /// launch with no points at all (killed before a single GPS fix arrived).
  Future<void> deleteWalk(String walkId);

  /// Every OSM way ID confirmed as walked, persisted locally. This is the
  /// offline-durable record of "which ways have I not done yet" — unlike
  /// `WalkedWaysRepository.fetchWalkedWayIds`, which requires the backend
  /// and a network connection, this never depends on either.
  Future<Set<int>> loadWalkedWayIds();

  /// Records [osmWayIds] as walked. Idempotent — re-recording an already
  /// known way ID is a safe no-op, since there's no "unwalk" operation and
  /// callers (e.g. a retried backup restore) may pass overlapping sets.
  Future<void> addWalkedWayIds(Iterable<int> osmWayIds);
}

class SqliteWalkRepository implements WalkRepository {
  // singleInstance defaults to true - required for the real on-disk
  // morow.db, which multiple SqliteWalkRepository instances (main.dart's
  // app-lifetime BackupService, MapScreen's own repo, Settings screen's own
  // BackupService) all open concurrently. With singleInstance: true,
  // sqflite caches and shares one native connection per path across all of
  // them, serialising access; with singleInstance: false each gets its own
  // connection, and two connections to the same file can genuinely
  // deadlock/collide (SQLITE_BUSY), as happened for real on-device
  // 2026-08-21 during a backup restore. Tests explicitly pass
  // singleInstance: false because they share one in-memory path
  // (`inMemoryDatabasePath`) across otherwise-unrelated test cases, and
  // need each one isolated rather than sharing a cached connection.
  SqliteWalkRepository({
    String? dbPath,
    DatabaseFactory? factory,
    bool singleInstance = true,
  }) // Dart disallows underscore-prefixed named parameters, so the public
    // names 'dbPath'/'singleInstance' cannot be made initializing formals
    // for '_dbPath'/'_singleInstance'.
    // ignore: prefer_initializing_formals
    : _dbPath = dbPath,
       _factory = factory ?? databaseFactory,
       // Same underscore-prefixed-field limitation as '_dbPath' above.
       // ignore: prefer_initializing_formals
       _singleInstance = singleInstance;

  final String? _dbPath;
  final DatabaseFactory _factory;
  final bool _singleInstance;
  Database? _db;

  Future<Database> _getDb() async {
    if (_db != null) return _db!;
    final path = _dbPath ?? p.join(await getDatabasesPath(), 'morow.db');
    _db = await _factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 4,
        singleInstance: _singleInstance,
        onCreate: (db, _) => _createSchema(db),
        onUpgrade: (db, oldVersion, _) async {
          if (oldVersion < 2) {
            await db.execute(
              'ALTER TABLE walks ADD COLUMN upload_status TEXT NOT NULL'
              " DEFAULT 'pending'",
            );
          }
          if (oldVersion < 3) {
            await _createWalkedWaysTable(db);
          }
          if (oldVersion < 4) {
            await db.execute(
              'ALTER TABLE walks ADD COLUMN osm_trace_id INTEGER',
            );
          }
        },
      ),
    );
    return _db!;
  }

  Future<void> _createSchema(Database db) async {
    await db.execute(
      'CREATE TABLE walks('
      ' id TEXT PRIMARY KEY,'
      ' activity_type TEXT NOT NULL,'
      ' started_at INTEGER NOT NULL,'
      ' ended_at INTEGER,'
      ' distance_metres REAL NOT NULL,'
      " upload_status TEXT NOT NULL DEFAULT 'pending',"
      ' osm_trace_id INTEGER)',
    );
    await db.execute(
      'CREATE TABLE walk_points('
      ' id INTEGER PRIMARY KEY AUTOINCREMENT,'
      ' walk_id TEXT NOT NULL,'
      ' lat REAL NOT NULL,'
      ' lon REAL NOT NULL,'
      ' recorded_at INTEGER NOT NULL,'
      ' FOREIGN KEY(walk_id) REFERENCES walks(id))',
    );
    await _createWalkedWaysTable(db);
  }

  Future<void> _createWalkedWaysTable(Database db) async {
    await db.execute(
      'CREATE TABLE IF NOT EXISTS walked_ways('
      ' osm_way_id INTEGER PRIMARY KEY,'
      ' recorded_at INTEGER NOT NULL)',
    );
  }

  @override
  Future<void> saveWalk(Walk walk) async {
    final db = await _getDb();
    await db.transaction((txn) async {
      await txn.insert('walks', {
        'id': walk.id,
        'activity_type': walk.activityType.prefsValue,
        'started_at': walk.startedAt.millisecondsSinceEpoch,
        'ended_at': walk.endedAt?.millisecondsSinceEpoch,
        'distance_metres': walk.distanceMetres,
        'upload_status': walk.uploadStatus.name,
        'osm_trace_id': walk.osmTraceId,
      });
      for (final point in walk.points) {
        await txn.insert('walk_points', {
          'walk_id': walk.id,
          'lat': point.position.latitude,
          'lon': point.position.longitude,
          'recorded_at': point.timestamp.millisecondsSinceEpoch,
        });
      }
    });
  }

  @override
  Future<void> startWalk(Walk walk) async {
    final db = await _getDb();
    await db.insert('walks', {
      'id': walk.id,
      'activity_type': walk.activityType.prefsValue,
      'started_at': walk.startedAt.millisecondsSinceEpoch,
      'ended_at': null,
      'distance_metres': 0.0,
      'upload_status': walk.uploadStatus.name,
    });
  }

  @override
  Future<void> appendPoint(String walkId, WalkPoint point) async {
    final db = await _getDb();
    await db.insert('walk_points', {
      'walk_id': walkId,
      'lat': point.position.latitude,
      'lon': point.position.longitude,
      'recorded_at': point.timestamp.millisecondsSinceEpoch,
    });
  }

  @override
  Future<void> finishWalk(
    String walkId, {
    required DateTime endedAt,
    required double distanceMetres,
  }) async {
    final db = await _getDb();
    await db.update(
      'walks',
      {
        'ended_at': endedAt.millisecondsSinceEpoch,
        'distance_metres': distanceMetres,
      },
      where: 'id = ?',
      whereArgs: [walkId],
    );
  }

  @override
  Future<void> deleteWalk(String walkId) async {
    final db = await _getDb();
    await db.transaction((txn) async {
      await txn.delete(
        'walk_points',
        where: 'walk_id = ?',
        whereArgs: [walkId],
      );
      await txn.delete('walks', where: 'id = ?', whereArgs: [walkId]);
    });
  }

  @override
  Future<List<Walk>> listWalks() async {
    final db = await _getDb();
    final walkRows = await db.query('walks', orderBy: 'started_at DESC');
    final walks = <Walk>[];

    for (final row in walkRows) {
      final id = row['id']! as String;
      final actType = ActivityType.fromPrefs(row['activity_type']! as String);
      if (actType == null) continue;

      final pointRows = await db.query(
        'walk_points',
        where: 'walk_id = ?',
        whereArgs: [id],
        orderBy: 'recorded_at ASC',
      );

      final points = pointRows
          .map(
            (p) => WalkPoint(
              position: LatLng(p['lat']! as double, p['lon']! as double),
              timestamp: DateTime.fromMillisecondsSinceEpoch(
                p['recorded_at']! as int,
              ),
            ),
          )
          .toList();

      final endedAtMs = row['ended_at'] as int?;
      final uploadStatusStr = row['upload_status'] as String? ?? 'pending';
      walks.add(
        Walk(
          id: id,
          activityType: actType,
          startedAt: DateTime.fromMillisecondsSinceEpoch(
            row['started_at']! as int,
          ),
          endedAt: endedAtMs == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(endedAtMs),
          uploadStatus: UploadStatus.values.byName(uploadStatusStr),
          osmTraceId: row['osm_trace_id'] as int?,
          points: points,
        ),
      );
    }
    return walks;
  }

  @override
  Future<void> updateUploadStatus(String walkId, UploadStatus status) async {
    final db = await _getDb();
    await db.update(
      'walks',
      {'upload_status': status.name},
      where: 'id = ?',
      whereArgs: [walkId],
    );
  }

  @override
  Future<void> markUploaded(String walkId, {required int osmTraceId}) async {
    final db = await _getDb();
    await db.update(
      'walks',
      {'upload_status': UploadStatus.uploaded.name, 'osm_trace_id': osmTraceId},
      where: 'id = ?',
      whereArgs: [walkId],
    );
  }

  @override
  Future<Set<int>> loadWalkedWayIds() async {
    final db = await _getDb();
    final rows = await db.query('walked_ways', columns: ['osm_way_id']);
    return rows.map((row) => row['osm_way_id']! as int).toSet();
  }

  @override
  Future<void> addWalkedWayIds(Iterable<int> osmWayIds) async {
    if (osmWayIds.isEmpty) return;
    final db = await _getDb();
    final now = DateTime.now().millisecondsSinceEpoch;
    final batch = db.batch();
    for (final wayId in osmWayIds) {
      batch.insert(
        'walked_ways',
        {'osm_way_id': wayId, 'recorded_at': now},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    await batch.commit(noResult: true);
  }
}
