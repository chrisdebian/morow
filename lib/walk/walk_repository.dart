import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/walk.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// How many walks, and old path marks with no walk, have no known owner.
typedef UnownedCount = ({int walks, int paths});

abstract interface class WalkRepository {
  Future<void> saveWalk(Walk walk);

  /// The signed-in person's walks, newest first. For anything shown to them.
  Future<List<Walk>> listWalks();

  /// Everyone's walks on this phone. Only for the backup, which must not lose
  /// one person's walks because another is signed in: never show these.
  Future<List<Walk>> listAllWalks();
  Future<void> updateUploadStatus(String walkId, UploadStatus status);

  /// [walkId]'s status as saved now, which may be newer than the one on a
  /// [Walk] read earlier. Null if the walk is no longer on this phone.
  Future<UploadStatus?> uploadStatus(String walkId);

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

  /// The user chose to delete this walk: removes it as [deleteWalk] does, and
  /// queues the same delete for MOROW's server (see [pendingServerDeletes]),
  /// all in one write so a killed app can't do one without the other.
  Future<void> deleteWalkByUser(String walkId);

  /// Whether [walkId] is known to be the signed-in person's. Check this just
  /// before sending a walk anywhere: false for someone else's walk, one with
  /// no known owner, and when nobody is signed in.
  Future<bool> belongsToSignedIn(String walkId);

  /// Walks the signed-in person deleted that the server hasn't confirmed
  /// deleting yet. Other people's are left out: the server answers "not
  /// found" for them, which would look like a finished delete.
  Future<List<String>> pendingServerDeletes();

  /// The server has confirmed the delete, so stop retrying it.
  Future<void> clearPendingServerDelete(String walkId);

  /// Every OSM way ID the signed-in person has walked, persisted locally.
  /// This is the offline-durable record of "which ways have I not done yet"
  /// — unlike `WalkedWaysRepository.fetchWalkedWayIds`, which requires the
  /// backend and a network connection, this never depends on either.
  Future<Set<int>> loadWalkedWayIds();

  /// Records [osmWayIds] as walked with no link to any walk, which is what a
  /// backup restore has to go on: these stay marked whichever walks are later
  /// deleted. Idempotent, since a retried restore may pass overlapping sets.
  /// They belong to [ownerId], or to whoever is signed in if that's null.
  Future<void> addWalkedWayIds(Iterable<int> osmWayIds, {int? ownerId});

  /// Every walked OSM way ID, by whose it is ([Walk.unknownOwner] if that
  /// isn't known). For the backup, which holds everyone's.
  Future<Map<int, Set<int>>> loadWalkedWaysByOwner();

  /// Records [osmWayIds] as walked by [walkId], so deleting that walk removes
  /// them again unless something else also marked them. Does nothing if the
  /// walk has already been deleted (e.g. while its upload was finishing).
  Future<void> recordWalkedWays(String walkId, Iterable<int> osmWayIds);

  /// How much on this phone has no known owner.
  Future<UnownedCount> countUnowned();

