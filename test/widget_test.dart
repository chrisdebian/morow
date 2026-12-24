import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/auth/login_screen.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/backup/backup_service.dart';
import 'package:morow/main.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_ownership.dart';
import 'package:morow/walk/walk_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockBackupService extends Mock implements BackupService {}

class _MockWalkOwnership extends Mock implements WalkOwnership {}

class _MockOsmAuthService extends Mock implements OsmAuthService {}

/// A [BackupService] to inject into [MorowApp] in tests — without this, the
/// widget's default constructs a real `SqliteWalkRepository`, whose
/// constructor touches the global sqflite `databaseFactory` eagerly, which
/// isn't initialised in the test environment ("Bad state: databaseFactory
/// not initialized"). Neither of the first two tests below reaches the
/// restore-check code path that would actually call this, so no stubs
/// beyond the bare mock are needed there.
BackupService _fakeBackupService() => _MockBackupService();

void main() {
  setUpAll(() {
    registerFallbackValue(<Walk>[]);
    registerFallbackValue(<int?, Set<int>>{});
    registerFallbackValue((UnownedCount _) async => null as bool?);
  });

  testWidgets('App shows loading indicator on startup', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(MorowApp(backupService: _fakeBackupService()));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('App navigates to consent screen when no consent recorded', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(MorowApp(backupService: _fakeBackupService()));
    await tester.pumpAndSettle();
    expect(find.text('Before you start'), findsOneWidget);
  });

  group('One more permission', () {
    late _MockOsmAuthService auth;
    late _MockWalkOwnership ownership;

    Future<void> openApp(
      WidgetTester tester, {
      bool needed = true,
      bool oldWalksUnclaimed = false,
    }) async {
      SharedPreferences.setMockInitialValues({'gdpr_consent': true});
      auth = _MockOsmAuthService();
      when(() => auth.isLoggedIn).thenAnswer((_) async => true);
      when(() => auth.needsNewPermission).thenAnswer((_) async => needed);
      when(
        () => auth.ownsOldWalks,
      ).thenAnswer((_) async => oldWalksUnclaimed);
      ownership = _MockWalkOwnership();
      when(
        () => ownership.settle(ask: any(named: 'ask')),
      ).thenAnswer((_) async => false);
      final backup = _MockBackupService();
      when(backup.isConfigured).thenAnswer((_) async => false);
      await tester.pumpWidget(
        MorowApp(
          backupService: backup,
          authService: auth,
          walkOwnership: ownership,
        ),
      );
      // Not pumpAndSettle: the spinner under the message never settles.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    final message = find.text('Please sign in again');

    testWidgets('an older login is asked, after its walks are matched', (
      tester,
    ) async {
      await openApp(tester);
      expect(message, findsOneWidget);
      verifyInOrder([
        () => ownership.settle(ask: any(named: 'ask')),
        () => auth.needsNewPermission,
      ]);
    });

    testWidgets('Not now goes on without signing in or out', (tester) async {
      await openApp(tester);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.byType(ActivityProfileScreen), findsOneWidget);
      verifyNever(auth.login);
      verifyNever(auth.logout);
    });

    testWidgets('Sign in opens the sign-in screen, then goes on', (
      tester,
    ) async {
      await openApp(tester);
      when(auth.login).thenAnswer((_) async {});
      await tester.tap(find.text('Sign in'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(LoginScreen), findsOneWidget);
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      verify(auth.login).called(1);
      expect(find.byType(ActivityProfileScreen), findsOneWidget);
    });

    testWidgets('going back from the sign-in screen still opens the app', (
      tester,
    ) async {
      await openApp(tester);
      await tester.tap(find.text('Sign in'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      verifyNever(auth.login);
      expect(find.byType(ActivityProfileScreen), findsOneWidget);
    });

    testWidgets('waits while old walks have no owner yet', (tester) async {
      await openApp(tester, oldWalksUnclaimed: true);
      await tester.pumpAndSettle();
      expect(message, findsNothing);
      expect(find.byType(ActivityProfileScreen), findsOneWidget);
    });

    testWidgets('a newer login is not asked', (tester) async {
      await openApp(tester, needed: false);
      await tester.pumpAndSettle();
      expect(message, findsNothing);
      expect(find.byType(ActivityProfileScreen), findsOneWidget);
    });
  });

  group('Cold-start restore check', () {
    // All these tests get past consent + login (gdpr_consent: true, a
    // logged-in auth service) and no activity_type set, so — assuming no
    // restore dialog intervenes — they land on ActivityProfileScreen, not
    // MapScreen. That's deliberate: MapScreen's default construction touches
    // several more real services (walk repository, etc.) with the same
    // databaseFactory problem noted above, which is unrelated to what these
    // tests are actually checking. ActivityProfileScreen has no such
    // dependencies, so it's a safe, simple "did routing complete" signal.
    late _MockWalkOwnership ownership;
    Widget appWithAuth(BackupService backupService) {
      final auth = _MockOsmAuthService();
      when(() => auth.isLoggedIn).thenAnswer((_) async => true);
      when(() => auth.needsNewPermission).thenAnswer((_) async => false);
      ownership = _MockWalkOwnership();
      when(
        () => ownership.settle(ask: any(named: 'ask')),
      ).thenAnswer((_) async => false);
      return MorowApp(
        backupService: backupService,
        authService: auth,
        walkOwnership: ownership,
      );
    }

    // Deliberately bounded pumps, not pumpAndSettle: _StartupRouter's own
    // Scaffold shows an indeterminate CircularProgressIndicator underneath
    // the dialog, which never stops animating while the dialog waits for a
    // user tap — pumpAndSettle would hang forever waiting for a "settled"
    // state that can't happen until after that tap.
    Future<void> pumpUntilDialogAppears(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets(
      'no dialog when no folder is configured, even with an empty DB',
      (tester) async {
        SharedPreferences.setMockInitialValues({'gdpr_consent': true});
        final backup = _MockBackupService();
        when(backup.isConfigured).thenAnswer((_) async => false);

        await tester.pumpWidget(appWithAuth(backup));
        await tester.pumpAndSettle();

        expect(find.text('Restore your walk history?'), findsNothing);
        expect(find.byType(ActivityProfileScreen), findsOneWidget);
        verifyNever(backup.shouldCheckForRestorableBackup);
        verify(() => ownership.settle(ask: any(named: 'ask'))).called(1);
      },
    );

    testWidgets('no dialog when configured but local walks already exist', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'gdpr_consent': true});
      final backup = _MockBackupService();
      when(backup.isConfigured).thenAnswer((_) async => true);
      when(
        backup.shouldCheckForRestorableBackup,
      ).thenAnswer((_) async => false);

      await tester.pumpWidget(appWithAuth(backup));
      await tester.pumpAndSettle();

      expect(find.text('Restore your walk history?'), findsNothing);
      expect(find.byType(ActivityProfileScreen), findsOneWidget);
      verifyNever(backup.readBackupFromConfiguredFolder);
    });

    testWidgets(
      'no dialog when configured, DB empty, but no backup file found',
      (tester) async {
        SharedPreferences.setMockInitialValues({'gdpr_consent': true});
        final backup = _MockBackupService();
        when(backup.isConfigured).thenAnswer((_) async => true);
        when(
          backup.shouldCheckForRestorableBackup,
        ).thenAnswer((_) async => true);
        when(
          backup.readBackupFromConfiguredFolder,
        ).thenAnswer((_) async => null);

        await tester.pumpWidget(appWithAuth(backup));
        await tester.pumpAndSettle();

        expect(find.text('Restore your walk history?'), findsNothing);
        expect(find.byType(ActivityProfileScreen), findsOneWidget);
      },
    );

    testWidgets(
      'shows the restore dialog when configured, DB empty, and a backup exists',
      (tester) async {
        SharedPreferences.setMockInitialValues({'gdpr_consent': true});
        final backup = _MockBackupService();
        when(backup.isConfigured).thenAnswer((_) async => true);
        when(
          backup.shouldCheckForRestorableBackup,
        ).thenAnswer((_) async => true);
        final foundWalk = Walk(
          id: 'w1',
          activityType: ActivityType.walker,
          startedAt: DateTime(2026, 5, 28),
        );
        when(
          backup.readBackupFromConfiguredFolder,
        ).thenAnswer(
          (_) async => (walks: [foundWalk], walkedWays: <int?, Set<int>>{}),
        );

        await tester.pumpWidget(appWithAuth(backup));
        await pumpUntilDialogAppears(tester);

        expect(find.text('Restore your walk history?'), findsOneWidget);
        expect(find.textContaining('1 walk'), findsOneWidget);
      },
    );

    testWidgets('tapping Restore in the dialog calls restoreWalks', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'gdpr_consent': true});
      final backup = _MockBackupService();
      when(backup.isConfigured).thenAnswer((_) async => true);
      when(
        backup.shouldCheckForRestorableBackup,
      ).thenAnswer((_) async => true);
      final foundWalk = Walk(
        id: 'w1',
        activityType: ActivityType.walker,
        startedAt: DateTime(2026, 5, 28),
      );
      when(
        backup.readBackupFromConfiguredFolder,
      ).thenAnswer(
        (_) async => (walks: [foundWalk], walkedWays: <int?, Set<int>>{}),
      );
      when(
        () => backup.restoreWalks([
          foundWalk,
        ], walkedWays: any(named: 'walkedWays')),
      ).thenAnswer((_) async => 1);

      await tester.pumpWidget(appWithAuth(backup));
      await pumpUntilDialogAppears(tester);

      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();

      verify(
        () => backup.restoreWalks([
          foundWalk,
        ], walkedWays: any(named: 'walkedWays')),
      ).called(1);
      expect(find.byType(ActivityProfileScreen), findsOneWidget);
    });

    testWidgets('tapping "Not now" does not call restoreWalks', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'gdpr_consent': true});
      final backup = _MockBackupService();
      when(backup.isConfigured).thenAnswer((_) async => true);
      when(
        backup.shouldCheckForRestorableBackup,
      ).thenAnswer((_) async => true);
      final foundWalk = Walk(
        id: 'w1',
        activityType: ActivityType.walker,
        startedAt: DateTime(2026, 5, 28),
      );
      when(
        backup.readBackupFromConfiguredFolder,
      ).thenAnswer(
        (_) async => (walks: [foundWalk], walkedWays: <int?, Set<int>>{}),
      );

      await tester.pumpWidget(appWithAuth(backup));
      await pumpUntilDialogAppears(tester);

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      verifyNever(() => backup.restoreWalks(any()));
      expect(find.byType(ActivityProfileScreen), findsOneWidget);
    });
  });
}
