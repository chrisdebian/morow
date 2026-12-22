import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/walk/walk_ownership.dart';
import 'package:morow/walk/walk_repository.dart';

class _MockAuth extends Mock implements OsmAuthService {}

class _MockRepo extends Mock implements WalkRepository {}

void main() {
  late _MockAuth auth;
  late _MockRepo repo;
  late WalkOwnership ownership;
  var asked = 0;

  Future<bool?> Function(UnownedCount) answer({required bool? yes}) =>
      (_) async {
        asked++;
        return yes;
      };

  void stub({
    bool loggedIn = true,
    OldWalks state = OldWalks.ask,
    int? account = 42,
    UnownedCount unowned = (walks: 3, paths: 0),
  }) {
    when(() => auth.isLoggedIn).thenAnswer((_) async => loggedIn);
    when(() => auth.oldWalks).thenAnswer((_) async => state);
    when(() => auth.accountId).thenAnswer((_) async => account);
    when(repo.countUnowned).thenAnswer((_) async => unowned);
  }

  setUp(() {
    asked = 0;
    auth = _MockAuth();
    repo = _MockRepo();
    ownership = WalkOwnership(repository: repo, authService: auth);
    when(auth.markOldWalksSettled).thenAnswer((_) async {});
    when(() => repo.claimUnowned(any())).thenAnswer((_) async {});
  });

  test(
    'signed in since before the update: gets the walks, no question',
    () async {
      stub(state: OldWalks.claim);
      await ownership.settle(ask: answer(yes: false));
      expect(asked, 0);
      verify(() => repo.claimUnowned(42)).called(1);
      verify(auth.markOldWalksSettled).called(1);
    },
  );

  test('new sign-in, yes: gets the walks', () async {
    stub();
    expect(await ownership.settle(ask: answer(yes: true)), isTrue);
    expect(asked, 1);
    verify(() => repo.claimUnowned(42)).called(1);
    verify(auth.markOldWalksSettled).called(1);
  });

  test('new sign-in, no: walks keep no owner, not asked again', () async {
    stub();
    expect(await ownership.settle(ask: answer(yes: false)), isFalse);
    verifyNever(() => repo.claimUnowned(any()));
    verify(auth.markOldWalksSettled).called(1);
  });

  test('question closed without an answer: asked again next time', () async {
    stub();
    await ownership.settle(ask: answer(yes: null));
    verifyNever(() => repo.claimUnowned(any()));
    verifyNever(auth.markOldWalksSettled);
  });

  test('nothing without an owner: no question', () async {
    stub(unowned: (walks: 0, paths: 0));
    await ownership.settle(ask: answer(yes: true));
    expect(asked, 0);
    verify(auth.markOldWalksSettled).called(1);
  });

  test('old path marks alone are asked about too', () async {
    stub(unowned: (walks: 0, paths: 5));
    await ownership.settle(ask: answer(yes: true));
    expect(asked, 1);
    verify(() => repo.claimUnowned(42)).called(1);
  });

  for (final state in [OldWalks.claim, OldWalks.ask]) {
    test('account number not known yet ($state): waits', () async {
      stub(state: state, account: null);
      await ownership.settle(ask: answer(yes: true));
      expect(asked, 0);
      verifyNever(() => repo.claimUnowned(any()));
      verifyNever(auth.markOldWalksSettled);
    });
  }

  test('already settled, or signed out: does nothing', () async {
    stub(state: OldWalks.settled);
    await ownership.settle(ask: answer(yes: true));
    stub(loggedIn: false, state: OldWalks.claim);
    await ownership.settle(ask: answer(yes: true));
    expect(asked, 0);
    verifyNever(() => repo.claimUnowned(any()));
    verifyNever(auth.markOldWalksSettled);
  });

  test('a slow answer from OSM does not hold up the app', () async {
    stub(state: OldWalks.claim);
    when(() => auth.accountId).thenAnswer((_) => Completer<int?>().future);
    ownership = WalkOwnership(
      repository: repo,
      authService: auth,
      accountTimeout: const Duration(milliseconds: 10),
    );
    await ownership.settle(ask: answer(yes: true));
    verifyNever(auth.markOldWalksSettled);
  });

  test('a database fault does not stop the app, and is retried', () async {
    stub(state: OldWalks.claim);
    when(() => repo.claimUnowned(any())).thenThrow(Exception('db'));
    await ownership.settle(ask: answer(yes: true));
    verifyNever(auth.markOldWalksSettled);
  });

  group('the question', () {
    Future<bool? Function()> show(WidgetTester tester, UnownedCount n) async {
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await askIfYours(context, n),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      return () => result;
    }

    testWidgets('several walks', (tester) async {
      final result = await show(tester, (walks: 3, paths: 9));
      expect(
        find.textContaining(
          'These 3 walks are already on this phone. Are they yours?',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();
      expect(result(), isTrue);
    });

    testWidgets('one walk', (tester) async {
      final result = await show(tester, (walks: 1, paths: 0));
      expect(
        find.textContaining('This walk is already on this phone. Is it yours?'),
        findsOneWidget,
      );
      await tester.tap(find.text('No'));
      await tester.pumpAndSettle();
      expect(result(), isFalse);
    });

    testWidgets('paths only', (tester) async {
      await show(tester, (walks: 0, paths: 5));
      expect(
        find.textContaining(
          'Some walked paths are already on this phone. Are they yours?',
        ),
        findsOneWidget,
      );
    });
  });
}
