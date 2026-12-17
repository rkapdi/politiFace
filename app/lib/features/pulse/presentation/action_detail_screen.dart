// lib/features/pulse/presentation/action_detail_screen.dart
//
// A White House presidential action from the fast lane (a proclamation,
// a memorandum, an order not yet in the Federal Register), shown in the
// app's own reader with its full text and an "In short" digest.
// Reached two ways: an in-app tap on a Washington feed row (args via
// extra), or a notification tap deep link carrying query parameters
// (/pulse/action?t=...&u=...&k=...&d=...). Cited to whitehouse.gov; the
// provenance line is honest that Federal Register publication follows.

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/reports/content_report.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/report_problem_button.dart';
import '../data/pulse_live_service.dart';
import '../domain/order_document.dart';
import 'order_reader_screen.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Aug 28, 2026" from an ISO date or timestamp; the raw text when it is
/// not one. Reads the calendar day as written, with no time zone shift.
String _readableDay(String iso) {
  final day = iso.length >= 10 ? iso.substring(0, 10) : iso;
  final d = DateTime.tryParse(day);
  return d == null ? day : '${_months[d.month - 1]} ${d.day}, ${d.year}';
}

class ActionDetailArgs {
  const ActionDetailArgs({
    required this.title,
    required this.url,
    required this.kind,
    required this.date,
    this.detail,
  });

  factory ActionDetailArgs.fromQuery(Map<String, String> q) => ActionDetailArgs(
        title: q['t'] ?? '',
        url: q['u'] ?? '',
        kind: q['k'] ?? 'presidential_action',
        date: q['d'] ?? '',
        detail: (q['x'] ?? '').isEmpty ? null : q['x'],
      );

  final String title;
  final String url;
  final String kind; // executive_order | proclamation | memorandum | ...
  final String date; // ISO date or timestamp

  /// A breaking desk item's sentence or two of context, when it has one.
  final String? detail;

  String get kindLabel => switch (kind) {
        'executive_order' => 'Executive order',
        'proclamation' => 'Proclamation',
        'memorandum' => 'Presidential memorandum',
        _ when isPersonEventKind(kind) => personEventLabel(kind),
        _ => 'Presidential action',
      };
}

class ActionDetailScreen extends StatelessWidget {
  const ActionDetailScreen({required this.args, super.key});

  final ActionDetailArgs args;

  @override
  Widget build(BuildContext context) {
    final day = _readableDay(args.date);
    // A confirmation or an impeachment vote is a fact on a record, not a
    // document to read: it gets its own short screen.
    if (isPersonEventKind(args.kind) && !hasReadableText(args.url)) {
      return _PersonEventScreen(args: args, day: day);
    }
    final nomination = args.kind == 'nomination';
    return OfficialTextReader(
      screenTitle: nomination ? 'Nominations' : 'Presidential action',
      pillLabel: args.kindLabel,
      title: args.title,
      url: args.url,
      byline: day.isEmpty ? '' : 'Announced $day',
      reportTarget: _reportTarget(args, 'action_detail'),
      sourceNote: nomination
          ? 'Source: The White House. The Senate decides whether to '
              'confirm each nominee.'
          : 'Source: The White House. The Federal Register publishes the '
              'official numbered text a few days after signing; this item '
              'updates automatically once that happens.',
    );
  }
}

/// A Pulse story is reported by its link, the one stable id it carries.
ContentReportTarget _reportTarget(ActionDetailArgs args, String surface) =>
    ContentReportTarget(
      type: ReportContentType.pulseStory,
      id: args.url.isEmpty ? args.title : args.url,
      surface: surface,
      version: args.date.isEmpty ? null : args.date,
    );

/// What a people event means, in a sentence or two of plain civics. Kept
/// factual: it explains the process, never the politics.
String? _whatItMeans(String kind) => switch (kind) {
      'confirmed' =>
        'The President nominates people for senior posts and the Senate '
            'votes on them. A majority vote confirms a nominee, who can '
            'then take office.',
      'rejected' =>
        'A nominee needs a majority of the Senate. This one did not get '
            'it and cannot take the office.',
      'withdrawn' =>
        'The President can withdraw a nomination at any time before the '
            'Senate votes on it.',
      'impeached' =>
        'Impeachment is the House formally accusing an official, by a '
            'majority vote. It does not remove them. The Senate then '
            'holds a trial, and removal takes two thirds of the Senate.',
      'impeachment_tabled' =>
        'To table a resolution is to set it aside without voting on the '
            'resolution itself. The official has not been impeached.',
      'impeachment_introduced' =>
        'Any member of the House can introduce an impeachment resolution, '
            'and most are never voted on. The official has not been '
            'impeached.',
      'removed' =>
        'The President can remove most senior officials in the executive '
            'branch at any time. Judges, and members of some independent '
            'boards, have more protection.',
      'resigned' =>
        'An official can resign at any time. The post is then vacant, or '
            'held by an acting official, until a replacement is named. '
            'Many posts also need the Senate to confirm the replacement.',
      'appointed' =>
        'Some posts are filled by the President alone. Many senior ones '
            'also need the Senate to confirm the person, and until then '
            'they may serve in an acting role.',
      'died' =>
        'The post is vacant until a successor is named. Many posts also '
            'need the Senate to confirm the replacement.',
      _ => null,
    };

class _PersonEventScreen extends StatelessWidget {
  const _PersonEventScreen({required this.args, required this.day});

  final ActionDetailArgs args;
  final String day;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final uri = Uri.tryParse(args.url);
    // An editor's report cites a source; everything else is a record.
    final reported = isDeskEventKind(args.kind);
    final meaning = _whatItMeans(args.kind);
    final detail = args.detail;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Washington'),
        actions: [
          ReportProblemButton(target: _reportTarget(args, 'person_event')),
          const SizedBox(width: PfSpace.sm),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          PfSpace.page,
          PfSpace.sm,
          PfSpace.page,
          PfSpace.xxl,
        ),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: PfPill(
              label: args.kindLabel,
              icon: Icons.account_balance_rounded,
              onPanel: false,
            ),
          ),
          const SizedBox(height: PfSpace.md),
          Semantics(
            header: true,
            child: Text(args.title, style: theme.textTheme.headlineMedium),
          ),
          if (day.isNotEmpty) ...[
            const SizedBox(height: PfSpace.sm),
            Text(
              reported ? 'Reported $day' : 'Recorded $day',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: c.ink2,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (detail != null && detail.isNotEmpty) ...[
            const SizedBox(height: PfSpace.lg),
            Text(
              detail,
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
            ),
          ],
          const SizedBox(height: PfSpace.xl),
          if (meaning != null) ...[
            PfPanel(
              color: c.accentSoft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('What this means', style: theme.textTheme.titleLarge),
                  const SizedBox(height: PfSpace.sm),
                  Text(
                    meaning,
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
                  ),
                ],
              ),
            ),
            const SizedBox(height: PfSpace.xl),
          ],
          if (uri != null && args.url.isNotEmpty)
            PfButton(
              label: reported ? 'See the source' : 'See the official record',
              trailingIcon: Icons.open_in_new_rounded,
              onPressed: () =>
                  launchUrl(uri, mode: LaunchMode.externalApplication),
            ),
          const SizedBox(height: PfSpace.lg),
          Text(
            reported
                ? 'Reported by Politiface from ${pfSourceHost(args.url)}, '
                    'and checked against a second source or an official '
                    'statement. It is not yet in an official record.'
                : 'Source: congress.gov. Read from the official record, not '
                    'from news reports.',
            style: theme.textTheme.labelSmall,
          ),
        ],
      ),
    );
  }
}
