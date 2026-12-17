// lib/core/reports/content_report_service.dart
//
// Sends a "Report a problem" report. Online it goes straight to the
// submit_content_report RPC; if that fails for a network reason the report
// rides the outbox (event type 'content_report') and is retried on resume
// and after sign-in like everything else, so a report made on a train is
// never lost. The server returns the same ticket for a repeat, so a retry
// can never file a report twice.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../ops/ops_log.dart';
import '../sync/sync_engine.dart';
import 'content_report.dart';

/// What happened to a report. See [DeliveryOutcome].
typedef ReportDelivery = DeliveryOutcome;

class ContentReportService {
  ContentReportService(this._sync, {Future<String?> Function()? appVersion})
      : _appVersion = appVersion ?? OpsLog.appVersion;

  final SyncEngine _sync;
  final Future<String?> Function() _appVersion;

  bool get canSend => _sync.isActive;

  Future<ReportDelivery> submit({
    required ContentReportTarget target,
    required ReportReason reason,
    String? note,
  }) async {
    final trimmed = note?.trim() ?? '';
    final payload = <String, Object?>{
      'content_type': target.type.wire,
      'content_id': target.id,
      'reason': reason.wire,
      'note': trimmed.isEmpty
          ? null
          : (trimmed.length > kReportNoteMax
              ? trimmed.substring(0, kReportNoteMax)
              : trimmed),
      'content_version': target.version,
      'surface': target.surface,
      'app_version': await _appVersion(),
    };
    return _sync.reportContent(payload);
  }
}

final contentReportServiceProvider = Provider<ContentReportService>(
  (ref) => ContentReportService(ref.watch(syncEngineProvider)),
);
