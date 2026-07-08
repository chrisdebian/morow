import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/settings/settings_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() {
    PackageInfo.setMockInitialValues(
      appName: 'MOROW',
      packageName: 'org.morow.morow',
      version: '0.5.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  group('SettingsScreen', () {
    testWidgets('shows the currently saved activity type as selected', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'activity_type': 'cyclist'});

      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      final picker = tester.widget<InkWell>(
        find.ancestor(
          of: find.text('Cyclist'),
          matching: find.byType(InkWell),
        ),
      );
      expect(picker, isNotNull);
    });

    testWidgets('renders all four activity options', (tester) async {
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Walker'), findsOneWidget);
      expect(find.text('Cyclist'), findsOneWidget);
      expect(find.text('Horse rider'), findsOneWidget);
      expect(find.text('4×4 / Byway'), findsOneWidget);
    });

    testWidgets('selecting a new activity type saves it immediately', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'activity_type': 'walker'});

      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Horse rider'));
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('activity_type'), 'horseRider');
    });

    testWidgets('shows a confirmation snackbar after selecting', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('4×4 / Byway'));
      await tester.pump();

      expect(find.text('Activity type set to 4×4 / Byway'), findsOneWidget);
    });

    testWidgets('no option selected when nothing saved yet', (tester) async {
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_circle), findsNothing);
    });

    testWidgets('shows the app version', (tester) async {
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Version'), findsOneWidget);
      expect(find.text('0.5.0'), findsOneWidget);
    });
  });

  group('ActivityTypePicker reuse sanity check', () {
    test(
      'ActivityType.fromPrefs still round-trips (shared with onboarding)',
      () {
        for (final type in ActivityType.values) {
          expect(ActivityType.fromPrefs(type.prefsValue), type);
        }
      },
    );
  });
}
