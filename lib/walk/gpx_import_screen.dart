import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';
import 'package:morow/walk/gpx_file_picker.dart';
import 'package:morow/walk/gpx_importer.dart';
import 'package:morow/walk/walk.dart';
import 'package:morow/walk/walk_history_screen.dart';

/// Imports a past walk from a GPX file made by another app (GPX import
/// plan, step 4): pick a file, check the preview, enter the date if the file
/// has none, choose the activity type, then import.
///
/// Pops with the imported [Walk], or null if the user backs out.
class GpxImportScreen extends StatefulWidget {
  const GpxImportScreen({
    required this.importer,
    required this.filePicker,
    this.initialActivityType = ActivityType.walker,
    this.firstDate,
    this.today,
    super.key,
  });

  final GpxImporter importer;
  final GpxFilePicker filePicker;
  final ActivityType initialActivityType;

  /// Earliest date the date picker offers (decision 4: any date). Defaults
  /// to 1 January 1990. Overridable for tests.
  final DateTime? firstDate;

  /// Today, for the date picker's last date. Overridable for tests.
  final DateTime? today;

  @override
  State<GpxImportScreen> createState() => _GpxImportScreenState();
}

class _GpxImportScreenState extends State<GpxImportScreen> {
  PreparedImport? _prepared;
  String? _fileName;
  String? _error;
  DateTime? _enteredDate;
  late ActivityType _activityType = widget.initialActivityType;
  bool _busy = false;

  Future<void> _pickFile() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await widget.filePicker.pickFile();
      if (file == null) return;
      final prepared = await widget.importer.prepare(file.bytes);
      setState(() {
        _prepared = prepared;
        _fileName = file.name;
        _enteredDate = null;
      });
    } on GpxImportException catch (e) {
      setState(() {
        _prepared = null;
        _fileName = null;
        _error = _withExisting(e);
      });
    } on Exception {
      setState(() {
        _prepared = null;
        _error = "MOROW couldn't open that file. Please try again.";
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickDate() async {
    final today = widget.today ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _enteredDate ?? today,
      firstDate: widget.firstDate ?? DateTime(1990),
      lastDate: today,
      helpText: 'When did you walk it?',
    );
    if (picked != null) setState(() => _enteredDate = picked);
  }

  Future<void> _import() async {
    final prepared = _prepared;
    if (prepared == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final walk = await widget.importer.importWalk(
        prepared,
        activityType: _activityType,
        enteredDate: _enteredDate,
      );
      if (mounted) Navigator.of(context).pop(walk);
    } on GpxImportException catch (e) {
      setState(() => _error = _withExisting(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _withExisting(GpxImportException e) {
    final existing = e.existingWalk;
    if (existing == null) return e.message;
    return '${e.message}\nThe walk already in MOROW: ${walkTitle(existing)}.';
  }

  bool get _canImport =>
      !_busy &&
      _prepared != null &&
      (_prepared!.hasTimes || _enteredDate != null);

  @override
  Widget build(BuildContext context) {
    final prepared = _prepared;
    return Scaffold(
      appBar: AppBar(title: const Text('Import a walk (GPX file)')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (prepared == null) ...[
            const Text(
              'Bring in a walk you recorded with another app. Choose a GPX '
              'file saved on this phone. MOROW marks the paths you walked and '
              "tells MOROW's server, as it does for walks you record. "
              'Imported walks are not uploaded to OpenStreetMap.',
            ),
            const SizedBox(height: 16),
          ] else
            _Preview(
              prepared: prepared,
              fileName: _fileName,
              enteredDate: _enteredDate,
              onPickDate: _busy ? null : _pickDate,
            ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              key: const Key('gpx_import_error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 8),
          ],
          if (prepared != null) ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<ActivityType>(
              initialValue: _activityType,
              decoration: const InputDecoration(labelText: 'Activity'),
              items: [
                for (final type in ActivityType.values)
                  DropdownMenuItem(value: type, child: Text(type.displayName)),
              ],
              onChanged: _busy
                  ? null
                  : (type) {
                      if (type != null) setState(() => _activityType = type);
                    },
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _canImport ? _import : null,
              icon: const Icon(Icons.download_done),
              label: const Text('Import'),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(
            onPressed: _busy ? null : _pickFile,
            icon: const Icon(Icons.folder_open),
            label: Text(
              prepared == null
                  ? 'Choose a GPX file'
                  : 'Choose a different file',
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: 16),
            const Center(child: CircularProgressIndicator()),
          ],
        ],
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({
    required this.prepared,
    required this.fileName,
    required this.enteredDate,
    required this.onPickDate,
  });

  final PreparedImport prepared;
  final String? fileName;
  final DateTime? enteredDate;
  final VoidCallback? onPickDate;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final points = prepared.gpx.points.map((p) => p.position).toList();
    // The walk as it would be saved, for distance and times. Its date is a
    // placeholder until the user enters one.
    final walk = buildImportedWalk(
      id: 'preview',
      gpx: prepared.gpx,
      fingerprint: prepared.fingerprint,
      activityType: ActivityType.walker,
      enteredDate: enteredDate ?? DateTime(2000),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (fileName != null) Text(fileName!, style: textTheme.titleMedium),
        if (prepared.gpx.name != null)
          Text(
            prepared.gpx.name!,
            style: textTheme.bodyMedium?.copyWith(color: scheme.outline),
          ),
        const SizedBox(height: 12),
        if (points.length >= 2)
          SizedBox(
            height: 200,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: FlutterMap(
                options: MapOptions(
                  initialCameraFit: CameraFit.coordinates(
                    coordinates: points,
                    padding: const EdgeInsets.all(24),
                  ),
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.none,
                  ),
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'org.morow.morow',
                  ),
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: points,
                        color: const Color(0xFF1A73E8),
                        strokeWidth: 4,
                      ),
                    ],
                  ),
                  const RichAttributionWidget(
                    alignment: AttributionAlignment.bottomLeft,
                    attributions: [
                      TextSourceAttribution('© OpenStreetMap contributors'),
                    ],
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
        if (prepared.hasTimes) ...[
          _Row('Date', formatWalkDay(walk.startedAt)),
          _Row('Start time', formatWalkTime(walk.startedAt)),
          _Row('Duration', formatWalkDuration(walk.duration)),
        ] else ...[
          Text(
            'This file has no date. When did you walk it?',
            style: textTheme.bodyLarge,
          ),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            key: const Key('gpx_import_pick_date'),
            onPressed: onPickDate,
            icon: const Icon(Icons.calendar_today),
            label: Text(
              enteredDate == null
                  ? 'Choose the date'
                  : formatWalkDay(enteredDate!),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'The walk will be labelled "Imported, date entered by you". '
            'Start time and duration will be left blank.',
            style: textTheme.bodySmall?.copyWith(color: scheme.outline),
          ),
          const SizedBox(height: 12),
        ],
        _Row('Distance', formatWalkDistance(walk.distanceMetres)),
        _Row('Points', '${points.length}'),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        SizedBox(width: 100, child: Text(label)),
        Expanded(child: Text(value)),
      ],
    ),
  );
}
