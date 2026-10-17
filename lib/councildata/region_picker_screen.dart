import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:morow/councildata/council_authority.dart';
import 'package:morow/councildata/council_authority_repository.dart';
import 'package:morow/councildata/council_way_api_service.dart';
import 'package:morow/councildata/downloaded_region.dart';
import 'package:morow/councildata/downloaded_region_repository.dart';
import 'package:morow/location/location_service.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _formatDate(DateTime dt) =>
    '${dt.day} ${_months[dt.month - 1]} ${dt.year}';

/// Rough download size for the picker, e.g. "about 7.9 MB". The figure is an
/// estimate from the server, so it's shown to one decimal at most.
String _formatSize(int? bytes) {
  if (bytes == null) return 'size unknown';
  final mb = bytes / 1000000;
  if (mb < 1) return 'under 1 MB';
  if (mb < 10) return 'about ${mb.toStringAsFixed(1)} MB';
  return 'about ${mb.round()} MB';
}

/// Lets a user browse the authorities with `council_ways` data available and
/// download one for offline use - see roadmap's "Offline map support"
/// entry. Deliberately no silent background refresh: downloading is always
/// a user-triggered tap, and a downloaded authority just sits there until
/// re-downloaded, even once the source data has moved on.
class RegionPickerScreen extends StatefulWidget {
  const RegionPickerScreen({
    CouncilAuthorityRepository? authorityRepository,
    DownloadedRegionRepository? downloadedRegionRepository,
    LocationService? locationService,
    super.key,
  })
    // Dart disallows underscore-prefixed named parameters, so the public
    // names above cannot be made initializing formals for the private
    // fields below - matching SqliteWalkRepository's own pattern.
    // ignore: prefer_initializing_formals
    : _authorityRepository = authorityRepository,
       // Same underscore-prefixed-field limitation as above.
       // ignore: prefer_initializing_formals
       _downloadedRegionRepository = downloadedRegionRepository,
       // Same underscore-prefixed-field limitation as above.
       // ignore: prefer_initializing_formals
       _locationService = locationService;

  final CouncilAuthorityRepository? _authorityRepository;
  final DownloadedRegionRepository? _downloadedRegionRepository;
  final LocationService? _locationService;

  @override
  State<RegionPickerScreen> createState() => _RegionPickerScreenState();
}

class _RegionPickerScreenState extends State<RegionPickerScreen> {
  late final CouncilAuthorityRepository _authorityRepository =
      widget._authorityRepository ?? CouncilWayApiService();
  late final DownloadedRegionRepository _downloadedRegionRepository =
      widget._downloadedRegionRepository ?? SqliteDownloadedRegionRepository();
  late final LocationService _locationService =
      widget._locationService ?? GeolocatorLocationService();
  static const _distance = Distance();

