import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_history_screen.dart';
import 'package:morow/walk/walk_repository.dart';

class _MockWalkRepository extends Mock implements WalkRepository {}

Widget _wrap(WalkRepository repo) => MaterialApp(
  home: WalkHistoryScreen(walkRepository: repo),
);

Walk _walk({
  String id = '1',
  ActivityType activityType = ActivityType.walker,
  DateTime? startedAt,
  DateTime? endedAt,
}) {
  final start = startedAt ?? DateTime(2026, 5, 28, 9);
  final end = endedAt ?? DateTime(2026, 5, 28, 10, 30);
  return Walk(
    id: id,
    activityType: activityType,
    startedAt: start,
    endedAt: end,
  );
}

void main() {
  group('WalkHistoryScreen', () {
    late _MockWalkRepository repo;

    setUp(() => repo = _MockWalkRepository());

    testWidgets('shows loading indicator while future is pending', (
      tester,
    ) async {
      final completer = Completer<List<Walk>>();
      when(() => repo.listWalks()).thenAnswer((_) => completer.future);
      await tester.pumpWidget(_wrap(repo));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      completer.complete([]);
    });

    testWidgets('shows empty state when no walks', (tester) async {
      when(() => repo.listWalks()).thenAnswer((_) async => []);
      await tester.pumpWidget(_wrap(repo));
      await tester.pumpAndSettle();
      expect(find.text('No walks recorded yet.'), findsOneWidget);
      expect(
        find.text('Start a walk on the map to see it here.'),
        findsOneWidget,
      );
    });

    testWidgets('shows one tile per walk', (tester) async {
      when(() => repo.listWalks()).thenAnswer(
        (_) async => [_walk(id: 'a'), _walk(id: 'b'), _walk(id: 'c')],
      );
      await tester.pumpWidget(_wrap(repo));
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsNWidgets(3));
    });

    testWidgets('tile shows formatted date', (tester) async {
      when(() => repo.listWalks()).thenAnswer(
        (_) async => [_walk(startedAt: DateTime(2026, 5, 28, 9, 5))],
      );
      await tester.pumpWidget(_wrap(repo));
      await tester.pumpAndSettle();
      expect(find.text('28 May 2026  09:05'), findsOneWidget);
    });

    testWidgets('tile shows activity type and points in subtitle', (
      tester,
    ) async {
      when(() => repo.listWalks()).thenAnswer(
        (_) async => [_walk(activityType: ActivityType.cyclist)],
      );
      await tester.pumpWidget(_wrap(repo));
      await tester.pumpAndSettle();
      expect(find.textContaining('Cyclist'), findsOneWidget);
      expect(find.textContaining('pts'), findsOneWidget);
    });

    testWidgets('tile shows duration', (tester) async {
      when(() => repo.listWalks()).thenAnswer(
        (_) async => [
          _walk(
            startedAt: DateTime(2026, 5, 28, 9),
            endedAt: DateTime(2026, 5, 28, 10, 30),
          ),
        ],
      );
      await tester.pumpWidget(_wrap(repo));
      await tester.pumpAndSettle();
      expect(find.text('1h 30m'), findsOneWidget);
    });

    testWidgets('tile shows cloud_done icon for uploaded walk', (tester) async {
      when(() => repo.listWalks()).thenAnswer(
        (_) async => [
          Walk(
            id: '1',
            activityType: ActivityType.walker,
            startedAt: DateTime(2026),
            uploadStatus: UploadStatus.uploaded,
          ),
        ],
      );
      await tester.pumpWidget(_wrap(repo));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.cloud_done), findsOneWidget);
    });

    testWidgets('tile shows cloud_off icon for failed walk', (tester) async {
      when(() => repo.listWalks()).thenAnswer(
        (_) async => [
          Walk(
            id: '1',
            activityType: ActivityType.walker,
            startedAt: DateTime(2026),
            uploadStatus: UploadStatus.failed,
          ),
        ],
      );
      await tester.pumpWidget(_wrap(repo));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.cloud_off), findsOneWidget);
    });

    testWidgets('tile shows cloud_queue icon for pending walk', (tester) async {
      when(() => repo.listWalks()).thenAnswer(
        (_) async => [_walk()],
      );
      await tester.pumpWidget(_wrap(repo));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.cloud_queue), findsOneWidget);
    });
  });

  group('formatters', () {
    test('formatWalkDate formats correctly', () {
      expect(
        formatWalkDate(DateTime(2026, 5, 28, 9, 5)),
        '28 May 2026  09:05',
      );
    });

    test('formatWalkDuration under one hour', () {
      expect(
        formatWalkDuration(const Duration(minutes: 45, seconds: 3)),
        '45m 03s',
      );
    });

    test('formatWalkDuration one hour or more', () {
      expect(
        formatWalkDuration(const Duration(hours: 1, minutes: 30)),
        '1h 30m',
      );
    });

    test('formatWalkDistance under 1 km', () {
      expect(formatWalkDistance(450), '450 m');
    });

    test('formatWalkDistance 1 km or more', () {
      expect(formatWalkDistance(2500), '2.50 km');
    });
  });
}
