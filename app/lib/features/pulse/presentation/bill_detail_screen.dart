// lib/features/pulse/presentation/bill_detail_screen.dart
//
// One bill (or enacted law), interpreted by nobody: the CRS summary with
// explicit attribution, the latest congress.gov action verbatim, and the
// link to the official record. Atlas vocabulary terms in the text are
// tappable and open the existing cited definitions. Politiface adds no
// commentary, verdicts, or derived judgments anywhere on this screen.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/reports/content_report.dart';
import '../../atlas/data/atlas_reference_loader.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/report_problem_button.dart';
import '../data/pulse_live_service.dart';
import 'vocab_rich_text.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Oct 22, 2026" from an ISO date; the raw text when it is not one.
String _readableDay(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : '${_months[d.month - 1]} ${d.day}, ${d.year}';
}

/// Typed navigation payload for `/pulse/bill`, passed via GoRouter
/// `state.extra` (the same pattern as `/fcle/result` with `MockResult`).
class BillDetailArgs {
  const BillDetailArgs({
    required this.bill,
    required this.title,
    required this.action,
    required this.actionDate,
    required this.url,
    this.congress,
    this.originDetail,
    this.summary,
    this.summaryVersion,
    this.summaryDate,
    this.summaryTruncated = false,
  });

  final String bill; // e.g. HR 8121
  final int? congress; // enables the live summary fetch when bundled
  final String title;
  final String action; // congress.gov latest-action text, verbatim
  final String actionDate;
  final String url; // the official congress.gov record
  final String? originDetail; // law rows: "Became Public Law 119-100"
  final String? summary;
  final String? summaryVersion;
  final String? summaryDate;
  final bool summaryTruncated;
}

class BillDetailScreen extends ConsumerStatefulWidget {
  const BillDetailScreen({required this.args, super.key});

  final BillDetailArgs args;

  @override
  ConsumerState<BillDetailScreen> createState() => _BillDetailScreenState();
}

class _BillDetailScreenState extends ConsumerState<BillDetailScreen> {
  static const _noSummaryCopy =
      'No CRS summary is available for this bill yet. The Congressional '
      'Research Service writes summaries after a bill is introduced, and '
      'they can take time to appear.';
  static const _truncatedCopy =
      'Shortened to fit offline. The full summary is on congress.gov.';
  static const _failedSummaryCopy =
      'The summary could not load. Check your connection.';

  Future<LiveBillSummary?>? _liveSummary;
  int? _liveCongress;
  // Null when the bill code cannot be parsed; deliberately not `late`.
  // ignore: use_late_for_private_fields_and_variables
  String? _liveType;
  // ignore: use_late_for_private_fields_and_variables
  String? _liveNumber;

  @override
  void initState() {
    super.initState();
    final args = widget.args;
    if (args.summary == null && args.congress != null) {
      final parts = args.bill.split(' ');
      if (parts.length == 2) {
        _liveCongress = args.congress;
        _liveType = parts[0];
        _liveNumber = parts[1];
        // No catchError here: a fetch failure must surface distinctly from
        // a genuine "no summary yet" so the FutureBuilder can tell them
        // apart (snapshot.hasError vs. snapshot.data == null).
        _liveSummary = _fetchLiveSummary();
      }
    }
  }

  Future<LiveBillSummary?> _fetchLiveSummary() =>
      PulseLiveService().fetchBillSummary(
        congress: _liveCongress!,
        type: _liveType!,
        number: _liveNumber!,
      );

  void _retryLiveSummary() {
    setState(() => _liveSummary = _fetchLiveSummary());
  }

  Widget _attribution(BuildContext context, String? version, String? date) {
    var copy = 'Summary by the Congressional Research Service, the '
        'nonpartisan research arm of the Library of Congress.';
    if (version != null && version.isNotEmpty) {
      final day = date == null || date.isEmpty ? '' : ', ${_readableDay(date)}';
      copy += ' Version: $version$day.';
    }
    return Text(copy, style: Theme.of(context).textTheme.bodySmall);
  }

