import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mocktail/mocktail.dart';
import 'package:morow/councildata/council_authority.dart';
import 'package:morow/councildata/council_authority_repository.dart';
import 'package:morow/councildata/council_way.dart';
import 'package:morow/councildata/downloaded_region.dart';
import 'package:morow/councildata/downloaded_region_repository.dart';
import 'package:morow/councildata/region_picker_screen.dart';
import 'package:morow/location/location_service.dart';
import 'package:morow/prow/prow_designation.dart';

class _MockAuthorityRepository extends Mock
    implements CouncilAuthorityRepository {}

class _MockDownloadedRegionRepository extends Mock
    implements DownloadedRegionRepository {}

class _MockLocationService extends Mock implements LocationService {}

Widget _wrap(
  CouncilAuthorityRepository authorityRepo,
  DownloadedRegionRepository downloadedRepo,
  LocationService locationService,
) => MaterialApp(
  home: RegionPickerScreen(
    authorityRepository: authorityRepo,
    downloadedRegionRepository: downloadedRepo,
    locationService: locationService,
  ),
);

CouncilAuthority _authority({
  String council = 'Wiltshire',
  int wayCount = 14103,
  DateTime? sourceUpdatedAt,
  LatLng centroid = const LatLng(51.35, -1.95),
  int? sizeBytes,
}) => CouncilAuthority(
  council: council,
  wayCount: wayCount,
  sourceUpdatedAt: sourceUpdatedAt ?? DateTime.utc(2025, 7, 14),
  centroid: centroid,
  sizeBytes: sizeBytes,
);

