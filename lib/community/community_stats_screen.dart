import 'package:flutter/material.dart';
import 'package:morow/community/community_stats_service.dart';

const _activities = <String, (IconData, String)>{
  'walking': (Icons.directions_walk, 'Walking'),
  'cycling': (Icons.directions_bike, 'Cycling'),
  'horse_riding': (Icons.sports_motorsports, 'Horse riding'),
  'driving': (Icons.directions_car, 'Driving'),
};

class CommunityStatsScreen extends StatefulWidget {
  const CommunityStatsScreen({super.key, CommunityStatsService? service})
    : _service = service ?? const _DefaultService();

  final CommunityStatsService _service;

  @override
  State<CommunityStatsScreen> createState() => _CommunityStatsScreenState();
}

class _DefaultService implements CommunityStatsService {
  const _DefaultService();

  @override
  Future<CommunityStats?> fetchStats(String period) =>
      CommunityStatsService().fetchStats(period);
}

class _CommunityStatsScreenState extends State<CommunityStatsScreen> {
  late DateTime _month;
  late Future<CommunityStats?> _statsFuture;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    _statsFuture = _fetch();
  }

  Future<CommunityStats?> _fetch() =>
      widget._service.fetchStats(_periodLabel(_month));

  String _periodLabel(DateTime month) =>
      '${month.year}-${month.month.toString().padLeft(2, '0')}';

  void _prevMonth() {
    setState(() {
      _month = DateTime(_month.year, _month.month - 1);
      _statsFuture = _fetch();
    });
  }

  void _nextMonth() {
    final now = DateTime.now();
    final next = DateTime(_month.year, _month.month + 1);
    if (next.isAfter(DateTime(now.year, now.month))) return;
    setState(() {
      _month = next;
      _statsFuture = _fetch();
    });
  }

  bool get _isCurrentMonth {
    final now = DateTime.now();
    return _month.year == now.year && _month.month == now.month;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Community stats')),
      body: Column(
        children: [
          _MonthPicker(
            label: _periodLabel(_month),
            onPrev: _prevMonth,
            onNext: _isCurrentMonth ? null : _nextMonth,
          ),
          Expanded(
            child: FutureBuilder<CommunityStats?>(
              future: _statsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final stats = snapshot.data;
                if (stats == null) return const _ErrorState();
                return _StatsBody(stats: stats);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthPicker extends StatelessWidget {
  const _MonthPicker({
    required this.label,
    required this.onPrev,
    required this.onNext,
  });

  final String label;
  final VoidCallback onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            tooltip: 'Previous month',
            onPressed: onPrev,
          ),
          SizedBox(
            width: 100,
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            tooltip: 'Next month',
            onPressed: onNext,
          ),
        ],
      ),
    );
  }
}

class _StatsBody extends StatelessWidget {
  const _StatsBody({required this.stats});

  final CommunityStats stats;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      children: [
        _SummaryCard(stats: stats),
        if (stats.byActivity.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'By activity',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          for (final entry in stats.byActivity.entries)
            _ActivityRow(activity: entry.key, actStats: entry.value),
        ],
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.stats});

  final CommunityStats stats;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            _StatRow(
              // counts every activity type, not just walks (see By activity)
              icon: Icons.route,
              label: 'Total activities',
              value: stats.totalWalks.toString(),
            ),
            _StatRow(
              icon: Icons.straighten,
              label: 'Total distance',
              value: '${stats.totalKm.toStringAsFixed(1)} km',
            ),
            _StatRow(
              icon: Icons.explore,
              label: 'New paths first walked',
              value: stats.newPathsFirstWalked.toString(),
            ),
            _StatRow(
              icon: Icons.people,
              label: 'Active users',
              value: stats.activeUsers.toString(),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 20, color: scheme.primary),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.activity, required this.actStats});

  final String activity;
  final ActivityStats actStats;

  @override
  Widget build(BuildContext context) {
    final (icon, label) = _activities[activity] ?? (Icons.route, activity);
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text('${actStats.km.toStringAsFixed(1)} km'),
          Text(
            '${actStats.users} ${actStats.users == 1 ? 'user' : 'users'}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.outline,
            ),
          ),
        ],
      ),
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
            'Could not load community stats.',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 4),
          Text(
            'Check your connection and try again.',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: scheme.outline),
          ),
        ],
      ),
    );
  }
}
