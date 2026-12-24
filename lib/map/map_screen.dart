import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/backup/backup_service.dart';
import 'package:morow/community/community_stats_screen.dart';
import 'package:morow/councildata/council_gap_matcher.dart';
import 'package:morow/councildata/council_open_data_screen.dart';
import 'package:morow/councildata/council_way.dart';
import 'package:morow/councildata/council_way_api_service.dart';
import 'package:morow/councildata/council_way_repository.dart';
import 'package:morow/councildata/downloaded_region_repository.dart';
import 'package:morow/councildata/offline_first_council_way_repository.dart';
import 'package:morow/councildata/region_picker_screen.dart';
import 'package:morow/location/battery_setting_service.dart';
import 'package:morow/location/location_service.dart';
import 'package:morow/map/map_legend.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/prow/prow_repository.dart';
import 'package:morow/prow/prow_service.dart';
import 'package:morow/settings/release_notes.dart';
import 'package:morow/settings/settings_screen.dart';
import 'package:morow/settings/update_checker.dart';
import 'package:morow/settings/whats_new.dart';
import 'package:morow/settings/whats_new_sheet.dart';
import 'package:morow/walk/gpx_file_picker.dart';
import 'package:morow/walk/gpx_importer.dart';
import 'package:morow/walk/morow_api_service.dart';
import 'package:morow/walk/osm_trace_deleter.dart';
import 'package:morow/walk/osm_trace_uploader.dart';
import 'package:morow/walk/route_path_fetcher.dart';
import 'package:morow/walk/upload_coordinator.dart';
import 'package:morow/walk/upload_diagnostics_screen.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_history_screen.dart';
import 'package:morow/walk/walk_ownership.dart';
import 'package:morow/walk/walk_recorder.dart';
import 'package:morow/walk/walk_repository.dart';
import 'package:morow/walk/walked_paths_marker.dart';
import 'package:morow/walk/walked_ways_repository.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

/// Pure decision logic for the GPS staleness watchdog - no I/O, no wall-clock
/// reads of its own, testable without waiting in real time.
///
/// Returns true when the stream has gone quiet for at least [staleThreshold]
/// (or never started, if [lastPointTimestamp] is null while recording) and no
/// restart has been attempted within the last [staleThreshold] either, so a
/// still-stalled stream doesn't trigger a fresh attempt on every tick.
bool shouldRestartGpsSubscription({
  required DateTime now,
  required DateTime? lastPointTimestamp,
  required DateTime? lastRestartAttempt,
  required Duration staleThreshold,
}) {
  if (lastPointTimestamp == null) return false;
  if (now.difference(lastPointTimestamp) < staleThreshold) return false;
  if (lastRestartAttempt != null &&
      now.difference(lastRestartAttempt) < staleThreshold) {
    return false;
  }
  return true;
}

Future<bool> _launchExternally(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    LocationService? locationService,
    this.prowRepository,
    this.walkRepository,
    this.traceUploader,
    this.traceDeleter,
    this.walkedWaysRepository,
    this.councilWayRepository,
    this.councilGapLayerEnabled = true,
    this.backupService,
    this.uploadCoordinator,
    this.authService,
    this.updateChecker,
    this.urlLauncher = _launchExternally,
    this.batterySettingService,
  }) : locationService = locationService ?? const _DefaultLocationService();

  final LocationService locationService;
  final ProwRepository? prowRepository;
  final WalkRepository? walkRepository;
  final OsmTraceUploader? traceUploader;
  final OsmTraceDeleter? traceDeleter;
  final WalkedWaysRepository? walkedWaysRepository;
  final CouncilWayRepository? councilWayRepository;

  /// Shared with the `WalkHistoryScreen` this widget navigates to, so the
  /// automatic on-resume retry here and the manual retry-tap there can't
  /// upload the same walk concurrently. See `UploadCoordinator`'s own docs.
  final UploadCoordinator? uploadCoordinator;

  /// Passed straight through to the Settings screen it navigates to —
  /// injectable so tests don't hit real SAF platform channels via a default
  /// [BackupService]. See settings_screen_test.dart / widget_test.dart for
  /// the same pattern.
  final BackupService? backupService;

  /// Passed straight through to the Settings screen it navigates to — same
  /// injectable-for-tests reasoning as [backupService], this time avoiding
  /// real `flutter_secure_storage` platform channels via a default
  /// [OsmAuthService].
  final OsmAuthService? authService;

  /// Injectable so tests don't hit the real releases API.
  final UpdateChecker? updateChecker;

  /// Android's battery setting (roadmap item 11.6); injectable for tests.
  final BatterySettingService? batterySettingService;

  /// Opens the release page from the update banner; injectable for tests.
  final Future<bool> Function(Uri) urlLauncher;

  // Was a kill-switch, off by default pending a formal confirmation from
  // Wiltshire Council that its ArcGIS Open Data Hub PRoW feed is genuinely
  // OGL-licensed - the feed's own structured licence field briefly showed
  // "No License Provided" despite the page text claiming OGL (flagged by
  // Barry Cornelius/Rowmaps, 2026-07-13). That confirmation landed 2026-09-01:
  // James Matthews (Wiltshire GIS Manager) replied in writing confirming the
  // PRoW FeatureServer data is released under OGL and that the Licence field
  // is the authoritative status going forward (see roadmap, council data gap
  // layer entry). Flag now defaults on.
  final bool councilGapLayerEnabled;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

// Const-constructible sentinel that is replaced at runtime.
class _DefaultLocationService implements LocationService {
  const _DefaultLocationService();

  GeolocatorLocationService get _real => GeolocatorLocationService();

  @override
  Future<LocationPermissionStatus> requestPermission() =>
      _real.requestPermission();

  @override
  Future<LatLng?> getCurrentLocation() => _real.getCurrentLocation();

  @override
  Future<void> openSettings() => _real.openSettings();

  @override
  Stream<LatLng> getPositionStream() => _real.getPositionStream();
}