  /// Gives every walk, waiting delete and old path mark with no known owner
  /// to [accountId]. Other people's are left alone.
  Future<void> claimUnowned(int accountId);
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
  //
  // Use [SqliteWalkRepository.forAuth] outside tests.
  //
  // accountId gives the signed-in person's OSM account number, or null if
  // it isn't known. It must not wait for the network. Required, so that no
  // caller can save walks with no owner by forgetting it. ownsUnowned says
  // whether walks with no known owner are theirs, see `ownsOldWalks`.
  SqliteWalkRepository({
    required this._accountId,
    required this._ownsUnowned,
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

  /// The phone's own database, as seen by whoever [auth] says is signed in.
  SqliteWalkRepository.forAuth(OsmAuthService auth)
    : this(
        accountId: () => auth.storedAccountId,
        ownsUnowned: () => auth.ownsOldWalks,
      );

  /// Owner stored in `permanent_way_owners` when the person isn't known. Not
  /// NULL, because SQLite's primary keys treat every NULL as different.
  static const int _unknownOwner = Walk.unknownOwner;

  /// How `walks` stores [ownerId]: there, unknown is NULL.
  static int? _walkOwner(int? ownerId) =>
      ownerId == _unknownOwner ? null : ownerId;

  final Future<int?> Function() _accountId;
  final Future<bool> Function() _ownsUnowned;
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
        version: 7,
        singleInstance: _singleInstance,
        onCreate: (db, _) async {
          await _createSchema(db);
          await _addWalkLinks(db);
          await _addImportColumns(db);
          await _addOwners(db);
        },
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
          if (oldVersion < 5) {
            await _addWalkLinks(db);
          }
          if (oldVersion < 6) {
            await _addImportColumns(db);
          }
          if (oldVersion < 7) {
            await _addOwners(db);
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

  /// Links walked paths to the walks that walked them. Paths already recorded
  /// have no known walk, so they're marked `permanent` and stay marked: an old
  /// walk's delete can't unmark them, and neither can deleting a newer walk
  /// that happens to cover the same path.
  Future<void> _addWalkLinks(Database db) async {
    await db.execute(
      'ALTER TABLE walked_ways ADD COLUMN permanent INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute('UPDATE walked_ways SET permanent = 1');
    await db.execute(
      'CREATE TABLE walk_way_links('
      ' walk_id TEXT NOT NULL,'
      ' osm_way_id INTEGER NOT NULL,'
      ' PRIMARY KEY (walk_id, osm_way_id))',
    );
    await db.execute(
      'CREATE TABLE pending_walk_deletes(walk_id TEXT PRIMARY KEY)',
    );
  }

  /// GPX import: where the walk came from, whether the user typed its date,
  /// and the imported file's fingerprint (to refuse importing it twice).
  Future<void> _addImportColumns(Database db) async {
    await db.execute(
      "ALTER TABLE walks ADD COLUMN source TEXT NOT NULL DEFAULT 'recorded'",
    );
    await db.execute(
      'ALTER TABLE walks ADD COLUMN date_entered_by_user INTEGER NOT NULL'
      ' DEFAULT 0',
    );
    await db.execute(
      'ALTER TABLE walks ADD COLUMN source_fingerprint TEXT',
    );
  }

  /// Whose each walk is, as an OSM account number. Existing rows start with
  /// no known owner. Paths linked to a walk belong to that walk's owner;
  /// `permanent` ones have no walk, and two people can both have marked the
  /// same path, so their owners need a table of their own.
  Future<void> _addOwners(Database db) async {
    await db.execute('ALTER TABLE walks ADD COLUMN owner_id INTEGER');
    await db.execute(
      'ALTER TABLE pending_walk_deletes ADD COLUMN owner_id INTEGER',
    );
    await db.execute(
      'CREATE TABLE permanent_way_owners('
      ' owner_id INTEGER NOT NULL,'
      ' osm_way_id INTEGER NOT NULL,'
      ' PRIMARY KEY (owner_id, osm_way_id))',
    );
    await db.execute(
      'INSERT INTO permanent_way_owners (owner_id, osm_way_id)'
      ' SELECT $_unknownOwner, osm_way_id FROM walked_ways'
      ' WHERE permanent = 1',
    );
  }

  /// The signed-in person's account number, or null if it can't be read:
  /// saving a walk matters more than knowing whose it is.
  Future<int?> _currentOwner() async {
    try {
      return await _accountId();
    } on Exception catch (e) {
      debugPrint('SqliteWalkRepository: account number not read: $e');
      return null;
    }
  }

  /// The owner numbers, as `permanent_way_owners` stores them, whose walks
  /// and paths the signed-in person sees.
  Future<Set<int>> _visibleOwners() async {
    var ownsUnowned = false;
    try {
      ownsUnowned = await _ownsUnowned();
    } on Exception catch (e) {
      debugPrint('SqliteWalkRepository: login not read: $e');
    }
    return {?await _currentOwner(), if (ownsUnowned) _unknownOwner};
  }

  @override
  Future<void> saveWalk(Walk walk) async {
    final db = await _getDb();
    final ownerId = _walkOwner(walk.ownerId ?? await _currentOwner());
    await db.transaction((txn) async {
      await txn.insert('walks', {
        'id': walk.id,
        'activity_type': walk.activityType.prefsValue,
        'started_at': walk.startedAt.millisecondsSinceEpoch,
        'ended_at': walk.endedAt?.millisecondsSinceEpoch,
        'distance_metres': walk.distanceMetres,
        'upload_status': walk.uploadStatus.name,
        'osm_trace_id': walk.osmTraceId,
        'source': walk.source.name,
        'date_entered_by_user': walk.dateEnteredByUser ? 1 : 0,
        'source_fingerprint': walk.sourceFingerprint,
        'owner_id': ownerId,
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
      'owner_id': _walkOwner(walk.ownerId),
    });
    if (walk.ownerId != null) return;
    // Looked up after the insert, so an instant stop's delete can't run
    // before the walk is there and leave it behind.
    final ownerId = await _currentOwner();
    if (ownerId == null) return;
    await db.update(
      'walks',
      {'owner_id': ownerId},
      where: 'id = ? AND owner_id IS NULL',
      whereArgs: [walk.id],
    );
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
    await db.transaction((txn) => _deleteWalkRows(txn, walkId));
  }

  @override
  Future<void> deleteWalkByUser(String walkId) async {
    final db = await _getDb();
    await db.transaction((txn) async {
      final rows = await txn.query(
        'walks',
        columns: ['owner_id'],
        where: 'id = ?',
        whereArgs: [walkId],
      );
      await _deleteWalkRows(txn, walkId);
      await txn.insert('pending_walk_deletes', {
        'walk_id': walkId,
        'owner_id': rows.isEmpty ? null : rows.single['owner_id'],
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    });
  }

  Future<void> _deleteWalkRows(Transaction txn, String walkId) async {
    await txn.delete(
      'walk_points',
      where: 'walk_id = ?',
      whereArgs: [walkId],
    );
    await txn.delete('walks', where: 'id = ?', whereArgs: [walkId]);
    await txn.delete(
      'walk_way_links',
      where: 'walk_id = ?',
      whereArgs: [walkId],
    );
    await txn.rawDelete(
      'DELETE FROM walked_ways WHERE permanent = 0 AND NOT EXISTS '
      '(SELECT 1 FROM walk_way_links l '
      'WHERE l.osm_way_id = walked_ways.osm_way_id)',
    );
  }

  @override
  Future<bool> belongsToSignedIn(String walkId) async {
    final owner = await _currentOwner();
    if (owner == null) return false;
    final db = await _getDb();
    final rows = await db.query(
      'walks',
      columns: ['id'],
      where: 'id = ? AND owner_id = ?',
      whereArgs: [walkId, owner],
    );
    return rows.isNotEmpty;
  }

  @override
  Future<List<String>> pendingServerDeletes() async {
    final owner = await _currentOwner();
    if (owner == null) return [];
    final db = await _getDb();
    final rows = await db.query(
      'pending_walk_deletes',
      where: 'owner_id = ?',
      whereArgs: [owner],
    );
    return [for (final row in rows) row['walk_id']! as String];
  }

  @override
  Future<void> clearPendingServerDelete(String walkId) async {
    final db = await _getDb();
    await db.delete(
      'pending_walk_deletes',
      where: 'walk_id = ?',
      whereArgs: [walkId],
    );
  }

  @override
  Future<List<Walk>> listWalks() async =>
      _listWalks(owners: await _visibleOwners());

  @override
  Future<List<Walk>> listAllWalks() => _listWalks();

  /// Walks belonging to [owners], or everyone's if that's null.
  Future<List<Walk>> _listWalks({Set<int>? owners}) async {
    final db = await _getDb();
    final walkRows = await db.query(
      'walks',
      // Whole numbers, so safe to put in the query itself.
      where: owners == null
          ? null
          : 'COALESCE(owner_id, $_unknownOwner) IN (${owners.join(', ')})',
      orderBy: 'started_at DESC',
    );
    final walks = <Walk>[];

    for (final row in walkRows) {
      final id = row['id']! as String;
      final actType = ActivityType.fromPrefs(row['activity_type']! as String);
      if (actType == null) continue;

      final pointRows = await db.query(
        'walk_points',
        where: 'walk_id = ?',
        whereArgs: [id],
        // id breaks ties: an imported file with no times gives every point
        // the same time, and its route must keep the file's order.
        orderBy: 'recorded_at ASC, id ASC',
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
          source: WalkSource.values.byName(
            row['source'] as String? ?? WalkSource.recorded.name,
          ),
          dateEnteredByUser: (row['date_entered_by_user'] as int? ?? 0) == 1,
          sourceFingerprint: row['source_fingerprint'] as String?,
          ownerId: row['owner_id'] as int?,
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
  Future<UploadStatus?> uploadStatus(String walkId) async {
    final db = await _getDb();
    final rows = await db.query(
      'walks',
      columns: ['upload_status'],
      where: 'id = ?',
      whereArgs: [walkId],
    );
    if (rows.isEmpty) return null;
    return UploadStatus.values.byName(rows.single['upload_status']! as String);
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
    final owners = await _visibleOwners();
    final byOwner = await loadWalkedWaysByOwner();
    return {for (final owner in owners) ...?byOwner[owner]};
  }

  @override
  Future<Map<int, Set<int>>> loadWalkedWaysByOwner() async {
    final db = await _getDb();
    final rows = await db.rawQuery(
      'SELECT owner_id, osm_way_id FROM permanent_way_owners'
      ' UNION SELECT COALESCE(w.owner_id, $_unknownOwner), l.osm_way_id'
      ' FROM walk_way_links l JOIN walks w ON w.id = l.walk_id',
    );
    final byOwner = <int, Set<int>>{};
    for (final row in rows) {
      byOwner
          .putIfAbsent(row['owner_id']! as int, () => {})
          .add(row['osm_way_id']! as int);
    }
    return byOwner;
  }

  @override
  Future<void> addWalkedWayIds(
    Iterable<int> osmWayIds, {
    int? ownerId,
  }) async {
    if (osmWayIds.isEmpty) return;
    final db = await _getDb();
    final owner = ownerId ?? await _currentOwner() ?? _unknownOwner;
    final now = DateTime.now().millisecondsSinceEpoch;
    final batch = db.batch();
    for (final wayId in osmWayIds) {
      batch
        ..insert(
          'walked_ways',
          {'osm_way_id': wayId, 'recorded_at': now, 'permanent': 1},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        )
        ..update(
          'walked_ways',
          {'permanent': 1},
          where: 'osm_way_id = ?',
          whereArgs: [wayId],
        )
        ..insert(
          'permanent_way_owners',
          {'owner_id': owner, 'osm_way_id': wayId},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<void> recordWalkedWays(String walkId, Iterable<int> osmWayIds) async {
    if (osmWayIds.isEmpty) return;
    final db = await _getDb();
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final walk = await txn.query(
        'walks',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [walkId],
      );
      if (walk.isEmpty) return;
      for (final wayId in osmWayIds) {
        await txn.insert('walked_ways', {
          'osm_way_id': wayId,
          'recorded_at': now,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
        await txn.insert('walk_way_links', {
          'walk_id': walkId,
          'osm_way_id': wayId,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  @override
  Future<UnownedCount> countUnowned() async {
    final db = await _getDb();
    final walks = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM walks WHERE owner_id IS NULL',
    );
    final paths = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM permanent_way_owners'
      ' WHERE owner_id = $_unknownOwner',
    );
    return (walks: walks.single['n']! as int, paths: paths.single['n']! as int);
  }

  @override
  Future<void> claimUnowned(int accountId) async {
    final db = await _getDb();
    await db.transaction((txn) async {
      for (final table in ['walks', 'pending_walk_deletes']) {
        await txn.update(
          table,
          {'owner_id': accountId},
          where: 'owner_id IS NULL',
        );
      }
      // They may have marked some of the same paths themselves already.
      await txn.rawInsert(
        'INSERT OR IGNORE INTO permanent_way_owners (owner_id, osm_way_id)'
        ' SELECT ?, osm_way_id FROM permanent_way_owners'
        ' WHERE owner_id = $_unknownOwner',
        [accountId],
      );
      await txn.delete(
        'permanent_way_owners',
        where: 'owner_id = ?',
        whereArgs: [_unknownOwner],
      );
    });
  }
}
