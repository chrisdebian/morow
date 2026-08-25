import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/auth/login_screen.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/backup/backup_service.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/settings/settings_screen.dart';
import 'package:morow/walk/walk.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockBackupService extends Mock implements BackupService {}

class _MockOsmAuthService extends Mock implements OsmAuthService {}

/// A [SettingsScreen] with a stubbed, not-configured [BackupService] and a
/// stubbed, signed-out [OsmAuthService] — these tests are about activity
/// type, not backup or OSM sign-in; without this, the widget's real
/// defaults would hit real (unavailable-in-test) SAF/secure-storage platform
/// channels during `_load()` and hang. See test/backup/ for backup-specific
/// coverage and the 'OSM account section' group below for sign-in coverage.
Widget _settingsScreen({OsmAuthService? authService}) {
  final backupService = _MockBackupService();
  when(backupService.isConfigured).thenAnswer((_) async => false);
  return MaterialApp(
    home: SettingsScreen(
      backupService: backupService,
      authService: authService ?? _signedOutAuth(),
    ),
  );
}

/// A stubbed, signed-out [OsmAuthService] — used by every backup-section
/// test below, none of which care about OSM sign-in state, for the same
/// hang-avoidance reason as [_settingsScreen]'s own default.
OsmAuthService _signedOutAuth() {
  final auth = _MockOsmAuthService();
  when(() => auth.isLoggedIn).thenAnswer((_) async => false);
  return auth;
}

