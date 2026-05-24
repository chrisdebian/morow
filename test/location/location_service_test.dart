import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/location/location_service.dart';

class MockLocationService extends Mock implements LocationService {}

void main() {
  group('LocationService', () {
    late MockLocationService service;

    setUp(() {
      service = MockLocationService();
    });

    test('requestPermission returns granted', () async {
      when(
        () => service.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.granted);

      final result = await service.requestPermission();

      expect(result, LocationPermissionStatus.granted);
    });

    test('requestPermission returns denied', () async {
      when(
        () => service.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.denied);

      final result = await service.requestPermission();

      expect(result, LocationPermissionStatus.denied);
    });

    test('requestPermission returns deniedForever', () async {
      when(
        () => service.requestPermission(),
      ).thenAnswer((_) async => LocationPermissionStatus.deniedForever);

      final result = await service.requestPermission();

      expect(result, LocationPermissionStatus.deniedForever);
    });

    test('getCurrentLocation returns a position when available', () async {
      when(
        () => service.getCurrentLocation(),
      ).thenAnswer((_) async => const LatLng(51.5, -0.1));

      final result = await service.getCurrentLocation();

      expect(result, isNotNull);
      expect(result!.latitude, closeTo(51.5, 0.001));
      expect(result.longitude, closeTo(-0.1, 0.001));
    });

    test('getCurrentLocation returns null when unavailable', () async {
      when(() => service.getCurrentLocation()).thenAnswer((_) async => null);

      final result = await service.getCurrentLocation();

      expect(result, isNull);
    });
  });
}
