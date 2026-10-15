import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/councildata/council_way.dart';
import 'package:morow/councildata/council_way_repository.dart';
import 'package:morow/councildata/downloaded_region.dart';
import 'package:morow/councildata/downloaded_region_repository.dart';
import 'package:morow/councildata/offline_first_council_way_repository.dart';
import 'package:morow/prow/prow_designation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _MockLiveRepository extends Mock implements CouncilWayRepository {}

class _MockDownloadedRegionRepository extends Mock
    implements DownloadedRegionRepository {}

CouncilWay _way(String prowRef, List<LatLng> points) => CouncilWay(
  council: 'Herefordshire',
  prowRef: prowRef,
  designation: ProwDesignation.byway,
  points: [points],
  attribution: 'Herefordshire Council, OGL v3.0',
);

DownloadedRegion _region(DateTime downloadedAt) => DownloadedRegion(
  council: 'Herefordshire',
  councilWaysDownloadedAt: downloadedAt,
  councilWaysSourceUpdatedAt: null,
);

// Two ways ~11 km apart, so the downloaded region's box spans
// 52.0-52.1 N, 2.8-2.7 W, and a 2 km view near one end can't see the other.
final CouncilWay _south = _way('HF1', const [
  LatLng(52, -2.8),
  LatLng(52.001, -2.799),
]);
final CouncilWay _north = _way('HF2', const [
  LatLng(52.1, -2.701),
  LatLng(52.1, -2.7),
]);

final CouncilWay _liveWay = _way('LIVE1', const [
  LatLng(51, -2),
  LatLng(51.001, -2),
]);

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    registerFallbackValue(const LatLng(0, 0));
  });

  late _MockLiveRepository live;
  late SqliteDownloadedRegionRepository downloaded;
  late OfflineFirstCouncilWayRepository repo;

  setUp(() {
    live = _MockLiveRepository();
    when(() => live.fetchNearby(any())).thenAnswer((_) async => [_liveWay]);
    downloaded = SqliteDownloadedRegionRepository(
      dbPath: inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
      singleInstance: false,
    );
    repo = OfflineFirstCouncilWayRepository(
      live: live,
      downloaded: downloaded,
    );
  });

  test('uses the live fetch when nothing is downloaded', () async {
    expect(await repo.fetchNearby(const LatLng(52, -2.8)), [_liveWay]);
    verify(() => live.fetchNearby(const LatLng(52, -2.8))).called(1);
  });

  test(
    'inside a downloaded region, returns nearby downloaded ways only and '
    'skips the live fetch',
    () async {
      await downloaded.saveDownloadedRegion(_region(DateTime(2026, 10, 13)), [
        _south,
        _north,
      ]);

      final result = await repo.fetchNearby(const LatLng(52.005, -2.79));

      expect(result!.map((w) => w.prowRef), ['HF1']);
      verifyNever(() => live.fetchNearby(any()));
    },
  );

  test(
    'inside a downloaded region with no ways in view, returns an empty list '
    'without a live fetch',
    () async {
      await downloaded.saveDownloadedRegion(_region(DateTime(2026, 10, 13)), [
        _south,
        _north,
      ]);

      expect(await repo.fetchNearby(const LatLng(52.05, -2.75)), isEmpty);
      verifyNever(() => live.fetchNearby(any()));
    },
  );

  test('outside a downloaded region, uses the live fetch', () async {
    await downloaded.saveDownloadedRegion(_region(DateTime(2026, 10, 13)), [
      _south,
      _north,
    ]);

    expect(await repo.fetchNearby(const LatLng(51, -2)), [_liveWay]);
  });

  test(
    'just outside a downloaded region with the live fetch failing, falls '
    'back to downloaded ways in view',
    () async {
      when(() => live.fetchNearby(any())).thenAnswer((_) async => null);
      await downloaded.saveDownloadedRegion(_region(DateTime(2026, 10, 13)), [
        _south,
        _north,
      ]);

      // ~1 km south of the region's box, so HF1 is still within 2 km.
      final result = await repo.fetchNearby(const LatLng(51.99, -2.8));

      expect(result!.map((w) => w.prowRef), ['HF1']);
    },
  );

  test(
    'far from any download with the live fetch failing, returns null',
    () async {
      when(() => live.fetchNearby(any())).thenAnswer((_) async => null);
      await downloaded.saveDownloadedRegion(_region(DateTime(2026, 10, 13)), [
        _south,
      ]);

      expect(await repo.fetchNearby(const LatLng(51, -2)), isNull);
    },
  );

  test('picks up a download made after the first fetch', () async {
    expect(await repo.fetchNearby(const LatLng(52, -2.8)), [_liveWay]);

    await downloaded.saveDownloadedRegion(_region(DateTime(2026, 10, 13)), [
      _south,
      _north,
    ]);

    final result = await repo.fetchNearby(const LatLng(52, -2.8));
    expect(result!.map((w) => w.prowRef), ['HF1']);
  });

  test('picks up a re-download with changed ways', () async {
    await downloaded.saveDownloadedRegion(_region(DateTime(2026, 10, 13)), [
      _south,
      _north,
    ]);
    await repo.fetchNearby(const LatLng(52, -2.8));

    final moved = _way('HF3', const [LatLng(52, -2.8), LatLng(52.002, -2.8)]);
    await downloaded.saveDownloadedRegion(_region(DateTime(2026, 10, 14)), [
      moved,
      _north,
    ]);

    final result = await repo.fetchNearby(const LatLng(52, -2.8));
    expect(result!.map((w) => w.prowRef), ['HF3']);
  });

  test('goes back to the live fetch once a region is deleted', () async {
    await downloaded.saveDownloadedRegion(_region(DateTime(2026, 10, 13)), [
      _south,
      _north,
    ]);
    await repo.fetchNearby(const LatLng(52, -2.8));

    await downloaded.deleteDownloadedRegion('Herefordshire');

    expect(await repo.fetchNearby(const LatLng(52, -2.8)), [_liveWay]);
  });

  test('a failing local database falls back to the live fetch', () async {
    final broken = _MockDownloadedRegionRepository();
    when(broken.listDownloadedRegions).thenThrow(Exception('corrupt'));
    final brokenRepo = OfflineFirstCouncilWayRepository(
      live: live,
      downloaded: broken,
    );

    expect(await brokenRepo.fetchNearby(const LatLng(52, -2.8)), [_liveWay]);
  });
}
