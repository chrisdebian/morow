import 'package:flutter_test/flutter_test.dart';
import 'package:morow/gamification/scoring.dart';

void main() {
  group('Scoring.basePoints', () {
    test('1 km gives 10 points', () {
      expect(Scoring.basePoints(1000), equals(10));
    });

    test('100 m gives 1 point', () {
      expect(Scoring.basePoints(100), equals(1));
    });

    test('99 m gives 0 points (floor rounding)', () {
      expect(Scoring.basePoints(99), equals(0));
    });

    test('0 m gives 0 points', () {
      expect(Scoring.basePoints(0), equals(0));
    });
  });

  group('Scoring.rarityMultiplier', () {
    test('rare paths give 3× multiplier', () {
      expect(Scoring.rarityMultiplier(PathRarity.rare), equals(3));
    });

    test('uncommon paths give 2× multiplier', () {
      expect(Scoring.rarityMultiplier(PathRarity.uncommon), equals(2));
    });

    test('common paths give 1× multiplier', () {
      expect(Scoring.rarityMultiplier(PathRarity.common), equals(1));
    });
  });

  group('Scoring.calculatePoints', () {
    test('1 km on rare path gives 30 points', () {
      expect(Scoring.calculatePoints(1000, PathRarity.rare), equals(30));
    });

    test('1 km on uncommon path gives 20 points', () {
      expect(Scoring.calculatePoints(1000, PathRarity.uncommon), equals(20));
    });

    test('1 km on common path gives 10 points', () {
      expect(Scoring.calculatePoints(1000, PathRarity.common), equals(10));
    });

    test('short walk below 100 m scores 0 regardless of rarity', () {
      expect(Scoring.calculatePoints(50, PathRarity.rare), equals(0));
    });
  });
}
