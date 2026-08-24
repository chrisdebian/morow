import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_trace_screen.dart';

Widget _wrap(Walk walk) => MaterialApp(home: WalkTraceScreen(walk: walk));

Walk _walk({List<WalkPoint>? points}) => Walk(
  id: '1',
  activityType: ActivityType.walker,
  startedAt: DateTime(2026, 5, 28, 9, 5),
  points: points,
);

void main() {
  group('WalkTraceScreen', () {
    testWidgets('shows the walk date in the app bar', (tester) async {
      await tester.pumpWidget(_wrap(_walk()));
      expect(find.text('28 May 2026  09:05'), findsOneWidget);
    });

    testWidgets('shows a message when there are fewer than 2 points', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(_walk()));
      expect(
        find.text('Not enough GPS points to show a trace.'),
        findsOneWidget,
      );
      expect(find.byType(FlutterMap), findsNothing);
    });

    testWidgets(
      'shows a message when there is exactly 1 point',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            _walk(
              points: [
                WalkPoint(
                  position: const LatLng(51.5, -2.1),
                  timestamp: DateTime(2026, 5, 28, 9),
                ),
              ],
            ),
          ),
        );
        expect(
          find.text('Not enough GPS points to show a trace.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('shows the map and trace when there are 2+ points', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          _walk(
            points: [
              WalkPoint(
                position: const LatLng(51.5, -2.1),
                timestamp: DateTime(2026, 5, 28, 9),
              ),
              WalkPoint(
                position: const LatLng(51.51, -2.11),
                timestamp: DateTime(2026, 5, 28, 9, 5),
              ),
            ],
          ),
        ),
      );
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.byType(PolylineLayer), findsOneWidget);
      // Checked via the widget's own data rather than a render-tree key
      // lookup: MarkerLayer culls markers outside the current viewport, and
      // the camera fit computed from `initialCameraFit` isn't guaranteed to
      // have settled by this point in a widget test, independent of whether
      // the markers are actually configured correctly.
      final markerLayer = tester.widget<MarkerLayer>(
        find.byType(MarkerLayer),
      );
      expect(markerLayer.markers, hasLength(2));
      expect(
        find.text('Not enough GPS points to show a trace.'),
        findsNothing,
      );
    });
  });
}
