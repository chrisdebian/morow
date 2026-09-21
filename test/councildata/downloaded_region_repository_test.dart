import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:morow/councildata/council_way.dart';
import 'package:morow/councildata/downloaded_region.dart';
import 'package:morow/councildata/downloaded_region_repository.dart';
import 'package:morow/prow/prow_designation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// singleInstance: false keeps each call's in-memory database isolated - see
// walk_repository_test.dart's own comment on the same pattern.
SqliteDownloadedRegionRepository _repo() => SqliteDownloadedRegionRepository(
  dbPath: inMemoryDatabasePath,
  factory: databaseFactoryFfiNoIsolate,
  singleInstance: false,
);

CouncilWay _way({
  String council = 'Wiltshire',
  String? prowRef = 'CHIP108',
  ProwDesignation? designation = ProwDesignation.byway,
  List<List<LatLng>> points = const [
    [LatLng(51.5, -0.1), LatLng(51.501, -0.099)],
  ],
  String attribution = 'Wiltshire Council, OGL v3.0',
}) => CouncilWay(
  council: council,
  prowRef: prowRef,
  designation: designation,
  points: points,
  attribution: attribution,
);

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'listDownloadedRegions returns empty list when nothing downloaded',
    () async {
      final repo = _repo();
      expect(await repo.listDownloadedRegions(), isEmpty);
    },
  );

  test('saveDownloadedRegion persists region metadata', () async {
    final repo = _repo();
    await repo.saveDownloadedRegion(
      DownloadedRegion(
        council: 'Wiltshire',
        councilWaysDownloadedAt: DateTime(2026, 9, 21, 10),
        councilWaysSourceUpdatedAt: DateTime.utc(2025, 7, 14),
      ),
      [_way()],
    );

    final result = await repo.listDownloadedRegions();
    expect(result, hasLength(1));
    expect(result.single.council, 'Wiltshire');
    expect(result.single.councilWaysDownloadedAt, DateTime(2026, 9, 21, 10));
    expect(result.single.councilWaysSourceUpdatedAt, DateTime.utc(2025, 7, 14));
  });

  test('saveDownloadedRegion allows a null source_updated_at', () async {
    final repo = _repo();
    await repo.saveDownloadedRegion(
      DownloadedRegion(
        council: 'Enfield',
        councilWaysDownloadedAt: DateTime(2026, 9, 21, 10),
        councilWaysSourceUpdatedAt: null,
      ),
      [_way(council: 'Enfield')],
    );

    final result = await repo.listDownloadedRegions();
    expect(result.single.councilWaysSourceUpdatedAt, isNull);
  });

  test(
    'loadDownloadedWays round-trips geometry, ref, designation and attribution',
    () async {
      final repo = _repo();
      final way = _way();
      await repo.saveDownloadedRegion(
        DownloadedRegion(
          council: 'Wiltshire',
          councilWaysDownloadedAt: DateTime(2026, 9, 21, 10),
          councilWaysSourceUpdatedAt: null,
        ),
        [way],
      );

      final result = await repo.loadDownloadedWays('Wiltshire');

      expect(result, hasLength(1));
      final loaded = result.single;
      expect(loaded.council, 'Wiltshire');
      expect(loaded.prowRef, 'CHIP108');
      expect(loaded.designation, ProwDesignation.byway);
      expect(loaded.attribution, 'Wiltshire Council, OGL v3.0');
      expect(loaded.points, way.points);
    },
  );

  test('loadDownloadedWays handles a null prowRef and designation', () async {
    final repo = _repo();
    await repo.saveDownloadedRegion(
      DownloadedRegion(
        council: 'Wiltshire',
        councilWaysDownloadedAt: DateTime(2026, 9, 21, 10),
        councilWaysSourceUpdatedAt: null,
      ),
      [_way(prowRef: null, designation: null)],
    );

    final result = await repo.loadDownloadedWays('Wiltshire');

    expect(result.single.prowRef, isNull);
    expect(result.single.designation, isNull);
  });

  test(
    'loadDownloadedWays returns empty list for an unknown council',
    () async {
      final repo = _repo();
      expect(await repo.loadDownloadedWays('Not A Real Council'), isEmpty);
    },
  );

  test(
    'saveDownloadedRegion replaces a previous download for the same council',
    () async {
      final repo = _repo();
      await repo.saveDownloadedRegion(
        DownloadedRegion(
          council: 'Wiltshire',
          councilWaysDownloadedAt: DateTime(2026, 9, 20),
          councilWaysSourceUpdatedAt: null,
        ),
        [_way(prowRef: 'OLD1'), _way(prowRef: 'OLD2')],
      );

      await repo.saveDownloadedRegion(
        DownloadedRegion(
          council: 'Wiltshire',
          councilWaysDownloadedAt: DateTime(2026, 9, 21),
          councilWaysSourceUpdatedAt: DateTime.utc(2025, 7, 14),
        ),
        [_way(prowRef: 'NEW1')],
      );

      final regions = await repo.listDownloadedRegions();
      expect(regions, hasLength(1));
      expect(regions.single.councilWaysDownloadedAt, DateTime(2026, 9, 21));

      final ways = await repo.loadDownloadedWays('Wiltshire');
      expect(ways, hasLength(1));
      expect(ways.single.prowRef, 'NEW1');
    },
  );

  test('deleteDownloadedRegion removes both the region and its ways', () async {
    final repo = _repo();
    await repo.saveDownloadedRegion(
      DownloadedRegion(
        council: 'Wiltshire',
        councilWaysDownloadedAt: DateTime(2026, 9, 21),
        councilWaysSourceUpdatedAt: null,
      ),
      [_way()],
    );

    await repo.deleteDownloadedRegion('Wiltshire');

    expect(await repo.listDownloadedRegions(), isEmpty);
    expect(await repo.loadDownloadedWays('Wiltshire'), isEmpty);
  });

  test(
    'deleteDownloadedRegion on an unknown council is a safe no-op',
    () async {
      final repo = _repo();
      await repo.deleteDownloadedRegion('Not A Real Council');
      expect(await repo.listDownloadedRegions(), isEmpty);
    },
  );

  test('multi-path geometry round-trips correctly', () async {
    final repo = _repo();
    final way = _way(
      points: const [
        [LatLng(51.5, -0.1), LatLng(51.501, -0.099)],
        [LatLng(52, -1), LatLng(52.001, -1.001), LatLng(52.002, -1.002)],
      ],
    );
    await repo.saveDownloadedRegion(
      DownloadedRegion(
        council: 'Wiltshire',
        councilWaysDownloadedAt: DateTime(2026, 9, 21),
        councilWaysSourceUpdatedAt: null,
      ),
      [way],
    );

    final result = await repo.loadDownloadedWays('Wiltshire');

    expect(result.single.points, hasLength(2));
    expect(result.single.points, way.points);
  });
}
