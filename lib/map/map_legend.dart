import 'package:flutter/material.dart';
import 'package:morow/prow/prow_designation.dart';

/// Colours used for path states that aren't a [ProwDesignation] itself —
/// duplicated from `map_screen.dart`'s inline colour literals so the legend
/// can describe them without importing rendering-only code.
class MapLegendColours {
  const MapLegendColours._();

  static const unwalkedHalo = Color(0xCCFF6F00);
  static const unconfirmed = Color(0xFF9E9E9E);
  static const candidate = Color(0xFFFFA000);
  static const councilGap = Color(0xFF00BFA5);
}

Future<void> showMapLegend(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => const MapLegendSheet(),
  );
}

/// Explains every colour and line style the map uses, so a new user isn't
/// left guessing what gold vs grey vs dashed-amber means.
class MapLegendSheet extends StatelessWidget {
  const MapLegendSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Map legend', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            Text(
              'Confirmed rights of way, by type',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            for (final d in ProwDesignation.values)
              _LegendRow(
                color: d.colour,
                label: d.legendLabel,
              ),
            const SizedBox(height: 16),
            Text(
              'Path status',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            const _LegendRow(
              color: MapLegendColours.unwalkedHalo,
              thickness: 6,
              label: 'Confirmed — not yet walked in MOROW',
            ),
            const _LegendRow(
              color: MapLegendColours.unconfirmed,
              label: 'Unconfirmed — no official designation tag yet',
            ),
            const _LegendRow(
              color: MapLegendColours.candidate,
              dashed: true,
              label: 'Possible right of way — not yet confirmed',
            ),
            const SizedBox(height: 16),
            Text(
              'Council data (optional layer)',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            const _LegendRow(
              color: MapLegendColours.councilGap,
              thickness: 5,
              dashed: true,
              label:
                  "In the council's official records, but not yet "
                  'correctly reflected in OpenStreetMap',
            ),
          ],
        ),
      ),
    );
  }
}

extension on ProwDesignation {
  String get legendLabel => switch (this) {
    ProwDesignation.publicFootpath => 'Public footpath',
    ProwDesignation.publicBridleway => 'Public bridleway',
    ProwDesignation.byway => 'Byway open to all traffic',
    ProwDesignation.restrictedByway => 'Restricted byway',
    ProwDesignation.publicCycleway => 'Public cycleway',
  };
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.color,
    required this.label,
    this.thickness = 3,
    this.dashed = false,
  });

  final Color color;
  final String label;
  final double thickness;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            height: 12,
            child: dashed
                ? Row(
                    children: List.generate(
                      4,
                      (i) => Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1),
                          child: i.isEven
                              ? Container(
                                  height: thickness,
                                  color: color,
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  )
                : Center(
                    child: Container(
                      height: thickness,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(thickness / 2),
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
        ],
      ),
    );
  }
}
