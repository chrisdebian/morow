import 'package:latlong2/latlong.dart';
import 'package:morow/councildata/council_way.dart';
import 'package:morow/councildata/council_way_repository.dart';
import 'package:morow/councildata/downloaded_region.dart';
import 'package:morow/councildata/downloaded_region_repository.dart';

/// Serves council ways from the user's downloaded regions when the map is
/// inside one, falling back to [_live] everywhere else.
///
/// Without this, region downloads were saved but never read back - the map
/// always did a live fetch, so a download made no visible difference
/// (reported 2026-10-13).
///
/// "Inside" means the map centre falls within the bounding box of a
/// downloaded authority's ways. Near a border with an authority that has
/// not been downloaded, that neighbour's ways are not shown until the user
/// pans out of the downloaded box - an accepted trade-off for never needing
/// the network inside a downloaded area.
class OfflineFirstCouncilWayRepository implements CouncilWayRepository {
  OfflineFirstCouncilWayRepository({
    required CouncilWayRepository live,
    required DownloadedRegionRepository downloaded,
  })
    // Dart disallows underscore-prefixed named parameters, matching
    // SqliteDownloadedRegionRepository's pattern.
    // ignore: prefer_initializing_formals
    : _live = live,
       // Same underscore-prefixed-field limitation as '_live' above.
       // ignore: prefer_initializing_formals
       _downloaded = downloaded;

  final CouncilWayRepository _live;
  final DownloadedRegionRepository _downloaded;

  // Same radius as CouncilWayApiService and ProwService, so offline results
  // cover exactly the area a live fetch would.
  static const _radiusDegrees = 0.018; // ≈ 2 km

  // The downloaded ways are decoded once and kept in memory - up to ~15,000
  // per authority, far too many to re-read from sqlite on every map pan.
  // _cacheKey records which downloads the cache was built from, so a
  // download or delete made in the region picker is picked up on the next
  // fetch without the two screens needing to share any state.
  String? _cacheKey;
  List<_Box> _regionBoxes = const [];
  List<(_Box, CouncilWay)> _ways = const [];

  @override
  Future<List<CouncilWay>?> fetchNearby(LatLng centre) async {
    await _refreshCacheIfStale();

    final view = _Box(
      south: centre.latitude - _radiusDegrees,
      north: centre.latitude + _radiusDegrees,
      west: centre.longitude - _radiusDegrees,
      east: centre.longitude + _radiusDegrees,
    );
    final nearby = [
      for (final (box, way) in _ways)
        if (box.overlaps(view)) way,
    ];

    if (_regionBoxes.any((box) => box.contains(centre))) return nearby;

    final live = await _live.fetchNearby(centre);
    // Offline or server down outside a downloaded box: still show whatever
    // downloaded ways reach into view, rather than nothing.
    if (live == null && nearby.isNotEmpty) return nearby;
    return live;
  }

  Future<void> _refreshCacheIfStale() async {
    final List<DownloadedRegion> regions;
    try {
      regions = await _downloaded.listDownloadedRegions();
    } on Exception {
      // A broken local database must never take the live layer down too.
      _cacheKey = null;
      _regionBoxes = const [];
      _ways = const [];
      return;
    }
    final key = [
      for (final r in regions)
        '${r.council}@${r.councilWaysDownloadedAt.millisecondsSinceEpoch}',
    ].join('|');
    if (key == _cacheKey) return;

    final regionBoxes = <_Box>[];
    final ways = <(_Box, CouncilWay)>[];
    for (final region in regions) {
      final regionWays = await _downloaded.loadDownloadedWays(region.council);
      _Box? regionBox;
      for (final way in regionWays) {
        final box = _Box.around(way.points);
        if (box == null) continue;
        ways.add((box, way));
        regionBox = regionBox == null ? box : regionBox.union(box);
      }
      if (regionBox != null) regionBoxes.add(regionBox);
    }
    _cacheKey = key;
    _regionBoxes = regionBoxes;
    _ways = ways;
  }
}

class _Box {
  const _Box({
    required this.south,
    required this.north,
    required this.west,
    required this.east,
  });

  final double south;
  final double north;
  final double west;
  final double east;

  /// `null` if [paths] has no points at all.
  static _Box? around(List<List<LatLng>> paths) {
    _Box? box;
    for (final path in paths) {
      for (final pt in path) {
        final point = _Box(
          south: pt.latitude,
          north: pt.latitude,
          west: pt.longitude,
          east: pt.longitude,
        );
        box = box == null ? point : box.union(point);
      }
    }
    return box;
  }

  _Box union(_Box other) => _Box(
    south: south < other.south ? south : other.south,
    north: north > other.north ? north : other.north,
    west: west < other.west ? west : other.west,
    east: east > other.east ? east : other.east,
  );

  bool overlaps(_Box other) =>
      south <= other.north &&
      north >= other.south &&
      west <= other.east &&
      east >= other.west;

  bool contains(LatLng pt) =>
      pt.latitude >= south &&
      pt.latitude <= north &&
      pt.longitude >= west &&
      pt.longitude <= east;
}
