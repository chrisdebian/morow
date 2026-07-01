import 'package:flutter/material.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_repository.dart';

class WalkHistoryScreen extends StatefulWidget {
  const WalkHistoryScreen({required this.walkRepository, super.key});

  final WalkRepository walkRepository;

  @override
  State<WalkHistoryScreen> createState() => _WalkHistoryScreenState();
}

class _WalkHistoryScreenState extends State<WalkHistoryScreen> {
  late final Future<List<Walk>> _walksFuture;

  @override
  void initState() {
    super.initState();
    _walksFuture = widget.walkRepository.listWalks();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Walk history')),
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
            itemBuilder: (_, index) => _WalkTile(walk: walks[index]),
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
  const _WalkTile({required this.walk});

  final Walk walk;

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
