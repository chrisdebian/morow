import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:morow/location/location_service.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    LocationService? locationService,
  }) : locationService = locationService ?? const _DefaultLocationService();

  final LocationService locationService;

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
}

class _MapScreenState extends State<MapScreen> {
  static const _ukCenter = LatLng(52.5, -1.5);
  static const _initialZoom = 6.0;
  static const _userZoom = 13.0;

  final _mapController = MapController();
  LocationPermissionStatus? _permissionStatus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _initialiseLocation(),
    );
  }

  Future<void> _initialiseLocation() async {
    final status = await widget.locationService.requestPermission();
    if (!mounted) return;

    setState(() => _permissionStatus = status);

    if (status == LocationPermissionStatus.granted) {
      final position = await widget.locationService.getCurrentLocation();
      if (!mounted || position == null) return;
      _mapController.move(position, _userZoom);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('MOROW')),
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
                urlTemplate:
                    'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'org.morow.morow',
              ),
              const RichAttributionWidget(
                attributions: [
                  TextSourceAttribution('© OpenStreetMap contributors'),
                ],
              ),
            ],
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
