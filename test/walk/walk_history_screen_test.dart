import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/gpx_file_picker.dart';
import 'package:morow/walk/gpx_import_screen.dart';
import 'package:morow/walk/gpx_importer.dart';
import 'package:morow/walk/osm_trace_deleter.dart';
import 'package:morow/walk/osm_trace_uploader.dart';
import 'package:morow/walk/upload_coordinator.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_history_screen.dart';
import 'package:morow/walk/walk_repository.dart';
import 'package:morow/walk/walk_trace_screen.dart';

class _MockWalkRepository extends Mock implements WalkRepository {}

class _MockOsmTraceUploader extends Mock implements OsmTraceUploader {}

class _MockOsmTraceDeleter extends Mock implements OsmTraceDeleter {}

Widget _wrap(
  WalkRepository repo, {
  OsmTraceUploader? traceUploader,
  OsmTraceDeleter? traceDeleter,
  UploadCoordinator? uploadCoordinator,
  GpxImporter? gpxImporter,
  GpxFilePicker? gpxFilePicker,
}) => MaterialApp(
  home: WalkHistoryScreen(
    walkRepository: repo,
    traceUploader: traceUploader,
    traceDeleter: traceDeleter,
    uploadCoordinator: uploadCoordinator ?? UploadCoordinator(),
    gpxImporter: gpxImporter,
    gpxFilePicker: gpxFilePicker,
  ),
);

class _NoFilePicker implements GpxFilePicker {
  @override
  Future<PickedFile?> pickFile() async => null;
}

class _OneFilePicker implements GpxFilePicker {
  @override
  Future<PickedFile?> pickFile() async => PickedFile(
    name: 'walk.gpx',
    bytes: Uint8List.fromList(
      utf8.encode(
        '''
<gpx><trk><trkseg>
  <trkpt lat="51.5" lon="-2.2"><time>2026-11-01T09:00:00Z</time></trkpt>
</trkseg></trk></gpx>
''',
      ),
    ),
  );
}

Walk _walk({
  String id = '1',
  ActivityType activityType = ActivityType.walker,
  DateTime? startedAt,
  DateTime? endedAt,
  List<WalkPoint>? points,
}) {
  final start = startedAt ?? DateTime(2026, 5, 28, 9);
  final end = endedAt ?? DateTime(2026, 5, 28, 10, 30);
  return Walk(
    id: id,
    activityType: activityType,
    startedAt: start,
    endedAt: end,
    points: points,
  );
}