void main() {
  late _MockAuthorityRepository authorityRepo;
  late _MockDownloadedRegionRepository downloadedRepo;
  late _MockLocationService locationService;

  setUpAll(() {
    registerFallbackValue(
      DownloadedRegion(
        council: 'x',
        councilWaysDownloadedAt: DateTime(2026),
        councilWaysSourceUpdatedAt: null,
      ),
    );
  });

  setUp(() {
    authorityRepo = _MockAuthorityRepository();
    downloadedRepo = _MockDownloadedRegionRepository();
    locationService = _MockLocationService();
    when(
      () => downloadedRepo.listDownloadedRegions(),
    ).thenAnswer((_) async => []);
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => null);
  });

  testWidgets('shows loading indicator while authorities load', (
    tester,
  ) async {
    final completer = Completer<List<CouncilAuthority>>();
    when(
      () => authorityRepo.fetchAuthorities(),
    ).thenAnswer((_) => completer.future);

    await tester.pumpWidget(
      _wrap(authorityRepo, downloadedRepo, locationService),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    completer.complete([]);
  });

  testWidgets('lists authorities with way count and freshness date', (
    tester,
  ) async {
    when(
      () => authorityRepo.fetchAuthorities(),
    ).thenAnswer((_) async => [_authority()]);

    await tester.pumpWidget(
      _wrap(authorityRepo, downloadedRepo, locationService),
    );
    await tester.pumpAndSettle();

    expect(find.text('Wiltshire'), findsOneWidget);
    expect(find.textContaining('14103 paths'), findsOneWidget);
    expect(find.textContaining('14 Jul 2025'), findsOneWidget);
  });

  testWidgets('shows the approximate download size', (tester) async {
    when(() => authorityRepo.fetchAuthorities()).thenAnswer(
      (_) async => [
        _authority(sizeBytes: 7889400),
        _authority(council: 'Kent', sizeBytes: 35573754),
        _authority(council: 'Enfield', sizeBytes: 204088),
        _authority(council: 'Powys'),
      ],
    );

    await tester.pumpWidget(
      _wrap(authorityRepo, downloadedRepo, locationService),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('about 7.9 MB'), findsOneWidget);
    expect(find.textContaining('about 36 MB'), findsOneWidget);
    expect(find.textContaining('under 1 MB'), findsOneWidget);
    expect(find.textContaining('size unknown'), findsOneWidget);
  });

  testWidgets('explains what a download is for', (tester) async {
    when(
      () => authorityRepo.fetchAuthorities(),
    ).thenAnswer((_) async => [_authority()]);

    await tester.pumpWidget(
      _wrap(authorityRepo, downloadedRepo, locationService),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('council data gaps layer on the map still works'),
      findsOneWidget,
    );
  });

  testWidgets('shows retry button when the fetch fails', (tester) async {
    when(() => authorityRepo.fetchAuthorities()).thenAnswer((_) async => null);

    await tester.pumpWidget(
      _wrap(authorityRepo, downloadedRepo, locationService),
    );
    await tester.pumpAndSettle();

    expect(find.text("Couldn't load the list of authorities"), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Retry'), findsOneWidget);
  });

  testWidgets('search filters the visible list', (tester) async {
    when(() => authorityRepo.fetchAuthorities()).thenAnswer(
      (_) async => [_authority(), _authority(council: 'Shropshire')],
    );

    await tester.pumpWidget(
      _wrap(authorityRepo, downloadedRepo, locationService),
    );
    await tester.pumpAndSettle();

    expect(find.text('Wiltshire'), findsOneWidget);
    expect(find.text('Shropshire'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('region_search_field')),
      'wilt',
    );
    await tester.pumpAndSettle();

    expect(find.text('Wiltshire'), findsOneWidget);
    expect(find.text('Shropshire'), findsNothing);
  });

  testWidgets(
    'tapping download fetches and saves the authority, then shows a checkmark',
    (
      tester,
    ) async {
      final authority = _authority();
      when(
        () => authorityRepo.fetchAuthorities(),
      ).thenAnswer((_) async => [authority]);
      when(() => authorityRepo.fetchByAuthority('Wiltshire')).thenAnswer(
        (_) async => [
          const CouncilWay(
            council: 'Wiltshire',
            prowRef: 'CHIP108',
            designation: ProwDesignation.byway,
            points: [
              [LatLng(51.5, -0.1)],
            ],
            attribution: 'Wiltshire Council, OGL v3.0',
          ),
        ],
      );
      when(
        () => downloadedRepo.saveDownloadedRegion(any(), any()),
      ).thenAnswer((_) async {});

      await tester.pumpWidget(
        _wrap(authorityRepo, downloadedRepo, locationService),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('region_download_Wiltshire')));
      await tester.pumpAndSettle();

      verify(() => downloadedRepo.saveDownloadedRegion(any(), any())).called(1);
      expect(find.byKey(const Key('region_delete_Wiltshire')), findsOneWidget);
      expect(find.byKey(const Key('region_download_Wiltshire')), findsNothing);
      expect(
        find.textContaining('Wiltshire saved for offline use'),
        findsOneWidget,
      );
      expect(
        find.textContaining('turn on the council data gaps layer'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'a failed download shows an error and leaves the download button in place',
    (
      tester,
    ) async {
      when(
        () => authorityRepo.fetchAuthorities(),
      ).thenAnswer((_) async => [_authority()]);
      when(
        () => authorityRepo.fetchByAuthority('Wiltshire'),
      ).thenAnswer((_) async => null);

      await tester.pumpWidget(
        _wrap(authorityRepo, downloadedRepo, locationService),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('region_download_Wiltshire')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining("Couldn't download Wiltshire"),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('region_download_Wiltshire')),
        findsOneWidget,
      );
      verifyNever(() => downloadedRepo.saveDownloadedRegion(any(), any()));
    },
  );

  testWidgets(
    'an already-downloaded authority shows a delete button and downloaded date',
    (
      tester,
    ) async {
      when(
        () => authorityRepo.fetchAuthorities(),
      ).thenAnswer((_) async => [_authority()]);
      when(() => downloadedRepo.listDownloadedRegions()).thenAnswer(
        (_) async => [
          DownloadedRegion(
            council: 'Wiltshire',
            councilWaysDownloadedAt: DateTime(2026, 9, 20),
            councilWaysSourceUpdatedAt: DateTime.utc(2025, 7, 14),
          ),
        ],
      );

      await tester.pumpWidget(
        _wrap(authorityRepo, downloadedRepo, locationService),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('region_delete_Wiltshire')), findsOneWidget);
      expect(find.textContaining('Downloaded 20 Sep 2026'), findsOneWidget);
    },
  );

  testWidgets('tapping delete removes the download', (tester) async {
    when(
      () => authorityRepo.fetchAuthorities(),
    ).thenAnswer((_) async => [_authority()]);
    when(() => downloadedRepo.listDownloadedRegions()).thenAnswer(
      (_) async => [
        DownloadedRegion(
          council: 'Wiltshire',
          councilWaysDownloadedAt: DateTime(2026, 9, 20),
          councilWaysSourceUpdatedAt: null,
        ),
      ],
    );
    when(
      () => downloadedRepo.deleteDownloadedRegion('Wiltshire'),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(
      _wrap(authorityRepo, downloadedRepo, locationService),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('region_delete_Wiltshire')));
    await tester.pumpAndSettle();

    verify(() => downloadedRepo.deleteDownloadedRegion('Wiltshire')).called(1);
    expect(find.byKey(const Key('region_download_Wiltshire')), findsOneWidget);
  });

  testWidgets('sorts by proximity to the user when location is available', (
    tester,
  ) async {
    when(() => authorityRepo.fetchAuthorities()).thenAnswer(
      (_) async => [
        _authority(council: 'Far', centroid: const LatLng(58, -3)),
        _authority(council: 'Near', centroid: const LatLng(51.51, -0.11)),
      ],
    );
    when(
      () => locationService.getCurrentLocation(),
    ).thenAnswer((_) async => const LatLng(51.5, -0.1));

    await tester.pumpWidget(
      _wrap(authorityRepo, downloadedRepo, locationService),
    );
    await tester.pumpAndSettle();

    final nearOffset = tester.getTopLeft(find.text('Near'));
    final farOffset = tester.getTopLeft(find.text('Far'));
    expect(nearOffset.dy, lessThan(farOffset.dy));
  });
}