  Widget _summaryBody(
    BuildContext context,
    List<CivicTerm> terms,
    String text,
    bool truncated,
  ) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VocabRichText(text: text, terms: terms),
          if (truncated)
            Padding(
              padding: const EdgeInsets.only(top: PfSpace.md),
              child: Text(
                _truncatedCopy,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      );

  Widget _noSummary(BuildContext context) => Text(
        _noSummaryCopy,
        style: Theme.of(context)
            .textTheme
            .bodyMedium
            ?.copyWith(color: context.pf.ink2),
      );

  Widget _failedSummary(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _failedSummaryCopy,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: context.pf.ink2),
          ),
          const SizedBox(height: PfSpace.md),
          PfButton(
            label: 'Try again',
            kind: PfButtonKind.quiet,
            icon: Icons.refresh_rounded,
            expand: false,
            onPressed: _retryLiveSummary,
          ),
        ],
      );

  Widget _summarySection(BuildContext context, List<CivicTerm> terms) {
    final args = widget.args;
    if (args.summary != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _attribution(context, args.summaryVersion, args.summaryDate),
          const SizedBox(height: PfSpace.md),
          _summaryBody(context, terms, args.summary!, args.summaryTruncated),
        ],
      );
    }
    if (_liveSummary != null) {
      return FutureBuilder<LiveBillSummary?>(
        future: _liveSummary,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: PfSpace.lg),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (snapshot.hasError) return _failedSummary(context);
          final live = snapshot.data;
          if (live == null) return _noSummary(context);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _attribution(context, live.version, live.date),
              const SizedBox(height: PfSpace.md),
              _summaryBody(context, terms, live.text, live.truncated),
            ],
          );
        },
      );
    }
    return _noSummary(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final args = widget.args;
    final terms =
        ref.watch(atlasReferenceProvider).value?.terms ?? const <CivicTerm>[];

    return Scaffold(
      appBar: AppBar(
        title: Text(args.bill),
        actions: [
          ReportProblemButton(
            target: ContentReportTarget(
              type: ReportContentType.bill,
              id: args.congress == null
                  ? args.bill
                  : '${args.congress}-${args.bill}',
              surface: 'bill',
              version: args.actionDate.isEmpty ? null : args.actionDate,
            ),
          ),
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
          Semantics(
            header: true,
            child: Text(args.title, style: theme.textTheme.headlineSmall),
          ),
          if (args.originDetail != null)
            Padding(
              padding: const EdgeInsets.only(top: PfSpace.sm),
              child: Text(
                args.originDetail!,
                style: theme.textTheme.labelLarge?.copyWith(color: c.ink2),
              ),
            ),
          const SizedBox(height: PfSpace.xl),
          PfPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PfEyebrow('What this bill does'),
                const SizedBox(height: PfSpace.sm),
                _summarySection(context, terms),
              ],
            ),
          ),
          if (args.action.trim().isNotEmpty) ...[
            const SizedBox(height: PfSpace.md),
            PfPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const PfEyebrow('Latest action'),
                  const SizedBox(height: PfSpace.sm),
                  Text(
                    _readableDay(args.actionDate),
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: PfSpace.xs),
                  VocabRichText(text: args.action, terms: terms),
                ],
              ),
            ),
          ],
          const SizedBox(height: PfSpace.xl),
          PfButton(
            label: 'View the official record on congress.gov',
            kind: PfButtonKind.outline,
            trailingIcon: Icons.open_in_new_rounded,
            onPressed: () => launchUrl(
              Uri.parse(args.url),
              mode: LaunchMode.externalApplication,
            ),
          ),
          const SizedBox(height: PfSpace.lg),
          Text(
            'From congress.gov, the official record of Congress. '
            'Politiface adds no commentary.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
