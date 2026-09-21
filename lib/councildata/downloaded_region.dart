/// Tracks one authority the user has explicitly downloaded for offline
/// browsing - metadata only; the actual way geometry lives in
/// `DownloadedRegionRepository`'s own storage, keyed by `council`.
class DownloadedRegion {
  const DownloadedRegion({
    required this.council,
    required this.councilWaysDownloadedAt,
    required this.councilWaysSourceUpdatedAt,
  });

  final String council;

  /// When this device last fetched and cached the data - compared against
  /// a fresh `CouncilAuthority.sourceUpdatedAt` to detect staleness (no
  /// silent background refresh - the user decides when to re-download).
  final DateTime councilWaysDownloadedAt;

  /// The upstream `source_updated_at` value at the time of download, or
  /// `null` if the authority predates Rowmaps (see `CouncilAuthority`).
  final DateTime? councilWaysSourceUpdatedAt;
}
