import 'package:flutter_test/flutter_test.dart';
import 'package:morow/map/map_screen.dart';

void main() {
  final now = DateTime(2026, 7, 27, 12);
  const threshold = Duration(seconds: 30);

  test('does not restart when never recording (no timestamp yet)', () {
    expect(
      shouldRestartGpsSubscription(
        now: now,
        lastPointTimestamp: null,
        lastRestartAttempt: null,
        staleThreshold: threshold,
      ),
      isFalse,
    );
  });

  test('does not restart when the last point is within the threshold', () {
    expect(
      shouldRestartGpsSubscription(
        now: now,
        lastPointTimestamp: now.subtract(const Duration(seconds: 29)),
        lastRestartAttempt: null,
        staleThreshold: threshold,
      ),
      isFalse,
    );
  });

  test('restarts once the last point exceeds the threshold', () {
    expect(
      shouldRestartGpsSubscription(
        now: now,
        lastPointTimestamp: now.subtract(const Duration(seconds: 31)),
        lastRestartAttempt: null,
        staleThreshold: threshold,
      ),
      isTrue,
    );
  });

  test('restarts exactly at the threshold boundary', () {
    expect(
      shouldRestartGpsSubscription(
        now: now,
        lastPointTimestamp: now.subtract(threshold),
        lastRestartAttempt: null,
        staleThreshold: threshold,
      ),
      isTrue,
    );
  });

  test('does not restart again immediately after a recent attempt', () {
    expect(
      shouldRestartGpsSubscription(
        now: now,
        lastPointTimestamp: now.subtract(const Duration(seconds: 40)),
        lastRestartAttempt: now.subtract(const Duration(seconds: 5)),
        staleThreshold: threshold,
      ),
      isFalse,
    );
  });

  test('restarts again once the throttle window has passed', () {
    expect(
      shouldRestartGpsSubscription(
        now: now,
        lastPointTimestamp: now.subtract(const Duration(seconds: 40)),
        lastRestartAttempt: now.subtract(const Duration(seconds: 31)),
        staleThreshold: threshold,
      ),
      isTrue,
    );
  });
}
