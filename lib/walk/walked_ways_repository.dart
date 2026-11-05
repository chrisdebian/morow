import 'package:morow/walk/walk.dart';
import 'package:morow/walk/way_matcher.dart';

// Kept as an abstract interface for test injection via mocktail; a
// typedef function would not be mockable.
abstract interface class WalkedWaysRepository {
  Future<Set<int>> fetchWalkedWayIds();

  /// Submits a completed walk and the ways it covered to the MOROW
  /// backend. Returns true on success. [matches] should already be
  /// filtered to confirmed ways only — see [WayMatcher.match].
  Future<bool> submitWalk(Walk walk, List<WayMatch> matches);

  /// Asks the MOROW backend to delete a walk. Returns true once there's
  /// nothing left to retry, including when the server never had the walk.
  /// Returns false if it should be tried again later (no signal, say).
  Future<bool> deleteWalk(String walkId);
}
