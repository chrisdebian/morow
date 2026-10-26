import 'package:flutter_test/flutter_test.dart';
import 'package:morow/walk/upload_coordinator.dart';

void main() {
  late UploadCoordinator coordinator;

  setUp(() {
    coordinator = UploadCoordinator();
  });

  test('tryAcquire succeeds for a walk with no upload in flight', () {
    expect(coordinator.tryAcquire('walk-1'), isTrue);
  });

  test('tryAcquire fails for a walk already held', () {
    expect(coordinator.tryAcquire('walk-1'), isTrue);
    expect(coordinator.tryAcquire('walk-1'), isFalse);
  });

  test('tryAcquire is independent per walk id', () {
    expect(coordinator.tryAcquire('walk-1'), isTrue);
    expect(coordinator.tryAcquire('walk-2'), isTrue);
  });

  test('release frees the lock so a later tryAcquire succeeds', () {
    expect(coordinator.tryAcquire('walk-1'), isTrue);
    coordinator.release('walk-1');
    expect(coordinator.tryAcquire('walk-1'), isTrue);
  });

  test('release is a safe no-op when nothing was acquired', () {
    expect(() => coordinator.release('never-acquired'), returnsNormally);
  });

  test('uploadedTraceId is null for a walk never marked uploaded', () {
    expect(coordinator.uploadedTraceId('walk-1'), isNull);
  });

  test('markUploaded is remembered after the lock is released', () {
    expect(coordinator.tryAcquire('walk-1'), isTrue);
    coordinator
      ..markUploaded('walk-1', 12345)
      ..release('walk-1');
    expect(coordinator.tryAcquire('walk-1'), isTrue);
    expect(coordinator.uploadedTraceId('walk-1'), 12345);
  });

  test('markUploaded is independent per walk id', () {
    coordinator.markUploaded('walk-1', 12345);
    expect(coordinator.uploadedTraceId('walk-2'), isNull);
  });
}
