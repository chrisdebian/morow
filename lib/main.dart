import 'dart:async';

import 'package:flutter/material.dart';
import 'package:morow/auth/consent_screen.dart';
import 'package:morow/auth/login_screen.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/backup/backup_service.dart';
import 'package:morow/map/map_screen.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/upload_coordinator.dart';
import 'package:morow/walk/walk_ownership.dart';
import 'package:morow/walk/walk_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const MorowApp());
}

class MorowApp extends StatefulWidget {
  const MorowApp({
    super.key,
    this._backupService,
    this._authService,
    this._walkOwnership,
  });

  final BackupService? _backupService;
  final OsmAuthService? _authService;
  final WalkOwnership? _walkOwnership;

  @override
  State<MorowApp> createState() => _MorowAppState();
}

class _MorowAppState extends State<MorowApp> with WidgetsBindingObserver {
  late final BackupService _backupService =
      widget._backupService ??
      BackupService(
        walkRepository: SqliteWalkRepository.forAuth(
          widget._authService ?? OsmAuthService(),
        ),
      );

  // Deliberately app-lifetime, not MapScreen-lifetime: MapScreen previously
  // created its own UploadCoordinator in initState, scoped only to that
  // widget's own State object. If MapScreen's State is ever recreated
  // without the whole process dying (e.g. the app returning to this root
  // and re-routing to a fresh MapScreen), a walk upload already in flight
  // under the old State's coordinator has no way to be seen by the new
  // one's empty lock set - two genuinely concurrent uploads for the same
  // walk can both succeed. Owning the coordinator here, at the one State
  // object that persists for the whole app session, closes that gap
  // regardless of the exact recreation trigger. See roadmap 2026-08-11
  // field finding (a walk uploaded twice on 2026-08-11 despite no process
  // kill in dumpsys exit-info, ruling out the 2026-08-07 fix's own gap).
  final _uploadCoordinator = UploadCoordinator();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Write cadence: on app background/pause (the roadmap's design
    // decision) — not every walk (too much IO for marginal benefit) and
    // not periodic (could still lose a walk finished just before the
    // timer), a background transition is the natural point a walk session
    // has actually finished.
    if (state == AppLifecycleState.paused) {
      unawaited(_backupService.writeBackupIfConfigured());
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MOROW',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3D6B52),
        ),
      ),
      home: _StartupRouter(
        backupService: _backupService,
        authService: widget._authService,
        walkOwnership: widget._walkOwnership,
        uploadCoordinator: _uploadCoordinator,
      ),
    );
  }
}

/// Routes to consent, login, or map based on first-run and auth state.
class _StartupRouter extends StatefulWidget {
  const _StartupRouter({
    required this.backupService,
    required this.uploadCoordinator,
    this.authService,
    this.walkOwnership,
  });

  final BackupService backupService;

  /// Injectable for tests, which have no way to fake a real OSM login via
  /// `flutter_secure_storage` platform channels — defaults to a real
  /// [OsmAuthService] otherwise.
  final OsmAuthService? authService;

  /// Injectable for tests, which have no database.
  final WalkOwnership? walkOwnership;

  /// Threaded down to [MapScreen] rather than left to default-construct its
  /// own — see [_MorowAppState._uploadCoordinator] for why this needs to be
  /// app-lifetime, not MapScreen-lifetime.
  final UploadCoordinator uploadCoordinator;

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

    final authService = widget.authService ?? OsmAuthService();
    final loggedIn = await authService.isLoggedIn;
    if (!mounted) return;

    if (!loggedIn) {
      unawaited(
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
        ),
      );
      return;
    }

    // Before the restore check, so restored walks get an owner too.
    final ownership =
        widget.walkOwnership ??
        WalkOwnership(
          repository: SqliteWalkRepository.forAuth(authService),
          authService: authService,
        );
    await ownership.settle(
      ask: (unowned) async =>
          mounted ? await askIfYours(context, unowned) : null,
    );
    if (!mounted) return;

    await _offerNewPermission(authService, ownership);
    if (!mounted) return;

    // Cold-start restore check: only worth silently checking if a folder
    // grant already exists (a genuinely new install has no grant yet, so
    // there's nothing to check — see BackupService's class doc, the SAF
    // grant doesn't survive a reinstall even though the backup file does)
    // and the local walk DB is unexpectedly empty (the trigger condition
    // decided for this feature — not every cold start, to avoid repeated
    // prompts on a normal, healthy install).
    if (await widget.backupService.isConfigured() &&
        await widget.backupService.shouldCheckForRestorableBackup()) {
      if (!mounted) return;
      await _offerRestoreIfBackupExists();
    }
    if (!mounted) return;

    final hasActivityProfile = prefs.getString(kActivityTypeKey) != null;

    unawaited(
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => hasActivityProfile
              ? MapScreen(uploadCoordinator: widget.uploadCoordinator)
              : const ActivityProfileScreen(),
        ),
      ),
    );
  }

  /// Asks someone whose login is from before MOROW needed to read their
  /// traces to sign in once more. They can put it off, and the old login
  /// stays until a new one replaces it, so nobody is kept from the map.
  Future<void> _offerNewPermission(
    OsmAuthService authService,
    WalkOwnership ownership,
  ) async {
    if (!await authService.needsNewPermission) return;
    // Walks from before the update aren't marked as theirs yet (OSM couldn't
    // be reached). A new login would lose track of that, so wait.
    if (await authService.ownsOldWalks) return;
    if (!mounted || !await askToSignInAgain(context) || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LoginScreen(
          authService: authService,
          walkOwnership: ownership,
          returnWhenDone: true,
        ),
      ),
    );
  }

  Future<void> _offerRestoreIfBackupExists() async {
    final backup = await widget.backupService.readBackupFromConfiguredFolder();
    final walks = backup?.walks;
    if (walks == null || walks.isEmpty || !mounted) return;

    final restore = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Restore your walk history?'),
        content: Text(
          'Found a backup with ${walks.length} walk'
          "${walks.length == 1 ? '' : 's'} from a previous install. "
          'Restore it now?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Not now'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (restore == true) {
      await widget.backupService.restoreWalks(
        walks,
        walkedWays: backup!.walkedWays,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: CircularProgressIndicator()),
    );
  }
}
