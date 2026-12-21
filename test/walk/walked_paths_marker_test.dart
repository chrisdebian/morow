import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/prow/prow_designation.dart';
import 'package:morow/prow/prow_repository.dart';
import 'package:morow/walk/route_path_fetcher.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_repository.dart';
import 'package:morow/walk/walked_paths_marker.dart';
import 'package:morow/walk/walked_ways_repository.dart';
import 'package:morow/walk/way_matcher.dart';

class _MockWalkRepository extends Mock implements WalkRepository {}

class _MockWalkedWaysRepository extends Mock implements WalkedWaysRepository {}

class _MockProwRepository extends Mock implements ProwRepository {}

WalkPoint _point(double lat, double lon) =>
    WalkPoint(position: LatLng(lat, lon), timestamp: DateTime(2026, 11, 28));

Walk _walk() => Walk(
  id: 'w1',
  activityType: ActivityType.walker,
  startedAt: DateTime(2026, 11, 28),
  points: [_point(51.4000, -2.1000), _point(51.4010, -2.1000)],
);

const _nearWay = ProwWay(
  osmId: 1,
  designation: ProwDesignation.publicFootpath,
  points: [LatLng(51.4000, -2.1000), LatLng(51.4010, -2.1000)],
);

const _farWay = ProwWay(
  osmId: 2,
  designation: ProwDesignation.publicFootpath,
  points: [LatLng(52, -1), LatLng(52.0010, -1)],
);

void main() {
  late _MockWalkRepository walkRepo;
  late _MockWalkedWaysRepository walkedWaysRepo;
  late WalkedPathsMarker marker;

  setUpAll(() {
    registerFallbackValue(_walk());
    registerFallbackValue(<WayMatch>[]);
    registerFallbackValue(<int>{});
    registerFallbackValue(const LatLng(0, 0));
  });

  setUp(() {
    walkRepo = _MockWalkRepository();
    walkedWaysRepo = _MockWalkedWaysRepository();
    when(
      () => walkRepo.belongsToSignedIn(any()),
    ).thenAnswer((_) async => true);
    when(
      () => walkRepo.recordWalkedWays(any(), any()),
    ).thenAnswer((_) async {});
    when(
      () => walkedWaysRepo.submitWalk(any(), any()),
    ).thenAnswer((_) async => true);
    marker = WalkedPathsMarker(
      walkRepository: walkRepo,
      walkedWaysRepository: walkedWaysRepo,
    );
  });

  test("another person's walk is marked on the phone but not sent to the "
      'server', () async {
    when(
      () => walkRepo.belongsToSignedIn('w1'),
    ).thenAnswer((_) async => false);

    expect(await marker.mark(_walk(), [_nearWay]), {1});

    verify(() => walkRepo.recordWalkedWays('w1', {1})).called(1);
    verifyNever(() => walkedWaysRepo.submitWalk(any(), any()));
  });

  test('saves matched ways on the phone, then tells the server', () async {
    final events = <String>[];
    when(() => walkRepo.recordWalkedWays(any(), any())).thenAnswer((_) async {
      events.add('saved');
    });
    when(() => walkedWaysRepo.submitWalk(any(), any())).thenAnswer((_) async {
      events.add('sent');
      return true;
    });

    final wayIds = await marker.mark(
      _walk(),
      [_nearWay, _farWay],
      onRecorded: (_) => events.add('shown'),
    );

    expect(wayIds, {1});
    expect(events, ['saved', 'shown', 'sent']);
    verify(() => walkRepo.recordWalkedWays('w1', {1})).called(1);
    final sent =
        verify(
              () => walkedWaysRepo.submitWalk(any(), captureAny()),
            ).captured.single
            as List<WayMatch>;
    expect(sent.map((m) => m.osmWayId), [1]);
  });

  test('does nothing when the walk covered no paths', () async {
    var shown = false;

    final wayIds = await marker.mark(
      _walk(),
      [_farWay],
      onRecorded: (_) => shown = true,
    );

    expect(wayIds, isEmpty);
    expect(shown, isFalse);
    verifyNever(() => walkRepo.recordWalkedWays(any(), any()));
    verifyNever(() => walkedWaysRepo.submitWalk(any(), any()));
  });

  test('keeps the ways saved on the phone when the server fails', () async {
    when(
      () => walkedWaysRepo.submitWalk(any(), any()),
    ).thenAnswer((_) async => false);

    final wayIds = await marker.mark(_walk(), [_nearWay]);

    expect(wayIds, {1});
    verify(() => walkRepo.recordWalkedWays('w1', {1})).called(1);
  });

  group('markAlongRoute', () {
    late _MockProwRepository prowRepo;
    late RoutePathFetcher fetcher;

    setUp(() {
      prowRepo = _MockProwRepository();
      fetcher = RoutePathFetcher(prowRepository: prowRepo);
    });

    test('fetches the paths along the route and marks them', () async {
      when(
        () => prowRepo.fetchNearby(any()),
      ).thenAnswer((_) async => [_nearWay, _farWay]);

      final wayIds = await marker.markAlongRoute(_walk(), fetcher);

      expect(wayIds, {1});
      verify(() => walkRepo.recordWalkedWays('w1', {1})).called(1);
      verify(() => walkedWaysRepo.submitWalk(any(), any())).called(1);
    });

    test('marks nothing when the paths cannot be fetched', () async {
      when(() => prowRepo.fetchNearby(any())).thenAnswer((_) async => null);

      expect(await marker.markAlongRoute(_walk(), fetcher), isNull);
      verifyNever(() => walkRepo.recordWalkedWays(any(), any()));
      verifyNever(() => walkedWaysRepo.submitWalk(any(), any()));
    });
  });
}
