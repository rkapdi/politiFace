// lib/features/shared/widgets/report_problem_button.dart
//
// "Report a problem": a flag on every screen that states facts. It opens a
// short sheet: what is wrong (seven plain reasons), an optional note, Send.
// Each report is a top-priority ticket for the editors.
//
// Reports need an account (it is how the server stops spam and counts
// distinct people); signed out, the sheet says so and offers the shared
// sign-in sheet, then sends. Offline, the report is saved and sent on the
// next connection (see ContentReportService).

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../../core/reports/content_report.dart';
import '../../../core/reports/content_report_service.dart';
import '../../../core/sync/sync_engine.dart';
import '../../settings/presentation/account_section.dart';
import 'pf/pf_kit.dart';

const kReportProblemLabel = 'Report a problem';
const kReportThanks = 'Thanks. We review every report fast.';

/// The flag. At least 44 by 44 points; the tooltip is also what a screen
/// reader says.
class ReportProblemButton extends StatelessWidget {
  const ReportProblemButton({required this.target, super.key});

  final ContentReportTarget target;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: kReportProblemLabel,
        // The icon's label is what a screen reader says; the tooltip would
        // only repeat it.
        excludeFromSemantics: true,
        child: IconButton(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: Icon(
            Icons.outlined_flag_rounded,
            color: context.pf.ink2,
            semanticLabel: kReportProblemLabel,
          ),
          onPressed: () {
            PfHaptics.tap();
            showReportProblemSheet(context, target);
          },
        ),
      );
}

Future<void> showReportProblemSheet(
  BuildContext context,
  ContentReportTarget target,
) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
        ),
        child: ReportProblemSheet(target: target),
      ),
    );

class ReportProblemSheet extends ConsumerStatefulWidget {
  const ReportProblemSheet({required this.target, super.key});

  final ContentReportTarget target;

  @override
  ConsumerState<ReportProblemSheet> createState() => _ReportProblemSheetState();
}

class _ReportProblemSheetState extends ConsumerState<ReportProblemSheet> {
  final _note = TextEditingController();
  ReportReason? _reason;
  bool _busy = false;
  DeliveryOutcome? _done;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null || _busy) return;
    var service = ref.read(contentReportServiceProvider);

    if (!service.canSend) {
      if (ref.read(authServiceProvider) == null) return;
      // The shared account sign-in, not the bare sheet: it runs the
      // account-switch guard, so a second student signing in here never
      // inherits the previous student's progress or unsent events.
      await showAccountSignInSheet(context, ref);
      if (!mounted) return;
      service = ref.read(contentReportServiceProvider);
      if (!service.canSend) return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    final outcome = await service.submit(
      target: widget.target,
      reason: reason,
      note: _note.text,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      switch (outcome) {
        case DeliveryOutcome.sent || DeliveryOutcome.queued:
          _done = outcome;
        case DeliveryOutcome.rejected:
          _error = 'We could not take this report. If you have sent a lot '
              'of reports in the last hour, please try again later.';
        case DeliveryOutcome.signedOut:
          _error = 'Sign in to send a report.';
      }
    });
    if (_done != null) {
      PfHaptics.select();
      SemanticsService.announce(kReportThanks, TextDirection.ltr);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    // Rebuilds when someone signs in from the sheet.
    final canSend = ref.watch(contentReportServiceProvider).canSend;
    final hasBackend = ref.watch(authServiceProvider) != null;

    final done = _done;
    if (done != null) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            PfSpace.page,
            0,
            PfSpace.page,
            PfSpace.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.check_circle_rounded, size: 40, color: c.pass),
              const SizedBox(height: PfSpace.md),
              Text(
                kReportThanks,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              if (done == DeliveryOutcome.queued) ...[
                const SizedBox(height: PfSpace.xs),
                Text(
                  'You are offline, so it sends when you reconnect.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
                ),
              ],
              const SizedBox(height: PfSpace.xl),
              PfButton(
                label: 'Done',
                kind: PfButtonKind.quiet,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      );
    }

    final sendLabel = canSend || !hasBackend ? 'Send' : 'Sign in to send';
    final sendEnabled = _reason != null && (canSend || hasBackend);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          PfSpace.page,
          0,
          PfSpace.page,
          PfSpace.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text("What's wrong?", style: theme.textTheme.titleLarge),
            ),
            const SizedBox(height: PfSpace.xs),
            Text(
              'An editor checks every report against the source.',
              style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
            ),
            const SizedBox(height: PfSpace.md),
            for (final r in ReportReason.values)
              RadioListTile<ReportReason>(
                value: r,
                groupValue: _reason,
                onChanged: _busy ? null : (v) => setState(() => _reason = v),
                title: Text(r.label),
                contentPadding: EdgeInsets.zero,
                visualDensity: VisualDensity.standard,
                activeColor: c.ink,
              ),
            const SizedBox(height: PfSpace.sm),
            TextField(
              controller: _note,
              enabled: !_busy,
              maxLength: kReportNoteMax,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Add a note (optional)',
                hintText: 'What should it say?',
                // Always visible, not only while typing.
                helperText: 'Please leave out personal information.',
              ),
            ),
            if (!canSend) ...[
              const SizedBox(height: PfSpace.sm),
              Text(
                hasBackend
                    ? 'Reports need an account, so we can stop spam. Sign in '
                        'and your report sends right after.'
                    : 'Reports need an account, and this version of the app '
                        'cannot sign in.',
                style: theme.textTheme.bodySmall?.copyWith(color: c.ink2),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: PfSpace.sm),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: theme.textTheme.bodySmall?.copyWith(color: c.risk),
                ),
              ),
            ],
            const SizedBox(height: PfSpace.lg),
            PfButton(
              label: sendLabel,
              loading: _busy,
              onPressed: sendEnabled ? _send : null,
            ),
          ],
        ),
      ),
    );
  }
}
