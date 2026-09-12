import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morow/settings/whats_new_sheet.dart';

void main() {
  Future<void> pumpSheetTrigger(
    WidgetTester tester, {
    required String version,
    required List<String> notes,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showWhatsNewSheet(
                context,
                version: version,
                notes: notes,
              ),
              child: const Text('trigger'),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('shows the version heading and every note', (tester) async {
    await pumpSheetTrigger(
      tester,
      version: '0.8.13',
      notes: ['First highlight', 'Second highlight'],
    );

    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();

    expect(find.text("What's new in 0.8.13"), findsOneWidget);
    expect(find.text('First highlight'), findsOneWidget);
    expect(find.text('Second highlight'), findsOneWidget);
  });

  testWidgets('dismisses on OK', (tester) async {
    await pumpSheetTrigger(
      tester,
      version: '0.8.13',
      notes: ['A highlight'],
    );

    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();
    expect(find.text("What's new in 0.8.13"), findsOneWidget);

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.text("What's new in 0.8.13"), findsNothing);
  });
}
