import 'dart:convert';

import 'package:latlong2/latlong.dart';
import 'package:morow/councildata/council_way.dart';
import 'package:morow/councildata/downloaded_region.dart';
import 'package:morow/prow/prow_designation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Kept as an abstract interface for test injection via mocktail; a typedef
/// function would not be mockable.
abstract interface class DownloadedRegionRepository {
  Future<List<DownloadedRegion>> listDownloadedRegions();

  /// Persists [region]'s metadata and [ways] together, replacing any
  /// previous download for the same authority (re-download after the
  /// source data has moved on) in one atomic write.
  Future<void> saveDownloadedRegion(
    DownloadedRegion region,
    List<CouncilWay> ways,
  );

  Future<List<CouncilWay>> loadDownloadedWays(String council);

  Future<void> deleteDownloadedRegion(String council);
}

class SqliteDownloadedRegionRepository implements DownloadedRegionRepository {
  // singleInstance defaults to true, matching SqliteWalkRepository - see
  // its own class doc. Tests pass false because they share one in-memory
  // path (`inMemoryDatabasePath`) across otherwise-unrelated test cases.
  SqliteDownloadedRegionRepository({
    String? dbPath,
    DatabaseFactory? factory,
    bool singleInstance = true,
  })
    // Dart disallows underscore-prefixed named parameters, so the public
    // name 'dbPath' cannot be made an initializing formal for '_dbPath' -
    // matching SqliteWalkRepository's pattern.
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
    // Deliberately its own database file, not a new table bolted onto the
    // existing morow.db - that file's schema version is owned solely by
    // SqliteWalkRepository (see its own class doc), and sqflite resolves
    // onCreate/onUpgrade against the file's actual on-disk version, not
    // per-caller: a second independent openDatabase() call against the
    // same path with its own version/onCreate would race whichever
    // repository happens to open the file first, silently skipping the
    // other's table creation on a fresh install. A separate file sidesteps
    // that entirely with no changes to the existing, well-tested walk data
    // path.
    final path =
        _dbPath ??
        p.join(await getDatabasesPath(), 'morow_downloaded_regions.db');
    _db = await _factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        singleInstance: _singleInstance,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE downloaded_regions('
            ' council TEXT PRIMARY KEY,'
            ' downloaded_at INTEGER NOT NULL,'
            ' source_updated_at INTEGER)',
          );
          await db.execute(
            'CREATE TABLE downloaded_council_ways('
            ' id INTEGER PRIMARY KEY AUTOINCREMENT,'
            ' council TEXT NOT NULL,'
            ' prow_ref TEXT,'
            ' designation TEXT,'
            ' geometry_json TEXT NOT NULL,'
            ' attribution TEXT NOT NULL,'
            ' FOREIGN KEY(council) REFERENCES downloaded_regions(council))',
          );
        },
      ),
    );
    return _db!;
  }

  @override
  Future<List<DownloadedRegion>> listDownloadedRegions() async {
    final db = await _getDb();
    final rows = await db.query('downloaded_regions', orderBy: 'council ASC');
    return rows.map(_parseRegionRow).toList(growable: false);
  }

  DownloadedRegion _parseRegionRow(Map<String, Object?> row) {
    final sourceUpdatedAtMs = row['source_updated_at'] as int?;
    return DownloadedRegion(
      council: row['council']! as String,
      councilWaysDownloadedAt: DateTime.fromMillisecondsSinceEpoch(
        row['downloaded_at']! as int,
      ),
      // isUtc: true - this always came from the backend's UTC-explicit
      // source_updated_at (see backend's date_to_utc_midnight()); without
      // it, fromMillisecondsSinceEpoch reconstructs local wall-clock time,
      // silently shifting the value on any non-UTC machine.
      councilWaysSourceUpdatedAt: sourceUpdatedAtMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              sourceUpdatedAtMs,
              isUtc: true,
            ),
    );
  }

  @override
  Future<void> saveDownloadedRegion(
    DownloadedRegion region,
    List<CouncilWay> ways,
  ) async {
    final db = await _getDb();
    await db.transaction((txn) async {
      await txn.delete(
        'downloaded_council_ways',
        where: 'council = ?',
        whereArgs: [region.council],
      );
      await txn.insert('downloaded_regions', {
        'council': region.council,
        'downloaded_at': region.councilWaysDownloadedAt.millisecondsSinceEpoch,
        'source_updated_at':
            region.councilWaysSourceUpdatedAt?.millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      for (final way in ways) {
        await txn.insert('downloaded_council_ways', {
          'council': way.council,
          'prow_ref': way.prowRef,
          'designation': way.designation?.osmValue,
          'geometry_json': _encodeGeometry(way.points),
          'attribution': way.attribution,
        });
      }
    });
  }

  @override
  Future<List<CouncilWay>> loadDownloadedWays(String council) async {
    final db = await _getDb();
    final rows = await db.query(
      'downloaded_council_ways',
      where: 'council = ?',
      whereArgs: [council],
    );
    return rows.map(_parseWayRow).toList(growable: false);
  }

  CouncilWay _parseWayRow(Map<String, Object?> row) {
    return CouncilWay(
      council: row['council']! as String,
      prowRef: row['prow_ref'] as String?,
      designation: ProwDesignation.fromOsmValue(row['designation'] as String?),
      points: _decodeGeometry(row['geometry_json']! as String),
      attribution: row['attribution']! as String,
    );
  }

  @override
  Future<void> deleteDownloadedRegion(String council) async {
    final db = await _getDb();
    await db.transaction((txn) async {
      await txn.delete(
        'downloaded_council_ways',
        where: 'council = ?',
        whereArgs: [council],
      );
      await txn.delete(
        'downloaded_regions',
        where: 'council = ?',
        whereArgs: [council],
      );
    });
  }

  // [lat, lon] pairs - an internal storage format, independent of the
  // backend API's own [lon, lat] wire format (see CouncilWayApiService).
  String _encodeGeometry(List<List<LatLng>> points) {
    return jsonEncode(
      points
          .map((path) => path.map((pt) => [pt.latitude, pt.longitude]).toList())
          .toList(),
    );
  }

  List<List<LatLng>> _decodeGeometry(String geometryJson) {
    final decoded = jsonDecode(geometryJson) as List<dynamic>;
    return decoded
        .cast<List<dynamic>>()
        .map(
          (path) => path
              .cast<List<dynamic>>()
              .map(
                (pt) => LatLng(
                  (pt[0] as num).toDouble(),
                  (pt[1] as num).toDouble(),
                ),
              )
              .toList(growable: false),
        )
        .toList(growable: false);
  }
}
