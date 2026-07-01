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

/// Abstracts device location so MapScreen can be tested without real GPS.
abstract class LocationService {
  /// Requests location permission, returning the resulting status.
  Future<LocationPermissionStatus> requestPermission();

  /// Returns the device's current position, or null if unavailable.
  Future<LatLng?> getCurrentLocation();

  /// Opens the device app-settings screen so the user can grant permission.
  Future<void> openSettings();

  /// Continuous stream of positions for walk recording.
  Stream<LatLng> getPositionStream();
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

  @override
  Stream<LatLng> getPositionStream() => Geolocator.getPositionStream(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 5,
    ),
  ).map((p) => LatLng(p.latitude, p.longitude));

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
