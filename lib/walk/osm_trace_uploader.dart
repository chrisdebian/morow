import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:morow/auth/osm_auth_service.dart';
import 'package:morow/walk/gpx_exporter.dart';
import 'package:morow/walk/walk.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Diagnostic record of a single `uploadTrace` attempt: how long the network
/// call actually took, and what it returned. Written to disk (not just
/// `debugPrint`) because logcat's ring buffer has repeatedly rotated past a
/// suspected duplicate-upload incident by the time anyone next checks the
/// device — see roadmap 2026-08-12 field finding. An unusually long
/// [durationMs] on a `success` entry is the signal to look for: it's
/// consistent with a transport-layer retry underneath `http.Client` that the
/// app's own single `send()` call has no visibility into.
class UploadDiagnostic {
  const UploadDiagnostic({
    required this.walkId,
    required this.timestamp,
    required this.durationMs,
    required this.outcome,
    required this.trigger,
  });

  factory UploadDiagnostic.fromJson(Map<String, dynamic> json) =>
      UploadDiagnostic(
        walkId: json['walkId'] as String,
        timestamp: DateTime.parse(json['timestamp'] as String),
        durationMs: json['durationMs'] as int,
        outcome: json['outcome'] as String,
        // Entries written before this field existed (pre-2026-09-19) have no
        // 'trigger' key — label them rather than crash reading old logs.
        trigger: json['trigger'] as String? ?? 'unknown',
      );

  final String walkId;
  final DateTime timestamp;
  final int durationMs;

  /// One of `success`, `http_error`, `unparseable`, `network_exception`; or,
  /// when nothing was sent, `already_on_osm` (an earlier attempt had arrived
  /// after all) or `check_failed` (couldn't find out whether one had).
  final String outcome;

  /// Which code path called `uploadTrace()`: one of `cold_start`,
  /// `app_resumed`, `drive_stop`, `manual_retry`, or `unknown` for entries
  /// written before this field existed. Exists specifically so a sixth
  /// duplicate-upload recurrence (roadmap, found 2026-09-19) is
  /// self-diagnosing from this screen alone — no live adb/logcat capture
  /// needed to see which two trigger paths raced.
  final String trigger;

  Map<String, dynamic> toJson() => {
    'walkId': walkId,
    'timestamp': timestamp.toIso8601String(),
    'durationMs': durationMs,
    'outcome': outcome,
    'trigger': trigger,
  };
}

const _diagnosticsPrefsKey = 'upload_diagnostics_log';
const _diagnosticsMaxEntries = 20;

Future<void> _recordUploadDiagnostic(UploadDiagnostic entry) async {
  final prefs = await SharedPreferences.getInstance();
  final existing = prefs.getStringList(_diagnosticsPrefsKey) ?? [];
  final updated = [...existing, jsonEncode(entry.toJson())];
  final trimmed = updated.length > _diagnosticsMaxEntries
      ? updated.sublist(updated.length - _diagnosticsMaxEntries)
      : updated;
  await prefs.setStringList(_diagnosticsPrefsKey, trimmed);
}

/// Reads back the diagnostic log written by [_recordUploadDiagnostic], most
/// recent last. Exposed for tests and for pulling evidence off a real
/// device via `run-as ... cat shared_prefs/*.xml` without needing a live
/// logcat session.
Future<List<UploadDiagnostic>> readUploadDiagnostics() async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getStringList(_diagnosticsPrefsKey) ?? [];
  return raw
      .map(
        (s) => UploadDiagnostic.fromJson(jsonDecode(s) as Map<String, dynamic>),
      )
      .toList();
}

/// The OSM trace tag that marks an upload as [walkId]'s, so a trace found on
/// OSM later can be matched to its walk for certain. Needed when OSM saved an
/// upload but the phone never heard back (seventh duplicate-upload
/// recurrence, roadmap 2026-11-30). OSM tags must be URL-safe; walk IDs are
/// UUIDs (letters, digits and hyphens).
String osmWalkTag(String walkId) => 'morow-walk-$walkId';

/// What looking for a walk among the person's traces on OSM found. If
/// `listRead` is false, OSM couldn't be asked, and the walk may be there.
typedef TraceSearch = ({bool listRead, int? traceId});

/// Uploads [walk] unless an earlier attempt already reached OSM. Returns its
/// trace ID there, or null if it should be tried again later.
///
/// [status] must be the walk's status as saved now, before this attempt
/// changes it. Anything but `pending` means an earlier attempt was made and
/// the phone never learned that it worked. OSM may still have saved it (weak
/// signal lost the answer, or the app was killed), so look there before
/// sending it again: the seventh duplicate-upload recurrence, 2026-11-30.
Future<int?> uploadUnlessOnOsm(
  OsmTraceUploader uploader,
  Walk walk, {
  required UploadStatus? status,
  required String trigger,
}) async {
  if (status != UploadStatus.pending) {
    final search = await uploader.findTrace(walk, trigger: trigger);
    if (!search.listRead) return null;
    if (search.traceId != null) return search.traceId;
  }
  return uploader.uploadTrace(walk, trigger: trigger);
}

abstract interface class OsmTraceUploader {
  /// Looks for [walk] among the signed-in person's traces on OSM, by its
  /// [osmWalkTag].
  Future<TraceSearch> findTrace(Walk walk, {required String trigger});

  /// Uploads the walk trace to OSM. Returns the trace ID OSM's API assigns
  /// it on success (its plain-text response body for `gpx/create`), or null
  /// on failure. The ID is proof of a successful upload, independent of
  /// whether the caller's own status bookkeeping for it completes — see
  /// `WalkRepository.markUploaded`.
  Future<int?> uploadTrace(Walk walk, {required String trigger});
}

