import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morow/walk/osm_trace_uploader.dart';
import 'package:morow/walk/upload_diagnostics_screen.dart';

Widget _wrap(Future<List<UploadDiagnostic>> Function() reader) =>
    MaterialApp(home: UploadDiagnosticsScreen(reader: reader));

UploadDiagnostic _entry({
  String walkId = '1',
  DateTime? timestamp,
  int durationMs = 800,
  String outcome = 'success',
  String trigger = 'cold_start',
}) => UploadDiagnostic(
  walkId: walkId,
  timestamp: timestamp ?? DateTime(2026, 9, 15, 17, 20),
  durationMs: durationMs,
  outcome: outcome,
  trigger: trigger,
);

void main() {
  group('UploadDiagnosticsScreen', () {
    testWidgets('shows loading indicator while future is pending', (
      tester,
    ) async {
      final completer = Completer<List<UploadDiagnostic>>();
      await tester.pumpWidget(_wrap(() => completer.future));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      completer.complete([]);
      await tester.pumpAndSettle();
    });

    testWidgets('shows empty state when no entries recorded', (tester) async {
      await tester.pumpWidget(_wrap(() async => []));
      await tester.pumpAndSettle();
      expect(find.text('No upload attempts recorded yet.'), findsOneWidget);
    });

    testWidgets('lists entries most recent first', (tester) async {
      final older = _entry(timestamp: DateTime(2026, 9, 15, 9));
      final newer = _entry(walkId: '2', timestamp: DateTime(2026, 9, 15, 17));
      await tester.pumpWidget(_wrap(() async => [older, newer]));
      await tester.pumpAndSettle();

      expect(find.text('Walk 1'), findsOneWidget);
      expect(find.text('Walk 2'), findsOneWidget);

      final listTiles = tester.widgetList<ListTile>(find.byType(ListTile));
      final titles = listTiles
          .map((t) => (t.title! as Text).data)
          .toList(growable: false);
      expect(titles, ['Walk 2', 'Walk 1']);
    });

    testWidgets('shows outcome and duration for each entry', (tester) async {
      await tester.pumpWidget(
        _wrap(() async => [_entry(durationMs: 1234)]),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('success — 1234 ms'), findsOneWidget);
    });

    testWidgets('shows the trigger that started the upload', (tester) async {
      await tester.pumpWidget(
        _wrap(() async => [_entry(trigger: 'drive_stop')]),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('trigger: drive_stop'), findsOneWidget);
    });

    testWidgets('a non-success outcome renders with the error icon', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(() async => [_entry(outcome: 'network_exception')]),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.error), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNothing);
    });
  });
}