  List<CouncilAuthority>? _authorities;
  Map<String, DownloadedRegion> _downloaded = {};
  LatLng? _userLocation;
  bool _loadFailed = false;
  final _downloadingCouncils = <String>{};
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(
      () => setState(() => _query = _searchController.text),
    );
    unawaited(_load());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final results = await Future.wait([
      _authorityRepository.fetchAuthorities(),
      _downloadedRegionRepository.listDownloadedRegions(),
      _locationService.getCurrentLocation(),
    ]);
    if (!mounted) return;
    final authorities = results[0] as List<CouncilAuthority>?;
    final downloaded = results[1]! as List<DownloadedRegion>;
    final location = results[2] as LatLng?;
    setState(() {
      _authorities = authorities;
      _loadFailed = authorities == null;
      _downloaded = {for (final r in downloaded) r.council: r};
      _userLocation = location;
    });
  }

  List<CouncilAuthority> _visibleAuthorities() {
    final authorities = _authorities;
    if (authorities == null) return const [];
    final query = _query.trim().toLowerCase();
    final filtered = query.isEmpty
        ? authorities
        : authorities
              .where((a) => a.council.toLowerCase().contains(query))
              .toList();

    final userLocation = _userLocation;
    if (userLocation == null) {
      return filtered..sort((a, b) => a.council.compareTo(b.council));
    }
    return filtered..sort(
      (a, b) => _distance(
        userLocation,
        a.centroid,
      ).compareTo(_distance(userLocation, b.centroid)),
    );
  }

  Future<void> _download(CouncilAuthority authority) async {
    setState(() => _downloadingCouncils.add(authority.council));
    final ways = await _authorityRepository.fetchByAuthority(authority.council);
    if (!mounted) return;

    if (ways == null) {
      setState(() => _downloadingCouncils.remove(authority.council));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Couldn't download ${authority.council} - try again"),
        ),
      );
      return;
    }

    await _downloadedRegionRepository.saveDownloadedRegion(
      DownloadedRegion(
        council: authority.council,
        councilWaysDownloadedAt: DateTime.now(),
        councilWaysSourceUpdatedAt: authority.sourceUpdatedAt,
      ),
      ways,
    );
    if (!mounted) return;
    setState(() {
      _downloadingCouncils.remove(authority.council);
      _downloaded = {
        ..._downloaded,
        authority.council: DownloadedRegion(
          council: authority.council,
          councilWaysDownloadedAt: DateTime.now(),
          councilWaysSourceUpdatedAt: authority.sourceUpdatedAt,
        ),
      };
    });
    // Says where the data shows up - a bare "downloaded" led a real user to
    // look for it on the map with the council layer off (2026-10-13).
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(
          '${authority.council} saved for offline use. To see it, turn on '
          'the council data gaps layer on the map - it shows council paths '
          'not yet in OpenStreetMap.',
        ),
      ),
    );
  }

  Future<void> _delete(CouncilAuthority authority) async {
    await _downloadedRegionRepository.deleteDownloadedRegion(authority.council);
    if (!mounted) return;
    setState(() {
      final updated = Map.of(_downloaded)..remove(authority.council);
      _downloaded = updated;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Download an area'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              key: const Key('region_search_field'),
              controller: _searchController,
              decoration: const InputDecoration(
                hintText: 'Search authorities',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
        ),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_authorities == null && !_loadFailed) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadFailed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text("Couldn't load the list of authorities"),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => unawaited(_load()),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    final visible = _visibleAuthorities();
    if (visible.isEmpty) {
      return const Center(child: Text('No authorities match your search'));
    }

    return ListView.builder(
      itemCount: visible.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) return const _DownloadExplanation();
        final authority = visible[index - 1];
        final downloadedRegion = _downloaded[authority.council];
        final isDownloading = _downloadingCouncils.contains(authority.council);
        return ListTile(
          key: Key('region_tile_${authority.council}'),
          title: Text(authority.council),
          subtitle: Text(_subtitle(authority, downloadedRegion)),
          trailing: isDownloading
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : downloadedRegion != null
              ? IconButton(
                  key: Key('region_delete_${authority.council}'),
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Remove downloaded data',
                  onPressed: () => unawaited(_delete(authority)),
                )
              : IconButton(
                  key: Key('region_download_${authority.council}'),
                  icon: const Icon(Icons.download_outlined),
                  tooltip: 'Download',
                  onPressed: () => unawaited(_download(authority)),
                ),
        );
      },
    );
  }

  String _subtitle(CouncilAuthority authority, DownloadedRegion? downloaded) {
    final sourceDate = authority.sourceUpdatedAt;
    final freshness = sourceDate == null
        ? 'Data last updated: unknown'
        : 'Data last updated: ${_formatDate(sourceDate)}';
    final summary =
        '${authority.wayCount} paths  •  ${_formatSize(authority.sizeBytes)}'
        '  •  $freshness';
    if (downloaded == null) return summary;
    return '$summary  •  '
        'Downloaded ${_formatDate(downloaded.councilWaysDownloadedAt)}';
  }
}

/// Says what a download is for, before anyone taps one: a real user
/// downloaded two counties and then looked for them on the map with the
/// council layer off (2026-10-13).
class _DownloadExplanation extends StatelessWidget {
  const _DownloadExplanation();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        'Downloading an authority saves its council rights of way records on '
        'this phone, so the council data gaps layer on the map still works '
        'without a signal. Sizes are approximate; large counties can be '
        '30 MB or more, so Wi-Fi is best.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}
