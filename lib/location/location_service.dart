import 'dart:io' show Platform;

import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Permission outcome returned by [LocationService.requestPermission].
enum LocationPermissionStatus {
  /// Permission granted; location is available.
  granted,

  /// User denied permission; can ask again.
  denied,

  /// User permanently denied permission; must open device settings.
  deniedForever,
}

/// One position from the phone's GPS.
class LocationFix {
  const LocationFix({required this.position, required this.time});

  final LatLng position;

  /// When the phone measured the position. The app may hear of it much
  /// later: Android can hold fixes back and deliver several together.
  final DateTime time;
}

/// Abstracts device location so MapScreen can be tested without real GPS.
abstract class LocationService {
  /// Requests location permission, returning the resulting status.
  Future<LocationPermissionStatus> requestPermission();

  /// Returns the device's current position, or null if unavailable.
  Future<LatLng?> getCurrentLocation();

  /// Opens the device app-settings screen so the user can grant permission.
  Future<void> openSettings();

  /// Continuous stream of positions for walk recording.
  Stream<LocationFix> getPositionStream();
}

/// Production implementation backed by the geolocator package.
class GeolocatorLocationService implements LocationService {
  @override
  Future<LocationPermissionStatus> requestPermission() async {
    var permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.deniedForever) {
      return LocationPermissionStatus.deniedForever;
    }

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    return switch (permission) {
      LocationPermission.always ||
      LocationPermission.whileInUse => LocationPermissionStatus.granted,
      LocationPermission.deniedForever =>
        LocationPermissionStatus.deniedForever,
      _ => LocationPermissionStatus.denied,
    };
  }

  @override
  Future<void> openSettings() => Geolocator.openAppSettings();

  // AndroidSettings.intervalDuration defaults to 5000ms when unset (see the
  // geolocator_android source) - the plain LocationSettings this used to
  // build never overrode that, so updates were throttled to at most once
  // every 5s on Android regardless of distanceFilter. At walking pace
  // that's 6-7.5m of built-in staleness on top of the filter itself,
  // confirmed in the field 2026-07-16 (the dot lagged even with the
  // screen unlocked). 1s/2m here trades a bit more battery/update volume
  // for a live dot that actually tracks movement.
  //
  // foregroundNotificationConfig runs the location subscription as a
  // genuine Android foreground service with a persistent notification.
  // This is the actual fix for a much bigger issue found the same day:
  // with no foreground service declared anywhere, Android's background
  // execution limits can kill this app entirely while it's backgrounded
  // mid-walk (screen locked, phone in a pocket - the normal state for
  // most of a real walk), silently losing the whole in-progress trace,
  // since WalkRecorder only holds points in memory until stopWalk()
  // completes normally. getPositionStream() is only ever called while
  // actively recording (see MapScreen._toggleRecording), never for a
  // passive "show my dot" mode, so scoping the foreground service to
  // this one stream is correct - it shouldn't run at any other time.
  static LocationSettings _positionStreamSettings() {
    if (Platform.isAndroid) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 2,
        intervalDuration: const Duration(seconds: 1),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'MOROW is recording your walk',
          notificationText: 'Tap to return to the app',
          enableWakeLock: true,
          // Non-dismissible while recording - the whole point of this
          // config is to survive backgrounding, so an accidentally-swiped
          // notification shouldn't be able to undermine that.
          setOngoing: true,
        ),
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 2,
    );
  }

  @override
  Stream<LocationFix> getPositionStream() =>
      Geolocator.getPositionStream(
        locationSettings: _positionStreamSettings(),
      ).map(
        (p) => LocationFix(
          position: LatLng(p.latitude, p.longitude),
          time: p.timestamp.toLocal(),
        ),
      );

  @override
  Future<LatLng?> getCurrentLocation() async {
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          // Indoors, GPS may have no satellite visibility at all, so the
          // fused provider can otherwise return a fast but inaccurate
          // WiFi/cell fix immediately. Giving it time to try for a real fix
          // first produces a noticeably better result in practice.
          timeLimit: Duration(seconds: 15),
        ),
      );
      return LatLng(position.latitude, position.longitude);
    } on Exception {
      return null;
    }
  }
}
