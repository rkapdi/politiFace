// lib/core/reports/content_report.dart
//
// "Report a problem": what a student can flag and why. The wire values
// match public.content_reports (migration 20261217000100); the labels are
// what the student reads in the sheet.
//
// A report carries no personal data beyond the account it is sent from:
// which item, where it was seen, a reason, an optional note.

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../features/fcle/domain/fcle_question.dart';
import '../../features/fcle/domain/server_ids.dart';

/// What kind of thing is being reported. [wire] is the database value.
enum ReportContentType {
  question('question'),
  explanation('explanation'),
  pulseStory('pulse_story'),
  executiveOrder('executive_order'),
  bill('bill'),
  member('member'),
  vocabulary('vocabulary'),
  dailyFive('daily_five'),
  duelCard('duel_card'),
  other('other');

  const ReportContentType(this.wire);

  final String wire;
}

/// Why it is wrong, in the order the sheet lists them.
enum ReportReason {
  wrongFact('wrong_fact', 'Wrong fact'),
  outdated('outdated', 'Out of date'),
  wrongAnswer('wrong_answer', 'Wrong answer marked correct'),
  sourceMismatch('source_mismatch', 'Source does not back it up'),
  unclear('unclear', 'Typo or unclear'),
  oneSided('one_sided', 'Seems one-sided'),
  other('other', 'Something else');

  const ReportReason(this.wire, this.label);

  final String wire;
  final String label;
}

/// The longest note the server accepts.
const kReportNoteMax = 500;

/// One reportable item as a screen shows it.
class ContentReportTarget {
  const ContentReportTarget({
    required this.type,
    required this.id,
    required this.surface,
    this.version,
  });

  /// An exam question (and its explanation) wherever it appears. The id is
  /// the server's question id, so a report lines up with the question bank
  /// and Today's 5 can skip a question while it is being checked.
  factory ContentReportTarget.question(
    FcleQuestion q, {
    required String surface,
    ReportContentType type = ReportContentType.question,
  }) =>
      ContentReportTarget(
        type: type,
        id: serverIdOfQuestion(q),
        surface: surface,
        version: questionVersion(q),
      );

  final ReportContentType type;

  /// Stable id of the item: a server uuid, a bill number, a term id.
  final String id;

  /// The screen it was reported from, for triage ("practice", "bill").
  final String surface;

  /// Whatever pins the exact text shown (a short hash, a date, a link).
  final String? version;
}

/// The server's id for a question: questions assembled by the server keep
/// it after a "server:" prefix; bundled ones map deterministically.
String serverIdOfQuestion(FcleQuestion q) => q.id.startsWith('server:')
    ? q.id.substring('server:'.length)
    : serverUuidForQuestion(q.id);

/// A short hash of what the student saw: the stem, the options, the key and
/// the explanation. Lets an editor tell whether a report was about the text
/// that is live now or an older one.
String questionVersion(FcleQuestion q) => contentHash([
      q.stem,
      for (final o in q.options) '${o.key}:${o.text}',
      q.answerKey,
      q.explanation,
    ]);

String contentHash(List<String> parts) =>
    sha256.convert(utf8.encode(parts.join('\u0000'))).toString().substring(0, 12);