class _MapScreenState extends State<MapScreen> with WidgetsBindingObserver {
  static const _ukCenter = LatLng(52.5, -1.5);
  static const _initialZoom = 6.0;
  // Path-level detail — the previous 13.0 was city-scale, not useful for
  // any activity type (walker/cyclist/horse rider/4×4) trying to see
  // individual paths and gates. Not activity-specific: all recording modes
  // need to be able to read the map at a glance, not just walkers.
  static const _userZoom = 16.0;
  // Re-fetch PRoW data once the map centre has moved this far from where it
  // was last fetched — leaves a buffer inside ProwService's ~2km fetch
  // radius so data arrives before you actually leave the fetched area.
  // Covers both triggers from the roadmap with one mechanism: panning to
  // browse elsewhere, and walking/cycling/riding far enough that the
  // auto-followed map centre itself has moved this far.
  static const _refetchThresholdMetres = 1000.0;
  static const _refetchDebounceDuration = Duration(milliseconds: 800);

  final _mapController = MapController();
  final _walkRecorder = WalkRecorder();

  late final ProwRepository _prowRepo;
  late final WalkRepository _walkRepo;
  late final WalkOwnership _walkOwnership;
  late final OsmTraceUploader _traceUploader;
  late final OsmTraceDeleter _traceDeleter;
  late final WalkedWaysRepository _walkedWaysRepo;
  late final CouncilWayRepository _councilWayRepo;
  late final UploadCoordinator _uploadCoordinator;
  late final WalkedPathsMarker _pathsMarker;
  StreamSubscription<LatLng>? _gpsSubscription;
  StreamSubscription<MapEvent>? _mapEventSubscription;
  Timer? _recordingTimer;
  Timer? _refetchDebounce;
  bool _prowFetchErrorShowing = false;

  // Set when the user explicitly dismisses the fetch-error snackbar (the X
  // button, not Retry) - without this, moving another _refetchThresholdMetres
  // (easily every minute or so while driving/cycling) re-triggers the exact
  // same "couldn't load path data" message the user just closed, which reads
  // as the dismiss button not working at all. Cleared on a successful fetch
  // or an explicit Retry tap, so this only suppresses repeats of the same
  // ongoing failure, not future genuine reports once connectivity returns.
  DateTime? _prowFetchErrorDismissedUntil;
  static const _prowFetchErrorDismissDuration = Duration(minutes: 2);

  // How long the GPS stream can go quiet mid-walk before it's treated as
  // stalled rather than just between fixes - well above normal update
  // intervals, so this only fires on a genuine silent stream stop.
  static const _gpsStaleThreshold = Duration(seconds: 30);
  DateTime? _lastGpsRestartAttempt;

  LocationPermissionStatus? _permissionStatus;
  ActivityType? _activityType;
  List<ProwWay> _prowWays = [];
  Set<int> _walkedWayIds = {};
  List<CouncilWay> _councilWays = [];
  // Off by default - a supplementary, optional layer the user opts into,
  // not always-on, per the roadmap's congestion-control requirement.
  bool _showCouncilGaps = false;
  bool _recentring = false;
  LatLng? _currentPosition;
  // Where ProwWays were last fetched from — null until the first fetch
  // completes, so _maybeRefetchProwData has nothing to compare against yet.
  LatLng? _lastFetchCenter;
  // Whether the map should keep re-centring on the live position while a
  // walk/ride/cycle/drive is being recorded. Any manual pan/zoom the user
  // makes turns this off (they're deliberately looking around), and it's
  // re-enabled by starting a new recording or tapping recentre.
  bool _followingPosition = true;

  // Guards against two overlapping _retryPendingUploads() scans, not just
  // two overlapping uploads of the same walk (UploadCoordinator already
  // covers that). initState's post-frame callback and
  // didChangeAppLifecycleState(resumed) both call _retryPendingUploads() --
  // and on a genuine cold start, Android's normal activity lifecycle fires
  // resumed shortly after onCreate regardless, so *every* launch triggers
  // both, not just a return from background. Each call takes its own fresh
  // listWalks() snapshot; if both snapshots are taken before either scan's
  // first upload has written back, both see the same walk as still pending
  // with no osmTraceId. UploadCoordinator's per-walk lock only blocks a
  // *concurrent* second upload -- it does nothing once the first scan has
  // already finished and released the lock, which is exactly what happened
  // here: the second scan reached the same walk ~3.4s after the first had
  // already completed it, using its own now-stale copy that still showed no
  // osmTraceId. See roadmap 2026-09-15 (fifth duplicate-upload recurrence) --
  // the diagnostics screen caught two clean `success` entries for the same
  // walk ID, ruling out the previously-suspected transport-layer retry.
  bool _retryScanInFlight = false;

  // Set when the release host has a newer release than the installed version.
  // The banner can be dismissed for this session; it comes back on next launch.
  UpdateInfo? _update;
  String? get _updateVersion => _update?.version;
  bool _updateDismissed = false;

  late final BatterySettingService _batterySetting;
  // True when the one-time battery question is still to be asked: worked
  // out at start-up so Record starts at once when it isn't needed.
  bool _batteryPromptNeeded = false;
  bool _startingRecording = false;

