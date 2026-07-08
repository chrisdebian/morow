import 'dart:async';

import 'package:flutter/material.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/onboarding/activity_type_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings screen — currently just activity type, reusing the onboarding
/// picker. Natural home for the deferred units and accessibility
/// preferences once those are designed.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  ActivityType? _selected;
  bool _loading = true;
  String _version = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final info = await PackageInfo.fromPlatform();
    if (!mounted) return;
    setState(() {
      _selected = ActivityType.fromPrefs(prefs.getString(kActivityTypeKey));
      _version = info.version;
      _loading = false;
    });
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
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Version'),
                      trailing: Text(_version.isEmpty ? '…' : _version),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
