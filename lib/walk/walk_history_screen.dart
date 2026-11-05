import 'dart:async';

import 'package:flutter/material.dart';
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

  @override
  State<WalkHistoryScreen> createState() => _WalkHistoryScreenState();
}

class _WalkHistoryScreenState extends State<WalkHistoryScreen> {
  late Future<List<Walk>> _walksFuture;
  final _retryingWalkIds = <String>{};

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
      } else {
        final traceId = await uploader.uploadTrace(
          walk,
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this walk?'),
        content: Text(
          walk.uploadStatus == UploadStatus.uploaded
              ? 'This removes it from your history and from MOROW. Its '
                    'paths come off your map, unless another walk covered '
                    'them or an older version of MOROW recorded it. It has '
                    'already been uploaded to OpenStreetMap, so its trace '
                    'stays there.'
              : 'This walk will be permanently removed from your history. '
                    'This cannot be undone.',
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
    );
    return confirmed ?? false;
  }

  Future<void> _delete(Walk walk) async {
    await widget.walkRepository.deleteWalkByUser(walk.id);
    if (!mounted) return;
    setState(() {
      _walksFuture = widget.walkRepository.listWalks();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Walk deleted')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Activity history')),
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

String formatWalkDate(DateTime dt) {
  final h = dt.hour.toString().padLeft(2, '0');
  final m = dt.minute.toString().padLeft(2, '0');
  return '${dt.day} ${_months[dt.month - 1]} ${dt.year}  $h:$m';
}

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
  };

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final (uploadIcon, uploadColor) = _uploadIcon(walk.uploadStatus, scheme);
    return ListTile(
      onTap: onTap,
      leading: Icon(walk.activityType.icon, color: scheme.primary),
      title: Text(formatWalkDate(walk.startedAt)),
      subtitle: Text('${walk.activityType.displayName}  •  ${walk.score} pts'),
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
              formatWalkDuration(walk.duration),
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
