import 'package:flutter/material.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';

/// Reusable list of activity-type selection tiles, shared by
/// [ActivityProfileScreen] (first-run onboarding) and the Settings screen
/// (changing activity type later).
class ActivityTypePicker extends StatelessWidget {
  const ActivityTypePicker({
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final ActivityType? selected;
  final ValueChanged<ActivityType> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: _ActivityOption.values
          .map(
            (opt) => _ActivityTile(
              option: opt,
              selected: selected == opt.type,
              onTap: () => onSelected(opt.type),
            ),
          )
          .toList(),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final _ActivityOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 2 : 1,
            ),
            color: selected
                ? scheme.primaryContainer
                : scheme.surfaceContainerLowest,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(
                option.icon,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      option.label,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: selected
                            ? scheme.onPrimaryContainer
                            : scheme.onSurface,
                      ),
                    ),
                    Text(
                      option.subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: selected
                            ? scheme.onPrimaryContainer.withAlpha(180)
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                Icon(Icons.check_circle, color: scheme.primary, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

enum _ActivityOption {
  walker(
    ActivityType.walker,
    Icons.directions_walk,
    'Walker',
    'Public footpaths, bridleways, byways',
  ),
  cyclist(
    ActivityType.cyclist,
    Icons.directions_bike,
    'Cyclist',
    'Bridleways, cycle tracks, byways',
  ),
  horseRider(
    ActivityType.horseRider,
    Icons.emoji_nature,
    'Horse rider',
    'Bridleways and byways',
  ),
  fourByFour(
    ActivityType.fourByFour,
    Icons.directions_car,
    '4×4 / Byway',
    'Byways open to all traffic',
  );

  const _ActivityOption(this.type, this.icon, this.label, this.subtitle);

  final ActivityType type;
  final IconData icon;
  final String label;
  final String subtitle;
}
