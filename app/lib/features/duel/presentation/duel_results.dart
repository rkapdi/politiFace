// lib/features/duel/presentation/duel_results.dart
//
// How it went, what was missed, and the way back in.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/haptics/pf_haptics.dart';
import '../../../core/reports/content_report.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/report_problem_button.dart';
import '../../shared/widgets/share_card_renderer.dart';
import '../domain/duel_match.dart';
import '../domain/duel_question.dart';
import '../domain/duel_rules.dart';
import 'duel_art.dart';
import 'duel_lobby.dart' show kDuelFootnote;
import 'duel_share_card.dart';

class DuelResults extends StatefulWidget {
  const DuelResults({
    required this.match,
    required this.onRematch,
    required this.onReview,
    required this.onDone,
    super.key,
  });

  final DuelMatch match;
  final VoidCallback onRematch;
  final VoidCallback onReview;
  final VoidCallback onDone;

  @override
  State<DuelResults> createState() => _DuelResultsState();
}

class _DuelResultsState extends State<DuelResults> {
  final _portal = OverlayPortalController();
  final _boundary = GlobalKey();
  final _shareKey = GlobalKey();
  bool _sharing = false;

  Future<void> _share() async {
    if (_sharing) return;
    final box = _shareKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = box != null && box.attached
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    setState(() => _sharing = true);
    _portal.show();
    try {
      // One frame to build the card, one to paint it.
      await WidgetsBinding.instance.endOfFrame;
      await WidgetsBinding.instance.endOfFrame;
      final image = await ShareCardRenderer(
        boundaryKey: _boundary,
        dateLabel: 'duel-${DateTime.now().millisecondsSinceEpoch}',
      ).render();
      await Share.shareXFiles(
        [image],
        subject: 'Politiface Duel',
        sharePositionOrigin: origin,
      );
    } on Object catch (e, st) {
      debugPrint('[duel-share] failed: $e\n$st');
      unawaited(Sentry.captureException(e, stackTrace: st));
      if (!mounted) return;
      PfHaptics.error();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Image share unavailable.')),
      );
    } finally {
      if (mounted) {
        _portal.hide();
        setState(() => _sharing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final match = widget.match;
    final won = match.winner == DuelSide.you;
    final stats = match.stats(DuelSide.you);
    final missed = match.log.where((e) => !e.correct).length;
    final theme = Theme.of(context);
    final c = context.pf;
    final fastest = stats.fastest;

    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (_) => Positioned(
        left: -10000,
        top: -10000,
        child: RepaintBoundary(
          key: _boundary,
          child: SizedBox(
            width: DuelShareCard.canvasWidth,
            height: DuelShareCard.canvasHeight,
            child: MediaQuery(
              data: const MediaQueryData(),
              child: DuelShareCard(match: match),
            ),
          ),
        ),
      ),
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          _Header(match: match, won: won),
          Padding(
            padding: EdgeInsets.fromLTRB(
              PfSpace.page,
              PfSpace.lg,
              PfSpace.page,
              PfSpace.lg + MediaQuery.paddingOf(context).bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PfGroup(
                  children: [
                    PfListRow(
                      title: 'Right answers',
                      trailing: _figure(
                        context,
                        '${stats.correct} of ${stats.answered}',
                      ),
                    ),
                    PfListRow(
                      title: 'Best chain',
                      trailing: _figure(context, '${stats.bestChain}'),
                    ),
                    if (match.pace.speedCounts && fastest != null)
                      PfListRow(
                        title: 'Fastest right answer',
                        trailing: _figure(
                          context,
                          '${(fastest.inMilliseconds / 1000).toStringAsFixed(1)} s',
                        ),
                      ),
                    for (final (i, r) in match.rounds.indexed)
                      PfListRow(
                        title: 'Round ${i + 1}: '
                            '${r.winner == DuelSide.you ? 'won' : 'lost'}',
                        subtitle: r.end == DuelRoundEnd.floored
                            ? 'Floored'
                            : 'On Standing',
                        trailing: _figure(
                          context,
                          '${r.yourStanding} to ${r.quillStanding}',
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: PfSpace.lg),
                PfButton(
                  label: won ? 'Rematch' : 'Run it back',
                  icon: Icons.bolt_rounded,
                  onPressed: widget.onRematch,
                ),
                const SizedBox(height: PfSpace.sm),
                PfButton(
                  kind: PfButtonKind.outline,
                  label: missed == 0
                      ? 'Review questions'
                      : 'Review questions ($missed missed)',
                  icon: Icons.fact_check_outlined,
                  onPressed: widget.onReview,
                ),
                const SizedBox(height: PfSpace.sm),
                PfButton(
                  key: _shareKey,
                  kind: PfButtonKind.outline,
                  label: _sharing ? 'Preparing…' : 'Share result',
                  icon: Icons.ios_share_rounded,
                  loading: _sharing,
                  onPressed: _sharing ? null : _share,
                ),
                const SizedBox(height: PfSpace.sm),
                PfButton(
                  kind: PfButtonKind.quiet,
                  label: 'Done',
                  onPressed: widget.onDone,
                ),
                const SizedBox(height: PfSpace.md),
                Text(
                  kDuelFootnote,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(color: c.ink3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _figure(BuildContext context, String text) =>
      Text(text, style: Theme.of(context).textTheme.titleMedium);
}

class _Header extends StatelessWidget {
  const _Header({required this.match, required this.won});

  final DuelMatch match;
  final bool won;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: won
            ? const DuelRays(
                base: DuelColors.you,
                ray: Color(0xFFFF9747),
                center: Alignment(0.5, 0.2),
              )
            : const DuelRays(
                base: DuelColors.quill,
                ray: Color(0xFFC8B2FF),
                center: Alignment(0.5, 0.2),
              ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          won ? 'The floor is yours.' : 'Floor lost.',
                          style: duelDisplay(36, color: DuelColors.ink),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '${match.wins(DuelSide.you)} to '
                        '${match.wins(DuelSide.quill)} against Quill, '
                        'practice bot',
                        style: duelLabel(16, color: DuelColors.ink),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                DuelFighter(
                  side: DuelSide.you,
                  faceLeft: true,
                  size: 118,
                  pose: won ? DuelPose.cheer : DuelPose.guard,
                ),
              ],
            ),
          ),
        ),
      );
}

// ---- Review ----

class DuelReview extends StatelessWidget {
  const DuelReview({required this.match, super.key});

  final DuelMatch match;

  @override
  Widget build(BuildContext context) {
    final missed = match.log.where((e) => !e.correct).toList();
    final right = match.log.where((e) => e.correct).toList();
    final items = <Widget>[
      if (missed.isNotEmpty) const PfSectionTitle('Missed'),
      for (final e in missed) _Entry(entry: e),
      if (right.isNotEmpty) const PfSectionTitle('Right'),
      for (final e in right) _Entry(entry: e),
    ];
    return SafeArea(
      top: false,
      child: ListView.separated(
        padding: const EdgeInsets.all(PfSpace.page),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: PfSpace.md),
        itemBuilder: (_, i) => items[i],
      ),
    );
  }
}

/// What a report about a duel card points at: the exam question itself, or
/// the study card behind a "who is who" card.
ContentReportTarget duelReportTarget(DuelQuestion q) {
  final exam = q.exam;
  if (exam != null) return ContentReportTarget.question(exam, surface: 'duel');
  return ContentReportTarget(
    type: ReportContentType.duelCard,
    id: q.id,
    surface: 'duel',
    version: contentHash([q.stem, ...q.options, q.answer, q.explanation]),
  );
}

class _Entry extends StatelessWidget {
  const _Entry({required this.entry});

  final DuelLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final q = entry.question;
    final picked = entry.picked;
    final uri = Uri.tryParse(q.citation);
    final photo = q.photo ??
        (q.optionPhotos == null ? null : q.optionPhotos![q.answerIndex]);
    return PfPanel(
      padding: const EdgeInsets.all(PfSpace.lg),
      radius: PfRadius.lg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  entry.byGavel ? '${q.topic}, Gavel' : q.topic,
                  style: theme.textTheme.labelLarge?.copyWith(color: c.ink2),
                ),
              ),
              ReportProblemButton(target: duelReportTarget(q)),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (photo != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(PfRadius.sm),
                  child: Image.asset(
                    photo,
                    width: 56,
                    height: 64,
                    fit: BoxFit.cover,
                    semanticLabel: 'Portrait',
                    errorBuilder: (_, __, ___) =>
                        const SizedBox(width: 56, height: 64),
                  ),
                ),
                const SizedBox(width: PfSpace.md),
              ],
              Expanded(child: Text(q.stem, style: theme.textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: PfSpace.md),
          if (!entry.correct)
            _line(
              context,
              Icons.close_rounded,
              picked == null
                  ? 'You ran out of time'
                  : 'You said: ${q.options[picked]}',
              c.ink2,
            ),
          _line(
            context,
            Icons.check_rounded,
            '${entry.correct ? 'You said' : 'Answer'}: ${q.answer}',
            c.ink,
          ),
          const SizedBox(height: PfSpace.sm),
          Text(
            q.explanation,
            style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
          ),
          if (uri != null && uri.hasScheme)
            TextButton.icon(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                foregroundColor: c.ink,
              ),
              onPressed: () {
                PfHaptics.tap();
                unawaited(
                  launchUrl(uri, mode: LaunchMode.externalApplication)
                      .catchError((Object _) => false),
                );
              },
              icon: const Icon(Icons.link_rounded, size: 18),
              label: Text('Source: ${pfSourceHost(q.citation)}'),
            ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, IconData icon, String text, Color color) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: PfSpace.sm),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context)
                    .textTheme
                    .bodyLarge
                    ?.copyWith(color: color, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
}
