/// Coordinates walk uploads so the same walk is never uploaded to OSM
/// concurrently from two different trigger paths.
///
/// `MapScreen` retries pending/failed/stuck-uploading walks automatically on
/// every app resume and cold start; `WalkHistoryScreen` also lets the user
/// manually retry a specific walk. Each screen previously only guarded
/// against re-firing itself, with no shared lock between them - if a walk's
/// upload was triggered from one path while the other path fired too
/// (e.g. the app resumed while a manual retry was already in flight), both
/// could call `uploadTrace()` for the same walk concurrently, each
/// succeeding independently and submitting the trace to OSM twice. See
/// roadmap 2026-08-07 field-test findings for the real-world report.
///
/// Holds no I/O dependencies itself, so it's testable without mocks -
/// matches the pattern used by `WalkRecorder`.
class UploadCoordinator {
  final _inFlight = <String>{};
  final _uploadedTraceIds = <String, int>{};

  /// Attempts to claim the upload lock for [walkId]. Returns true if the
  /// lock was free and is now held by the caller; returns false if an
  /// upload for this walk is already in progress elsewhere. Synchronous and
  /// side-effecting in one step (no separate check-then-set) so it can't
  /// race with itself even under interleaved async callers.
  bool tryAcquire(String walkId) => _inFlight.add(walkId);

  /// Releases the lock for [walkId]. Safe to call even if never acquired -
  /// callers should release unconditionally in a `finally` block.
  void release(String walkId) => _inFlight.remove(walkId);

  /// Records that OSM accepted [walkId]'s trace as [osmTraceId]. Call this
  /// while still holding the lock, so it's set before any other caller can
  /// acquire it.
  ///
  /// The lock alone only stops *concurrent* uploads. A caller working from
  /// an older `listWalks()` snapshot can acquire it just after the first
  /// upload released it, and its copy of the walk still has no
  /// `osmTraceId`. That is the seventh duplicate-upload recurrence
  /// (2026-10-23): a `drive_stop` upload, then an `app_resumed` scan 1-2s
  /// later, same walk, both `success`.
  void markUploaded(String walkId, int osmTraceId) =>
      _uploadedTraceIds[walkId] = osmTraceId;

  /// The OSM trace ID recorded by [markUploaded] for [walkId] this session,
  /// or null if none. Check this after acquiring the lock, alongside the
  /// walk's own `osmTraceId`, which may be stale.
  int? uploadedTraceId(String walkId) => _uploadedTraceIds[walkId];
}
