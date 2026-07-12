import 'package:flutter/material.dart';
import 'package:morow/councildata/council_open_data_service.dart';

/// Shows which UK councils have released their Rights of Way data under an
/// OSM-compatible open licence — the same data that determines why some
/// areas of the map show more detail than others.
class CouncilOpenDataScreen extends StatefulWidget {
  const CouncilOpenDataScreen({super.key, CouncilOpenDataService? service})
    : _service = service ?? const _DefaultService();

  final CouncilOpenDataService _service;

  @override
  State<CouncilOpenDataScreen> createState() => _CouncilOpenDataScreenState();
}

class _DefaultService implements CouncilOpenDataService {
  const _DefaultService();

  @override
  Future<List<CouncilOpenDataEntry>> fetchEntries() =>
      CouncilOpenDataService().fetchEntries();
}

class _CouncilOpenDataScreenState extends State<CouncilOpenDataScreen> {
  late Future<List<CouncilOpenDataEntry>> _entriesFuture;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _entriesFuture = widget._service.fetchEntries();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Council data licensing')),
      body: FutureBuilder<List<CouncilOpenDataEntry>>(
        future: _entriesFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final entries = snapshot.data;
          if (entries == null || entries.isEmpty) {
            return const _ErrorState();
          }
          return _CouncilList(
            entries: entries,
            query: _query,
            onQueryChanged: (q) => setState(() => _query = q),
          );
        },
      ),
    );
  }
}

class _CouncilList extends StatelessWidget {
  const _CouncilList({
    required this.entries,
    required this.query,
    required this.onQueryChanged,
  });

  final List<CouncilOpenDataEntry> entries;
  final String query;
  final ValueChanged<String> onQueryChanged;

  @override
  Widget build(BuildContext context) {
    final openCount = entries.where((e) => e.isOpen).length;
    final filtered = query.isEmpty
        ? entries
        : entries
              .where(
                (e) => e.name.toLowerCase().contains(query.toLowerCase()),
              )
              .toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'MOROW uses OpenStreetMap for all rights of way data. Some '
            'councils have also released their own official records under '
            "an open licence — where they haven't, an area may show less "
            'detail even where paths exist, not because MOROW failed to '
            'find them.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.outline,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(
            '$openCount of ${entries.length} authorities open',
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            key: const Key('council_search_field'),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search councils',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: onQueryChanged,
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No councils match your search.'))
              : ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (context, index) =>
                      _CouncilRow(entry: filtered[index]),
                ),
        ),
      ],
    );
  }
}

class _CouncilRow extends StatelessWidget {
  const _CouncilRow({required this.entry});

  final CouncilOpenDataEntry entry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(
        entry.isOpen ? Icons.check_circle : Icons.radio_button_unchecked,
        color: entry.isOpen ? Colors.green : scheme.outlineVariant,
      ),
      title: Text(entry.name),
      subtitle: Text(entry.statusNote),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_off, size: 64, color: scheme.outlineVariant),
          const SizedBox(height: 16),
          Text(
            'Could not load council data.',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ],
      ),
    );
  }
}
