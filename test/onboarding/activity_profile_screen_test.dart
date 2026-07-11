import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ActivityType', () {
    test('prefsValue matches name', () {
      expect(ActivityType.walker.prefsValue, 'walker');
      expect(ActivityType.cyclist.prefsValue, 'cyclist');
      expect(ActivityType.horseRider.prefsValue, 'horseRider');
      expect(ActivityType.fourByFour.prefsValue, 'fourByFour');
    });

    test('fromPrefs round-trips all values', () {
      for (final type in ActivityType.values) {
        expect(ActivityType.fromPrefs(type.prefsValue), type);
      }
    });

    test('fromPrefs returns null for unknown string', () {
      expect(ActivityType.fromPrefs('unknown'), isNull);
    });

    test('fromPrefs returns null for null input', () {
      expect(ActivityType.fromPrefs(null), isNull);
    });

    test('backendValue matches the MOROW backend WalkSubmitRequest values', () {
      expect(ActivityType.walker.backendValue, 'walking');
      expect(ActivityType.cyclist.backendValue, 'cycling');
      expect(ActivityType.horseRider.backendValue, 'horse_riding');
      expect(ActivityType.fourByFour.backendValue, 'driving');
    });
  });

  group('ActivityProfileScreen', () {
    testWidgets('renders all four activity options', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: ActivityProfileScreen()),
      );

      expect(find.text('Walker'), findsOneWidget);
      expect(find.text('Cyclist'), findsOneWidget);
      expect(find.text('Horse rider'), findsOneWidget);
      expect(find.text('4×4 / Byway'), findsOneWidget);
    });

    testWidgets('Continue button is disabled before selection', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: ActivityProfileScreen()),
      );

      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.onPressed, isNull);
    });

    testWidgets('selecting an option enables Continue button', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: ActivityProfileScreen()),
      );

      await tester.tap(find.text('Walker'));
      await tester.pump();

      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.onPressed, isNotNull);
    });

    testWidgets('selecting an option shows a checkmark', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: ActivityProfileScreen()),
      );

      expect(find.byIcon(Icons.check_circle), findsNothing);

      await tester.tap(find.text('Cyclist'));
      await tester.pump();

      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('only one option selected at a time', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: ActivityProfileScreen()),
      );

      await tester.tap(find.text('Walker'));
      await tester.pump();
      expect(find.byIcon(Icons.check_circle), findsOneWidget);

      await tester.tap(find.text('Cyclist'));
      await tester.pump();
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('shows accessibility coming-soon note', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: ActivityProfileScreen()),
      );

      expect(
        find.text('Accessibility preferences — coming soon'),
        findsOneWidget,
      );
    });

    testWidgets('shows settings footer note', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: ActivityProfileScreen()),
      );

      expect(
        find.text('You can change this at any time in Settings.'),
        findsOneWidget,
      );
    });
  });
}
