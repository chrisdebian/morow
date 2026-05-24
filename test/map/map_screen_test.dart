import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/location/location_service.dart';
import 'package:morow/map/map_screen.dart';

class MockLocationService extends Mock implements LocationService {}

void main() {
  late MockLocationService locationService;

  setUp(() {
    locationService = MockLocationService();
  });

  testWidgets('shows map when permission granted and location returned', (
    tester,
  ) async {
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.granted);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => const LatLng(53, -2));

    await tester.pumpWidget(
      MaterialApp(home: MapScreen(locationService: locationService)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MapScreen), findsOneWidget);
    expect(
      find.text('Location permission denied.', findRichText: true),
      findsNothing,
    );
  });

  testWidgets('shows permission banner when permission denied forever', (
    tester,
  ) async {
    when(
      () => locationService.requestPermission(),
    ).thenAnswer((_) async => LocationPermissionStatus.deniedForever);

    await tester.pumpWidget(
      MaterialApp(home: MapScreen(locationService: locationService)),
    );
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

    await tester.pumpWidget(
      MaterialApp(home: MapScreen(locationService: locationService)),
    );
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

    await tester.pumpWidget(
      MaterialApp(home: MapScreen(locationService: locationService)),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Location permission denied'),
      findsNothing,
    );
  });
}
