import 'dart:async';

import 'package:flutter/material.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/walk/walk_repository.dart';

/// Finds an owner for walks that have none: those from before walks had
/// owners, and those recorded while signed out.
///
/// Someone signed in since before the update gets them without a question.
/// Anyone who signs in later is asked, since they may be a different person.
class WalkOwnership {
  WalkOwnership({
    required this._repository,
    required this._authService,
    this._accountTimeout = const Duration(seconds: 3),
  });

  final WalkRepository _repository;
  final OsmAuthService _authService;

  /// How long to wait for OSM when the account number isn't stored yet.
  /// Short, because the app's start waits for it; the next start tries again.
  final Duration _accountTimeout;

  /// Gives walks with no owner to the signed-in person, calling [ask] first
  /// if they may not be theirs. [ask] returns null if it wasn't answered,
  /// and is then called again next time.
  ///
  /// Returns true if it gave them any walks or paths to show.
  ///
  /// Never throws an [Exception]: a fault here mustn't stop the app opening.
  Future<bool> settle({
    required Future<bool?> Function(UnownedCount unowned) ask,
  }) async {
    try {
      if (!await _authService.isLoggedIn) return false;
      final state = await _authService.oldWalks;
      if (state == OldWalks.settled) return false;
      final account = await _authService.accountId.timeout(_accountTimeout);
      if (account == null) return false;

      var theirs = true;
      if (state == OldWalks.ask) {
        final unowned = await _repository.countUnowned();
        if (unowned.walks == 0 && unowned.paths == 0) {
          theirs = false;
        } else {
          final answer = await ask(unowned);
          if (answer == null) return false;
          theirs = answer;
        }
      }
      if (theirs) await _repository.claimUnowned(account);
      await _authService.markOldWalksSettled();
      return theirs;
    } on Exception catch (e) {
      debugPrint('WalkOwnership: not settled, will try again: $e');
      return false;
    }
  }
}

/// Asks whether the walks with no owner belong to the person signed in.
/// Null if the question was closed without an answer.
Future<bool?> askIfYours(BuildContext context, UnownedCount unowned) {
  final question = switch (unowned.walks) {
    0 => 'Some walked paths are already on this phone. Are they yours?',
    1 => 'This walk is already on this phone. Is it yours?',
    final n => 'These $n walks are already on this phone. Are they yours?',
  };
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Walks on this phone'),
      content: Text(
        '$question\n\n'
        "If you choose No, they stay on this phone and you'll be asked again "
        'at the next sign-in.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('No'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Yes'),
        ),
      ],
    ),
  );
}
