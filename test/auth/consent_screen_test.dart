import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morow/auth/consent_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('shows a tappable link to the full privacy notice', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: ConsentScreen()),
    );

    expect(find.text('Read the full privacy notice'), findsOneWidget);
    expect(
      find.widgetWithText(InkWell, 'Read the full privacy notice'),
      findsOneWidget,
    );
  });

  testWidgets('accept and decline buttons are present', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ConsentScreen()),
    );

    expect(find.text('I understand and accept'), findsOneWidget);
    expect(find.text('Decline'), findsOneWidget);
  });

  testWidgets('explains why a walk matters before the privacy section', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: ConsentScreen()),
    );

    expect(find.text('Why your walk matters'), findsOneWidget);
    expect(find.text('Your data and privacy'), findsOneWidget);
    expect(
      find.textContaining('real, dated evidence that a path exists'),
      findsOneWidget,
    );

    // "Why" section must come first - that's the whole point of the reorder.
    final whyRect = tester.getRect(find.text('Why your walk matters'));
    final privacyRect = tester.getRect(find.text('Your data and privacy'));
    expect(whyRect.top, lessThan(privacyRect.top));
  });
}
