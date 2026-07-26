import 'package:latlong2/latlong.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/walk.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

abstract interface class WalkRepository {
  Future<void> saveWalk(Walk walk);
  Future<List<Walk>> listWalks();
  Future<void> updateUploadStatus(String walkId, UploadStatus status);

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
  SqliteWalkRepository({String? dbPath, DatabaseFactory? factory})
    // Dart disallows underscore-prefixed named parameters, so the public
    // name 'dbPath' cannot be made an initializing formal for '_dbPath'.
    // ignore: prefer_initializing_formals
    : _dbPath = dbPath,
      _factory = factory ?? databaseFactory;

  final String? _dbPath;
  final DatabaseFactory _factory;
  Database? _db;

  Future<Database> _getDb() async {
    if (_db != null) return _db!;
    final path = _dbPath ?? p.join(await getDatabasesPath(), 'morow.db');
    _db = await _factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        singleInstance: false,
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
      " upload_status TEXT NOT NULL DEFAULT 'pending')",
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
