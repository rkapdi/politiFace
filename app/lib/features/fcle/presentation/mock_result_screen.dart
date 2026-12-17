// lib/features/fcle/presentation/mock_result_screen.dart
//
// Mock FCLE results: score against the 60% bar, per-domain breakdown,
// the score-challenge share ("beat my score"), and a straight line into
// weak-area practice. A mock is practice, not a prediction; the copy
// says so (FLDOE positioning rule).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/feedback/pf_feedback.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../../core/reports/content_report.dart';
import '../../shared/widgets/feedback_motion.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/report_problem_button.dart';
import '../../shared/widgets/share_card_renderer.dart';
import '../domain/mock_engine.dart';
import 'fcle_share_card.dart';

class MockResultScreen extends ConsumerStatefulWidget {
  const MockResultScreen({required this.result, super.key});

  final MockResult result;

  @override
  ConsumerState<MockResultScreen> createState() => _MockResultScreenState();
}

class _MockResultScreenState extends ConsumerState<MockResultScreen> {
  final _portalController = OverlayPortalController();
  final _boundaryKey = GlobalKey();
  final _shareButtonKey = GlobalKey();
  bool _isSharing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _portalController.show();
      // The verdict lands when the score has finished counting up (see
      // _onCounted). This is the safety net if the count never runs.
      Future.delayed(const Duration(milliseconds: 1200), _onCounted);
    });
  }

  bool _verdictPlayed = false;

  /// The score has landed. A pass is a milestone; a fail gets the neutral
  /// "complete" (the visual and copy already carry pass/fail, so this
  /// stays low-key). PfFeedback keeps the sound off under VoiceOver so it
  /// never lands on top of the screen announcement; the haptic still
  /// plays.
  void _onCounted() {
    if (_verdictPlayed || !mounted) return;
    _verdictPlayed = true;
    ref.read(feedbackProvider).play(
          widget.result.passed ? PfMoment.milestone : PfMoment.complete,
        );
  }

  String get _todayLabel {
    final now = DateTime.now();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[now.month - 1]} ${now.day}';
  }

  Rect? _shareOriginRect() {
    final ctx = _shareButtonKey.currentContext;
    final box = ctx?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _onShare() async {
    if (_isSharing) return;
    final originRect = _shareOriginRect();
    setState(() => _isSharing = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final renderer = ShareCardRenderer(
        boundaryKey: _boundaryKey,
        dateLabel: 'mock-fcle-${DateTime.now().millisecondsSinceEpoch}',
      );
      final xfile = await renderer.render();
      await Share.shareXFiles(
        [xfile],
        subject: 'Mock FCLE',
        sharePositionOrigin: originRect,
      );
    } on Object catch (e, st) {
      debugPrint('[fcle-share] render failed: $e\n$st');
      unawaited(Sentry.captureException(e, stackTrace: st));
      if (!mounted) return;
      PfHaptics.error();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Image share unavailable.'),
          duration: Duration(seconds: 3),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final result = widget.result;
    final passLine = (result.total * MockEngine.passFraction).ceil();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mock results'),
        automaticallyImplyLeading: false,
      ),
      body: Stack(
        children: [
          OverlayPortal(
            controller: _portalController,
            overlayChildBuilder: (overlayContext) => Positioned(
              left: -10000,
              top: -10000,
              child: RepaintBoundary(
                key: _boundaryKey,
                child: SizedBox(
                  width: FcleShareCard.canvasWidth,
                  height: FcleShareCard.canvasHeight,
                  child: MediaQuery(
                    data: const MediaQueryData(),
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: FcleShareCard(
                        result: result,
                        dateLabel: _todayLabel,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                PfSpace.page,
                PfSpace.sm,
                PfSpace.page,
                PfSpace.xxl,
              ),
              children: [
                PfPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const PfEyebrow('Your score'),
                      const SizedBox(height: PfSpace.xs),
                      CountUpText(
                        value: result.score,
                        format: (n) => '$n / ${result.total}',
                        // The score is felt as it counts up, and the
                        // verdict lands with the final number.
                        hapticTicks: true,
                        finalBeat: false,
                        onCounted: _onCounted,
                        style: theme.textTheme.displayLarge,
                      ),
                      const SizedBox(height: PfSpace.md),
                      ExcludeSemantics(
                        child: PfProgressBar(
                          value: result.total == 0
                              ? 0
                              : result.score / result.total,
                          target: MockEngine.passFraction,
                          below: !result.passed,
                        ),
                      ),
                      const SizedBox(height: PfSpace.md),
                      // The verdict is a word and an icon on a filled or a
                      // hollow pill, never a colour by itself.
                      PfPill(
                        label: result.passed ? 'Passed' : 'Not yet',
                        icon: result.passed
                            ? Icons.check_circle_rounded
                            : Icons.arrow_downward_rounded,
                        tone: result.passed ? PfTone.pass : PfTone.risk,
                      ),
                      const SizedBox(height: PfSpace.sm),
                      Text(
                        result.passed
                            ? 'Above the passing bar of $passLine.'
                            : 'The passing bar is $passLine. Keep practicing.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: PfSpace.md),
                Text(
                  'A mock is practice, not a prediction of your official result.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(color: c.ink2),
                ),
                if (result.pendingSync) ...[
                  const SizedBox(height: PfSpace.xs),
                  Text(
                    'Scored offline. Your attempt syncs on the next connection.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(color: c.ink2),
                  ),
                ],
                const SizedBox(height: PfSpace.xxl),
                const PfSectionTitle('By domain'),
                const SizedBox(height: PfSpace.md),
                PfPanel(
                  child: Column(
                    children: [
                      for (final (i, entry)
                          in result.perDomain.entries.indexed) ...[
                        if (i > 0) const SizedBox(height: PfSpace.lg),
                        _DomainBar(
                          label: entry.key.label,
                          score: entry.value,
                          passFraction: MockEngine.passFraction,
                        ),
                      ],
                    ],
                  ),
                ),
                if (result.review.isNotEmpty) ...[
                  const SizedBox(height: PfSpace.xxl),
                  _AnswerReview(items: result.review),
                ],
                const SizedBox(height: PfSpace.xxl),
                PfButton(
                  key: _shareButtonKey,
                  label: 'Challenge a friend',
                  icon: Icons.ios_share_rounded,
                  loading: _isSharing,
                  onPressed: _isSharing ? null : _onShare,
                ),
                const SizedBox(height: PfSpace.md),
                PfButton(
                  kind: PfButtonKind.outline,
                  label: 'Practice ${result.weakestDomain.label}',
                  onPressed: () => context.pushReplacement(
                    '/fcle/practice?domain=${result.weakestDomain.code}',
                  ),
                ),
                const SizedBox(height: PfSpace.md),
                PfButton(
                  kind: PfButtonKind.quiet,
                  label: 'Back to FCLE prep',
                  onPressed: () => context.go('/fcle'),
                ),
              ],
            ),
          ),
          // Big burst only on a pass: a mock exam pass is the biggest
          // moment this screen has to offer.
          CelebrationBurst(fire: result.passed, big: true),
        ],
      ),
    );
  }
}

class _DomainBar extends StatelessWidget {
  const _DomainBar({
    required this.label,
    required this.score,
    required this.passFraction,
  });

  final String label;
  final DomainScore score;
  final double passFraction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final fraction = score.total == 0 ? 0.0 : score.correct / score.total;
    final below = fraction < passFraction;
    // One semantic node per domain: "American Democracy, 16/20".
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: PfSpace.md),
              if (below) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.arrow_downward_rounded,
                    size: 14,
                    color: c.risk,
                    semanticLabel: 'Below the pass line',
                  ),
                ),
                const SizedBox(width: 3),
              ],
              Text(
                '${score.correct}/${score.total}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ExcludeSemantics(
            child: PfProgressBar(
              value: fraction,
              target: passFraction,
              below: below,
            ),
          ),
        ],
      ),
    );
  }
}

