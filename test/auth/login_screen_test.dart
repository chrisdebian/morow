import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/auth/login_screen.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/walk_ownership.dart';
import 'package:morow/walk/walk_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockAuth extends Mock implements OsmAuthService {}

class _MockRepo extends Mock implements WalkRepository {}

void main() {
  testWidgets('signing in asks about walks with no owner, then goes on', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final auth = _MockAuth();
    final repo = _MockRepo();
    when(auth.login).thenAnswer((_) async {});
    when(() => auth.isLoggedIn).thenAnswer((_) async => true);
    when(() => auth.oldWalks).thenAnswer((_) async => OldWalks.ask);
    when(() => auth.accountId).thenAnswer((_) async => 42);
    when(auth.markOldWalksSettled).thenAnswer((_) async {});
    when(repo.countUnowned).thenAnswer((_) async => (walks: 2, paths: 0));
    when(() => repo.claimUnowned(any())).thenAnswer((_) async {});

    await tester.pumpWidget(
      MaterialApp(
        home: LoginScreen(
          authService: auth,
          walkOwnership: WalkOwnership(repository: repo, authService: auth),
        ),
      ),
    );
    await tester.tap(find.byType(FilledButton));
    // Not pumpAndSettle: the sign-in button's spinner never settles.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.textContaining('These 2 walks'), findsOneWidget);
    expect(find.byType(ActivityProfileScreen), findsNothing);

    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
    verify(() => repo.claimUnowned(42)).called(1);
    expect(find.byType(ActivityProfileScreen), findsOneWidget);
  });

  testWidgets('signing in again goes back, not to the first-time screens', (
    tester,
  ) async {
    final auth = _MockAuth();
    when(auth.login).thenAnswer((_) async {});
    when(() => auth.isLoggedIn).thenAnswer((_) async => true);
    when(() => auth.oldWalks).thenAnswer((_) async => OldWalks.settled);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => LoginScreen(
                  authService: auth,
                  walkOwnership: WalkOwnership(
                    repository: _MockRepo(),
                    authService: auth,
                  ),
                  returnWhenDone: true,
                ),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    verify(auth.login).called(1);
    expect(find.text('Open'), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(ActivityProfileScreen), findsNothing);
  });
}
