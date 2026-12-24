import 'dart:async';

import 'package:flutter/material.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/gpx_file_picker.dart';
import 'package:morow/walk/gpx_import_screen.dart';
import 'package:morow/walk/gpx_importer.dart';
import 'package:morow/walk/osm_trace_deleter.dart';
import 'package:morow/walk/osm_trace_uploader.dart';
import 'package:morow/walk/upload_coordinator.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_repository.dart';
import 'package:morow/walk/walk_trace_screen.dart';

class WalkHistoryScreen extends StatefulWidget {
  const WalkHistoryScreen({
    required this.walkRepository,
    required this.uploadCoordinator,
    this.traceUploader,
    this.traceDeleter,
    this.gpxImporter,
    this.gpxFilePicker,
    this.initialImportActivityType = ActivityType.walker,
    super.key,
  });

  final WalkRepository walkRepository;

  /// Shared with the `MapScreen` this widget is pushed from, so a manual
  /// retry tap here can't race with the automatic on-resume retry there
  /// uploading the same walk concurrently. See `UploadCoordinator`'s docs.
  final UploadCoordinator uploadCoordinator;

  /// When provided, pending/failed walks' upload-status icon becomes
  /// tappable to retry the upload immediately, rather than waiting for the
  /// next automatic retry (app resume/cold start — see `MapScreen`).
  final OsmTraceUploader? traceUploader;

  /// When provided, deleting a walk that has an OSM trace offers to remove
  /// that trace from OpenStreetMap too (unticked by default).
  final OsmTraceDeleter? traceDeleter;

  /// When both are provided, the app bar offers "Import a walk (GPX file)".
  final GpxImporter? gpxImporter;
  final GpxFilePicker? gpxFilePicker;

  /// The activity type the import screen starts with (the user's own).
  final ActivityType initialImportActivityType;

  @override
  State<WalkHistoryScreen> createState() => _WalkHistoryScreenState();
}

class _WalkHistoryScreenState extends State<WalkHistoryScreen> {
  late Future<List<Walk>> _walksFuture;
  final _retryingWalkIds = <String>{};

  /// Walks the user chose, in the delete dialog, to remove from OSM as well.
  final _removeFromOsmWalkIds = <String>{};

  @override
  void initState() {
    super.initState();
    _walksFuture = widget.walkRepository.listWalks();
  }