void main() {
  setUpAll(() {
    registerFallbackValue(_walk());
    registerFallbackValue(UploadStatus.pending);
  });

  group('WalkHistoryScreen', () {
    late _MockWalkRepository repo;

    setUp(() {
      repo = _MockWalkRepository();
      when(
        () => repo.belongsToSignedIn(any()),
      ).thenAnswer((_) async => true);
      when(
        () => repo.uploadStatus(any()),
      ).thenAnswer((_) async => UploadStatus.pending);
      when(
        () => repo.updateUploadStatus(any(), any()),
      ).thenAnswer((_) async {});
    });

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

    testWidgets(
      'pending walk icon is not tappable when no traceUploader given',
      (tester) async {
        when(() => repo.listWalks()).thenAnswer((_) async => [_walk()]);
        await tester.pumpWidget(_wrap(repo));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Not yet uploaded — tap to retry'), findsNothing);
      },
    );

    testWidgets(
      'tapping a pending walk icon retries the upload and shows uploaded',
      (tester) async {
        final uploader = _MockOsmTraceUploader();
        final walk = _walk();
        when(() => repo.listWalks()).thenAnswer((_) async => [walk]);
        when(
          () => repo.updateUploadStatus(any(), any()),
        ).thenAnswer((_) async {});
        when(
          () => repo.markUploaded(any(), osmTraceId: any(named: 'osmTraceId')),
        ).thenAnswer((_) async {});
        when(
          () => uploader.uploadTrace(any(), trigger: any(named: 'trigger')),
        ).thenAnswer((_) async => 12345);

        await tester.pumpWidget(_wrap(repo, traceUploader: uploader));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Not yet uploaded — tap to retry'));
        await tester.pumpAndSettle();

        verify(
          () => uploader.uploadTrace(walk, trigger: any(named: 'trigger')),
        ).called(1);
        verify(
          () => repo.markUploaded(walk.id, osmTraceId: 12345),
        ).called(1);
      },
    );

    testWidgets(
      'tapping a failed walk icon retries and shows failed again on error',
      (tester) async {
        final uploader = _MockOsmTraceUploader();
        final walk = _walk();
        when(() => repo.listWalks()).thenAnswer(
          (_) async => [
            Walk(
              id: walk.id,
              activityType: walk.activityType,
              startedAt: walk.startedAt,
              endedAt: walk.endedAt,
              uploadStatus: UploadStatus.failed,
            ),
          ],
        );
        when(
          () => repo.updateUploadStatus(any(), any()),
        ).thenAnswer((_) async {});
        when(
          () => uploader.uploadTrace(any(), trigger: any(named: 'trigger')),
        ).thenAnswer((_) async => null);

        await tester.pumpWidget(_wrap(repo, traceUploader: uploader));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Not yet uploaded — tap to retry'));
        await tester.pumpAndSettle();

        verify(
          () => repo.updateUploadStatus(walk.id, UploadStatus.failed),
        ).called(1);
      },
    );

    testWidgets('tapping retry sends nothing if the walk is on OSM', (
      tester,
    ) async {
      final uploader = _MockOsmTraceUploader();
      when(() => repo.listWalks()).thenAnswer((_) async => [_walk()]);
      when(
        () => repo.uploadStatus('1'),
      ).thenAnswer((_) async => UploadStatus.failed);
      when(
        () => repo.markUploaded(any(), osmTraceId: any(named: 'osmTraceId')),
      ).thenAnswer((_) async {});
      when(
        () => uploader.findTrace(any(), trigger: any(named: 'trigger')),
      ).thenAnswer((_) async => (listRead: true, traceId: 777));

      await tester.pumpWidget(_wrap(repo, traceUploader: uploader));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tap to retry'));
      await tester.pumpAndSettle();

      verifyNever(
        () => uploader.uploadTrace(any(), trigger: any(named: 'trigger')),
      );
      verifyInOrder([
        () => repo.uploadStatus('1'),
        () => repo.updateUploadStatus('1', UploadStatus.uploading),
        () => repo.markUploaded('1', osmTraceId: 777),
      ]);
    });

    testWidgets("tapping retry never uploads another person's walk", (
      tester,
    ) async {
      final uploader = _MockOsmTraceUploader();
      when(() => repo.listWalks()).thenAnswer((_) async => [_walk()]);
      when(
        () => repo.belongsToSignedIn('1'),
      ).thenAnswer((_) async => false);

      await tester.pumpWidget(_wrap(repo, traceUploader: uploader));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tap to retry'));
      await tester.pumpAndSettle();

      verifyNever(
        () => uploader.uploadTrace(any(), trigger: any(named: 'trigger')),
      );
      verifyNever(() => repo.updateUploadStatus(any(), any()));
      expect(
        find.textContaining("isn't linked to the OpenStreetMap account"),
        findsOneWidget,
      );
    });

    testWidgets('shows a visible "Tap to retry" label for a pending walk', (
      tester,
    ) async {
      final uploader = _MockOsmTraceUploader();
      when(() => repo.listWalks()).thenAnswer((_) async => [_walk()]);

      await tester.pumpWidget(_wrap(repo, traceUploader: uploader));
      await tester.pumpAndSettle();

      expect(find.text('Tap to retry'), findsOneWidget);
    });

    testWidgets('does not show "Tap to retry" label when no traceUploader', (
      tester,
    ) async {
      when(() => repo.listWalks()).thenAnswer((_) async => [_walk()]);

      await tester.pumpWidget(_wrap(repo));
      await tester.pumpAndSettle();

      expect(find.text('Tap to retry'), findsNothing);
    });

    testWidgets(
      'shows a spinner and "Retrying…" while the retry is in flight, '
      'and ignores a second tap until it completes',
      (tester) async {
        final uploader = _MockOsmTraceUploader();
        final walk = _walk();
        final uploadCompleter = Completer<int?>();
        when(() => repo.listWalks()).thenAnswer((_) async => [walk]);
        when(
          () => repo.updateUploadStatus(any(), any()),
        ).thenAnswer((_) async {});
        when(
          () => repo.markUploaded(any(), osmTraceId: any(named: 'osmTraceId')),
        ).thenAnswer((_) async {});
        when(
          () => uploader.uploadTrace(any(), trigger: any(named: 'trigger')),
        ).thenAnswer((_) => uploadCompleter.future);

        await tester.pumpWidget(_wrap(repo, traceUploader: uploader));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Tap to retry'));
        await tester.pump();

        expect(find.text('Retrying…'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        // A tap while retrying should not start a second concurrent upload.
        await tester.tap(find.text('Retrying…'));
        await tester.pump();
        verify(
          () => uploader.uploadTrace(walk, trigger: any(named: 'trigger')),
        ).called(1);

        uploadCompleter.complete(12345);
        await tester.pumpAndSettle();

        expect(find.text('Retrying…'), findsNothing);
        verify(
          () => repo.markUploaded(walk.id, osmTraceId: 12345),
        ).called(1);
      },
    );

    testWidgets('uploaded walk icon is never tappable', (tester) async {
      final uploader = _MockOsmTraceUploader();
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
      await tester.pumpWidget(_wrap(repo, traceUploader: uploader));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Not yet uploaded — tap to retry'), findsNothing);
      verifyNever(
        () => uploader.uploadTrace(any(), trigger: any(named: 'trigger')),
      );
    });

    testWidgets('tapping a walk opens its trace on the map', (tester) async {
      final walk = _walk(
        points: [
          WalkPoint(
            position: const LatLng(51.5, -2.1),
            timestamp: DateTime(2026, 5, 28, 9),
          ),
          WalkPoint(
            position: const LatLng(51.51, -2.11),
            timestamp: DateTime(2026, 5, 28, 9, 5),
          ),
        ],
      );
      when(() => repo.listWalks()).thenAnswer((_) async => [walk]);
      await tester.pumpWidget(_wrap(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(ListTile));
      await tester.pumpAndSettle();

      expect(find.byType(WalkTraceScreen), findsOneWidget);
    });

    testWidgets('tapping the retry icon does not also open the trace screen', (
      tester,
    ) async {
      final uploader = _MockOsmTraceUploader();
      when(() => repo.listWalks()).thenAnswer(
        (_) async => [
          Walk(
            id: '1',
            activityType: ActivityType.walker,
            startedAt: DateTime(2026),
          ),
        ],
      );
      when(
        () => uploader.uploadTrace(any(), trigger: any(named: 'trigger')),
      ).thenAnswer((_) async => 42);
      when(
        () => repo.markUploaded(any(), osmTraceId: any(named: 'osmTraceId')),
      ).thenAnswer((_) async {});

      await tester.pumpWidget(_wrap(repo, traceUploader: uploader));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Not yet uploaded — tap to retry'));
      await tester.pump();

      expect(find.byType(WalkTraceScreen), findsNothing);
    });

    testWidgets('swiping a walk shows a delete confirmation dialog', (
      tester,
    ) async {
      when(() => repo.listWalks()).thenAnswer((_) async => [_walk()]);
      await tester.pumpWidget(_wrap(repo));
      await tester.pumpAndSettle();

      await tester.drag(find.byType(Dismissible), const Offset(-500, 0));
      await tester.pumpAndSettle();

      expect(find.text('Delete this walk?'), findsOneWidget);
      verifyNever(() => repo.deleteWalkByUser(any()));
    });

    testWidgets(
      'delete confirmation for a non-uploaded walk warns it cannot be undone',
      (tester) async {
        when(() => repo.listWalks()).thenAnswer((_) async => [_walk()]);
        await tester.pumpWidget(_wrap(repo));
        await tester.pumpAndSettle();

        await tester.drag(find.byType(Dismissible), const Offset(-500, 0));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'This walk will be permanently removed from your history. '
            'This cannot be undone.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'delete confirmation for an uploaded walk notes the OSM trace stays',
      (tester) async {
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

        await tester.drag(find.byType(Dismissible), const Offset(-500, 0));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'This removes it from your history and from MOROW. Its paths '
            'come off your map, unless another walk covered them or an older '
            'version of MOROW recorded it. It has already been uploaded to '
            'OpenStreetMap, so its trace stays there.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'cancelling the confirmation keeps the walk and never deletes it',
      (tester) async {
        final walk = _walk();
        when(() => repo.listWalks()).thenAnswer((_) async => [walk]);
        await tester.pumpWidget(_wrap(repo));
        await tester.pumpAndSettle();

        await tester.drag(find.byType(Dismissible), const Offset(-500, 0));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(find.byType(Dismissible), findsOneWidget);
        verifyNever(() => repo.deleteWalkByUser(any()));
      },
    );

    testWidgets(
      'confirming delete calls the repository and removes the walk',
      (tester) async {
        final walk = _walk(id: 'to-delete');
        var listCalls = 0;
        when(() => repo.listWalks()).thenAnswer((_) async {
          listCalls++;
          return listCalls == 1 ? [walk] : [];
        });
        when(() => repo.deleteWalkByUser(any())).thenAnswer((_) async {});

        await tester.pumpWidget(_wrap(repo));
        await tester.pumpAndSettle();

        await tester.drag(find.byType(Dismissible), const Offset(-500, 0));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();

        verify(() => repo.deleteWalkByUser('to-delete')).called(1);
        expect(find.text('Walk deleted'), findsOneWidget);
        expect(find.text('No walks recorded yet.'), findsOneWidget);
      },
    );
  });

  group('WalkHistoryScreen: removing the OSM trace', () {
    late _MockWalkRepository repo;
    late _MockOsmTraceDeleter deleter;

    final uploadedWalk = Walk(
      id: 'up',
      activityType: ActivityType.walker,
      startedAt: DateTime(2026),
      uploadStatus: UploadStatus.uploaded,
      osmTraceId: 777,
    );

    setUp(() {
      repo = _MockWalkRepository();
      deleter = _MockOsmTraceDeleter();
      var listCalls = 0;
      when(() => repo.listWalks()).thenAnswer((_) async {
        listCalls++;
        return listCalls == 1 ? [uploadedWalk] : [];
      });
      when(() => repo.deleteWalkByUser(any())).thenAnswer((_) async {});
    });

    Future<void> openDialog(
      WidgetTester tester, {
      bool withDeleter = true,
    }) async {
      await tester.pumpWidget(
        _wrap(repo, traceDeleter: withDeleter ? deleter : null),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Dismissible), const Offset(-500, 0));
      await tester.pumpAndSettle();
    }

    testWidgets('offers an unticked box for a walk with an OSM trace', (
      tester,
    ) async {
      await openDialog(tester);

      expect(find.text('Also remove it from OpenStreetMap'), findsOneWidget);
      final box = tester.widget<CheckboxListTile>(
        find.byType(CheckboxListTile),
      );
      expect(box.value, isFalse);
      expect(
        find.text(
          'This removes it from your history and from MOROW. Its paths '
          'come off your map, unless another walk covered them or an older '
          'version of MOROW recorded it. It was also uploaded to '
          'OpenStreetMap.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('no box when no deleter is available', (tester) async {
      await openDialog(tester, withDeleter: false);

      expect(find.byType(CheckboxListTile), findsNothing);
      expect(find.textContaining('so its trace stays there'), findsOneWidget);
    });

    testWidgets('no box for a walk with no OSM trace', (tester) async {
      when(() => repo.listWalks()).thenAnswer((_) async => [_walk()]);
      await openDialog(tester);

      expect(find.byType(CheckboxListTile), findsNothing);
    });

    testWidgets('leaving the box unticked keeps the OSM trace', (
      tester,
    ) async {
      await openDialog(tester);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      verify(() => repo.deleteWalkByUser('up')).called(1);
      verifyNever(() => deleter.deleteTrace(any()));
      expect(find.text('Walk deleted'), findsOneWidget);
    });

    testWidgets('ticking the box removes the OSM trace too', (tester) async {
      when(() => deleter.deleteTrace(any())).thenAnswer((_) async => true);
      await openDialog(tester);
      await tester.tap(find.text('Also remove it from OpenStreetMap'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      verify(() => repo.deleteWalkByUser('up')).called(1);
      verify(() => deleter.deleteTrace(777)).called(1);
      expect(
        find.text('Walk deleted, and removed from OpenStreetMap'),
        findsOneWidget,
      );
    });

    testWidgets('if OSM removal fails the walk is still deleted', (
      tester,
    ) async {
      when(() => deleter.deleteTrace(any())).thenAnswer((_) async => false);
      await openDialog(tester);
      await tester.tap(find.text('Also remove it from OpenStreetMap'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      verify(() => repo.deleteWalkByUser('up')).called(1);
      expect(
        find.text(
          "Walk deleted. Couldn't remove it from OpenStreetMap. You can "
          'delete it on the OSM website.',
        ),
        findsOneWidget,
      );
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

  group('imported walks', () {
    late _MockWalkRepository repo;

    setUp(() {
      repo = _MockWalkRepository();
      when(
        () => repo.belongsToSignedIn(any()),
      ).thenAnswer((_) async => true);
    });

    testWidgets('an imported walk with times is labelled "Imported"', (
      tester,
    ) async {
      final walk = Walk(
        id: 'imp',
        activityType: ActivityType.walker,
        startedAt: DateTime(2026, 11, 1, 9),
        endedAt: DateTime(2026, 11, 1, 9, 45),
        source: WalkSource.imported,
        uploadStatus: UploadStatus.notForOsm,
      );
      when(() => repo.listWalks()).thenAnswer((_) async => [walk]);
      await tester.pumpWidget(_wrap(repo));
      await tester.pumpAndSettle();

      expect(find.text('1 Nov 2026  09:00'), findsOneWidget);
      expect(find.text('Walker  •  0 pts\nImported'), findsOneWidget);
      expect(find.text('45m 00s'), findsOneWidget);
      expect(find.byIcon(Icons.smartphone), findsOneWidget);
    });

    testWidgets('a walk with an entered date shows no time or duration', (
      tester,
    ) async {
      final walk = Walk(
        id: 'imp',
        activityType: ActivityType.walker,
        startedAt: DateTime(2025, 6, 14),
        endedAt: DateTime(2025, 6, 14),
        source: WalkSource.imported,
        dateEnteredByUser: true,
        uploadStatus: UploadStatus.notForOsm,
      );
      when(() => repo.listWalks()).thenAnswer((_) async => [walk]);
      await tester.pumpWidget(_wrap(repo));
      await tester.pumpAndSettle();

      expect(find.text('14 Jun 2025'), findsOneWidget);
      expect(
        find.text('Walker  •  0 pts\nImported, date entered by you'),
        findsOneWidget,
      );
      expect(find.text('duration unknown'), findsOneWidget);
    });

    testWidgets('a recorded walk has no source label', (tester) async {
      when(() => repo.listWalks()).thenAnswer((_) async => [_walk()]);
      await tester.pumpWidget(_wrap(repo));
      await tester.pumpAndSettle();

      expect(find.textContaining('Imported'), findsNothing);
    });

    testWidgets('no Import button without an importer', (tester) async {
      when(() => repo.listWalks()).thenAnswer((_) async => []);
      await tester.pumpWidget(_wrap(repo));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Import a walk (GPX file)'), findsNothing);
    });

    testWidgets('the Import button opens the import screen', (tester) async {
      when(() => repo.listWalks()).thenAnswer((_) async => []);
      await tester.pumpWidget(
        _wrap(
          repo,
          gpxImporter: GpxImporter(repository: repo),
          gpxFilePicker: _NoFilePicker(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Import a walk (GPX file)'));
      await tester.pumpAndSettle();

      expect(find.byType(GpxImportScreen), findsOneWidget);
    });

    testWidgets('after an import the list refreshes and says so', (
      tester,
    ) async {
      final saved = <Walk>[];
      when(() => repo.listWalks()).thenAnswer((_) async => [...saved]);
      when(() => repo.saveWalk(any())).thenAnswer((inv) async {
        saved.add(inv.positionalArguments.first as Walk);
      });
      await tester.pumpWidget(
        _wrap(
          repo,
          gpxImporter: GpxImporter(repository: repo),
          gpxFilePicker: _OneFilePicker(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No walks recorded yet.'), findsOneWidget);

      await tester.tap(find.byTooltip('Import a walk (GPX file)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose a GPX file'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Import'));
      await tester.pumpAndSettle();

      final title = formatWalkDate(DateTime.utc(2026, 11, 1, 9).toLocal());
      expect(find.text('Walk imported: $title'), findsOneWidget);
      expect(find.text('Walker  •  0 pts\nImported'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('walkTitle and walkSourceLabel', () {
    test('formatWalkDay and formatWalkTime split formatWalkDate', () {
      final dt = DateTime(2026, 3, 7, 8, 4);
      expect(formatWalkDay(dt), '7 Mar 2026');
      expect(formatWalkTime(dt), '08:04');
      expect(formatWalkDate(dt), '7 Mar 2026  08:04');
    });
  });
}
