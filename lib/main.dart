import 'dart:async';

import 'package:flutter/material.dart';
import 'package:morow/auth/consent_screen.dart';
import 'package:morow/auth/login_screen.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/map/map_screen.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const MorowApp());
}

class MorowApp extends StatelessWidget {
  const MorowApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MOROW',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3D6B52),
        ),
      ),
      home: const _StartupRouter(),
    );
  }
}

/// Routes to consent, login, or map based on first-run and auth state.
class _StartupRouter extends StatefulWidget {
  const _StartupRouter();

  @override
  State<_StartupRouter> createState() => _StartupRouterState();
}

class _StartupRouterState extends State<_StartupRouter> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_route()));
  }

  Future<void> _route() async {
    final prefs = await SharedPreferences.getInstance();
    final hasConsented = prefs.getBool('gdpr_consent') ?? false;

    if (!mounted) return;

    if (!hasConsented) {
      unawaited(
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const ConsentScreen()),
        ),
      );
      return;
    }

    final loggedIn = await OsmAuthService().isLoggedIn;
    if (!mounted) return;

    if (!loggedIn) {
      unawaited(
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
        ),
      );
      return;
    }

    final hasActivityProfile = prefs.getString(kActivityTypeKey) != null;

    unawaited(
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => hasActivityProfile
              ? const MapScreen()
              : const ActivityProfileScreen(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: CircularProgressIndicator()),
    );
  }
}