class OsmApiTraceUploader implements OsmTraceUploader {
  OsmApiTraceUploader({required this.authService, http.Client? client})
    : _client = client ?? http.Client();

  static const _url = 'https://api.openstreetmap.org/api/0.6/gpx/create';
  static const _listUrl =
      'https://api.openstreetmap.org/api/0.6/user/gpx_files.json';

  /// Other walks wait behind this one, so don't wait long on a weak signal.
  static const _listTimeout = Duration(seconds: 30);

  final OsmAuthService authService;
  final http.Client _client;

  @override
  Future<TraceSearch> findTrace(Walk walk, {required String trigger}) async {
    // Too short to have ever been sent (see uploadTrace).
    if (walk.points.length < 2) return (listRead: true, traceId: null);

    final stopwatch = Stopwatch()..start();
    TraceSearch search;
    try {
      search = await _searchTraces(osmWalkTag(walk.id)).timeout(_listTimeout);
    } on Exception catch (e) {
      debugPrint('OsmApiTraceUploader: trace list not read: $e');
      search = (listRead: false, traceId: null);
    }
    stopwatch.stop();

    if (!search.listRead || search.traceId != null) {
      unawaited(
        _recordUploadDiagnostic(
          UploadDiagnostic(
            walkId: walk.id,
            timestamp: DateTime.now().toUtc(),
            durationMs: stopwatch.elapsedMilliseconds,
            outcome: search.listRead ? 'already_on_osm' : 'check_failed',
            trigger: trigger,
          ),
        ),
      );
    }
    return search;
  }

  Future<TraceSearch> _searchTraces(String tag) async {
    const unread = (listRead: false, traceId: null);
    final token = await authService.accessToken;
    if (token == null) return unread;

    final request = http.Request('GET', Uri.parse(_listUrl))
      ..headers['Authorization'] = 'Bearer $token';
    final response = await _client.send(request);
    final body = await response.stream.bytesToString();
    if (response.statusCode != 200) {
      debugPrint(
        'OsmApiTraceUploader: trace list, OSM answered ${response.statusCode}',
      );
      return unread;
    }

    // Anything unexpected counts as unread: taking it for "not there" would
    // upload the walk twice.
    final json = jsonDecode(body);
    if (json is! Map<String, dynamic>) return unread;
    final traces = json['traces'];
    if (traces is! List) return unread;
    for (final trace in traces) {
      if (trace is! Map<String, dynamic>) return unread;
      final id = trace['id'];
      final tags = trace['tags'];
      if (id is! int || tags is! List) return unread;
      if (tags.contains(tag)) return (listRead: true, traceId: id);
    }
    return (listRead: true, traceId: null);
  }

  @override
  Future<int?> uploadTrace(Walk walk, {required String trigger}) async {
    if (walk.points.length < 2) return null;

    final token = await authService.accessToken;
    if (token == null) return null;

    final request = http.MultipartRequest('POST', Uri.parse(_url))
      ..headers['Authorization'] = 'Bearer $token'
      ..fields['description'] = _description(walk)
      ..fields['visibility'] = 'trackable'
      ..fields['tags'] =
          'morow,${walk.activityType.prefsValue},${osmWalkTag(walk.id)}'
      ..files.add(
        http.MultipartFile.fromString(
          'file',
          walkToGpx(walk),
          filename: 'trace.gpx',
        ),
      );

    final stopwatch = Stopwatch()..start();
    try {
      final response = await _client.send(request);
      final body = await response.stream.bytesToString();
      stopwatch.stop();

      if (response.statusCode != 200) {
        unawaited(
          _recordUploadDiagnostic(
            UploadDiagnostic(
              walkId: walk.id,
              timestamp: DateTime.now().toUtc(),
              durationMs: stopwatch.elapsedMilliseconds,
              outcome: 'http_error',
              trigger: trigger,
            ),
          ),
        );
        return null;
      }

      // OSM's gpx/create returns the new trace's numeric ID as the entire
      // plain-text response body on success. Parse failure here would mean
      // OSM changed that contract — treat as upload-succeeded-but-unproven
      // rather than silently claiming an ID we don't actually have.
      final traceId = int.tryParse(body.trim());
      if (traceId == null) {
        debugPrint(
          'OsmApiTraceUploader: 200 response but unparseable trace ID '
          'body: "$body"',
        );
      }
      unawaited(
        _recordUploadDiagnostic(
          UploadDiagnostic(
            walkId: walk.id,
            timestamp: DateTime.now().toUtc(),
            durationMs: stopwatch.elapsedMilliseconds,
            outcome: traceId == null ? 'unparseable' : 'success',
            trigger: trigger,
          ),
        ),
      );
      return traceId;
    } on Exception catch (_) {
      stopwatch.stop();
      unawaited(
        _recordUploadDiagnostic(
          UploadDiagnostic(
            walkId: walk.id,
            timestamp: DateTime.now().toUtc(),
            durationMs: stopwatch.elapsedMilliseconds,
            outcome: 'network_exception',
            trigger: trigger,
          ),
        ),
      );
      return null; // Network failure — walk is already persisted locally.
    }
  }

  static String _description(Walk walk) {
    final d = walk.startedAt.toLocal();
    final month = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    final verb = walk.activityType.recordingVerb;
    return 'MOROW $verb ${d.year}-$month-$day';
  }
}
