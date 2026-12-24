import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/backup/backup_service.dart';
import 'package:morow/councildata/council_way.dart';
import 'package:morow/councildata/council_way_repository.dart';
import 'package:morow/location/battery_setting_service.dart';
import 'package:morow/location/location_service.dart';
import 'package:morow/map/map_legend.dart';
import 'package:morow/map/map_screen.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/prow/prow_designation.dart';
import 'package:morow/prow/prow_repository.dart';
import 'package:morow/settings/update_checker.dart';
import 'package:morow/walk/osm_trace_uploader.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_repository.dart';
import 'package:morow/walk/walked_ways_repository.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockLocationService extends Mock implements LocationService {}

class MockProwRepository extends Mock implements ProwRepository {}

class MockWalkRepository extends Mock implements WalkRepository {}

class MockOsmTraceUploader extends Mock implements OsmTraceUploader {}

class MockWalkedWaysRepository extends Mock implements WalkedWaysRepository {}

class MockCouncilWayRepository extends Mock implements CouncilWayRepository {}

class MockBackupService extends Mock implements BackupService {}

class MockOsmAuthService extends Mock implements OsmAuthService {}

class MockUpdateChecker extends Mock implements UpdateChecker {}

final _update999 = UpdateInfo(
  version: '9.9.9',
  releasePage: Uri.parse('https://example.org/morow/releases/tag/v9.9.9'),
);

class FakeBatterySettingService implements BatterySettingService {
  FakeBatterySettingService({this.unrestricted = false});

  bool unrestricted;
  int requests = 0;

  @override
  bool get hasSetting => true;

  @override
  Future<bool> isUnrestricted() async => unrestricted;

  @override
  Future<bool> requestUnrestricted() async {
    requests++;
    return true;
  }

  @override
  Future<bool> openBatterySettings() async => true;
}

