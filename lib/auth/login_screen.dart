import 'dart:async';

import 'package:flutter/material.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';

/// OSM sign-in screen shown after the user has given GDPR consent.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _loading = false;
  String? _error;

  final _auth = OsmAuthService();

  Future<void> _login() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _auth.login();
      if (!mounted) return;
      unawaited(
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => const ActivityProfileScreen(),
          ),
        ),
      );
    } on Exception {
      if (!mounted) return;
      setState(() {
        _error = 'Sign in failed or was cancelled. Please try again.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
    );
  }
}
