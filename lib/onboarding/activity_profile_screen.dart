import 'dart:async';

import 'package:flutter/material.dart';
import 'package:morow/map/map_screen.dart';
import 'package:morow/onboarding/activity_type_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SharedPreferences key for the user's chosen activity type.
const String kActivityTypeKey = 'activity_type';

/// The four activity types MOROW supports.
enum ActivityType {
  walker,
  cyclist,
  horseRider,
  fourByFour;

  String get prefsValue => name;

  /// Value expected by the MOROW backend's `WalkSubmitRequest.activity`
  /// field — distinct from [prefsValue] since the backend's naming
  /// predates and doesn't match this enum's member names.
  String get backendValue => switch (this) {
    ActivityType.walker => 'walking',
    ActivityType.cyclist => 'cycling',
    ActivityType.horseRider => 'horse_riding',
    ActivityType.fourByFour => 'driving',
  };

  static ActivityType? fromPrefs(String? value) {
    if (value == null) return null;
    return ActivityType.values.where((e) => e.name == value).firstOrNull;
  }

  String get displayName => switch (this) {
    ActivityType.walker => 'Walker',
    ActivityType.cyclist => 'Cyclist',
    ActivityType.horseRider => 'Horse rider',
    ActivityType.fourByFour => '4×4 / Byway',
  };

  IconData get icon => switch (this) {
    ActivityType.walker => Icons.directions_walk,
    ActivityType.cyclist => Icons.directions_bike,
    ActivityType.horseRider => Icons.emoji_nature,
    ActivityType.fourByFour => Icons.directions_car,
  };

  /// Verb used in recording controls, e.g. "Start ride" for a cyclist.
  String get recordingVerb => switch (this) {
    ActivityType.walker => 'walk',
    ActivityType.cyclist => 'cycle',
    ActivityType.horseRider => 'ride',
    ActivityType.fourByFour => 'drive',
  };
}

/// First-run screen asking the user to select their primary activity type.
///
/// Shown once after login; the choice is stored in [SharedPreferences] under
/// [kActivityTypeKey] and can be changed later in Settings.
class ActivityProfileScreen extends StatefulWidget {
  const ActivityProfileScreen({super.key});

  @override
  State<ActivityProfileScreen> createState() => _ActivityProfileScreenState();
}

class _ActivityProfileScreenState extends State<ActivityProfileScreen> {
  ActivityType? _selected;
  bool _saving = false;

  Future<void> _confirm() async {
    final choice = _selected;
    if (choice == null) return;
    setState(() => _saving = true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kActivityTypeKey, choice.prefsValue);
    if (!mounted) return;
    unawaited(
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const MapScreen()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Your activity')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'How will you use MOROW?',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'This determines which rights of way are highlighted'
                ' on the map.',
              ),
              const SizedBox(height: 24),
              ActivityTypePicker(
                selected: _selected,
                onSelected: (type) => setState(() => _selected = type),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(Icons.accessibility_new, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Accessibility preferences — coming soon',
                      style: TextStyle(
                        color: scheme.onSurface.withAlpha(153),
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 32),
              const Text(
                'You can change this at any time in Settings.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: (_selected == null || _saving)
                      ? null
                      : () => unawaited(_confirm()),
                  child: _saving
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Continue'),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}
