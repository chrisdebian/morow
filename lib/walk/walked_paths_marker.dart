import 'package:morow/prow/prow_repository.dart';
import 'package:morow/walk/route_path_fetcher.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_repository.dart';
import 'package:morow/walk/walked_ways_repository.dart';
import 'package:morow/walk/way_matcher.dart';

/// Marks the paths a finished walk covered as walked: matches the walk's
/// points against [ProwWay]s, saves the matches on the phone, then tells
/// MOROW's server.
///
/// Kept apart from the OSM trace upload so that walks which never go to OSM
/// (imported GPX files) can mark their paths too. Recorded walks still call
/// this only after their OSM upload succeeds, as before.
class WalkedPathsMarker {
  const WalkedPathsMarker({
    required WalkRepository walkRepository,
    required WalkedWaysRepository walkedWaysRepository,
  }) : _walkRepo = walkRepository,
       _walkedWaysRepo = walkedWaysRepository;

  final WalkRepository _walkRepo;
  final WalkedWaysRepository _walkedWaysRepo;

  /// Returns the OSM way IDs saved for [walk] (empty if it covered none).
  ///
  /// [onRecorded] runs once the ways are saved on the phone and before the
  /// server is told, so the map can show them at once even with no signal.
  Future<Set<int>> mark(
    Walk walk,
    List<ProwWay> ways, {
    void Function(Set<int> wayIds)? onRecorded,
  }) async {
    final matches = WayMatcher.match(walk.points, ways);
    if (matches.isEmpty) return const {};
    final wayIds = {for (final m in matches) m.osmWayId};

    // Record locally first, unconditionally — the user genuinely walked
    // these ways regardless of whether the network submission below
    // succeeds, and this is the offline-durable "not done yet" record (see
    // WalkRepository.addWalkedWayIds). Backend submission failing (e.g. no
    // signal in the field, the normal case for PRoW walking) must not lose
    // this locally.
    await _walkRepo.recordWalkedWays(walk.id, wayIds);
    onRecorded?.call(wayIds);

    // Tell MOROW's own backend which confirmed ways this walk covered, so
    // the "needs survey" halo can clear for them, and so it's visible from
    // any other device logged into the same OSM account. This is separate
    // from the OSM trace upload, which OSM's servers have no connection to
    // MOROW's own way-tracking data.
    //
    // Checked here, not only before the OSM upload: that can be slow enough
    // for someone else to have signed in since.
    if (await _walkRepo.belongsToSignedIn(walk.id)) {
      await _walkedWaysRepo.submitWalk(walk, matches);
    }
    return wayIds;
  }

  /// Fetches the paths along [walk]'s whole route with [fetcher], then
  /// marks them as [mark] does. For imported walks, which can be anywhere.
  ///
  /// Returns `null` if the paths couldn't be fetched (no signal, say):
  /// nothing is marked then.
  Future<Set<int>?> markAlongRoute(
    Walk walk,
    RoutePathFetcher fetcher, {
    void Function(Set<int> wayIds)? onRecorded,
  }) async {
    final ways = await fetcher.fetchAlong([
      for (final p in walk.points) p.position,
    ]);
    if (ways == null) return null;
    return mark(walk, ways, onRecorded: onRecorded);
  }
}
