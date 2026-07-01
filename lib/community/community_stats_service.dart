import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

const _requestTimeout = Duration(seconds: 10);

class ActivityStats {
  const ActivityStats({required this.km, required this.users});

  final double km;
  final int users;
}

class CommunityStats {
  const CommunityStats({
    required this.period,
    required this.totalWalks,
    required this.totalKm,
    required this.newPathsFirstWalked,
    required this.activeUsers,
    required this.byActivity,
  });

  factory CommunityStats.fromJson(Map<String, dynamic> json) {
    final raw = (json['by_activity'] as Map<String, dynamic>?) ?? {};
    final byActivity = raw.map((k, v) {
      final entry = v as Map<String, dynamic>;
      return MapEntry(
        k,
        ActivityStats(
          km: (entry['km'] as num).toDouble(),
          users: entry['users'] as int,
        ),
      );
    });
    return CommunityStats(
      period: json['period'] as String,
      totalWalks: json['total_walks'] as int,
      totalKm: (json['total_km'] as num).toDouble(),
      newPathsFirstWalked: json['new_paths_first_walked'] as int,
      activeUsers: json['active_users'] as int,
      byActivity: byActivity,
    );
  }

  final String period;
  final int totalWalks;
  final double totalKm;
  final int newPathsFirstWalked;
  final int activeUsers;
  final Map<String, ActivityStats> byActivity;
}

class CommunityStatsService {
  CommunityStatsService({http.Client? client, String? baseUrl})
    : _client = client ?? http.Client(),
      _baseUrl =
          baseUrl ??
          const String.fromEnvironment(
            'MOROW_API_BASE_URL',
            defaultValue: 'http://10.0.2.2:8000',
          );

  final http.Client _client;
  final String _baseUrl;

  Future<CommunityStats?> fetchStats(String period) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/v1/stats').replace(
        queryParameters: {'period': period},
      );
      final response = await _client.get(uri).timeout(_requestTimeout);
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return CommunityStats.fromJson(body);
    } on Exception {
      return null;
    }
  }
}