void main() {
  late MockLocationService locationService;
  late MockProwRepository prowRepository;
  late MockWalkRepository walkRepository;
  late MockOsmTraceUploader traceUploader;
  late MockWalkedWaysRepository walkedWaysRepository;
  late MockCouncilWayRepository councilWayRepository;
  late MockBackupService backupService;
  late MockOsmAuthService authService;
  late MockUpdateChecker updateChecker;

  setUp(() {
    SharedPreferences.setMockInitialValues({'access_disclaimer_shown': true});
    locationService = MockLocationService();
    prowRepository = MockProwRepository();
    walkRepository = MockWalkRepository();
    traceUploader = MockOsmTraceUploader();
    when(
      () => walkRepository.belongsToSignedIn(any()),
    ).thenAnswer((_) async => true);
    when(
      () => prowRepository.fetchNearby(any()),
    ).thenAnswer((_) async => []);
    when(
      () => walkRepository.saveWalk(any()),
    ).thenAnswer((_) async {});
    when(
      () => walkRepository.listWalks(),
    ).thenAnswer((_) async => []);
    when(
      () => walkRepository.updateUploadStatus(any(), any()),
    ).thenAnswer((_) async {});
    when(
      () => walkRepository.markUploaded(
        any(),
        osmTraceId: any(named: 'osmTraceId'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => walkRepository.startWalk(any()),
    ).thenAnswer((_) async {});
    when(
      () => walkRepository.appendPoint(any(), any()),
    ).thenAnswer((_) async {});
    when(
      () => walkRepository.finishWalk(
        any(),
        endedAt: any(named: 'endedAt'),
        distanceMetres: any(named: 'distanceMetres'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => walkRepository.deleteWalk(any()),
    ).thenAnswer((_) async {});
    when(
      () => walkRepository.loadWalkedWayIds(),
    ).thenAnswer((_) async => {});
    when(
      () => walkRepository.addWalkedWayIds(any()),
    ).thenAnswer((_) async {});
    when(
      () => walkRepository.recordWalkedWays(any(), any()),
    ).thenAnswer((_) async {});
    when(
      () => walkRepository.pendingServerDeletes(),
    ).thenAnswer((_) async => []);
    when(
      () => walkRepository.clearPendingServerDelete(any()),
    ).thenAnswer((_) async {});
    when(
      () => traceUploader.uploadTrace(any(), trigger: any(named: 'trigger')),
    ).thenAnswer((_) async => 12345);
    when(
      () => walkRepository.uploadStatus(any()),
    ).thenAnswer((_) async => UploadStatus.pending);
    when(
      () => traceUploader.findTrace(any(), trigger: any(named: 'trigger')),
    ).thenAnswer((_) async => (listRead: true, traceId: null));
    walkedWaysRepository = MockWalkedWaysRepository();
    when(
      () => walkedWaysRepository.fetchWalkedWayIds(),
    ).thenAnswer((_) async => {});
    councilWayRepository = MockCouncilWayRepository();
    when(
      () => councilWayRepository.fetchNearby(any()),
    ).thenAnswer((_) async => []);
    // Passed straight through to the Settings screen tests navigate to —
    // without this, MapScreen's SettingsScreen defaults to a real
    // BackupService, which hits real (unavailable-in-test) SAF platform
    // channels and hangs pumpAndSettle. See widget_test.dart for the same
    // pattern.
    backupService = MockBackupService();
    when(backupService.isConfigured).thenAnswer((_) async => false);
    // Same reasoning as backupService above — without this, the Settings
    // screen MapScreen navigates to defaults to a real OsmAuthService, which
    // hits real (unavailable-in-test) flutter_secure_storage platform
    // channels and hangs pumpAndSettle. See settings_screen_test.dart for
    // the same pattern.
    authService = MockOsmAuthService();
    when(() => authService.isLoggedIn).thenAnswer((_) async => false);
    // No update by default, so tests never reach the real releases API.
    updateChecker = MockUpdateChecker();
    when(
      () => updateChecker.checkForUpdate(any()),
    ).thenAnswer((_) async => null);
  });

  setUpAll(() {
    registerFallbackValue(const LatLng(0, 0));
    registerFallbackValue(UploadStatus.pending);
    registerFallbackValue(<int>{});
    registerFallbackValue(
      Walk(
        id: '',
        activityType: ActivityType.walker,
        startedAt: DateTime(2026),
      ),
    );
    registerFallbackValue(
      WalkPoint(position: const LatLng(0, 0), timestamp: DateTime(2026)),
    );
    PackageInfo.setMockInitialValues(
      appName: 'MOROW',
      packageName: 'org.morow.morow',
      version: '0.5.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  // Kill-switch now defaults on, matching production - see MapScreen's own
  // doc comment (Wiltshire's formal licence confirmation landed 2026-09-01).
  // The kill-switch/disabled-state tests below pass councilGapLayerEnabled:
  // false explicitly via widgetWithCouncilGapLayerDisabled(), since they
  // exist to cover the disabled path regardless of the current default.
  MapScreen widget() => MapScreen(
    locationService: locationService,
    prowRepository: prowRepository,
    walkRepository: walkRepository,
    traceUploader: traceUploader,
    walkedWaysRepository: walkedWaysRepository,
    councilWayRepository: councilWayRepository,
    backupService: backupService,
    authService: authService,
    updateChecker: updateChecker,
  );

  MapScreen widgetWithCouncilGapLayer() => MapScreen(
    locationService: locationService,
    prowRepository: prowRepository,
    walkRepository: walkRepository,
    traceUploader: traceUploader,
    walkedWaysRepository: walkedWaysRepository,
    councilWayRepository: councilWayRepository,
    backupService: backupService,
    authService: authService,
    updateChecker: updateChecker,
  );

  MapScreen widgetWithCouncilGapLayerDisabled() => MapScreen(
    locationService: locationService,
    prowRepository: prowRepository,
    walkRepository: walkRepository,
    traceUploader: traceUploader,
    walkedWaysRepository: walkedWaysRepository,
    councilWayRepository: councilWayRepository,
    councilGapLayerEnabled: false,
    backupService: backupService,
    authService: authService,
    updateChecker: updateChecker,
  );

  testWidgets('shows map when permission granted and location returned', (
    tester,
  ) async {
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => const LatLng(53, -2));

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    expect(find.byType(MapScreen), findsOneWidget);
    expect(
      find.text('Location permission denied.', findRichText: true),
      findsNothing,
    );
  });

  testWidgets('shows a current-position marker once location is known', (
    tester,
  ) async {
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => const LatLng(53, -2));
    when(
      () => locationService.getPositionStream(),
    ).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('current_position_marker')), findsOneWidget);
  });

  testWidgets('shows no marker before a location is available', (
    tester,
  ) async {
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(() => locationService.getCurrentLocation()).thenAnswer(
      (_) => Completer<LatLng?>().future,
    );
    when(
      () => locationService.getPositionStream(),
    ).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pump();

    expect(find.byKey(const Key('current_position_marker')), findsNothing);
  });

  testWidgets('recentre button moves the map to the current location', (
    tester,
  ) async {
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => const LatLng(53, -2));
    when(
      () => locationService.getPositionStream(),
    ).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('recentre_fab')), findsOneWidget);

    await tester.tap(find.byKey(const Key('recentre_fab')));
    await tester.pumpAndSettle();

    // getCurrentLocation is called once on init and once on tap.
    verify(() => locationService.getCurrentLocation()).called(2);
  });

  testWidgets('shows a snackbar when the location fix fails', (tester) async {
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => null);
    when(
      () => locationService.getPositionStream(),
    ).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('recentre_fab')));
    await tester.pumpAndSettle();

    expect(find.textContaining("Couldn't get your location"), findsOneWidget);
  });

  testWidgets('highlights only unsurveyed paths with the amber halo', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'activity_type': 'walker'});
    const surveyed = ProwWay(
      osmId: 1,
      designation: ProwDesignation.publicFootpath,
      points: [LatLng(53, -2), LatLng(53.01, -2)],
    );
    const unsurveyed = ProwWay(
      osmId: 2,
      designation: ProwDesignation.publicFootpath,
      points: [LatLng(53, -2.01), LatLng(53.01, -2.01)],
    );
    when(
      () => prowRepository.fetchNearby(any()),
    ).thenAnswer((_) async => [surveyed, unsurveyed]);
    when(
      () => walkedWaysRepository.fetchWalkedWayIds(),
    ).thenAnswer((_) async => {1});
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => const LatLng(53, -2));
    when(
      () => locationService.getPositionStream(),
    ).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    final haloLayer = tester
        .widgetList<PolylineLayer<Object>>(
          find.byType(PolylineLayer<Object>),
        )
        .first;
    expect(haloLayer.polylines, hasLength(1));
    expect(haloLayer.polylines.single.points, unsurveyed.points);
    expect(haloLayer.polylines.single.color, const Color(0xCCFF6F00));
  });

  testWidgets(
    'unconfirmed ways never get the amber halo and render grey',
    (tester) async {
      SharedPreferences.setMockInitialValues({'activity_type': 'walker'});
      const unconfirmed = ProwWay(
        osmId: 3,
        designation: ProwDesignation.publicFootpath,
        points: [LatLng(53, -2), LatLng(53.01, -2)],
        confirmed: false,
      );
      when(
        () => prowRepository.fetchNearby(any()),
      ).thenAnswer((_) async => [unconfirmed]);
      when(
        () => walkedWaysRepository.fetchWalkedWayIds(),
      ).thenAnswer((_) async => {});
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.granted);
      when(
        () => locationService.getCurrentLocation(),
      ).thenAnswer((_) async => const LatLng(53, -2));
      when(
        () => locationService.getPositionStream(),
      ).thenAnswer((_) => const Stream.empty());

      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      final layers = tester
          .widgetList<PolylineLayer<Object>>(find.byType(PolylineLayer<Object>))
          .toList();
      final haloLayer = layers[0];
      final plainLayer = layers[1];

      expect(haloLayer.polylines, isEmpty);
      expect(plainLayer.polylines, hasLength(1));
      expect(plainLayer.polylines.single.color, const Color(0xFF9E9E9E));
    },
  );

  testWidgets('shows permission banner when permission denied forever', (
    tester,
  ) async {
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.deniedForever);

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Location permission denied'),
      findsOneWidget,
    );
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('shows map without banner when permission merely denied', (
    tester,
  ) async {
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.denied);

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Location permission denied'),
      findsNothing,
    );
  });

  testWidgets('shows map without banner when location null after grant', (
    tester,
  ) async {
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => null);

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Location permission denied'),
      findsNothing,
    );
  });

  testWidgets('FAB toggles walk recording and shows banner', (tester) async {
    SharedPreferences.setMockInitialValues({
      'activity_type': 'walker',
      'osm_data_licence_shown': true,
      'access_disclaimer_shown': true,
    });
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => const LatLng(53, -2));
    when(
      () => locationService.getPositionStream(),
    ).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.directions_walk), findsOneWidget);
    expect(find.byIcon(Icons.stop), findsNothing);
    expect(find.text('Recording'), findsNothing);
    expect(
      tester
          .widget<FloatingActionButton>(find.byKey(const Key('record_fab')))
          .tooltip,
      'Start walk',
    );

    await tester.tap(find.byKey(const Key('record_fab')));
    await tester.pump();

    expect(find.byIcon(Icons.stop), findsOneWidget);
    expect(find.text('Recording'), findsOneWidget);
    expect(
      tester
          .widget<FloatingActionButton>(find.byKey(const Key('record_fab')))
          .tooltip,
      'Stop walk',
    );

    await tester.tap(find.byKey(const Key('record_fab')));
    await tester.pump();

    expect(find.byIcon(Icons.directions_walk), findsOneWidget);
    expect(find.text('Recording'), findsNothing);
  });

  testWidgets('FAB tooltip matches the selected activity type', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'activity_type': 'horseRider',
      'osm_data_licence_shown': true,
      'access_disclaimer_shown': true,
    });
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => const LatLng(53, -2));
    when(
      () => locationService.getPositionStream(),
    ).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<FloatingActionButton>(find.byKey(const Key('record_fab')))
          .tooltip,
      'Start ride',
    );
    expect(find.byIcon(Icons.emoji_nature), findsOneWidget);
    expect(find.byIcon(Icons.directions_walk), findsNothing);

    await tester.tap(find.byKey(const Key('record_fab')));
    await tester.pump();

    expect(
      tester
          .widget<FloatingActionButton>(find.byKey(const Key('record_fab')))
          .tooltip,
      'Stop ride',
    );
    // While recording, the icon always shows Stop regardless of activity
    // type - only the idle-state icon is activity-specific.
    expect(find.byIcon(Icons.stop), findsOneWidget);
    expect(find.byIcon(Icons.emoji_nature), findsNothing);
  });

  testWidgets('shows ODbL notice on first walk stop', (tester) async {
    SharedPreferences.setMockInitialValues({
      'activity_type': 'walker',
      'access_disclaimer_shown': true,
    });
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => const LatLng(53, -2));
    when(
      () => locationService.getPositionStream(),
    ).thenAnswer(
      (_) =>
          Stream.fromIterable([const LatLng(53, -2), const LatLng(53.001, -2)]),
    );

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('record_fab')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('record_fab')));
    await tester.pumpAndSettle();

    expect(find.text('Your walk contributes to OpenStreetMap'), findsOneWidget);
    expect(find.textContaining('ODbL'), findsOneWidget);
    expect(find.text('Got it'), findsOneWidget);
  });

  testWidgets('ODbL notice uses the activity verb, not always "walk"', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'activity_type': 'fourByFour',
      'access_disclaimer_shown': true,
    });
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => const LatLng(53, -2));
    when(
      () => locationService.getPositionStream(),
    ).thenAnswer(
      (_) =>
          Stream.fromIterable([const LatLng(53, -2), const LatLng(53.001, -2)]),
    );

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('record_fab')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('record_fab')));
    await tester.pumpAndSettle();

    expect(
      find.text('Your drive contributes to OpenStreetMap'),
      findsOneWidget,
    );
    expect(find.text('Your walk contributes to OpenStreetMap'), findsNothing);
  });

  testWidgets('does not show ODbL notice when already acknowledged', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'activity_type': 'walker',
      'osm_data_licence_shown': true,
      'access_disclaimer_shown': true,
    });
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => const LatLng(53, -2));
    when(
      () => locationService.getPositionStream(),
    ).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('record_fab')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('record_fab')));
    await tester.pumpAndSettle();

    expect(find.text('Your walk contributes to OpenStreetMap'), findsNothing);
  });

  testWidgets('sets upload status to uploading then uploaded on walk stop', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'activity_type': 'walker',
      'osm_data_licence_shown': true,
      'access_disclaimer_shown': true,
    });
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => const LatLng(53, -2));
    when(
      () => locationService.getPositionStream(),
    ).thenAnswer(
      (_) =>
          Stream.fromIterable([const LatLng(53, -2), const LatLng(53.001, -2)]),
    );

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('record_fab')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('record_fab')));
    await tester.pumpAndSettle();

    // The final 'uploaded' transition now happens via markUploaded (which
    // also records the OSM trace ID atomically), not updateUploadStatus —
    // see roadmap 2026-08-10 field finding.
    final captured = verify(
      () => walkRepository.updateUploadStatus(any(), captureAny()),
    ).captured;
    expect(captured, [UploadStatus.uploading]);
    verify(
      () => walkRepository.markUploaded(any(), osmTraceId: 12345),
    ).called(1);
  });

  testWidgets('sets upload status to failed when upload returns null', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'activity_type': 'walker',
      'osm_data_licence_shown': true,
      'access_disclaimer_shown': true,
    });
    when(
      () => traceUploader.uploadTrace(any(), trigger: any(named: 'trigger')),
    ).thenAnswer((_) async => null);
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => const LatLng(53, -2));
    when(
      () => locationService.getPositionStream(),
    ).thenAnswer(
      (_) =>
          Stream.fromIterable([const LatLng(53, -2), const LatLng(53.001, -2)]),
    );

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('record_fab')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('record_fab')));
    await tester.pumpAndSettle();

    final captured = verify(
      () => walkRepository.updateUploadStatus(any(), captureAny()),
    ).captured;
    expect(
      captured,
      containsAllInOrder([UploadStatus.uploading, UploadStatus.failed]),
    );
    verifyNever(
      () => walkRepository.markUploaded(
        any(),
        osmTraceId: any(named: 'osmTraceId'),
      ),
    );
  });

  testWidgets('legend button opens the map legend sheet', (tester) async {
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.denied);

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('map_legend_button')));
    await tester.pumpAndSettle();

    expect(find.text('Map legend'), findsOneWidget);
    expect(find.text('Public footpath'), findsOneWidget);
  });

  group('follows the live position while recording', () {
    late StreamController<LatLng> positionController;

    setUp(() {
      positionController = StreamController<LatLng>.broadcast();
      SharedPreferences.setMockInitialValues({
        'activity_type': 'walker',
        'osm_data_licence_shown': true,
        'access_disclaimer_shown': true,
      });
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.granted);
      when(
        () => locationService.getCurrentLocation(),
      ).thenAnswer((_) async => const LatLng(53, -2));
      when(
        () => locationService.getPositionStream(),
      ).thenAnswer((_) => positionController.stream);
    });

    tearDown(() => positionController.close());

    LatLng centerOf(WidgetTester tester) => tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!
        .camera
        .center;

    testWidgets('recentres the map on each new GPS fix', (tester) async {
      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('record_fab')));
      await tester.pump();

      positionController.add(const LatLng(53.5, -2.5));
      await tester.pump();

      expect(centerOf(tester), const LatLng(53.5, -2.5));
    });

    testWidgets('a manual pan stops the map from following', (tester) async {
      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('record_fab')));
      await tester.pump();

      await tester.drag(find.byType(FlutterMap), const Offset(-80, -80));
      await tester.pump();
      final afterPan = centerOf(tester);

      positionController.add(const LatLng(60, -10));
      await tester.pump();

      expect(centerOf(tester), afterPan);
      expect(centerOf(tester), isNot(const LatLng(60, -10)));
    });

    testWidgets('tapping recentre resumes following after a manual pan', (
      tester,
    ) async {
      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('record_fab')));
      await tester.pump();

      await tester.drag(find.byType(FlutterMap), const Offset(-80, -80));
      await tester.pump();

      await tester.tap(find.byKey(const Key('recentre_fab')));
      await tester.pumpAndSettle();

      positionController.add(const LatLng(53.7, -2.7));
      await tester.pump();

      expect(centerOf(tester), const LatLng(53.7, -2.7));
    });

    testWidgets('starting a new recording resumes following', (
      tester,
    ) async {
      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('record_fab')));
      await tester.pump();
      await tester.drag(find.byType(FlutterMap), const Offset(-80, -80));
      await tester.pump();

      // Stop, then start a new recording.
      await tester.tap(find.byKey(const Key('record_fab')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('record_fab')));
      await tester.pump();

      positionController.add(const LatLng(53.9, -2.9));
      await tester.pump();

      expect(centerOf(tester), const LatLng(53.9, -2.9));
    });

    testWidgets('recording start persists the walk immediately', (
      tester,
    ) async {
      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('record_fab')));
      await tester.pump();

      verify(() => walkRepository.startWalk(any())).called(1);
    });

    testWidgets('each GPS fix while recording is appended incrementally', (
      tester,
    ) async {
      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('record_fab')));
      await tester.pump();

      positionController.add(const LatLng(53.5, -2.5));
      await tester.pump();
      positionController.add(const LatLng(53.51, -2.51));
      await tester.pump();

      verify(() => walkRepository.appendPoint(any(), any())).called(2);
    });

    testWidgets('stopping a negligible walk deletes it, not finishWalk', (
      tester,
    ) async {
      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('record_fab')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('record_fab')));
      await tester.pump();

      verify(() => walkRepository.deleteWalk(any())).called(1);
      verifyNever(
        () => walkRepository.finishWalk(
          any(),
          endedAt: any(named: 'endedAt'),
          distanceMetres: any(named: 'distanceMetres'),
        ),
      );
    });

    testWidgets('stopping a real walk finishes it rather than a bulk save', (
      tester,
    ) async {
      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('record_fab')));
      await tester.pump();

      // ~1.5km apart - comfortably past the 10m negligible-walk threshold
      // regardless of how little wall-clock time the test itself takes.
      positionController.add(const LatLng(53.5, -2.5));
      await tester.pump();
      positionController.add(const LatLng(53.51, -2.51));
      await tester.pump();

      await tester.tap(find.byKey(const Key('record_fab')));
      await tester.pump();

      verify(
        () => walkRepository.finishWalk(
          any(),
          endedAt: any(named: 'endedAt'),
          distanceMetres: any(named: 'distanceMetres'),
        ),
      ).called(1);
      verifyNever(() => walkRepository.deleteWalk(any()));
    });

    testWidgets(
      'a GPS stream error while recording does not crash the app',
      (tester) async {
        await tester.pumpWidget(MaterialApp(home: widget()));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('record_fab')));
        await tester.pump();

        positionController.addError(Exception('platform location error'));
        await tester.pump();

        // The app is still up and still recording - the error was handled,
        // not left to propagate as an uncaught stream error.
        expect(tester.takeException(), isNull);
        expect(find.text('Recording'), findsOneWidget);
      },
    );
  });

  group('re-fetches PRoW data on significant map movement', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'activity_type': 'walker',
        'osm_data_licence_shown': true,
        'access_disclaimer_shown': true,
      });
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.granted);
      when(
        () => locationService.getCurrentLocation(),
      ).thenAnswer((_) async => const LatLng(53, -2));
      when(
        () => locationService.getPositionStream(),
      ).thenAnswer((_) => const Stream.empty());
    });

    MapController controllerOf(WidgetTester tester) =>
        tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;

    testWidgets('re-fetches after moving more than 1km from the last fetch', (
      tester,
    ) async {
      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      // ~2.5km from the initial (53, -2) fetch point.
      controllerOf(tester).move(const LatLng(53.02, -1.97), 16);
      await tester.pump(const Duration(milliseconds: 900));

      final captured = verify(
        () => prowRepository.fetchNearby(captureAny()),
      ).captured;
      expect(captured, hasLength(2));
      expect(captured[1], const LatLng(53.02, -1.97));
    });

    testWidgets('does not re-fetch for movement under the threshold', (
      tester,
    ) async {
      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      // ~130m from the initial fetch point — well under the 1km threshold.
      controllerOf(tester).move(const LatLng(53.001, -2.001), 16);
      await tester.pump(const Duration(milliseconds: 900));

      verify(() => prowRepository.fetchNearby(any())).called(1);
    });

    testWidgets('debounces rapid successive movements into one re-fetch', (
      tester,
    ) async {
      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      controllerOf(tester).move(const LatLng(53.02, -1.97), 16);
      await tester.pump(const Duration(milliseconds: 200));
      controllerOf(tester).move(const LatLng(53.03, -1.96), 16);
      await tester.pump(const Duration(milliseconds: 200));
      controllerOf(tester).move(const LatLng(53.04, -1.95), 16);
      await tester.pump(const Duration(milliseconds: 900));

      // One initial fetch + one debounced re-fetch, not one per movement.
      verify(() => prowRepository.fetchNearby(any())).called(2);
    });
  });

  group('PRoW fetch failure handling', () {
    MapController controllerOf(WidgetTester tester) =>
        tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;

    testWidgets('shows an error SnackBar when the initial fetch fails', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'activity_type': 'walker',
        'access_disclaimer_shown': true,
      });
      when(
        () => prowRepository.fetchNearby(any()),
      ).thenAnswer((_) async => null);
      when(
        () => walkedWaysRepository.fetchWalkedWayIds(),
      ).thenAnswer((_) async => {});
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.granted);
      when(
        () => locationService.getCurrentLocation(),
      ).thenAnswer((_) async => const LatLng(53, -2));
      when(
        () => locationService.getPositionStream(),
      ).thenAnswer((_) => const Stream.empty());

      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      expect(
        find.textContaining("Couldn't load path data"),
        findsOneWidget,
      );
    });

    testWidgets(
      'keeps showing previous data and shows a SnackBar when a refetch fails',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'activity_type': 'walker',
          'access_disclaimer_shown': true,
        });
        const surveyed = ProwWay(
          osmId: 1,
          designation: ProwDesignation.publicFootpath,
          points: [LatLng(53, -2), LatLng(53.01, -2)],
        );
        var callCount = 0;
        when(() => prowRepository.fetchNearby(any())).thenAnswer((_) async {
          callCount++;
          return callCount == 1 ? [surveyed] : null;
        });
        when(
          () => walkedWaysRepository.fetchWalkedWayIds(),
        ).thenAnswer((_) async => {});
        when(
          () => locationService.requestPermission(),
        ).thenAnswer((_) async => LocationPermissionStatus.granted);
        when(
          () => locationService.getCurrentLocation(),
        ).thenAnswer((_) async => const LatLng(53, -2));
        when(
          () => locationService.getPositionStream(),
        ).thenAnswer((_) => const Stream.empty());

        await tester.pumpWidget(MaterialApp(home: widget()));
        await tester.pumpAndSettle();

        final haloLayerBefore = tester
            .widgetList<PolylineLayer<Object>>(
              find.byType(PolylineLayer<Object>),
            )
            .first;
        expect(haloLayerBefore.polylines, hasLength(1));

        // ~2.5km from the initial fetch point - triggers a move-based
        // refetch, which the stub above answers with null (failure).
        controllerOf(tester).move(const LatLng(53.02, -1.97), 16);
        await tester.pump(const Duration(milliseconds: 900));
        await tester.pump();

        expect(
          find.textContaining("Couldn't load path data"),
          findsOneWidget,
        );
        final haloLayerAfter = tester
            .widgetList<PolylineLayer<Object>>(
              find.byType(PolylineLayer<Object>),
            )
            .first;
        expect(haloLayerAfter.polylines, hasLength(1));
      },
    );

    testWidgets('tapping Retry on the error SnackBar re-fetches', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'activity_type': 'walker',
        'access_disclaimer_shown': true,
      });
      when(
        () => prowRepository.fetchNearby(any()),
      ).thenAnswer((_) async => null);
      when(
        () => walkedWaysRepository.fetchWalkedWayIds(),
      ).thenAnswer((_) async => {});
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.granted);
      when(
        () => locationService.getCurrentLocation(),
      ).thenAnswer((_) async => const LatLng(53, -2));
      when(
        () => locationService.getPositionStream(),
      ).thenAnswer((_) => const Stream.empty());

      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Retry'));
      await tester.pump();

      verify(() => prowRepository.fetchNearby(any())).called(2);
    });

    testWidgets('error SnackBar has a Dismiss button that hides it', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'activity_type': 'walker',
        'access_disclaimer_shown': true,
      });
      when(
        () => prowRepository.fetchNearby(any()),
      ).thenAnswer((_) async => null);
      when(
        () => walkedWaysRepository.fetchWalkedWayIds(),
      ).thenAnswer((_) async => {});
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.granted);
      when(
        () => locationService.getCurrentLocation(),
      ).thenAnswer((_) async => const LatLng(53, -2));
      when(
        () => locationService.getPositionStream(),
      ).thenAnswer((_) => const Stream.empty());

      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Dismiss'), findsOneWidget);

      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();

      expect(find.textContaining("Couldn't load path data"), findsNothing);
    });

    testWidgets(
      'does not stack a second error SnackBar while one is already showing',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'activity_type': 'walker',
          'access_disclaimer_shown': true,
        });
        when(
          () => prowRepository.fetchNearby(any()),
        ).thenAnswer((_) async => null);
        when(
          () => walkedWaysRepository.fetchWalkedWayIds(),
        ).thenAnswer((_) async => {});
        when(
          () => locationService.requestPermission(),
        ).thenAnswer((_) async => LocationPermissionStatus.granted);
        when(
          () => locationService.getCurrentLocation(),
        ).thenAnswer((_) async => const LatLng(53, -2));
        when(
          () => locationService.getPositionStream(),
        ).thenAnswer((_) => const Stream.empty());

        await tester.pumpWidget(MaterialApp(home: widget()));
        await tester.pumpAndSettle();

        expect(find.textContaining("Couldn't load path data"), findsOneWidget);

        // A move-triggered refetch while the first error is still showing
        // and still failing should not queue up a second SnackBar.
        controllerOf(tester).move(const LatLng(53.02, -1.97), 16);
        await tester.pump(const Duration(milliseconds: 900));
        await tester.pump();

        expect(find.textContaining("Couldn't load path data"), findsOneWidget);
      },
    );

    testWidgets(
      'dismissing the error SnackBar suppresses it on the next failed '
      'refetch, not just the current one',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'activity_type': 'walker',
          'access_disclaimer_shown': true,
        });
        when(
          () => prowRepository.fetchNearby(any()),
        ).thenAnswer((_) async => null);
        when(
          () => walkedWaysRepository.fetchWalkedWayIds(),
        ).thenAnswer((_) async => {});
        when(
          () => locationService.requestPermission(),
        ).thenAnswer((_) async => LocationPermissionStatus.granted);
        when(
          () => locationService.getCurrentLocation(),
        ).thenAnswer((_) async => const LatLng(53, -2));
        when(
          () => locationService.getPositionStream(),
        ).thenAnswer((_) => const Stream.empty());

        await tester.pumpWidget(MaterialApp(home: widget()));
        await tester.pumpAndSettle();

        expect(find.textContaining("Couldn't load path data"), findsOneWidget);
        await tester.tap(find.byTooltip('Dismiss'));
        await tester.pumpAndSettle();
        expect(find.textContaining("Couldn't load path data"), findsNothing);

        // A further move-triggered refetch, still failing, is exactly the
        // "driving past the threshold again a minute later" case the fix
        // targets - it must not re-show the message the user just closed.
        controllerOf(tester).move(const LatLng(53.02, -1.97), 16);
        await tester.pump(const Duration(milliseconds: 900));
        await tester.pump();

        expect(find.textContaining("Couldn't load path data"), findsNothing);
      },
    );

    testWidgets(
      'a successful fetch clears the dismiss suppression for future failures',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'activity_type': 'walker',
          'access_disclaimer_shown': true,
        });
        const surveyed = ProwWay(
          osmId: 1,
          designation: ProwDesignation.publicFootpath,
          points: [LatLng(53, -2), LatLng(53.01, -2)],
        );
        var callCount = 0;
        when(() => prowRepository.fetchNearby(any())).thenAnswer((_) async {
          callCount++;
          // Fails first, succeeds second (after Retry), fails third (a
          // later, independent failure after connectivity briefly returned).
          return callCount == 2 ? [surveyed] : null;
        });
        when(
          () => walkedWaysRepository.fetchWalkedWayIds(),
        ).thenAnswer((_) async => {});
        when(
          () => locationService.requestPermission(),
        ).thenAnswer((_) async => LocationPermissionStatus.granted);
        when(
          () => locationService.getCurrentLocation(),
        ).thenAnswer((_) async => const LatLng(53, -2));
        when(
          () => locationService.getPositionStream(),
        ).thenAnswer((_) => const Stream.empty());

        await tester.pumpWidget(MaterialApp(home: widget()));
        await tester.pumpAndSettle();

        expect(find.textContaining("Couldn't load path data"), findsOneWidget);
        await tester.tap(find.byTooltip('Dismiss'));
        await tester.pumpAndSettle();

        // Retry explicitly clears the suppression too (callCount==2 → success).
        // Simulate the same effect via a successful move-triggered refetch
        // instead, to isolate testing the success-clears-suppression path
        // specifically (not the Retry-clears-it path, already covered above).
        controllerOf(tester).move(const LatLng(53.02, -1.97), 16);
        await tester.pump(const Duration(milliseconds: 900));
        await tester.pump();
        expect(find.textContaining("Couldn't load path data"), findsNothing);

        // A further failure after the earlier success must show again - the
        // dismiss suppression should not persist forever.
        controllerOf(tester).move(const LatLng(53.04, -1.94), 16);
        await tester.pump(const Duration(milliseconds: 900));
        await tester.pump();
        expect(find.textContaining("Couldn't load path data"), findsOneWidget);
      },
    );

    testWidgets(
      'the error banner stays visible well past the old 8-second SnackBar '
      'timeout - a missed prompt must not leave no visible sign anything '
      'is wrong',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'activity_type': 'walker',
          'access_disclaimer_shown': true,
        });
        when(
          () => prowRepository.fetchNearby(any()),
        ).thenAnswer((_) async => null);
        when(
          () => walkedWaysRepository.fetchWalkedWayIds(),
        ).thenAnswer((_) async => {});
        when(
          () => locationService.requestPermission(),
        ).thenAnswer((_) async => LocationPermissionStatus.granted);
        when(
          () => locationService.getCurrentLocation(),
        ).thenAnswer((_) async => const LatLng(53, -2));
        when(
          () => locationService.getPositionStream(),
        ).thenAnswer((_) => const Stream.empty());

        await tester.pumpWidget(MaterialApp(home: widget()));
        await tester.pumpAndSettle();

        expect(find.textContaining("Couldn't load path data"), findsOneWidget);

        await tester.pump(const Duration(seconds: 30));
        await tester.pump();

        expect(find.textContaining("Couldn't load path data"), findsOneWidget);
      },
    );

    testWidgets(
      'a genuine successful fetch hides an actively-showing error banner, '
      'not just a future dismiss/retry',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'activity_type': 'walker',
          'access_disclaimer_shown': true,
        });
        const surveyed = ProwWay(
          osmId: 1,
          designation: ProwDesignation.publicFootpath,
          points: [LatLng(53, -2), LatLng(53.01, -2)],
        );
        var callCount = 0;
        when(() => prowRepository.fetchNearby(any())).thenAnswer((_) async {
          callCount++;
          // Fails on the initial fetch, succeeds on the move-triggered
          // refetch - no Retry/Dismiss tap in between.
          return callCount == 1 ? null : [surveyed];
        });
        when(
          () => walkedWaysRepository.fetchWalkedWayIds(),
        ).thenAnswer((_) async => {});
        when(
          () => locationService.requestPermission(),
        ).thenAnswer((_) async => LocationPermissionStatus.granted);
        when(
          () => locationService.getCurrentLocation(),
        ).thenAnswer((_) async => const LatLng(53, -2));
        when(
          () => locationService.getPositionStream(),
        ).thenAnswer((_) => const Stream.empty());

        await tester.pumpWidget(MaterialApp(home: widget()));
        await tester.pumpAndSettle();

        expect(find.textContaining("Couldn't load path data"), findsOneWidget);

        controllerOf(tester).move(const LatLng(53.02, -1.97), 16);
        await tester.pump(const Duration(milliseconds: 900));
        await tester.pumpAndSettle();

        expect(find.textContaining("Couldn't load path data"), findsNothing);
      },
    );
  });

  testWidgets('about dialog shows MOROW full name and repo URL', (
    tester,
  ) async {
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.denied);

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('more_actions_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('about_menu_item')));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Maintaining Our Rights of Way'),
      findsOneWidget,
    );
    expect(find.textContaining('github.com/chrisdebian/morow'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
  });

  testWidgets('shows access disclaimer on first run only', (tester) async {
    SharedPreferences.setMockInitialValues({});
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.denied);

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    expect(find.text('Before you set out'), findsOneWidget);
    expect(find.textContaining('access may be temporarily'), findsOneWidget);

    await tester.tap(find.text('Understood'));
    await tester.pumpAndSettle();

    expect(find.text('Before you set out'), findsNothing);
    expect(
      (await SharedPreferences.getInstance()).getBool(
        'access_disclaimer_shown',
      ),
      isTrue,
    );
  });

  testWidgets('does not show access disclaimer when already acknowledged', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'access_disclaimer_shown': true});
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.denied);

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    expect(find.text('Before you set out'), findsNothing);
  });

  testWidgets('retries pending and failed walks on startup', (tester) async {
    final pendingWalk = Walk(
      id: 'pending-1',
      activityType: ActivityType.walker,
      startedAt: DateTime(2026),
    );
    final failedWalk = Walk(
      id: 'failed-1',
      activityType: ActivityType.walker,
      startedAt: DateTime(2026),
      uploadStatus: UploadStatus.failed,
    );
    final uploadedWalk = Walk(
      id: 'uploaded-1',
      activityType: ActivityType.walker,
      startedAt: DateTime(2026),
      uploadStatus: UploadStatus.uploaded,
    );
    when(
      () => walkRepository.listWalks(),
    ).thenAnswer((_) async => [pendingWalk, failedWalk, uploadedWalk]);
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.denied);

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    verify(
      () => traceUploader.uploadTrace(
        pendingWalk,
        trigger: any(named: 'trigger'),
      ),
    ).called(1);
    verify(
      () =>
          traceUploader.uploadTrace(failedWalk, trigger: any(named: 'trigger')),
    ).called(1);
    verifyNever(
      () => traceUploader.uploadTrace(
        uploadedWalk,
        trigger: any(named: 'trigger'),
      ),
    );
  });

  for (final (what, search, traceId) in [
    ('found on OSM', (listRead: true, traceId: 777), 777),
    ('the list unreadable', (listRead: false, traceId: null), null),
  ]) {
    testWidgets('a retry with $what sends nothing', (tester) async {
      // The list still says pending: read before the first attempt failed.
      final walk = Walk(
        id: 'lost-answer',
        activityType: ActivityType.walker,
        startedAt: DateTime(2026),
      );
      when(() => walkRepository.listWalks()).thenAnswer((_) async => [walk]);
      when(
        () => walkRepository.uploadStatus('lost-answer'),
      ).thenAnswer((_) async => UploadStatus.failed);
      when(
        () => traceUploader.findTrace(walk, trigger: any(named: 'trigger')),
      ).thenAnswer((_) async => search);
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.denied);

      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      verifyNever(
        () => traceUploader.uploadTrace(any(), trigger: any(named: 'trigger')),
      );
      if (traceId != null) {
        verify(
          () => walkRepository.markUploaded('lost-answer', osmTraceId: traceId),
        ).called(1);
      } else {
        verify(
          () => walkRepository.updateUploadStatus(
            'lost-answer',
            UploadStatus.failed,
          ),
        ).called(1);
      }
    });
  }

  testWidgets(
    'retries a walk stuck at uploading (killed mid-upload previously)',
    (tester) async {
      // Not the app's own transient in-flight state (that's guarded by
      // UploadCoordinator) - this represents a walk left at `uploading`
      // by a genuinely killed prior session, which should not be stuck
      // forever. See roadmap 2026-08-07 field-test findings.
      final stuckWalk = Walk(
        id: 'stuck-uploading-1',
        activityType: ActivityType.walker,
        startedAt: DateTime(2026),
        uploadStatus: UploadStatus.uploading,
      );
      when(
        () => walkRepository.listWalks(),
      ).thenAnswer((_) async => [stuckWalk]);
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.denied);

      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      verify(
        () => traceUploader.uploadTrace(
          stuckWalk,
          trigger: any(named: 'trigger'),
        ),
      ).called(1);
    },
  );

  testWidgets(
    'self-heals a walk stuck at uploading that already has an osmTraceId, '
    'without re-uploading it',
    (tester) async {
      // Distinct from the case above: this walk's upload genuinely already
      // succeeded (osmTraceId is proof OSM accepted it) — only the local
      // status write got interrupted before recording that. Re-uploading
      // here would create the exact duplicate trace this fix exists to
      // prevent. See roadmap 2026-08-10 field finding.
      final stuckButUploadedWalk = Walk(
        id: 'stuck-but-uploaded-1',
        activityType: ActivityType.walker,
        startedAt: DateTime(2026),
        uploadStatus: UploadStatus.uploading,
        osmTraceId: 999,
      );
      when(
        () => walkRepository.listWalks(),
      ).thenAnswer((_) async => [stuckButUploadedWalk]);
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.denied);

      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      verifyNever(
        () => traceUploader.uploadTrace(
          stuckButUploadedWalk,
          trigger: any(named: 'trigger'),
        ),
      );
      verify(
        () => walkRepository.markUploaded(
          'stuck-but-uploaded-1',
          osmTraceId: 999,
        ),
      ).called(1);
    },
  );

  testWidgets("uploads the signed-in person's walks and leaves others alone", (
    tester,
  ) async {
    Walk pending(String id) => Walk(
      id: id,
      activityType: ActivityType.walker,
      startedAt: DateTime(2026),
      endedAt: DateTime(2026, 1, 1, 1),
    );
    final theirs = pending('theirs');
    final mine = pending('mine');
    when(
      () => walkRepository.listWalks(),
    ).thenAnswer((_) async => [theirs, mine]);
    when(
      () => walkRepository.belongsToSignedIn('theirs'),
    ).thenAnswer((_) async => false);
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.denied);

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    verify(
      () => traceUploader.uploadTrace(mine, trigger: any(named: 'trigger')),
    ).called(1);
    verifyNever(
      () => traceUploader.uploadTrace(theirs, trigger: any(named: 'trigger')),
    );
    // Still waiting for its owner, not shown as failed.
    verifyNever(() => walkRepository.updateUploadStatus('theirs', any()));
  });

  testWidgets('coming back to the front settles walks with no owner before '
      'uploading', (tester) async {
    var claimed = false;
    final old = Walk(
      id: 'old',
      activityType: ActivityType.walker,
      startedAt: DateTime(2026),
      endedAt: DateTime(2026, 1, 1, 1),
    );
    when(() => walkRepository.listWalks()).thenAnswer((_) async => [old]);
    when(
      () => walkRepository.belongsToSignedIn('old'),
    ).thenAnswer((_) async => claimed);
    when(() => walkRepository.claimUnowned(42)).thenAnswer((_) async {
      claimed = true;
    });
    when(() => authService.isLoggedIn).thenAnswer((_) async => true);
    when(() => authService.oldWalks).thenAnswer((_) async => OldWalks.claim);
    when(() => authService.accountId).thenAnswer((_) async => 42);
    when(authService.markOldWalksSettled).thenAnswer((_) async {});
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.denied);

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();
    verifyNever(
      () => traceUploader.uploadTrace(any(), trigger: any(named: 'trigger')),
    );

    clearInteractions(walkRepository);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    verify(
      () => traceUploader.uploadTrace(old, trigger: any(named: 'trigger')),
    ).called(1);
    // Their old paths belong on the map now too.
    verify(() => walkRepository.loadWalkedWayIds()).called(1);
  });

  testWidgets('retries pending walks when the app resumes', (tester) async {
    final pendingWalk = Walk(
      id: 'pending-1',
      activityType: ActivityType.walker,
      startedAt: DateTime(2026),
    );
    when(
      () => walkRepository.listWalks(),
    ).thenAnswer((_) async => [pendingWalk]);
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.denied);
    // The startup attempt fails (no signal), so the walk is genuinely still
    // pending when the app resumes. A startup *success* must not be retried
    // - see the seventh-recurrence test below.
    when(
      () => traceUploader.uploadTrace(any(), trigger: any(named: 'trigger')),
    ).thenAnswer((_) async => null);

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();
    // The startup retry above already accounts for one call; only a
    // subsequent resume should trigger a second one.
    clearInteractions(traceUploader);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    verify(
      () => traceUploader.uploadTrace(
        pendingWalk,
        trigger: any(named: 'trigger'),
      ),
    ).called(1);
  });

  testWidgets(
    'a resumed event that fires while the cold-start scan is still running '
    'does not re-upload the same walk a second time',
    (tester) async {
      // Regression test for the fifth duplicate-upload recurrence
      // (2026-09-15): on a genuine cold start, Android's normal activity
      // lifecycle fires `resumed` shortly after onCreate regardless of
      // whether the app is actually returning from the background. If that
      // happens while initState's own retry scan is still awaiting
      // listWalks()/uploadTrace(), the second scan used to take its own
      // independent (and by then stale) snapshot and re-upload the same
      // walk once the first scan had already finished and released its
      // per-walk lock — see the diagnostics screen entries in the roadmap
      // write-up (two clean `success` calls, ~3.4s apart, same walk ID).
      final pendingWalk = Walk(
        id: 'pending-1',
        activityType: ActivityType.walker,
        startedAt: DateTime(2026),
      );
      when(
        () => walkRepository.listWalks(),
      ).thenAnswer((_) async => [pendingWalk]);
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.denied);

      final uploadStarted = Completer<void>();
      final uploadResult = Completer<int?>();
      when(
        () => traceUploader.uploadTrace(
          pendingWalk,
          trigger: any(named: 'trigger'),
        ),
      ).thenAnswer((_) {
        uploadStarted.complete();
        return uploadResult.future;
      });

      await tester.pumpWidget(MaterialApp(home: widget()));
      // Let initState's post-frame callback reach the in-flight upload
      // call, but no further — this is the moment a genuine cold-start
      // `resumed` event could plausibly land, before the first scan's
      // upload (and its status/osmTraceId write-back) has completed.
      await uploadStarted.future;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      // Now let the first upload actually finish.
      uploadResult.complete(12345);
      await tester.pumpAndSettle();

      verify(
        () => traceUploader.uploadTrace(
          pendingWalk,
          trigger: any(named: 'trigger'),
        ),
      ).called(1);
    },
  );

  testWidgets(
    'a resume scan that reaches a walk just after its drive-stop upload '
    'finished does not re-upload it',
    (tester) async {
      // Regression test for the seventh duplicate-upload recurrence
      // (2026-10-23, read off the diagnostics screen 2026-10-26): the same
      // walk ID uploaded twice, both `success`, first `drive_stop` then
      // `app_resumed` 1-2s later. The resume scan's listWalks() snapshot
      // still showed the walk as pending with no osmTraceId, and it only
      // reached the walk after the drive-stop upload had released its
      // per-walk lock, so the lock alone didn't stop it.
      SharedPreferences.setMockInitialValues({
        'activity_type': 'walker',
        'osm_data_licence_shown': true,
        'access_disclaimer_shown': true,
      });
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.granted);
      when(
        () => locationService.getCurrentLocation(),
      ).thenAnswer((_) async => const LatLng(53, -2));
      when(() => locationService.getPositionStream()).thenAnswer(
        (_) => Stream.fromIterable([
          const LatLng(53, -2),
          const LatLng(53.001, -2),
        ]),
      );
      late Walk startedWalk;
      when(() => walkRepository.startWalk(any())).thenAnswer((invocation) {
        startedWalk = invocation.positionalArguments.first as Walk;
        return Future.value();
      });

      final uploadStarted = Completer<void>();
      final uploadResult = Completer<int?>();
      when(
        () => traceUploader.uploadTrace(any(), trigger: any(named: 'trigger')),
      ).thenAnswer((_) {
        if (!uploadStarted.isCompleted) uploadStarted.complete();
        return uploadResult.future;
      });

      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('record_fab')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('record_fab')));
      await tester.pump();
      // The drive-stop upload is now in flight, holding the per-walk lock.
      await uploadStarted.future;

      // The resume scan starts and asks for its snapshot, which comes back
      // only after the drive-stop upload has finished - still stale.
      final snapshot = Completer<List<Walk>>();
      when(() => walkRepository.listWalks()).thenAnswer((_) => snapshot.future);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      uploadResult.complete(12345);
      await tester.pump();

      snapshot.complete([
        Walk(
          id: startedWalk.id,
          activityType: ActivityType.walker,
          startedAt: startedWalk.startedAt,
          endedAt: startedWalk.startedAt.add(const Duration(minutes: 5)),
        ),
      ]);
      await tester.pumpAndSettle();

      verify(
        () => traceUploader.uploadTrace(any(), trigger: any(named: 'trigger')),
      ).called(1);
    },
  );

  testWidgets('does not retry on non-resumed lifecycle transitions', (
    tester,
  ) async {
    final pendingWalk = Walk(
      id: 'pending-1',
      activityType: ActivityType.walker,
      startedAt: DateTime(2026),
    );
    when(
      () => walkRepository.listWalks(),
    ).thenAnswer((_) async => [pendingWalk]);
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.denied);

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();
    clearInteractions(traceUploader);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    verifyNever(
      () => traceUploader.uploadTrace(
        pendingWalk,
        trigger: any(named: 'trigger'),
      ),
    );
  });

  testWidgets('settings button navigates to the Settings screen', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'access_disclaimer_shown': true,
      'activity_type': 'walker',
    });
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => const LatLng(53, -2));
    when(
      () => locationService.getPositionStream(),
    ).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(MaterialApp(home: widget()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('more_actions_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings_button')));
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets(
    'changing activity type in Settings and returning updates the map',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'access_disclaimer_shown': true,
        'activity_type': 'walker',
      });
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.granted);
      when(
        () => locationService.getCurrentLocation(),
      ).thenAnswer((_) async => const LatLng(53, -2));
      when(
        () => locationService.getPositionStream(),
      ).thenAnswer((_) => const Stream.empty());

      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      var fab = tester.widget<FloatingActionButton>(
        find.byKey(const Key('record_fab')),
      );
      expect(fab.tooltip, 'Start walk');

      await tester.tap(find.byKey(const Key('more_actions_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings_button')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cyclist'));
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();

      fab = tester.widget<FloatingActionButton>(
        find.byKey(const Key('record_fab')),
      );
      expect(fab.tooltip, 'Start cycle');
    },
  );

  group(
    'council data gap layer kill-switch (councilGapLayerEnabled: false)',
    () {
      testWidgets('the toggle button does not appear at all', (tester) async {
        SharedPreferences.setMockInitialValues({
          'activity_type': 'walker',
          'access_disclaimer_shown': true,
        });
        when(
          () => locationService.requestPermission(),
        ).thenAnswer((_) async => LocationPermissionStatus.granted);
        when(
          () => locationService.getCurrentLocation(),
        ).thenAnswer((_) async => const LatLng(53, -2));
        when(
          () => locationService.getPositionStream(),
        ).thenAnswer((_) => const Stream.empty());

        await tester.pumpWidget(
          MaterialApp(home: widgetWithCouncilGapLayerDisabled()),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('council_gap_layer_button')),
          findsNothing,
        );
        expect(find.byIcon(Icons.layers_outlined), findsNothing);
      });

      testWidgets('council-ways is never fetched while disabled', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({
          'activity_type': 'walker',
          'access_disclaimer_shown': true,
        });
        when(
          () => locationService.requestPermission(),
        ).thenAnswer((_) async => LocationPermissionStatus.granted);
        when(
          () => locationService.getCurrentLocation(),
        ).thenAnswer((_) async => const LatLng(53, -2));
        when(
          () => locationService.getPositionStream(),
        ).thenAnswer((_) => const Stream.empty());

        await tester.pumpWidget(
          MaterialApp(home: widgetWithCouncilGapLayerDisabled()),
        );
        await tester.pumpAndSettle();

        verifyNever(() => councilWayRepository.fetchNearby(any()));
      });
    },
  );

  group('council data gap layer (councilGapLayerEnabled: true)', () {
    Future<void> pumpReady(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'activity_type': 'walker',
        'access_disclaimer_shown': true,
      });
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.granted);
      when(
        () => locationService.getCurrentLocation(),
      ).thenAnswer((_) async => const LatLng(53, -2));
      when(
        () => locationService.getPositionStream(),
      ).thenAnswer((_) => const Stream.empty());

      await tester.pumpWidget(MaterialApp(home: widgetWithCouncilGapLayer()));
      await tester.pumpAndSettle();
    }

    testWidgets('is off by default, showing the outlined icon', (
      tester,
    ) async {
      await pumpReady(tester);

      expect(find.byIcon(Icons.layers_outlined), findsOneWidget);
      expect(find.byIcon(Icons.layers), findsNothing);
    });

    testWidgets(
      'first toggle-on shows the explainer dialog before enabling',
      (tester) async {
        await pumpReady(tester);

        await tester.tap(find.byKey(const Key('council_gap_layer_button')));
        await tester.pumpAndSettle();

        expect(find.text('Council data gaps'), findsOneWidget);
        // Not yet enabled - dialog must be dismissed first.
        expect(find.byIcon(Icons.layers), findsNothing);

        await tester.tap(find.text('Understood'));
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.layers), findsOneWidget);
      },
    );

    testWidgets(
      'does not show the explainer dialog again after the first time',
      (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({
          'activity_type': 'walker',
          'access_disclaimer_shown': true,
          'council_gap_layer_explained': true,
        });
        when(
          () => locationService.requestPermission(),
        ).thenAnswer((_) async => LocationPermissionStatus.granted);
        when(
          () => locationService.getCurrentLocation(),
        ).thenAnswer((_) async => const LatLng(53, -2));
        when(
          () => locationService.getPositionStream(),
        ).thenAnswer((_) => const Stream.empty());

        await tester.pumpWidget(MaterialApp(home: widgetWithCouncilGapLayer()));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('council_gap_layer_button')));
        await tester.pumpAndSettle();

        expect(find.text('Council data gaps'), findsNothing);
        expect(find.byIcon(Icons.layers), findsOneWidget);
      },
    );

    testWidgets('a council way with no matching OSM way renders as a gap', (
      tester,
    ) async {
      when(() => councilWayRepository.fetchNearby(any())).thenAnswer(
        (_) async => [
          const CouncilWay(
            council: 'Wiltshire',
            prowRef: 'CHIP108',
            designation: ProwDesignation.byway,
            points: [
              [LatLng(53, -2), LatLng(53.001, -2)],
            ],
            attribution: 'Wiltshire Council, OGL v3.0',
          ),
        ],
      );

      await pumpReady(tester);
      await tester.tap(find.byKey(const Key('council_gap_layer_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Understood'));
      await tester.pumpAndSettle();

      final gapLayer = tester
          .widgetList<PolylineLayer<Object>>(find.byType(PolylineLayer<Object>))
          .last;
      expect(gapLayer.polylines, hasLength(1));
      expect(gapLayer.polylines.single.color, MapLegendColours.councilGap);
    });

    testWidgets(
      'a council way matched by a confirmed OSM way does not render',
      (tester) async {
        when(() => councilWayRepository.fetchNearby(any())).thenAnswer(
          (_) async => [
            const CouncilWay(
              council: 'Wiltshire',
              prowRef: 'CHIP108',
              designation: ProwDesignation.byway,
              points: [
                [LatLng(53, -2), LatLng(53.001, -2)],
              ],
              attribution: 'Wiltshire Council, OGL v3.0',
            ),
          ],
        );
        when(() => prowRepository.fetchNearby(any())).thenAnswer(
          (_) async => [
            const ProwWay(
              osmId: 99,
              designation: ProwDesignation.byway,
              points: [LatLng(53, -2), LatLng(53.001, -2)],
            ),
          ],
        );

        await pumpReady(tester);
        await tester.tap(find.byKey(const Key('council_gap_layer_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Understood'));
        await tester.pumpAndSettle();

        final gapLayer = tester
            .widgetList<PolylineLayer<Object>>(
              find.byType(PolylineLayer<Object>),
            )
            .last;
        expect(gapLayer.polylines, isEmpty);
      },
    );

    testWidgets('toggling off hides the gap layer again', (tester) async {
      when(() => councilWayRepository.fetchNearby(any())).thenAnswer(
        (_) async => [
          const CouncilWay(
            council: 'Wiltshire',
            prowRef: 'CHIP108',
            designation: ProwDesignation.byway,
            points: [
              [LatLng(53, -2), LatLng(53.001, -2)],
            ],
            attribution: 'Wiltshire Council, OGL v3.0',
          ),
        ],
      );

      await pumpReady(tester);
      await tester.tap(find.byKey(const Key('council_gap_layer_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Understood'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('council_gap_layer_button')));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.layers_outlined), findsOneWidget);
      final gapLayer = tester
          .widgetList<PolylineLayer<Object>>(find.byType(PolylineLayer<Object>))
          .last;
      expect(gapLayer.polylines, isEmpty);
    });
  });

  group('recovers an interrupted walk left by a process kill', () {
    // Covers the 2026-08-04 field-test bug: a process killed mid-walk (e.g.
    // Android LOW_MEMORY) used to lose the whole walk, since points only
    // lived in memory. Now they're persisted incrementally, so an orphaned
    // walk (endedAt still unset) can be recovered on the next launch.
    testWidgets(
      'an orphaned walk with points is finished using its last point time',
      (tester) async {
        final lastFix = DateTime(2026, 5, 28, 10, 20);
        final orphan = Walk(
          id: 'orphan',
          activityType: ActivityType.walker,
          startedAt: DateTime(2026, 5, 28, 10),
          points: [
            WalkPoint(position: const LatLng(51.5, -0.1), timestamp: lastFix),
          ],
        );
        when(
          () => walkRepository.listWalks(),
        ).thenAnswer((_) async => [orphan]);
        when(
          () => locationService.requestPermission(),
        ).thenAnswer((_) async => LocationPermissionStatus.denied);

        await tester.pumpWidget(MaterialApp(home: widget()));
        await tester.pumpAndSettle();

        verify(
          () => walkRepository.finishWalk(
            'orphan',
            endedAt: lastFix,
            distanceMetres: any(named: 'distanceMetres'),
          ),
        ).called(1);
      },
    );

    testWidgets(
      'a deleted walk is sent to the server, and kept for retry if that fails',
      (tester) async {
        when(
          () => walkRepository.pendingServerDeletes(),
        ).thenAnswer((_) async => ['gone', 'stuck']);
        when(
          () => walkedWaysRepository.deleteWalk('gone'),
        ).thenAnswer((_) async => true);
        when(
          () => walkedWaysRepository.deleteWalk('stuck'),
        ).thenAnswer((_) async => false);
        when(
          () => locationService.requestPermission(),
        ).thenAnswer((_) async => LocationPermissionStatus.denied);

        await tester.pumpWidget(MaterialApp(home: widget()));
        await tester.pumpAndSettle();

        verify(
          () => walkRepository.clearPendingServerDelete('gone'),
        ).called(1);
        verifyNever(() => walkRepository.clearPendingServerDelete('stuck'));
      },
    );

    testWidgets('waiting deletes stop if the person changes part-way', (
      tester,
    ) async {
      var pending = ['first', 'second'];
      when(
        () => walkRepository.pendingServerDeletes(),
      ).thenAnswer((_) async => pending);
      when(() => walkedWaysRepository.deleteWalk('first')).thenAnswer((
        _,
      ) async {
        // Someone else signs in while the server is answering.
        pending = [];
        return true;
      });
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.denied);

      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      verify(() => walkedWaysRepository.deleteWalk('first')).called(1);
      verifyNever(() => walkedWaysRepository.deleteWalk('second'));
      verifyNever(() => walkRepository.clearPendingServerDelete('second'));
    });

    testWidgets('an orphaned walk with no points is deleted, not finished', (
      tester,
    ) async {
      final orphan = Walk(
        id: 'orphan-empty',
        activityType: ActivityType.walker,
        startedAt: DateTime(2026, 5, 28, 10),
      );
      when(() => walkRepository.listWalks()).thenAnswer((_) async => [orphan]);
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.denied);

      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      verify(() => walkRepository.deleteWalk('orphan-empty')).called(1);
      verifyNever(
        () => walkRepository.finishWalk(
          any(),
          endedAt: any(named: 'endedAt'),
          distanceMetres: any(named: 'distanceMetres'),
        ),
      );
    });

    testWidgets(
      'shows a SnackBar telling the user their recording ended early',
      (tester) async {
        // Covers the other half of the 2026-08-06/07 field-test finding:
        // recovery itself was already correct (no data loss), but happened
        // silently - the user had no way to know their walk had ended and
        // needed restarting manually.
        final orphan = Walk(
          id: 'orphan',
          activityType: ActivityType.walker,
          startedAt: DateTime(2026, 5, 28, 10),
          points: [
            WalkPoint(
              position: const LatLng(51.5, -0.1),
              timestamp: DateTime(2026, 5, 28, 10, 20),
            ),
          ],
        );
        when(
          () => walkRepository.listWalks(),
        ).thenAnswer((_) async => [orphan]);
        when(
          () => locationService.requestPermission(),
        ).thenAnswer((_) async => LocationPermissionStatus.denied);

        await tester.pumpWidget(MaterialApp(home: widget()));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('ended unexpectedly and was saved'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'does not show the recovery SnackBar for an empty deleted orphan',
      (tester) async {
        final orphan = Walk(
          id: 'orphan-empty',
          activityType: ActivityType.walker,
          startedAt: DateTime(2026, 5, 28, 10),
        );
        when(
          () => walkRepository.listWalks(),
        ).thenAnswer((_) async => [orphan]);
        when(
          () => locationService.requestPermission(),
        ).thenAnswer((_) async => LocationPermissionStatus.denied);

        await tester.pumpWidget(MaterialApp(home: widget()));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('ended unexpectedly and was saved'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'does not force-finish the walk currently being recorded on app '
      'resume',
      (tester) async {
        // Regression test for the 2026-08-14 field-test bug: an ordinary
        // screen lock/unlock during a drive fires
        // AppLifecycleState.resumed without the process ever dying, and
        // _recoverInterruptedWalks used to treat the still-live walk
        // (endedAt genuinely still null while recording) as an orphan
        // from a dead process and force-finish it out from under the
        // still-running GPS subscription.
        SharedPreferences.setMockInitialValues({
          'activity_type': 'walker',
          'osm_data_licence_shown': true,
          'access_disclaimer_shown': true,
        });
        when(
          () => locationService.requestPermission(),
        ).thenAnswer((_) async => LocationPermissionStatus.granted);
        when(
          () => locationService.getCurrentLocation(),
        ).thenAnswer((_) async => const LatLng(53, -2));
        when(
          () => locationService.getPositionStream(),
        ).thenAnswer((_) => const Stream.empty());
        when(
          () => walkRepository.listWalks(),
        ).thenAnswer((_) async => []);

        await tester.pumpWidget(MaterialApp(home: widget()));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('record_fab')));
        await tester.pump();

        final started =
            verify(
                  () => walkRepository.startWalk(captureAny()),
                ).captured.single
                as Walk;
        expect(started.endedAt, isNull);

        // The live walk is now "in the database" with endedAt still
        // null, exactly as it genuinely is mid-recording - the scenario
        // that used to be wrongly treated as an orphan.
        when(
          () => walkRepository.listWalks(),
        ).thenAnswer((_) async => [started]);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        verifyNever(
          () => walkRepository.finishWalk(
            started.id,
            endedAt: any(named: 'endedAt'),
            distanceMetres: any(named: 'distanceMetres'),
          ),
        );
        // The second half of the same bug: uploadStatus defaults to
        // pending regardless of endedAt, so the live walk must also be
        // excluded from the upload-retry sweep, not just the finish sweep.
        verifyNever(
          () =>
              traceUploader.uploadTrace(any(), trigger: any(named: 'trigger')),
        );
        // Recording is still visibly active, not reverted to idle.
        expect(find.byIcon(Icons.stop), findsOneWidget);
        expect(find.text('Recording'), findsOneWidget);
      },
    );
  });

  group('update banner', () {
    setUp(() {
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.denied);
    });

    testWidgets('shows nothing when no newer release exists', (tester) async {
      await tester.pumpWidget(MaterialApp(home: widget()));
      await tester.pumpAndSettle();

      expect(find.textContaining('is available'), findsNothing);
    });

    testWidgets('tapping the banner opens the release page', (tester) async {
      when(
        () => updateChecker.checkForUpdate(any()),
      ).thenAnswer((_) async => _update999);
      Uri? openedUri;

      await tester.pumpWidget(
        MaterialApp(
          home: MapScreen(
            locationService: locationService,
            prowRepository: prowRepository,
            walkRepository: walkRepository,
            traceUploader: traceUploader,
            walkedWaysRepository: walkedWaysRepository,
            councilWayRepository: councilWayRepository,
            backupService: backupService,
            authService: authService,
            updateChecker: updateChecker,
            urlLauncher: (uri) async {
              openedUri = uri;
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      verify(() => updateChecker.checkForUpdate('0.5.0')).called(1);
      final banner = find.text('MOROW 9.9.9 is available. Tap to download.');
      expect(banner, findsOneWidget);

      await tester.tap(banner);
      await tester.pumpAndSettle();

      expect(
        openedUri,
        Uri.parse('https://example.org/morow/releases/tag/v9.9.9'),
      );
    });

    testWidgets('dismissing the banner hides it without opening a URL', (
      tester,
    ) async {
      when(
        () => updateChecker.checkForUpdate(any()),
      ).thenAnswer((_) async => _update999);
      var opened = false;

      await tester.pumpWidget(
        MaterialApp(
          home: MapScreen(
            locationService: locationService,
            prowRepository: prowRepository,
            walkRepository: walkRepository,
            traceUploader: traceUploader,
            walkedWaysRepository: walkedWaysRepository,
            councilWayRepository: councilWayRepository,
            backupService: backupService,
            authService: authService,
            updateChecker: updateChecker,
            urlLauncher: (_) async {
              opened = true;
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();

      expect(find.textContaining('is available'), findsNothing);
      expect(opened, isFalse);
    });

    testWidgets('a failed launch shows a message', (tester) async {
      when(
        () => updateChecker.checkForUpdate(any()),
      ).thenAnswer((_) async => _update999);

      await tester.pumpWidget(
        MaterialApp(
          home: MapScreen(
            locationService: locationService,
            prowRepository: prowRepository,
            walkRepository: walkRepository,
            traceUploader: traceUploader,
            walkedWaysRepository: walkedWaysRepository,
            councilWayRepository: councilWayRepository,
            backupService: backupService,
            authService: authService,
            updateChecker: updateChecker,
            urlLauncher: (_) async => false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('is available'));
      await tester.pumpAndSettle();

      expect(find.text('Could not open the release page.'), findsOneWidget);
    });
  });

  group('one-time battery question on first Record (item 11.6)', () {
    const prompt = 'Keep recording with the screen locked?';
    late FakeBatterySettingService battery;

    setUp(() {
      battery = FakeBatterySettingService();
      SharedPreferences.setMockInitialValues({
        'activity_type': 'walker',
        'osm_data_licence_shown': true,
        'access_disclaimer_shown': true,
      });
      when(
        () => locationService.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.granted);
      when(
        () => locationService.getCurrentLocation(),
      ).thenAnswer((_) async => const LatLng(53, -2));
      when(
        () => locationService.getPositionStream(),
      ).thenAnswer((_) => const Stream.empty());
    });

    MapScreen screen() => MapScreen(
      locationService: locationService,
      prowRepository: prowRepository,
      walkRepository: walkRepository,
      traceUploader: traceUploader,
      walkedWaysRepository: walkedWaysRepository,
      councilWayRepository: councilWayRepository,
      backupService: backupService,
      authService: authService,
      updateChecker: updateChecker,
      batterySettingService: battery,
    );

    Future<void> tapRecord(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('record_fab')));
      await tester.pumpAndSettle();
    }

    Future<bool?> promptShownFlag() async =>
        (await SharedPreferences.getInstance()).getBool(
          kBatteryPromptShownKey,
        );

    testWidgets('asks before the first recording; Allow starts it and '
        "shows Android's request", (tester) async {
      await tester.pumpWidget(MaterialApp(home: screen()));
      await tester.pumpAndSettle();

      await tapRecord(tester);
      expect(find.text(prompt), findsOneWidget);
      verifyNever(() => walkRepository.startWalk(any()));

      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();

      expect(find.text(prompt), findsNothing);
      verify(() => walkRepository.startWalk(any())).called(1);
      expect(find.byIcon(Icons.stop), findsOneWidget);
      expect(battery.requests, 1);
      expect(await promptShownFlag(), isTrue);
    });

    testWidgets('Not now still starts recording, without the request', (
      tester,
    ) async {
      await tester.pumpWidget(MaterialApp(home: screen()));
      await tester.pumpAndSettle();

      await tapRecord(tester);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      verify(() => walkRepository.startWalk(any())).called(1);
      expect(battery.requests, 0);
      expect(await promptShownFlag(), isTrue);
    });

    testWidgets('asks only once', (tester) async {
      await tester.pumpWidget(MaterialApp(home: screen()));
      await tester.pumpAndSettle();

      await tapRecord(tester);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      await tapRecord(tester); // stop
      await tapRecord(tester); // start again

      expect(find.text(prompt), findsNothing);
      expect(find.byIcon(Icons.stop), findsOneWidget);
    });

    testWidgets('not asked when answered in an earlier session', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'activity_type': 'walker',
        'osm_data_licence_shown': true,
        'access_disclaimer_shown': true,
        kBatteryPromptShownKey: true,
      });
      await tester.pumpWidget(MaterialApp(home: screen()));
      await tester.pumpAndSettle();

      await tapRecord(tester);

      expect(find.text(prompt), findsNothing);
      verify(() => walkRepository.startWalk(any())).called(1);
    });

    testWidgets('not asked when MOROW is already unrestricted', (
      tester,
    ) async {
      battery.unrestricted = true;
      await tester.pumpWidget(MaterialApp(home: screen()));
      await tester.pumpAndSettle();

      await tapRecord(tester);

      expect(find.text(prompt), findsNothing);
      verify(() => walkRepository.startWalk(any())).called(1);
      expect(await promptShownFlag(), isNull);
    });

    testWidgets('not asked when changed in Android settings since start-up', (
      tester,
    ) async {
      await tester.pumpWidget(MaterialApp(home: screen()));
      await tester.pumpAndSettle();
      battery.unrestricted = true;

      await tapRecord(tester);

      expect(find.text(prompt), findsNothing);
      verify(() => walkRepository.startWalk(any())).called(1);
    });
  });
}
