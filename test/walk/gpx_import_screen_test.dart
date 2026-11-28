import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/gpx_file_picker.dart';
import 'package:morow/walk/gpx_import_screen.dart';
import 'package:morow/walk/gpx_importer.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_history_screen.dart';
import 'package:morow/walk/walk_repository.dart';

class _MockWalkRepository extends Mock implements WalkRepository {}

class _FakePicker implements GpxFilePicker {
  _FakePicker(this.file);

  PickedFile? file;

  @override
  Future<PickedFile?> pickFile() async => file;
}

PickedFile _file(String text, {String name = 'walk.gpx'}) =>
    PickedFile(name: name, bytes: Uint8List.fromList(utf8.encode(text)));

const _withTimes = '''
<gpx>
  <trk>
    <name>Round the hill</name>
    <trkseg>
      <trkpt lat="51.5" lon="-2.2"><time>2026-11-01T09:00:00Z</time></trkpt>
      <trkpt lat="51.51" lon="-2.2"><time>2026-11-01T09:45:00Z</time></trkpt>
    </trkseg>
  </trk>
</gpx>
''';

const _noTimes = '''
<gpx>
  <trk>
    <trkseg>
      <trkpt lat="51.5" lon="-2.2"/>
      <trkpt lat="51.51" lon="-2.2"/>
    </trkseg>
  </trk>
</gpx>
''';

final DateTime _today = DateTime(2026, 11, 24);

/// Hosts the import screen behind a button, so the walk it pops with can be
/// checked.
class _Host extends StatefulWidget {
  const _Host({required this.importer, required this.picker});

  final GpxImporter importer;
  final GpxFilePicker picker;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  Walk? result;
  bool popped = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: TextButton(
      onPressed: () async {
        final walk = await Navigator.of(context).push<Walk>(
          MaterialPageRoute(
            builder: (_) => GpxImportScreen(
              importer: widget.importer,
              filePicker: widget.picker,
              today: _today,
            ),
          ),
        );
        setState(() {
          result = walk;
          popped = true;
        });
      },
      child: const Text('open'),
    ),
  );
}

