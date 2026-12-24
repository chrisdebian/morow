import 'dart:async';

import 'package:flutter/material.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/walk_ownership.dart';
import 'package:morow/walk/walk_repository.dart';

/// OSM sign-in screen shown after the user has given GDPR consent.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    this._authService,
    this._walkOwnership,
    this.returnWhenDone = false,
  });

  /// True when signing in again from inside the app: go back to where the
  /// person was, rather than on to the first-time screens.
  final bool returnWhenDone;

  /// Both injectable for tests, which have no secure storage or database.
  final OsmAuthService? _authService;
  final WalkOwnership? _walkOwnership;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _loading = false;
  String? _error;

  late final OsmAuthService _auth = widget._authService ?? OsmAuthService();

  Future<void> _login() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _auth.login();
      if (!mounted) return;
      final ownership =
          widget._walkOwnership ??
          WalkOwnership(
            repository: SqliteWalkRepository.forAuth(_auth),
            authService: _auth,
          );
      await ownership.settle(
        ask: (unowned) async =>
            mounted ? await askIfYours(context, unowned) : null,
      );
      if (!mounted) return;
      if (widget.returnWhenDone) {
        Navigator.of(context).pop();
        return;
      }
      unawaited(
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => const ActivityProfileScreen(),
          ),
        ),
      );
    } on Exception catch (e, st) {
      debugPrint('OSM sign-in failed: $e\n$st');
      if (!mounted) return;
      setState(() {
        _error = 'Sign in failed or was cancelled. Please try again.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_loading,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !_loading) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Signing in, please wait…')),
        );
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Sign in')),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                'Sign in with OpenStreetMap',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              const Text(
                'MOROW uses your OpenStreetMap account to upload GPS traces '
                'and track your walks. You will be taken to the OpenStreetMap '
                'website to sign in — no new account is needed if you already '
                'have one.',
              ),
              const SizedBox(height: 16),
              Text(
                'Once you have signed in and authorised MOROW, you should '
                'return to this screen automatically. If the OpenStreetMap '
                "page stays open instead, just tap your device's Back "
                'button once to come back to MOROW — this is a known '
                'browser quirk, not a sign that something has gone wrong.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
                ),
              ),
              const SizedBox(height: 32),
              if (_error != null) ...[
                Text(
                  _error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
                const SizedBox(height: 16),
              ],
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _loading ? null : () => unawaited(_login()),
                  child: _loading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Sign in with OpenStreetMap'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tells someone who signed in before MOROW asked to read their traces that
/// it needs one more permission. Returns true if they want to sign in now.
Future<bool> askToSignInAgain(BuildContext context) async {
  final signIn = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Please sign in again'),
      content: const Text(
        'MOROW needs one more permission from OpenStreetMap: to read your GPS '
        'traces. It uses this to check whether a walk is already there, so '
        "the same walk isn't uploaded twice.\n\n"
        'Your walks stay on this phone. If you have no signal, choose Not '
        "now and you'll be asked again next time.",
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Not now'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Sign in'),
        ),
      ],
    ),
  );
  return signIn ?? false;
}
