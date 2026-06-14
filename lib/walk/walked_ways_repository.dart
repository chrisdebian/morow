// Kept as an abstract interface for test injection via mocktail; a
// typedef function would not be mockable.
// ignore: one_member_abstracts
abstract interface class WalkedWaysRepository {
  Future<Set<int>> fetchWalkedWayIds();
}