void main() {
  late _MockWalkRepository repo;
  late _FakePicker picker;
  late GpxImporter importer;

  setUpAll(() {
    registerFallbackValue(
      Walk(id: 'x', activityType: ActivityType.walker, startedAt: _today),
    );
  });

  setUp(() {
    repo = _MockWalkRepository();
    when(() => repo.listWalks()).thenAnswer((_) async => []);
    when(() => repo.saveWalk(any())).thenAnswer((_) async {});
    picker = _FakePicker(null);
    importer = GpxImporter(repository: repo, newId: () => 'imp-1');
  });

  Future<_HostState> open(WidgetTester tester) async {
    // Tall enough that the whole preview is built without scrolling.
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: _Host(importer: importer, picker: picker),
      ),
    );
    final host = tester.state<_HostState>(find.byType(_Host));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return host;
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Finder importButton() => find.widgetWithText(FilledButton, 'Import');

  testWidgets('starts with an explanation and a file button only', (
    tester,
  ) async {
    await open(tester);

    expect(find.text('Import a walk (GPX file)'), findsOneWidget);
    expect(
      find.textContaining('not uploaded to OpenStreetMap'),
      findsOneWidget,
    );
    expect(
      find.textContaining('MOROW marks the paths you walked'),
      findsOneWidget,
    );
    expect(find.textContaining('stay on this phone'), findsNothing);
    expect(find.text('Choose a GPX file'), findsOneWidget);
    expect(importButton(), findsNothing);
  });

  testWidgets('cancelling the file picker changes nothing', (tester) async {
    await open(tester);
    await choose(tester, 'Choose a GPX file');

    expect(find.text('Choose a GPX file'), findsOneWidget);
    expect(find.byKey(const Key('gpx_import_error')), findsNothing);
  });

  testWidgets('a file with times shows the preview and imports', (
    tester,
  ) async {
    picker.file = _file(_withTimes);
    final host = await open(tester);
    await choose(tester, 'Choose a GPX file');

    expect(find.text('walk.gpx'), findsOneWidget);
    expect(find.text('Round the hill'), findsOneWidget);
    final start = DateTime.utc(2026, 11, 1, 9).toLocal();
    expect(find.text(formatWalkDay(start)), findsOneWidget);
    expect(find.text(formatWalkTime(start)), findsOneWidget);
    expect(find.text('45m 00s'), findsOneWidget);
    expect(find.text('Choose a different file'), findsOneWidget);

    await tester.tap(importButton());
    await tester.pumpAndSettle();

    expect(host.popped, isTrue);
    expect(host.result?.id, 'imp-1');
    expect(host.result?.source, WalkSource.imported);
    expect(host.result?.uploadStatus, UploadStatus.notForOsm);
    verify(() => repo.saveWalk(any())).called(1);
  });

  testWidgets('the chosen activity type is used', (tester) async {
    picker.file = _file(_withTimes);
    final host = await open(tester);
    await choose(tester, 'Choose a GPX file');

    await tester.tap(find.text('Walker'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Horse rider').last);
    await tester.pumpAndSettle();
    await tester.tap(importButton());
    await tester.pumpAndSettle();

    expect(host.result?.activityType, ActivityType.horseRider);
  });

  testWidgets('a file with no times needs a date before importing', (
    tester,
  ) async {
    picker.file = _file(_noTimes);
    final host = await open(tester);
    await choose(tester, 'Choose a GPX file');

    expect(
      find.text('This file has no date. When did you walk it?'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(importButton()).onPressed, isNull);

    await tester.tap(find.byKey(const Key('gpx_import_pick_date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.text(formatWalkDay(_today)), findsOneWidget);
    expect(tester.widget<FilledButton>(importButton()).onPressed, isNotNull);

    await tester.tap(importButton());
    await tester.pumpAndSettle();

    expect(host.result?.dateEnteredByUser, isTrue);
    expect(host.result?.startedAt, _today);
  });

  testWidgets('a file that is not GPX shows a plain message', (tester) async {
    picker.file = _file('hello', name: 'notes.txt');
    await open(tester);
    await choose(tester, 'Choose a GPX file');

    expect(
      find.text("This file isn't a GPX file, or it's damaged."),
      findsOneWidget,
    );
    expect(importButton(), findsNothing);
  });

  testWidgets('a file imported before is refused and names the walk', (
    tester,
  ) async {
    final bytes = _file(_withTimes).bytes;
    final existing = Walk(
      id: 'old',
      activityType: ActivityType.walker,
      startedAt: DateTime(2026, 11, 1, 9, 5),
      source: WalkSource.imported,
      sourceFingerprint: gpxFingerprint(bytes),
    );
    when(() => repo.listWalks()).thenAnswer((_) async => [existing]);
    picker.file = _file(_withTimes);
    await open(tester);
    await choose(tester, 'Choose a GPX file');

    expect(
      find.text(
        "You've already imported this file.\n"
        'The walk already in MOROW: 1 Nov 2026  09:05.',
      ),
      findsOneWidget,
    );
    expect(importButton(), findsNothing);
  });

  testWidgets('an overlapping walk is refused and nothing is saved', (
    tester,
  ) async {
    picker.file = _file(_withTimes);
    final host = await open(tester);
    await choose(tester, 'Choose a GPX file');

    final start = DateTime.utc(2026, 11, 1, 9).toLocal();
    when(() => repo.listWalks()).thenAnswer(
      (_) async => [
        Walk(
          id: 'rec',
          activityType: ActivityType.walker,
          startedAt: start,
          endedAt: start.add(const Duration(minutes: 10)),
        ),
      ],
    );
    await tester.tap(importButton());
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('gpx_import_error')),
      findsOneWidget,
    );
    expect(find.textContaining('overlaps'), findsOneWidget);
    expect(host.popped, isFalse);
    verifyNever(() => repo.saveWalk(any()));
  });
}