/// The answers, after the exam: the missed ones first, all of them on
/// request. Each has the correct answer, the explanation and a "Report a
/// problem" flag. Never shown during the timed exam.
class _AnswerReview extends StatefulWidget {
  const _AnswerReview({required this.items});

  final List<MockReviewItem> items;

  @override
  State<_AnswerReview> createState() => _AnswerReviewState();
}

class _AnswerReviewState extends State<_AnswerReview> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final numbered = [
      for (final (i, item) in widget.items.indexed) (i + 1, item),
    ];
    final missed = numbered.where((e) => e.$2.correct != true).toList();
    final shown = _all ? numbered : missed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Not PfSectionTitle: its 4 px inset would push the heading off
        // the left edge the subtitle and the cards share.
        Semantics(
          header: true,
          child: Text('Review your answers', style: theme.textTheme.titleMedium),
        ),
        const SizedBox(height: PfSpace.xs),
        Text(
          missed.isEmpty
              ? 'You got every question right.'
              : _all
                  ? 'All ${numbered.length} questions.'
                  : '${missed.length} to look at again.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: PfSpace.md),
        for (final (n, item) in shown) ...[
          _ReviewCard(number: n, item: item),
          const SizedBox(height: PfSpace.sm),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            // No side padding, so the label lines up with the cards; the
            // vertical padding and minimum height keep a 44 px target.
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: PfSpace.sm),
              minimumSize: const Size(0, 44),
              alignment: Alignment.centerLeft,
            ),
            onPressed: () => setState(() => _all = !_all),
            child: Text(
              _all ? 'Show only the ones I missed' : 'Show all answers',
            ),
          ),
        ),
      ],
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.number, required this.item});

  final int number;
  final MockReviewItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final q = item.question;
    final correct = item.correct;
    String optionText(String key) {
      for (final o in q.options) {
        if (o.key == key) return '${o.key.toUpperCase()}. ${o.text}';
      }
      return key.toUpperCase();
    }

    return PfPanel(
      padding: const EdgeInsets.fromLTRB(
        PfSpace.lg,
        PfSpace.xs,
        PfSpace.xs,
        PfSpace.lg,
      ),
      radius: PfRadius.lg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: PfEyebrow('Question $number, ${q.domain.label}'),
              ),
              ReportProblemButton(
                target: ContentReportTarget.question(q, surface: 'mock_review'),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: PfSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(q.stem, style: theme.textTheme.titleMedium),
                const SizedBox(height: PfSpace.sm),
                Row(
                  children: [
                    Icon(
                      switch (correct) {
                        true => Icons.check_circle_rounded,
                        false => Icons.cancel_outlined,
                        null => Icons.help_outline_rounded,
                      },
                      size: 18,
                      color: (correct ?? false) ? c.pass : c.ink2,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Your answer: ${optionText(item.chosenKey)}',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
                if (correct == false) ...[
                  const SizedBox(height: PfSpace.xs),
                  Text(
                    'Correct answer: ${optionText(q.answerKey)}',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
                if (q.explanation.isNotEmpty) ...[
                  const SizedBox(height: PfSpace.sm),
                  Text(
                    q.explanation,
                    style: theme.textTheme.bodySmall?.copyWith(color: c.ink2),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