  @override
  void initState() {
    super.initState();
    _batterySetting =
        widget.batterySettingService ?? PlatformBatterySettingService();
    unawaited(_checkBatteryPromptNeeded());
    _prowRepo = widget.prowRepository ?? ProwService();
    _walkRepo =
        widget.walkRepository ??
        SqliteWalkRepository.forAuth(widget.authService ?? OsmAuthService());
    _walkOwnership = WalkOwnership(
      repository: _walkRepo,
      authService: widget.authService ?? OsmAuthService(),
    );
    _traceUploader =
        widget.traceUploader ??
        OsmApiTraceUploader(authService: OsmAuthService());
    _traceDeleter =
        widget.traceDeleter ??
        OsmApiTraceDeleter(authService: OsmAuthService());
    _walkedWaysRepo = widget.walkedWaysRepository ?? MorowApiService();
    _councilWayRepo =
        widget.councilWayRepository ??
        OfflineFirstCouncilWayRepository(
          live: CouncilWayApiService(),
          downloaded: SqliteDownloadedRegionRepository(),
        );
    _uploadCoordinator = widget.uploadCoordinator ?? UploadCoordinator();
    _pathsMarker = WalkedPathsMarker(
      walkRepository: _walkRepo,
      walkedWaysRepository: _walkedWaysRepo,
    );
    _mapEventSubscription = _mapController.mapEventStream.listen((event) {
      if (event.source != MapEventSource.mapController) {
        _followingPosition = false;
      }
      _maybeRefetchProwData();
    });
    WidgetsBinding.instance.addObserver(this);
    // Seed from the local, offline-durable record immediately, ahead of
    // the network-dependent _refetchProwData fetch — a user opening the
    // app with no signal should still see everywhere they've confirmed as
    // walked, not a blank overlay until connectivity returns.
    unawaited(_loadLocalWalkedWayIds());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_maybeShowAccessDisclaimer());
      unawaited(_checkWhatsNew());
      unawaited(_checkForUpdate());
      unawaited(_initialiseLocation());
      unawaited(_retryPendingUploads(trigger: 'cold_start'));
    });
  }

  Future<void> _loadLocalWalkedWayIds() async {
    final ids = await _walkRepo.loadWalkedWayIds();
    if (!mounted || ids.isEmpty) return;
    setState(() => _walkedWayIds = {..._walkedWayIds, ...ids});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A walk finishing with no signal is the normal field case, not the
    // edge case — retrying only once at cold start (above) leaves it
    // stuck until the app happens to be relaunched with a connection.
    // Retrying on every foreground return covers the much more common
    // "walked back into signal, app was already running in the
    // background" case too. See roadmap: "an unsynced walk can be lost
    // forever, not just locally".
    if (state == AppLifecycleState.resumed) {
      debugPrint('MapScreen: app resumed, triggering upload retry');
      unawaited(_retryPendingUploads(trigger: 'app_resumed'));
    }
  }

  // Debounced so continuous panning/movement fires one Overpass query after
  // things settle, not one per frame.
  void _maybeRefetchProwData() {
    final lastCenter = _lastFetchCenter;
    if (lastCenter == null) return;

    final movedMetres = const Distance().distance(
      lastCenter,
      _mapController.camera.center,
    );
    if (movedMetres < _refetchThresholdMetres) return;

    _refetchDebounce?.cancel();
    _refetchDebounce = Timer(_refetchDebounceDuration, () {
      unawaited(_refetchProwData(_mapController.camera.center));
    });
  }

  Future<void> _refetchProwData(LatLng center) async {
    final results = await (
      _prowRepo.fetchNearby(center),
      _walkedWaysRepo.fetchWalkedWayIds(),
    ).wait;
    if (!mounted) return;
    final ways = results.$1;
    if (ways == null) {
      // Keep showing whatever was last successfully loaded rather than
      // clearing the map to look like "no paths here" - a failed refetch
      // shouldn't erase data that's still perfectly valid.
      _showProwFetchError(() => unawaited(_refetchProwData(center)));
      return;
    }
    _prowFetchErrorDismissedUntil = null;
    _hideProwFetchErrorIfShowing();
    setState(() {
      _prowWays = ways;
      // Union, not replace: fetchWalkedWayIds() silently returns an empty
      // set on any network/auth failure (see MorowApiService), so a transient
      // failure here should never erase previously known walked-way state.
      // Deleting a walk is the one thing that removes paths: see
      // _syncDeletedWalks.
      _walkedWayIds = {..._walkedWayIds, ...results.$2};
      _lastFetchCenter = center;
    });
    unawaited(_refetchCouncilWays(center));
  }

  // Fetched independently, not alongside the core .wait above - this is a
  // supplementary, optional layer (see CouncilWayRepository docs), so a
  // slow or failing council-data fetch should never delay or block the
  // core PRoW map from showing, and a failure here shows no error to the
  // user at all, unlike a core ProwWays fetch failure.
  Future<void> _refetchCouncilWays(LatLng center) async {
    if (!widget.councilGapLayerEnabled) return;
    final ways = await _councilWayRepo.fetchNearby(center);
    if (!mounted || ways == null) return;
    setState(() => _councilWays = ways);
  }

  void _showProwFetchError(VoidCallback onRetry) {
    // Avoid stacking a fresh banner on top of one already showing - map
    // panning can retrigger this on every debounced move while the
    // underlying fetch keeps failing, which otherwise makes the message
    // feel like it never goes away.
    if (_prowFetchErrorShowing) return;
    final dismissedUntil = _prowFetchErrorDismissedUntil;
    if (dismissedUntil != null && DateTime.now().isBefore(dismissedUntil)) {
      return;
    }
    _prowFetchErrorShowing = true;

    final messenger = ScaffoldMessenger.of(context);
    // MaterialBanner, unlike SnackBar, has no auto-dismiss timer - it stays
    // up until a subsequent fetch for the current area actually succeeds
    // (see the `hideCurrentMaterialBanner()` calls in the fetch success
    // paths) or the user acts on Retry/Dismiss. A fixed timeout previously
    // let a missed prompt leave no visible sign anything was wrong.
    messenger.showMaterialBanner(
      MaterialBanner(
        content: const Text(
          "Couldn't load path data — OpenStreetMap's map service may "
          'be busy.',
        ),
        actions: [
          TextButton(
            onPressed: () {
              // Reset synchronously so a retry that fails immediately can
              // show its own error rather than being suppressed by the
              // still-open old one.
              _prowFetchErrorShowing = false;
              _prowFetchErrorDismissedUntil = null;
              messenger.hideCurrentMaterialBanner();
              onRetry();
            },
            child: const Text('Retry'),
          ),
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Dismiss',
            onPressed: () {
              _prowFetchErrorShowing = false;
              _prowFetchErrorDismissedUntil = DateTime.now().add(
                _prowFetchErrorDismissDuration,
              );
              messenger.hideCurrentMaterialBanner();
            },
          ),
        ],
      ),
    );
  }

  void _hideProwFetchErrorIfShowing() {
    if (!_prowFetchErrorShowing) return;
    _prowFetchErrorShowing = false;
    ScaffoldMessenger.of(context).hideCurrentMaterialBanner();
  }

  Future<void> _checkForUpdate() async {
    final info = await PackageInfo.fromPlatform();
    final checker = widget.updateChecker ?? UpdateChecker();
    final update = await checker.checkForUpdate(info.version);
    if (!mounted || update == null) return;
    setState(() => _update = update);
  }

  Future<void> _openUpdateRelease(BuildContext context) async {
    final uri = _update?.releasePage;
    if (uri == null) return;
    bool launched;
    try {
      launched = await widget.urlLauncher(uri);
    } on Object catch (_) {
      launched = false;
    }
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the release page.')),
      );
    }
  }

  Future<void> _checkWhatsNew() async {
    final info = await PackageInfo.fromPlatform();
    final version = await nextWhatsNewVersion(info.version);
    if (!mounted || version == null) return;
    final notes = releaseNotesFor(version);
    if (notes == null) return;
    await showWhatsNewSheet(context, version: version, notes: notes);
  }

  Future<void> _maybeShowAccessDisclaimer() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('access_disclaimer_shown') ?? false) return;
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Before you set out'),
        content: const Text(
          'MOROW shows public rights of way as recorded in OpenStreetMap. '
          'A path appearing on the map does not guarantee it is currently '
          'open or passable — access may be temporarily withdrawn, '
          'diverted, or disputed. Conditions can change due to weather, '
          'landowner action, or local authority orders. Always check for '
          'closure notices before setting out, and obey any signs you '
          'encounter on the ground.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Understood'),
          ),
        ],
      ),
    );

    await prefs.setBool('access_disclaimer_shown', true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _gpsSubscription?.cancel().ignore();
    _mapEventSubscription?.cancel().ignore();
    _recordingTimer?.cancel();
    _refetchDebounce?.cancel();
    super.dispose();
  }

  Future<void> _initialiseLocation() async {
    final status = await widget.locationService.requestPermission();
    if (!mounted) return;

    setState(() => _permissionStatus = status);

    if (status != LocationPermissionStatus.granted) return;

    final position = await widget.locationService.getCurrentLocation();
    if (!mounted || position == null) return;
    _mapController.move(position, _userZoom);

    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final activityType = ActivityType.fromPrefs(
      prefs.getString(kActivityTypeKey),
    );

    final results = await (
      _prowRepo.fetchNearby(position),
      _walkedWaysRepo.fetchWalkedWayIds(),
    ).wait;
    if (!mounted) return;

    final prowWays = results.$1;
    setState(() {
      _activityType = activityType;
      if (prowWays != null) _prowWays = prowWays;
      _walkedWayIds = results.$2;
      _currentPosition = position;
      _lastFetchCenter = position;
    });
    if (prowWays == null) {
      _showProwFetchError(() => unawaited(_refetchProwData(position)));
    }
    unawaited(_refetchCouncilWays(position));
  }

  Future<void> _reloadActivityType() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _activityType = ActivityType.fromPrefs(prefs.getString(kActivityTypeKey));
    });
  }

  Future<void> _checkBatteryPromptNeeded() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(kBatteryPromptShownKey) ?? false) return;
    final unrestricted = await _batterySetting.isUnrestricted();
    if (mounted) _batteryPromptNeeded = !unrestricted;
  }

  /// Asks once, the first time Record is tapped, whether MOROW may keep
  /// recording with the screen locked (roadmap item 11.6). Returns true if
  /// the user chose Allow. The answer is remembered either way.
  Future<bool> _askAboutBatteryOnce() async {
    _batteryPromptNeeded = false;
    // The user may have changed it in Android's settings since start-up.
    if (await _batterySetting.isUnrestricted()) return false;
    if (!mounted) return false;
    final allow = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Keep recording with the screen locked?'),
        content: const Text(
          "Android may pause your phone's GPS while the screen is locked "
          'to save battery. This leaves long straight lines in your walk. '
          'Choose Allow, and Android will ask you to let MOROW keep '
          'recording.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Not now'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Allow'),
          ),
        ],
      ),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kBatteryPromptShownKey, true);
    return allow ?? false;
  }

  void _toggleRecording() {
    if (!_walkRecorder.isRecording && _batteryPromptNeeded) {
      unawaited(_startAfterBatteryQuestion());
      return;
    }
    _toggleRecordingNow();
  }

  Future<void> _startAfterBatteryQuestion() async {
    if (_startingRecording) return;
    _startingRecording = true;
    try {
      final allow = await _askAboutBatteryOnce();
      if (!mounted || _walkRecorder.isRecording) return;
      // Start first, while MOROW is still in front: Android refuses to
      // start a location foreground service from the background, and its
      // request screen puts MOROW in the background.
      _toggleRecordingNow();
      if (allow) await _batterySetting.requestUnrestricted();
    } finally {
      _startingRecording = false;
    }
  }

  void _toggleRecordingNow() {
    if (_walkRecorder.isRecording) {
      _gpsSubscription?.cancel().ignore();
      _gpsSubscription = null;
      _recordingTimer?.cancel();
      _recordingTimer = null;
      final completed = _walkRecorder.stopWalk();
      if (completed.isNegligible) {
        // Undo the incremental rows written for this walk while it was
        // recording (see the start branch below) - matches the pre-existing
        // "don't save an accidental start/stop tap" behaviour.
        unawaited(_walkRepo.deleteWalk(completed.id));
      } else {
        unawaited(_finishAndUpload(completed));
      }
      setState(() {});
    } else {
      final actType = _activityType;
      if (actType == null) return;
      _walkRecorder.startWalk(actType);
      // Persisted immediately, not just at stopWalk() - so a process kill
      // mid-walk (Android LOW_MEMORY, crash, etc.) loses at most the points
      // since the last GPS fix, not the whole walk. See WalkRepository docs.
      unawaited(_walkRepo.startWalk(_walkRecorder.currentWalk!));
      _followingPosition = true;
      _lastGpsRestartAttempt = null;
      _subscribeToGps();
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        _checkGpsStaleness();
        if (_walkRecorder.isRecording && mounted) setState(() {});
      });
      setState(() {});
    }
  }

  void _subscribeToGps() {
    _gpsSubscription?.cancel().ignore();
    _gpsSubscription = widget.locationService.getPositionStream().listen(
      (
        pos,
      ) {
        final point = _walkRecorder.addPoint(pos);
        final walkId = _walkRecorder.currentWalk?.id;
        if (point != null && walkId != null) {
          unawaited(_walkRepo.appendPoint(walkId, point));
        }
        _currentPosition = pos;
        if (_followingPosition) {
          _mapController.move(pos, _mapController.camera.zoom);
        }
        if (mounted) setState(() {});
      },
      onError: (Object e, StackTrace st) {
        debugPrint('MapScreen: GPS position stream error: $e\n$st');
      },
    );
  }

  /// Detects a GPS stream that has silently stopped emitting mid-walk (a
  /// known `geolocator` behaviour around some power-saving/location-provider
  /// transitions - the subscription itself stays "alive" but nothing further
  /// arrives). Re-subscribing is a safe, bounded recovery action; throttled
  /// to once per [_gpsStaleThreshold] so a still-stalled stream doesn't
  /// trigger a fresh restart attempt on every 1-second tick.
  void _checkGpsStaleness() {
    if (!_walkRecorder.isRecording) return;

    final now = DateTime.now();
    if (!shouldRestartGpsSubscription(
      now: now,
      lastPointTimestamp: _walkRecorder.lastPointTimestamp,
      lastRestartAttempt: _lastGpsRestartAttempt,
      staleThreshold: _gpsStaleThreshold,
    )) {
      return;
    }

    debugPrint('MapScreen: GPS stream stale, restarting subscription');
    _lastGpsRestartAttempt = now;
    _subscribeToGps();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('GPS signal lost — trying to reconnect...'),
        ),
      );
    }
  }

  Future<void> _finishAndUpload(Walk walk) async {
    debugPrint('MapScreen: walk ${walk.id} finished, starting upload');
    // Points are already persisted incrementally (see _subscribeToGps and
    // the start branch of _toggleRecording) - only the walk's own row needs
    // closing out here, not a full saveWalk.
    await _walkRepo.finishWalk(
      walk.id,
      endedAt: walk.endedAt!,
      distanceMetres: walk.distanceMetres,
    );
    await _maybeShowLicenceNoticeAndUpload(walk);
  }

  Future<void> _toggleCouncilGapLayer() async {
    if (!_showCouncilGaps) {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool('council_gap_layer_explained') ?? false) && mounted) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: const Text('Council data gaps'),
            content: const Text(
              "This highlights rights of way recorded in a council's own "
              'official Definitive Map data that have no matching, '
              'correctly-tagged way in OpenStreetMap yet.\n\n'
              'A highlighted path is not missing or wrong - it genuinely '
              'exists, just not correctly reflected in the open map data '
              'MOROW and other apps rely on. Worth checking on the '
              'ground and helping get it properly tagged in OpenStreetMap.\n\n'
              'This layer only covers councils that have released their '
              'data under an open licence, so it will show nothing at all '
              "in most areas today - that reflects the council's data "
              'availability, not a problem with the path or the app.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Understood'),
              ),
            ],
          ),
        );
        await prefs.setBool('council_gap_layer_explained', true);
      }
    }
    if (!mounted) return;
    setState(() => _showCouncilGaps = !_showCouncilGaps);
  }

  Future<void> _showAboutDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('MOROW'),
        content: const Text(
          'Maintaining Our Rights of Way\n\n'
          'Know the way. Respect the way.\n\n'
          'An open source app for exploring, logging, and preserving '
          'Public Rights of Way across the UK.\n\n'
          'github.com/chrisdebian/morow\n\n'
          'Reminder: a path shown here is recorded in OpenStreetMap but '
          'may not currently be open or legally accessible. Always check '
          'for closure notices and obey signs on the ground.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          backupService: widget.backupService,
          authService: widget.authService,
          batterySettingService: _batterySetting,
        ),
      ),
    );
    await _reloadActivityType();
  }

  Future<void> _maybeShowLicenceNoticeAndUpload(Walk walk) async {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool('osm_data_licence_shown') ?? false) && mounted) {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text(
            'Your ${walk.activityType.recordingVerb} contributes to '
            'OpenStreetMap',
          ),
          content: const Text(
            'Your GPS trace is uploaded to OpenStreetMap under the '
            'Open Database Licence (ODbL) — the same terms as any '
            'other OSM contribution.\n\n'
            'You can view or delete your traces at any time via your '
            'OSM account at openstreetmap.org.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Got it'),
            ),
          ],
        ),
      );
      await prefs.setBool('osm_data_licence_shown', true);
    }
    await _uploadWalk(walk, trigger: 'drive_stop');
  }

  /// No-ops (returns immediately) if [walk] already has an upload in flight
  /// from another trigger path (the automatic on-resume retry below, or
  /// `WalkHistoryScreen`'s manual retry-tap) - see `UploadCoordinator`.
  ///
  /// [trigger] identifies which code path called this - recorded on the
  /// diagnostic log (see `UploadDiagnostic.trigger`) so a future duplicate-
  /// upload recurrence shows which two trigger paths raced directly on
  /// `UploadDiagnosticsScreen`, without needing a live adb/logcat capture.
  /// Added after the sixth recurrence (roadmap, found 2026-09-19).
  Future<void> _uploadWalk(Walk walk, {required String trigger}) async {
    if (!_uploadCoordinator.tryAcquire(walk.id)) return;
    debugPrint(
      'MapScreen: upload lock acquired for walk ${walk.id}'
      ' (status=${walk.uploadStatus}, osmTraceId=${walk.osmTraceId}, '
      'trigger=$trigger)',
    );
    try {
      // walk.osmTraceId is only ever set once OSM's API has actually
      // confirmed this exact trace was accepted (see markUploaded). A walk
      // can reach here with uploadStatus still `uploading` but a non-null
      // osmTraceId if the app died between that confirmation and the local
      // status write catching up - in that case the upload already
      // genuinely succeeded, so self-heal the status instead of uploading
      // a second, duplicate trace to OSM. See roadmap 2026-08-10 field
      // finding (a walk uploaded twice with no visible sign in the app).
      // The coordinator's record covers a stale [walk] snapshot whose upload
      // finished elsewhere moments ago - see UploadCoordinator.markUploaded.
      final knownTraceId =
          walk.osmTraceId ?? _uploadCoordinator.uploadedTraceId(walk.id);
      if (knownTraceId != null) {
        debugPrint(
          'MapScreen: walk ${walk.id} already has osmTraceId '
          '$knownTraceId - self-healing status without re-uploading',
        );
        await _walkRepo.markUploaded(walk.id, osmTraceId: knownTraceId);
        return;
      }

      // Asked of the database now, not of [walk], which may be from before
      // its owner was known or before someone else signed in. The walk keeps
      // its status and waits for its owner.
      if (!await _walkRepo.belongsToSignedIn(walk.id)) {
        debugPrint(
          "MapScreen: walk ${walk.id} isn't the signed-in person's, "
          'not uploading',
        );
        return;
      }

      // Also asked of the database, before this attempt changes it.
      final status = await _walkRepo.uploadStatus(walk.id);
      await _walkRepo.updateUploadStatus(walk.id, UploadStatus.uploading);
      debugPrint('MapScreen: uploading walk ${walk.id} (saved as $status)');
      final traceId = await uploadUnlessOnOsm(
        _traceUploader,
        walk,
        status: status,
        trigger: trigger,
      );
      debugPrint(
        'MapScreen: upload of walk ${walk.id} returned '
        'osmTraceId=$traceId',
      );
      if (traceId == null) {
        await _walkRepo.updateUploadStatus(walk.id, UploadStatus.failed);
        return;
      }
      _uploadCoordinator.markUploaded(walk.id, traceId);
      await _walkRepo.markUploaded(walk.id, osmTraceId: traceId);

      await _pathsMarker.mark(
        walk,
        _prowWays,
        onRecorded: (wayIds) {
          if (mounted) {
            setState(() => _walkedWayIds = {..._walkedWayIds, ...wayIds});
          }
        },
      );
    } finally {
      debugPrint('MapScreen: releasing upload lock for walk ${walk.id}');
      _uploadCoordinator.release(walk.id);
    }
  }

  /// Marks the paths an imported walk covered (GPX import step 5). Imports
  /// never go to OSM, so this replaces the after-upload step recorded walks
  /// get in [_uploadWalk].
  Future<void> _markImportedWalk(Walk walk) async {
    await _pathsMarker.markAlongRoute(
      walk,
      RoutePathFetcher(prowRepository: _prowRepo),
      onRecorded: (wayIds) {
        if (mounted) {
          setState(() => _walkedWayIds = {..._walkedWayIds, ...wayIds});
        }
      },
    );
  }

  Future<void> _openWalkHistory() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WalkHistoryScreen(
          walkRepository: _walkRepo,
          traceUploader: _traceUploader,
          traceDeleter: _traceDeleter,
          uploadCoordinator: _uploadCoordinator,
          gpxImporter: GpxImporter(
            repository: _walkRepo,
            markPaths: _markImportedWalk,
          ),
          gpxFilePicker: SafGpxFilePicker(),
          initialImportActivityType: _activityType ?? ActivityType.walker,
        ),
      ),
    );
    await _syncDeletedWalks();
  }

  /// Tells the server about walks the user has deleted, retrying any it
  /// missed earlier, then rebuilds the walked paths on the map. Rebuilt rather
  /// than unioned, since a deleted walk's paths have to come off.
  Future<void> _syncDeletedWalks() async {
    final pending = await _walkRepo.pendingServerDeletes();
    if (pending.isEmpty) return;
    for (final walkId in pending) {
      // Each delete can be slow, and someone else may have signed in since.
      if (!(await _walkRepo.pendingServerDeletes()).contains(walkId)) continue;
      if (await _walkedWaysRepo.deleteWalk(walkId)) {
        await _walkRepo.clearPendingServerDelete(walkId);
      }
    }
    final results = await (
      _walkRepo.loadWalkedWayIds(),
      _walkedWaysRepo.fetchWalkedWayIds(),
    ).wait;
    if (!mounted) return;
    setState(() => _walkedWayIds = {...results.$1, ...results.$2});
  }

  /// No-ops if a scan is already running -- see [_retryScanInFlight]'s docs
  /// for why this is needed on top of [_uploadCoordinator]'s per-walk lock.
  /// [trigger] identifies which caller started this scan (`cold_start` or
  /// `app_resumed`) - forwarded to every upload the scan performs.
  Future<void> _retryPendingUploads({required String trigger}) async {
    if (_retryScanInFlight) {
      debugPrint(
        'MapScreen: _retryPendingUploads already in flight, skipping',
      );
      return;
    }
    _retryScanInFlight = true;
    try {
      debugPrint('MapScreen: _retryPendingUploads triggered');
      // The app's start has just done this itself. Coming back to the front
      // covers a phone that was offline then, whose walks would otherwise
      // wait for the next start.
      if (trigger == 'app_resumed') {
        final gained = await _walkOwnership.settle(
          ask: (unowned) async => mounted && !_walkRecorder.isRecording
              ? await askIfYours(context, unowned)
              : null,
        );
        if (gained) await _loadLocalWalkedWayIds();
      }
      await _syncDeletedWalks();
      await _recoverInterruptedWalks();
      final walks = await _walkRepo.listWalks();
      // A walk still live in _walkRecorder has uploadStatus == pending (the
      // default set at startWalk) regardless of endedAt, so without this
      // exclusion it would match the loop below and get uploaded to OSM as
      // an incomplete trace on every AppLifecycleState.resumed while still
      // being actively recorded - the second half of the 2026-08-14 bug
      // alongside _recoverInterruptedWalks' own guard above.
      final liveWalkId = _walkRecorder.isRecording
          ? _walkRecorder.currentWalk?.id
          : null;
      for (final walk in walks) {
        if (walk.id == liveWalkId) continue;
        // uploading is included so a walk left stuck mid-upload by a prior
        // killed session gets retried too - safe now that _uploadWalk itself
        // guards against a genuinely-still-in-flight upload via the
        // coordinator, and against a genuinely-already-succeeded upload via
        // osmTraceId, rather than trusting the persisted status alone.
        if (walk.uploadStatus == UploadStatus.pending ||
            walk.uploadStatus == UploadStatus.failed ||
            walk.uploadStatus == UploadStatus.uploading) {
          debugPrint(
            'MapScreen: _retryPendingUploads picking up walk ${walk.id} '
            '(status=${walk.uploadStatus})',
          );
          await _uploadWalk(walk, trigger: trigger);
        }
      }
    } finally {
      _retryScanInFlight = false;
    }
  }

  /// Closes out any walk left with `endedAt` unset - the app process was
  /// killed mid-recording (see WalkRepository.startWalk docs) before a
  /// normal stop could run. Runs ahead of the pending-upload retry above so
  /// a recovered walk with real points is picked up and uploaded exactly
  /// like any other unsynced walk, rather than being silently stuck
  /// "in progress" forever.
  ///
  /// A killed process genuinely can't resume live GPS tracking, so closing
  /// the walk out here is the right technical call - but doing it silently
  /// left the user with no way to know their recording had ended early and
  /// needed restarting manually. Shows a SnackBar when this actually
  /// happens (never on the common no-op case). See roadmap 2026-08-07
  /// field-test findings.
  ///
  /// **Must exclude the walk currently live in [_walkRecorder].** This
  /// method also runs on every `AppLifecycleState.resumed` event (see
  /// `_retryPendingUploads`'s caller), not just cold start - and a genuine
  /// screen lock/unlock or brief app-switch during an ordinary drive fires
  /// `resumed` constantly without the process ever dying. A walk still
  /// being actively recorded in this same running session also has
  /// `endedAt == null` in the database (nothing sets it until a real
  /// stop), so without this guard every such resume wrongly force-finished
  /// the in-progress walk out from under the still-running GPS
  /// subscription - found 2026-08-14 via on-device logs showing a single
  /// drive fragmented into several short "recordings" with no matching
  /// process-kill event for most of the gaps, i.e. no OS-level death, just
  /// this method incorrectly treating a live walk as orphaned.
  Future<void> _recoverInterruptedWalks() async {
    final walks = await _walkRepo.listWalks();
    final liveWalkId = _walkRecorder.isRecording
        ? _walkRecorder.currentWalk?.id
        : null;
    var recoveredCount = 0;
    for (final walk in walks) {
      if (walk.endedAt != null) continue;
      if (walk.id == liveWalkId) continue;
      if (walk.points.isEmpty) {
        // Killed before a single GPS fix landed - nothing worth keeping.
        await _walkRepo.deleteWalk(walk.id);
      } else {
        await _walkRepo.finishWalk(
          walk.id,
          endedAt: walk.points.last.timestamp,
          distanceMetres: walk.distanceMetres,
        );
        recoveredCount++;
      }
    }

    if (recoveredCount > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            recoveredCount == 1
                ? 'Your last recording ended unexpectedly and was saved '
                      'automatically — start a new one to keep tracking.'
                : '$recoveredCount recordings ended unexpectedly and were '
                      'saved automatically — start a new one to keep tracking.',
          ),
          duration: const Duration(seconds: 8),
        ),
      );
    }
  }

  Future<void> _recentreOnLocation() async {
    if (_recentring) return;
    setState(() => _recentring = true);

    final position = await widget.locationService.getCurrentLocation();

    if (!mounted) return;
    setState(() => _recentring = false);

    if (position == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Couldn't get your location — check GPS is on and try again, "
            'ideally outdoors.',
          ),
        ),
      );
      return;
    }
    _mapController.move(position, _userZoom);
    _followingPosition = true;
    setState(() => _currentPosition = position);
  }

  bool get _canRecord =>
      _permissionStatus == LocationPermissionStatus.granted &&
      _activityType != null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('MOROW'),
        actions: [
          // Only the two most-frequently-tapped toggles stay as direct
          // icons - a long actions list was squeezing the title down to
          // "M…" on narrow phones (real user report, 2026-09-14). Everything
          // else moves behind the overflow menu below so the title never
          // truncates.
          IconButton(
            key: const Key('map_legend_button'),
            icon: const Icon(Icons.legend_toggle),
            tooltip: 'Map legend',
            onPressed: () => unawaited(showMapLegend(context)),
          ),
          if (widget.councilGapLayerEnabled)
            IconButton(
              key: const Key('council_gap_layer_button'),
              icon: Icon(
                _showCouncilGaps ? Icons.layers : Icons.layers_outlined,
              ),
              tooltip: _showCouncilGaps
                  ? 'Hide council data gaps'
                  : 'Show council data gaps',
              onPressed: () => unawaited(_toggleCouncilGapLayer()),
            ),
          PopupMenuButton<void>(
            key: const Key('more_actions_button'),
            tooltip: 'More',
            itemBuilder: (_) => [
              PopupMenuItem<void>(
                key: const Key('about_menu_item'),
                onTap: _showAboutDialog,
                child: const ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('About MOROW'),
                ),
              ),
              PopupMenuItem<void>(
                key: const Key('community_stats_menu_item'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CommunityStatsScreen(),
                  ),
                ),
                child: const ListTile(
                  leading: Icon(Icons.bar_chart),
                  title: Text('Community stats'),
                ),
              ),
              PopupMenuItem<void>(
                key: const Key('activity_history_menu_item'),
                onTap: () => unawaited(_openWalkHistory()),
                child: const ListTile(
                  leading: Icon(Icons.history),
                  title: Text('Activity history'),
                ),
              ),
              PopupMenuItem<void>(
                key: const Key('upload_diagnostics_menu_item'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const UploadDiagnosticsScreen(),
                  ),
                ),
                child: const ListTile(
                  leading: Icon(Icons.bug_report_outlined),
                  title: Text('Upload diagnostics'),
                ),
              ),
              PopupMenuItem<void>(
                key: const Key('council_data_button'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CouncilOpenDataScreen(),
                  ),
                ),
                child: const ListTile(
                  leading: Icon(Icons.policy_outlined),
                  title: Text('Council data licensing'),
                ),
              ),
              PopupMenuItem<void>(
                key: const Key('download_area_button'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const RegionPickerScreen(),
                  ),
                ),
                child: const ListTile(
                  leading: Icon(Icons.download_outlined),
                  title: Text('Download an area'),
                ),
              ),
              PopupMenuItem<void>(
                key: const Key('settings_button'),
                onTap: () => unawaited(_openSettings()),
                child: const ListTile(
                  leading: Icon(Icons.settings),
                  title: Text('Settings'),
                ),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FloatingActionButton.small(
            key: const Key('recentre_fab'),
            heroTag: 'recentre',
            onPressed: _recentring
                ? null
                : () => unawaited(_recentreOnLocation()),
            tooltip: 'Centre on my location',
            child: _recentring
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location),
          ),
          const SizedBox(height: 12),
          FloatingActionButton(
            key: const Key('record_fab'),
            heroTag: 'record',
            onPressed: _canRecord ? _toggleRecording : null,
            tooltip:
                '${_walkRecorder.isRecording ? 'Stop' : 'Start'} '
                '${_activityType?.recordingVerb ?? 'recording'}',
            child: Icon(
              _walkRecorder.isRecording
                  ? Icons.stop
                  : (_activityType?.icon ?? Icons.directions_walk),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: const MapOptions(
              initialCenter: _ukCenter,
              initialZoom: _initialZoom,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'org.morow.morow',
              ),
              PolylineLayer(
                // Confirmed-but-unsurveyed paths (never walked in MOROW) get
                // a bold amber halo so they visually stand out as "needs a
                // visit" — the opposite of the old design, which quietly
                // highlighted already-walked paths and left unsurveyed ones
                // looking identical to everything else. Unconfirmed ways
                // (no designation or prow_ref — see ProwWay.confirmed) never
                // get this treatment: MOROW has no evidence they're actually
                // a right of way, so it shouldn't imply a "confirmed but
                // unwalked" status they haven't earned.
                polylines: <Polyline<Object>>[
                  if (_activityType != null)
                    for (final w in _prowWays)
                      if (w.confirmed &&
                          w.designation.isAllowedFor(_activityType!) &&
                          !_walkedWayIds.contains(w.osmId))
                        Polyline(
                          points: w.points,
                          color: const Color(0xCCFF6F00),
                          strokeWidth: 8,
                        ),
                ],
              ),
              PolylineLayer(
                // Unconfirmed ways render muted grey rather than their
                // designation colour, so they're visible (and still
                // encourage a survey/tagging contribution) without being
                // mistaken for a confirmed public right of way. Tier 2
                // candidates (see roadmap "Candidate PRoW detection") get a
                // dashed amber treatment — deliberately distinct from both
                // the plain grey (no signal at all) and the solid amber halo
                // used for confirmed-but-unwalked ways above, since a
                // detected candidate is still legally unconfirmed.
                polylines: <Polyline<Object>>[
                  if (_activityType != null)
                    for (final w in _prowWays)
                      if (w.designation.isAllowedFor(_activityType!))
                        Polyline(
                          points: w.points,
                          color: w.confirmed
                              ? w.designation.colour
                              : (w.isCandidate
                                    ? const Color(0xFFFFA000)
                                    : const Color(0xFF9E9E9E)),
                          strokeWidth: 3,
                          pattern: w.confirmed || !w.isCandidate
                              ? const StrokePattern.solid()
                              : StrokePattern.dashed(segments: const [8, 4]),
                        ),
                ],
              ),
              PolylineLayer(
                // Council data gap layer - rights of way recorded in a
                // council's own open Definitive Map data with no matching,
                // correctly-tagged OSM way nearby (the CHIP108 pattern).
                // Optional/toggle-gated, not always-on, per the roadmap's
                // congestion-control requirement. Deliberately distinct
                // colour/style from every other layer above, so it can't be
                // mistaken for a confirmed way, an unconfirmed way, or a
                // Tier 2 candidate - see map_legend.dart.
                polylines: <Polyline<Object>>[
                  if (_showCouncilGaps)
                    for (final gap in CouncilGapMatcher.findGaps(
                      _councilWays,
                      _prowWays,
                    ))
                      for (final path in gap.points)
                        Polyline(
                          points: path,
                          color: MapLegendColours.councilGap,
                          strokeWidth: 5,
                          pattern: StrokePattern.dashed(segments: const [4, 4]),
                        ),
                ],
              ),
              MarkerLayer(
                // Without this, the map only ever centres on the user once
                // (or on recentre-tap) with nothing marking where "here"
                // actually is on the map itself — reported 2026-07-01 as
                // costing real time scrolling/zooming to relocate yourself.
                markers: [
                  if (_currentPosition != null)
                    Marker(
                      point: _currentPosition!,
                      width: 20,
                      height: 20,
                      child: Container(
                        key: const Key('current_position_marker'),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF1A73E8),
                          border: Border.all(color: Colors.white, width: 2),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x40000000),
                              blurRadius: 3,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const RichAttributionWidget(
                // Default bottomRight collides with the recentre/record FAB
                // column added 2026-07-01, hiding it behind them — confirmed
                // on device.
                alignment: AttributionAlignment.bottomLeft,
                attributions: [
                  TextSourceAttribution('© OpenStreetMap contributors'),
                ],
              ),
            ],
          ),
          if (_walkRecorder.isRecording && _walkRecorder.currentWalk != null)
            Positioned(
              top: 8,
              left: 8,
              right: 8,
              child: _RecordingBanner(walk: _walkRecorder.currentWalk!),
            )
          // Top of the screen, not the bottom: the bottom is already taken by
          // the attribution, the FAB column and the permission banner. Hidden
          // while recording so it never covers the recording banner.
          else if (!_updateDismissed && _updateVersion != null)
            Positioned(
              top: 8,
              left: 8,
              right: 8,
              child: _UpdateBanner(
                version: _updateVersion!,
                onTap: () => _openUpdateRelease(context),
                onDismiss: () => setState(() => _updateDismissed = true),
              ),
            ),
          if (_permissionStatus == LocationPermissionStatus.deniedForever)
            _PermissionBanner(
              onOpenSettings: widget.locationService.openSettings,
            ),
        ],
      ),
    );
  }
}

