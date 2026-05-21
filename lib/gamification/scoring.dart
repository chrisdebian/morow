/// Rarity tier of a public right of way, derived from usage data.
enum PathRarity {
  /// Walked by very few people — 3× point multiplier.
  rare,

  /// Moderately walked — 2× point multiplier.
  uncommon,

  /// Heavily walked — 1× point multiplier (no bonus).
  common,
}

/// Pure scoring logic — no Flutter dependency; fully unit-testable.
abstract class Scoring {
  /// Base points for a walk: 1 point per 100 metres, floored.
  static int basePoints(double distanceMetres) =>
      (distanceMetres / 100).floor();

  /// Multiplier for [rarity]: rare = 3, uncommon = 2, common = 1.
  static int rarityMultiplier(PathRarity rarity) => switch (rarity) {
    PathRarity.rare => 3,
    PathRarity.uncommon => 2,
    PathRarity.common => 1,
  };

  /// Total points for walking [distanceMetres] on a path of [rarity].
  static int calculatePoints(double distanceMetres, PathRarity rarity) =>
      basePoints(distanceMetres) * rarityMultiplier(rarity);
}