void main() {
  setUpAll(() {
    PackageInfo.setMockInitialValues(
      appName: 'MOROW',
      packageName: 'org.morow.morow',
      version: '0.5.0',
      buildNumber: '1',
      buildSignature: '',
    );
    registerFallbackValue(<Walk>[]);
    registerFallbackValue(<int>{});
  });

  group('SettingsScreen', () {
    testWidgets('shows the currently saved activity type as selected', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'activity_type': 'cyclist'});

      await tester.pumpWidget(_settingsScreen());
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

      await tester.pumpWidget(_settingsScreen());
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

      await tester.pumpWidget(_settingsScreen());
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

      await tester.pumpWidget(_settingsScreen());
      await tester.pumpAndSettle();

      await tester.tap(find.text('4×4 / Byway'));
      await tester.pump();

      expect(find.text('Activity type set to 4×4 / Byway'), findsOneWidget);
    });

    testWidgets('no option selected when nothing saved yet', (tester) async {
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(_settingsScreen());
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_circle), findsNothing);
    });

    testWidgets('shows the app version', (tester) async {
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(_settingsScreen());
      await tester.pumpAndSettle();

      expect(find.text('Version'), findsOneWidget);
      expect(find.text('0.5.0'), findsOneWidget);
    });
  });

  group('Local backup section', () {
    testWidgets('shows "No backup folder set" when not configured', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final backupService = _MockBackupService();
      when(backupService.isConfigured).thenAnswer((_) async => false);

      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(
            backupService: backupService,
            authService: _signedOutAuth(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No backup folder set'), findsOneWidget);
      expect(find.text('Set up'), findsOneWidget);
    });

    testWidgets('shows "Backup folder connected" when already configured', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final backupService = _MockBackupService();
      when(backupService.isConfigured).thenAnswer((_) async => true);

      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(
            backupService: backupService,
            authService: _signedOutAuth(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Backup folder connected'), findsOneWidget);
      expect(find.text('Change'), findsOneWidget);
    });

    testWidgets(
      'tapping "Set up" picks a folder, writes a backup, and confirms',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final backupService = _MockBackupService();
        when(backupService.isConfigured).thenAnswer((_) async => false);
        when(backupService.configureFolder).thenAnswer((_) async => true);
        when(backupService.writeBackupIfConfigured).thenAnswer((_) async {});

        await tester.pumpWidget(
          MaterialApp(
            home: SettingsScreen(
              backupService: backupService,
              authService: _signedOutAuth(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Set up'));
        await tester.tap(find.text('Set up'));
        await tester.pumpAndSettle();

        verify(backupService.configureFolder).called(1);
        verify(backupService.writeBackupIfConfigured).called(1);
        // findsWidgets, not findsOneWidget — the ListTile title and the
        // confirmation SnackBar both legitimately say this at the same time.
        expect(find.text('Backup folder connected'), findsWidgets);
        expect(find.text('No folder was chosen'), findsNothing);
      },
    );

    testWidgets(
      'tapping "Set up" and cancelling the picker shows "No folder was chosen"',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final backupService = _MockBackupService();
        when(backupService.isConfigured).thenAnswer((_) async => false);
        when(backupService.configureFolder).thenAnswer((_) async => false);

        await tester.pumpWidget(
          MaterialApp(
            home: SettingsScreen(
              backupService: backupService,
              authService: _signedOutAuth(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Set up'));
        await tester.tap(find.text('Set up'));
        await tester.pumpAndSettle();

        verifyNever(backupService.writeBackupIfConfigured);
        expect(find.text('No folder was chosen'), findsOneWidget);
        expect(find.text('No backup folder set'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping "Restore from a folder" with no backup there shows the '
      'not-found message',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final backupService = _MockBackupService();
        when(backupService.isConfigured).thenAnswer((_) async => false);
        when(backupService.pickFolderAndCheckForBackup).thenAnswer(
          (_) async => (pickedFolder: true, walks: null, walkedWayIds: <int>{}),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: SettingsScreen(
              backupService: backupService,
              authService: _signedOutAuth(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Restore from a folder'));
        await tester.tap(find.text('Restore from a folder'));
        await tester.pumpAndSettle();

        expect(find.text('No backup found in that folder'), findsOneWidget);
        // A folder was still picked, so the connected state should update
        // even though there was nothing to restore.
        expect(find.text('Backup folder connected'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping "Restore from a folder" with cancelled picker changes nothing',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final backupService = _MockBackupService();
        when(backupService.isConfigured).thenAnswer((_) async => false);
        when(backupService.pickFolderAndCheckForBackup).thenAnswer(
          (_) async =>
              (pickedFolder: false, walks: null, walkedWayIds: <int>{}),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: SettingsScreen(
              backupService: backupService,
              authService: _signedOutAuth(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Restore from a folder'));
        await tester.tap(find.text('Restore from a folder'));
        await tester.pumpAndSettle();

        expect(find.text('No backup folder set'), findsOneWidget);
        expect(find.text('No backup found in that folder'), findsNothing);
      },
    );

    testWidgets(
      'finding a backup shows a confirmation dialog, and confirming '
      'restores it',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final backupService = _MockBackupService();
        when(backupService.isConfigured).thenAnswer((_) async => false);
        final foundWalk = Walk(
          id: 'w1',
          activityType: ActivityType.walker,
          startedAt: DateTime(2026, 5, 28),
        );
        when(backupService.pickFolderAndCheckForBackup).thenAnswer(
          (_) async =>
              (pickedFolder: true, walks: [foundWalk], walkedWayIds: <int>{}),
        );
        when(
          () => backupService.restoreWalks([
            foundWalk,
          ], walkedWayIds: any(named: 'walkedWayIds')),
        ).thenAnswer((_) async => 1);

        await tester.pumpWidget(
          MaterialApp(
            home: SettingsScreen(
              backupService: backupService,
              authService: _signedOutAuth(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Restore from a folder'));
        await tester.tap(find.text('Restore from a folder'));
        await tester.pumpAndSettle();

        expect(find.text('Restore backup?'), findsOneWidget);
        expect(find.textContaining('Found 1 walk'), findsOneWidget);

        await tester.tap(find.text('Restore'));
        await tester.pumpAndSettle();

        verify(
          () => backupService.restoreWalks([
            foundWalk,
          ], walkedWayIds: any(named: 'walkedWayIds')),
        ).called(1);
        expect(find.text('Restored 1 walk'), findsOneWidget);
      },
    );

    testWidgets(
      'cancelling the restore confirmation dialog does not restore anything',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final backupService = _MockBackupService();
        when(backupService.isConfigured).thenAnswer((_) async => false);
        final foundWalk = Walk(
          id: 'w1',
          activityType: ActivityType.walker,
          startedAt: DateTime(2026, 5, 28),
        );
        when(backupService.pickFolderAndCheckForBackup).thenAnswer(
          (_) async =>
              (pickedFolder: true, walks: [foundWalk], walkedWayIds: <int>{}),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: SettingsScreen(
              backupService: backupService,
              authService: _signedOutAuth(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Restore from a folder'));
        await tester.tap(find.text('Restore from a folder'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        verifyNever(() => backupService.restoreWalks(any()));
      },
    );
  });

  group('OSM account section', () {
    testWidgets(
      'shows "Not signed in" with no log-out button when signed out',
      (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({});

        await tester.pumpWidget(_settingsScreen());
        await tester.pumpAndSettle();

        expect(find.text('Not signed in'), findsOneWidget);
        expect(find.text('Log out'), findsNothing);
      },
    );

    testWidgets('shows "Signed in" with a Log out button when signed in', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final auth = _MockOsmAuthService();
      when(() => auth.isLoggedIn).thenAnswer((_) async => true);

      await tester.pumpWidget(_settingsScreen(authService: auth));
      await tester.pumpAndSettle();

      expect(find.text('Signed in'), findsOneWidget);
      expect(find.text('Log out'), findsOneWidget);
    });

    testWidgets('tapping Log out asks for confirmation before doing anything', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final auth = _MockOsmAuthService();
      when(() => auth.isLoggedIn).thenAnswer((_) async => true);
      when(auth.logout).thenAnswer((_) async {});

      await tester.pumpWidget(_settingsScreen(authService: auth));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Log out'));
      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();

      expect(find.text('Log out of OpenStreetMap?'), findsOneWidget);
      verifyNever(auth.logout);
    });

    testWidgets('cancelling the confirmation does not log out', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final auth = _MockOsmAuthService();
      when(() => auth.isLoggedIn).thenAnswer((_) async => true);
      when(auth.logout).thenAnswer((_) async {});

      await tester.pumpWidget(_settingsScreen(authService: auth));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Log out'));
      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      verifyNever(auth.logout);
      expect(find.text('Signed in'), findsOneWidget);
    });

    testWidgets(
      'confirming Log out clears the session and returns to sign-in',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final auth = _MockOsmAuthService();
        when(() => auth.isLoggedIn).thenAnswer((_) async => true);
        when(auth.logout).thenAnswer((_) async {});

        await tester.pumpWidget(_settingsScreen(authService: auth));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Log out'));
        await tester.tap(find.text('Log out'));
        await tester.pumpAndSettle();
        // Two "Log out" texts exist now (the ListTile button behind the
        // dialog, and the dialog's own confirm action) — target the
        // dialog's explicitly.
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Log out'),
          ),
        );
        await tester.pumpAndSettle();

        verify(auth.logout).called(1);
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.byType(SettingsScreen), findsNothing);
      },
    );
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
