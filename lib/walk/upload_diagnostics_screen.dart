import 'package:flutter/material.dart';
import 'package:morow/walk/osm_trace_uploader.dart';

/// Displays the rolling upload-timing diagnostic log recorded by
/// [OsmApiTraceUploader.uploadTrace] (`readUploadDiagnostics()`).
///
/// Added 2026-09-15 after a fifth duplicate-upload recurrence with no way to
/// read the diagnostics back off a real device: the currently-installed
/// build is a release APK, and `run-as` (the extraction method every prior
/// recurrence's write-up assumed) only works on a debuggable build. This
/// screen surfaces the same data on-device instead, with no extra tooling
/// needed for any future recurrence either. See roadmap 2026-09-15 entry.
class UploadDiagnosticsScreen extends StatefulWidget {
  const UploadDiagnosticsScreen({
    super.key,
    this.reader = readUploadDiagnostics,
  });

  /// Injectable for tests — defaults to the real `readUploadDiagnostics()`.
  final Future<List<UploadDiagnostic>> Function() reader;

  @override
  State<UploadDiagnosticsScreen> createState() =>
      _UploadDiagnosticsScreenState();
}

class _UploadDiagnosticsScreenState extends State<UploadDiagnosticsScreen> {
  late Future<List<UploadDiagnostic>> _entriesFuture;

  @override
  void initState() {
    super.initState();
    _entriesFuture = widget.reader();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Upload diagnostics')),
      body: FutureBuilder<List<UploadDiagnostic>>(
        future: _entriesFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final entries = snapshot.data ?? const [];
          if (entries.isEmpty) {
            return const Center(
              child: Text('No upload attempts recorded yet.'),
            );
          }
          // Most recent first — the log itself is stored oldest-last.
          final ordered = entries.reversed.toList();
          return ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: ordered.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) => _DiagnosticTile(entry: ordered[i]),
          );
        },
      ),
    );
  }
}

class _DiagnosticTile extends StatelessWidget {
  const _DiagnosticTile({required this.entry});

  final UploadDiagnostic entry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onOsm =
        entry.outcome == 'success' || entry.outcome == 'already_on_osm';
    return ListTile(
      leading: Icon(
        onOsm ? Icons.check_circle : Icons.error,
        color: onOsm ? scheme.primary : scheme.error,
      ),
      title: Text('Walk ${entry.walkId}'),
      subtitle: Text(
        '${entry.timestamp.toLocal()}\n'
        '${entry.outcome} — ${entry.durationMs} ms\n'
        'trigger: ${entry.trigger}',
      ),
      isThreeLine: true,
    );
  }
}