  Future<void> _retry(Walk walk) async {
    final uploader = widget.traceUploader;
    if (uploader == null || _retryingWalkIds.contains(walk.id)) return;
    if (!widget.uploadCoordinator.tryAcquire(walk.id)) return;

    setState(() => _retryingWalkIds.add(walk.id));
    try {
      // See MapScreen._uploadWalk for why this check comes first: a
      // non-null osmTraceId is proof OSM already accepted this walk's
      // trace in a prior attempt, even if the local status is still stuck
      // showing something else — re-uploading would create a duplicate.
      final knownTraceId =
          walk.osmTraceId ?? widget.uploadCoordinator.uploadedTraceId(walk.id);
      if (knownTraceId != null) {
        await widget.walkRepository.markUploaded(
          walk.id,
          osmTraceId: knownTraceId,
        );
      } else if (!await widget.walkRepository.belongsToSignedIn(walk.id)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                "Not uploaded: this walk isn't linked to the OpenStreetMap "
                'account signed in now.',
              ),
            ),
          );
        }
      } else {
        final status = await widget.walkRepository.uploadStatus(walk.id);
        // Saved before sending, so a walk whose upload is cut short by the
        // app being killed is looked for on OSM next time.
        await widget.walkRepository.updateUploadStatus(
          walk.id,
          UploadStatus.uploading,
        );
        final traceId = await uploadUnlessOnOsm(
          uploader,
          walk,
          status: status,
          trigger: 'manual_retry',
        );
        if (traceId != null) {
          widget.uploadCoordinator.markUploaded(walk.id, traceId);
          await widget.walkRepository.markUploaded(
            walk.id,
            osmTraceId: traceId,
          );
        } else {
          await widget.walkRepository.updateUploadStatus(
            walk.id,
            UploadStatus.failed,
          );
        }
      }
      if (mounted) {
        setState(() {
          _walksFuture = widget.walkRepository.listWalks();
        });
      }
    } finally {
      widget.uploadCoordinator.release(walk.id);
      if (mounted) setState(() => _retryingWalkIds.remove(walk.id));
    }
  }

  Future<bool> _confirmDelete(Walk walk) async {
    final traceId = walk.osmTraceId;
    final canRemoveFromOsm = traceId != null && widget.traceDeleter != null;
    var removeFromOsm = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Delete this walk?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_deleteMessage(walk, canRemoveFromOsm: canRemoveFromOsm)),
              if (canRemoveFromOsm)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Also remove it from OpenStreetMap'),
                  subtitle: const Text(
                    'If you leave this unticked, its trace stays there.',
                  ),
                  value: removeFromOsm,
                  onChanged: (value) =>
                      setDialogState(() => removeFromOsm = value ?? false),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      ),
    );
    if ((confirmed ?? false) && removeFromOsm) {
      _removeFromOsmWalkIds.add(walk.id);
    }
    return confirmed ?? false;
  }

  static String _deleteMessage(Walk walk, {required bool canRemoveFromOsm}) {
    if (walk.uploadStatus != UploadStatus.uploaded && !canRemoveFromOsm) {
      return 'This walk will be permanently removed from your history. '
          'This cannot be undone.';
    }
    const fromMorow =
        'This removes it from your history and from MOROW. Its '
        'paths come off your map, unless another walk covered '
        'them or an older version of MOROW recorded it.';
    if (canRemoveFromOsm) {
      return '$fromMorow It was also uploaded to OpenStreetMap.';
    }
    return '$fromMorow It has already been uploaded to OpenStreetMap, so its '
        'trace stays there.';
  }

  Future<void> _delete(Walk walk) async {
    final removeFromOsm = _removeFromOsmWalkIds.remove(walk.id);
    await widget.walkRepository.deleteWalkByUser(walk.id);
    var message = 'Walk deleted';
    final traceId = walk.osmTraceId;
    final deleter = widget.traceDeleter;
    if (removeFromOsm && traceId != null && deleter != null) {
      message = await deleter.deleteTrace(traceId)
          ? 'Walk deleted, and removed from OpenStreetMap'
          : "Walk deleted. Couldn't remove it from OpenStreetMap. You can "
                'delete it on the OSM website.';
    }
    if (!mounted) return;
    setState(() {
      _walksFuture = widget.walkRepository.listWalks();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _openImport(GpxImporter importer, GpxFilePicker picker) async {
    final walk = await Navigator.of(context).push<Walk>(
      MaterialPageRoute(
        builder: (_) => GpxImportScreen(
          importer: importer,
          filePicker: picker,
          initialActivityType: widget.initialImportActivityType,
        ),
      ),
    );
    if (walk == null || !mounted) return;
    // Braces matter: an arrow here would return the Future from setState,
    // which debug builds reject before the list refreshes or the message
    // below is shown.
    setState(() {
      _walksFuture = widget.walkRepository.listWalks();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Walk imported: ${walkTitle(walk)}')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final importer = widget.gpxImporter;
    final picker = widget.gpxFilePicker;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Activity history'),
        actions: [
          if (importer != null && picker != null)
            IconButton(
              tooltip: 'Import a walk (GPX file)',
              icon: const Icon(Icons.file_download_outlined),
              onPressed: () => unawaited(_openImport(importer, picker)),
            ),
        ],
      ),
      body: FutureBuilder<List<Walk>>(
        future: _walksFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final walks = snapshot.data ?? [];
          if (walks.isEmpty) return const _EmptyState();
          return ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: walks.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, index) {
              final walk = walks[index];
              return Dismissible(
                key: ValueKey(walk.id),
                direction: DismissDirection.endToStart,
                confirmDismiss: (_) => _confirmDelete(walk),
                onDismissed: (_) => unawaited(_delete(walk)),
                background: Container(
                  color: Theme.of(context).colorScheme.errorContainer,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Icon(
                    Icons.delete_outline,
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
                child: _WalkTile(
                  walk: walk,
                  isRetrying: _retryingWalkIds.contains(walk.id),
                  onRetry: widget.traceUploader != null
                      ? () => unawaited(_retry(walk))
                      : null,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => WalkTraceScreen(walk: walk),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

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

String formatWalkDate(DateTime dt) =>
    '${formatWalkDay(dt)}  ${formatWalkTime(dt)}';

/// The date only, e.g. "1 Nov 2026".
String formatWalkDay(DateTime dt) =>
    '${dt.day} ${_months[dt.month - 1]} ${dt.year}';

/// The time only, e.g. "09:05".
String formatWalkTime(DateTime dt) {
  final h = dt.hour.toString().padLeft(2, '0');
  final m = dt.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

/// A walk's heading: date and start time, or the date alone when the user
/// entered it (an imported file with no times has no start time).
String walkTitle(Walk walk) => walk.dateEnteredByUser
    ? formatWalkDay(walk.startedAt)
    : formatWalkDate(walk.startedAt);

/// How a walk got into MOROW, for the history list; null for recorded walks.
String? walkSourceLabel(Walk walk) => switch (walk.source) {
  WalkSource.recorded => null,
  WalkSource.imported =>
    walk.dateEnteredByUser ? 'Imported, date entered by you' : 'Imported',
};

String formatWalkDuration(Duration d) {
  if (d.inHours > 0) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    return '${d.inHours}h ${m}m';
  }
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '${m}m ${s}s';
}

String formatWalkDistance(double metres) {
  if (metres >= 1000) return '${(metres / 1000).toStringAsFixed(2)} km';
  return '${metres.toStringAsFixed(0)} m';
}

class _WalkTile extends StatelessWidget {
  const _WalkTile({
    required this.walk,
    this.onRetry,
    this.onTap,
    this.isRetrying = false,
  });

  final Walk walk;

  /// Called when the tile itself is tapped (opens the walk's trace on a
  /// map) — distinct from [onRetry], which only fires on the smaller
  /// upload-status icon within the tile.
  final VoidCallback? onTap;

  /// Called when the user taps this walk's upload-status icon while it's
  /// [UploadStatus.pending] or [UploadStatus.failed]. `null` disables the
  /// tap affordance (e.g. no uploader available).
  final VoidCallback? onRetry;

  /// True while a retry triggered from this tile is in flight — shows a
  /// small spinner instead of the icon and disables further taps.
  final bool isRetrying;

  static (IconData, Color?) _uploadIcon(
    UploadStatus status,
    ColorScheme scheme,
  ) => switch (status) {
    UploadStatus.pending => (Icons.cloud_queue, scheme.outline),
    UploadStatus.uploading => (Icons.cloud_upload, scheme.primary),
    UploadStatus.uploaded => (Icons.cloud_done, Colors.green),
    UploadStatus.failed => (Icons.cloud_off, scheme.error),
    // Kept on this phone only: never sent to OSM automatically.
    UploadStatus.notForOsm => (Icons.smartphone, scheme.outline),
  };

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final (uploadIcon, uploadColor) = _uploadIcon(walk.uploadStatus, scheme);
    return ListTile(
      onTap: onTap,
      leading: Icon(walk.activityType.icon, color: scheme.primary),
      title: Text(walkTitle(walk)),
      subtitle: Text(
        [
          '${walk.activityType.displayName}  •  ${walk.score} pts',
          ?walkSourceLabel(walk),
        ].join('\n'),
      ),
      trailing: FittedBox(
        // The three-item trailing column (icon + two text lines) is 1px
        // taller than the tile's computed height allows — confirmed
        // on-device via the debug-mode "BOTTOM OVERFLOWED BY 1.00 PIXELS"
        // banner (invisible in release builds, but a real layout bug).
        // Padding tweaks (minVerticalPadding) had no effect — this is font
        // leading, not layout padding — so scale down slightly instead of
        // fighting for exact pixel parity, which also protects against
        // overflow at larger accessibility text-scale settings.
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if ((walk.uploadStatus == UploadStatus.pending ||
                    walk.uploadStatus == UploadStatus.failed) &&
                onRetry != null)
              Tooltip(
                message: 'Not yet uploaded — tap to retry',
                child: InkWell(
                  onTap: isRetrying ? null : onRetry,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isRetrying)
                          SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: uploadColor,
                            ),
                          )
                        else
                          Icon(uploadIcon, size: 16, color: uploadColor),
                        const SizedBox(width: 4),
                        Text(
                          isRetrying ? 'Retrying…' : 'Tap to retry',
                          style: textTheme.bodySmall?.copyWith(
                            color: uploadColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              Icon(uploadIcon, size: 16, color: uploadColor),
            Text(
              walk.dateEnteredByUser
                  ? 'duration unknown'
                  : formatWalkDuration(walk.duration),
              style: textTheme.bodyMedium,
            ),
            Text(
              formatWalkDistance(walk.distanceMetres),
              style: textTheme.bodySmall?.copyWith(color: scheme.outline),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.directions_walk, size: 64, color: scheme.outlineVariant),
          const SizedBox(height: 16),
          Text('No walks recorded yet.', style: textTheme.bodyLarge),
          const SizedBox(height: 4),
          Text(
            'Start a walk on the map to see it here.',
            style: textTheme.bodyMedium?.copyWith(color: scheme.outline),
          ),
        ],
      ),
    );
  }
}
