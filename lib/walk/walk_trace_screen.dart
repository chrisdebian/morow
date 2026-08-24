import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_history_screen.dart';

/// Shows a single past walk's recorded GPS trace on a static map, reached by
/// tapping a walk in [WalkHistoryScreen]. Read-only — no recording, no PRoW
/// overlay, just the trace itself with start/end markers.
class WalkTraceScreen extends StatelessWidget {
  const WalkTraceScreen({required this.walk, super.key});

  final Walk walk;

  @override
  Widget build(BuildContext context) {
    final points = walk.points.map((p) => p.position).toList();
    return Scaffold(
      appBar: AppBar(title: Text(formatWalkDate(walk.startedAt))),
      body: points.length < 2
          ? const _NoTraceState()
          : FlutterMap(
              options: MapOptions(
                initialCameraFit: CameraFit.coordinates(
                  coordinates: points,
                  padding: const EdgeInsets.all(32),
                ),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'org.morow.morow',
                ),
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: points,
                      color: const Color(0xFF1A73E8),
                      strokeWidth: 4,
                    ),
                  ],
                ),
                MarkerLayer(markers: _endpointMarkers(points)),
                const RichAttributionWidget(
                  alignment: AttributionAlignment.bottomLeft,
                  attributions: [
                    TextSourceAttribution('© OpenStreetMap contributors'),
                  ],
                ),
              ],
            ),
    );
  }

  List<Marker> _endpointMarkers(List<LatLng> points) => [
    Marker(
      point: points.first,
      width: 16,
      height: 16,
      child: Container(
        key: const Key('walk_trace_start_marker'),
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.green,
          border: Border.fromBorderSide(
            BorderSide(color: Colors.white, width: 2),
          ),
        ),
      ),
    ),
    Marker(
      point: points.last,
      width: 16,
      height: 16,
      child: Container(
        key: const Key('walk_trace_end_marker'),
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.red,
          border: Border.fromBorderSide(
            BorderSide(color: Colors.white, width: 2),
          ),
        ),
      ),
    ),
  ];
}

class _NoTraceState extends StatelessWidget {
  const _NoTraceState();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.route_outlined, size: 64, color: scheme.outlineVariant),
          const SizedBox(height: 16),
          Text(
            'Not enough GPS points to show a trace.',
            style: textTheme.bodyLarge,
          ),
        ],
      ),
    );
  }
}
