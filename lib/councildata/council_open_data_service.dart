import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

/// Open-licence status for a single Surveying Authority's PRoW data.
///
/// Sourced from the council open-data tracker maintained alongside the
/// separate PRoW Open Data project (see the roadmap for full detail on how
/// each status is confirmed). Bundled as a static asset and refreshed
/// periodically at release time — not fetched live.
class CouncilOpenDataEntry {
  const CouncilOpenDataEntry({
    required this.name,
    required this.type,
    required this.isOpen,
    required this.statusNote,
  });

  factory CouncilOpenDataEntry.fromJson(Map<String, dynamic> json) =>
      CouncilOpenDataEntry(
        name: json['name'] as String,
        type: json['type'] as String,
        isOpen: json['isOpen'] as bool,
        statusNote: json['statusNote'] as String,
      );

  final String name;
  final String type;
  final bool isOpen;
  final String statusNote;
}

class CouncilOpenDataService {
  CouncilOpenDataService({AssetBundle? bundle})
    : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;

  Future<List<CouncilOpenDataEntry>> fetchEntries() async {
    final raw = await _bundle.loadString('assets/council_open_data.json');
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .map((e) => CouncilOpenDataEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
