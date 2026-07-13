import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morow/map/map_legend.dart';

void main() {
  testWidgets('lists every designation and path-status row', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: MapLegendSheet())),
    );

    expect(find.text('Map legend'), findsOneWidget);
    expect(find.text('Public footpath'), findsOneWidget);
    expect(find.text('Public bridleway'), findsOneWidget);
    expect(find.text('Byway open to all traffic'), findsOneWidget);
    expect(find.text('Restricted byway'), findsOneWidget);
    expect(find.text('Public cycleway'), findsOneWidget);
    expect(
      find.text('Confirmed — not yet walked in MOROW'),
      findsOneWidget,
    );
    expect(
      find.text('Unconfirmed — no official designation tag yet'),
      findsOneWidget,
    );
    expect(
      find.text('Possible right of way — not yet confirmed'),
      findsOneWidget,
    );
    expect(find.text('Council data (optional layer)'), findsOneWidget);
    expect(
      find.text(
        "In the council's official records, but not yet "
        'correctly reflected in OpenStreetMap',
      ),
      findsOneWidget,
    );
  });

  testWidgets('showMapLegend opens the sheet as a modal bottom sheet', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => showMapLegend(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byType(MapLegendSheet), findsOneWidget);
  });
}
