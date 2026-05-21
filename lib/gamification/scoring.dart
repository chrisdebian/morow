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
  /// Any completed walk (distance > 0) earns at least 1 point — so a short
  /// right of way still scores when combined with the rarity multiplier.
  static int basePoints(double distanceMetres) {
    if (distanceMetres <= 0) return 0;
    final calculated = (distanceMetres / 100).floor();
    return calculated < 1 ? 1 : calculated;
  }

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