class _RecordingBanner extends StatelessWidget {
  const _RecordingBanner({required this.walk});

  final Walk walk;

  static String formatDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  static String formatDistance(double metres) {
    if (metres >= 1000) return '${(metres / 1000).toStringAsFixed(2)} km';
    return '${metres.toStringAsFixed(0)} m';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(8),
      color: scheme.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.fiber_manual_record, color: Colors.red, size: 14),
            const SizedBox(width: 6),
            const Text(
              'Recording',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            Text(formatDuration(walk.duration)),
            const SizedBox(width: 12),
            Text(formatDistance(walk.distanceMetres)),
          ],
        ),
      ),
    );
  }
}

class _UpdateBanner extends StatelessWidget {
  const _UpdateBanner({
    required this.version,
    required this.onTap,
    required this.onDismiss,
  });

  final String version;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(8),
      color: scheme.secondaryContainer,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.system_update_alt, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text('MOROW $version is available. Tap to download.'),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                tooltip: 'Dismiss',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionBanner extends StatelessWidget {
  const _PermissionBanner({required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Material(
        color: Theme.of(context).colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Location permission denied. MOROW cannot centre the '
                  'map on your position.',
                ),
              ),
              TextButton(
                onPressed: onOpenSettings,
                child: const Text('Settings'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
