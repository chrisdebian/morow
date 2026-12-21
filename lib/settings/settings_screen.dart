import 'dart:async';

import 'package:flutter/material.dart';
import 'package:morow/auth/login_screen.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/backup/backup_service.dart';
import 'package:morow/location/battery_setting_service.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/onboarding/activity_type_picker.dart';
import 'package:morow/settings/release_notes.dart';
import 'package:morow/settings/whats_new_sheet.dart';
import 'package:morow/walk/walk_repository.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kNoReleaseNotesFallback =
    'No highlights recorded for this version — see CHANGELOG.md on the '
    'MOROW repository for the full technical changelog.';

/// Settings screen — activity type, local backup, OSM account, and app
/// version. Natural home for the deferred units and accessibility
/// preferences once those are designed.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    this._backupService,
    this._authService,
    this._batterySettingService,
  });

  final BackupService? _backupService;

  /// Injectable for tests — defaults to a real [OsmAuthService] otherwise,
  /// matching the pattern already used for [_backupService] and for
  /// [OsmAuthService] injection in `_StartupRouter` (main.dart).
  final OsmAuthService? _authService;

  /// Android's battery setting (roadmap item 11.6); injectable for tests.
  final BatterySettingService? _batterySettingService;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  late final BackupService _backupService =
      widget._backupService ??
      BackupService(
        walkRepository: SqliteWalkRepository.forAuth(_authService),
      );
  late final OsmAuthService _authService =
      widget._authService ?? OsmAuthService();
  late final BatterySettingService _batterySetting =
      widget._batterySettingService ?? PlatformBatterySettingService();

  ActivityType? _selected;
  bool _loading = true;
  String _version = '';
  bool _backupConfigured = false;
  bool _backupBusy = false;
  bool _loggedIn = false;
  bool _logoutBusy = false;
  bool _batteryUnrestricted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from Android's request or battery settings: show the
  // setting as it is now.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshBatterySetting());
    }
  }

  Future<void> _refreshBatterySetting() async {
    if (!_batterySetting.hasSetting) return;
    final unrestricted = await _batterySetting.isUnrestricted();
    if (!mounted) return;
    setState(() => _batteryUnrestricted = unrestricted);
  }

  Future<void> _changeBatterySetting() async {
    final opened = _batteryUnrestricted
        ? await _batterySetting.openBatterySettings()
        : await _batterySetting.requestUnrestricted();
    if (opened || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("Couldn't open Android's battery settings"),
      ),
    );
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final info = await PackageInfo.fromPlatform();
    final backupConfigured = await _backupService.isConfigured();
    final loggedIn = await _authService.isLoggedIn;
    final batteryUnrestricted =
        _batterySetting.hasSetting && await _batterySetting.isUnrestricted();
    if (!mounted) return;
    setState(() {
      _selected = ActivityType.fromPrefs(prefs.getString(kActivityTypeKey));
      _version = info.version;
      _backupConfigured = backupConfigured;
      _loggedIn = loggedIn;
      _batteryUnrestricted = batteryUnrestricted;
      _loading = false;
    });
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out of OpenStreetMap?'),
        content: const Text(
          "Your walks stay on this phone, and you'll see them again when you "
          "sign back in. Any that haven't been uploaded yet will wait for "
          'you.\n\n'
          'Someone else can sign in with their own OpenStreetMap account. '
          "They won't see your walks.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _logoutBusy = true);
    await _authService.logout();
    if (!mounted) return;
    unawaited(
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
        (route) => false,
      ),
    );
  }

  Future<void> _select(ActivityType type) async {
    setState(() => _selected = type);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kActivityTypeKey, type.prefsValue);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Activity type set to ${type.displayName}')),
    );
  }

  Future<void> _configureBackupFolder() async {
    setState(() => _backupBusy = true);
    final picked = await _backupService.configureFolder();
    if (picked) {
      // Write immediately — proves the folder actually works (permission
      // genuinely granted, writable) rather than only finding out at the
      // next app-background, when the user has already moved on.
      await _backupService.writeBackupIfConfigured();
    }
    if (!mounted) return;
    setState(() {
      _backupBusy = false;
      if (picked) _backupConfigured = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          picked ? 'Backup folder connected' : 'No folder was chosen',
        ),
      ),
    );
  }

  Future<void> _restoreFromFolder() async {
    setState(() => _backupBusy = true);
    final result = await _backupService.pickFolderAndCheckForBackup();
    if (!mounted) return;

    if (!result.pickedFolder) {
      setState(() => _backupBusy = false);
      return;
    }
    setState(() {
      _backupBusy = false;
      _backupConfigured = true;
    });

    if (result.walks == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No backup found in that folder')),
      );
      return;
    }

    final walks = result.walks!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Restore backup?'),
        content: Text(
          'Found ${walks.length} walk${walks.length == 1 ? '' : 's'} in '
          'this backup. Any walks already on this device are kept as-is; '
          "only ones that aren't here yet will be added.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _backupBusy = true);
    final restoredCount = await _backupService.restoreWalks(
      walks,
      walkedWays: result.walkedWays,
    );
    if (!mounted) return;
    setState(() => _backupBusy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Restored $restoredCount walk${restoredCount == 1 ? '' : 's'}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Activity type',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'This determines which rights of way are highlighted'
                      ' on the map.',
                    ),
                    const SizedBox(height: 16),
                    ActivityTypePicker(
                      selected: _selected,
                      onSelected: (type) => unawaited(_select(type)),
                    ),
                    const SizedBox(height: 24),
                    const Divider(),
                    const Text(
                      'Local backup',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Keeps your walk history safe in a folder you choose, '
                      'even if the app is uninstalled and reinstalled.',
                    ),
                    const SizedBox(height: 16),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        _backupConfigured
                            ? Icons.check_circle
                            : Icons.folder_off_outlined,
                      ),
                      title: Text(
                        _backupConfigured
                            ? 'Backup folder connected'
                            : 'No backup folder set',
                      ),
                      subtitle: Text(
                        _backupConfigured
                            ? 'A backup is kept up to date automatically.'
                            : 'Choose a folder to keep an automatic backup.',
                      ),
                      trailing: TextButton(
                        onPressed: _backupBusy
                            ? null
                            : () => unawaited(_configureBackupFolder()),
                        child: Text(_backupConfigured ? 'Change' : 'Set up'),
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.restore),
                      title: const Text('Restore from a folder'),
                      subtitle: const Text(
                        "If you've reinstalled the app, pick your previous "
                        'backup folder to restore your walk history.',
                      ),
                      onTap: _backupBusy
                          ? null
                          : () => unawaited(_restoreFromFolder()),
                    ),
                    const SizedBox(height: 8),
                    if (_batterySetting.hasSetting) ...[
                      const Divider(),
                      const Text(
                        'Recording with the screen locked',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        "Android may pause your phone's GPS while the screen "
                        'is locked to save battery. This leaves long '
                        'straight lines in your walks.',
                      ),
                      const SizedBox(height: 16),
                      ListTile(
                        key: const Key('battery_setting_tile'),
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          _batteryUnrestricted
                              ? Icons.check_circle
                              : Icons.battery_alert,
                        ),
                        title: Text(
                          _batteryUnrestricted ? 'Allowed' : 'Not allowed',
                        ),
                        subtitle: Text(
                          _batteryUnrestricted
                              ? 'MOROW keeps recording when the screen is '
                                    'locked.'
                              : 'GPS may pause while the screen is locked.',
                        ),
                        trailing: TextButton(
                          onPressed: () => unawaited(_changeBatterySetting()),
                          child: Text(
                            _batteryUnrestricted ? 'Change' : 'Allow',
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    const Divider(),
                    const Text(
                      'OpenStreetMap account',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        _loggedIn
                            ? Icons.check_circle
                            : Icons.account_circle_outlined,
                      ),
                      title: Text(
                        _loggedIn ? 'Signed in' : 'Not signed in',
                      ),
                      trailing: _loggedIn
                          ? TextButton(
                              onPressed: _logoutBusy
                                  ? null
                                  : () => unawaited(_logout()),
                              child: _logoutBusy
                                  ? const SizedBox(
                                      height: 16,
                                      width: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text('Log out'),
                            )
                          : null,
                    ),
                    const SizedBox(height: 8),
                    const Divider(),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Version'),
                      trailing: Text(_version.isEmpty ? '…' : _version),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Changelog'),
                      subtitle: const Text("What's new in this version"),
                      trailing: const Icon(
                        Icons.new_releases_outlined,
                        size: 16,
                      ),
                      onTap: () => unawaited(
                        showWhatsNewSheet(
                          context,
                          version: _version,
                          notes:
                              releaseNotesFor(_version) ??
                              const [_kNoReleaseNotesFallback],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
