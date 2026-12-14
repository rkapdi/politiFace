import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/feedback/pf_feedback.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../benchmark/domain/benchmark.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../domain/round_state.dart';

/// Reveal phase of the daily round: the day-complete summary, with a review
/// link and the action that advances the chapter.
class RoundRevealPhase extends ConsumerWidget {
  const RoundRevealPhase({
    required this.state,
    required this.onDone,
    super.key,
  });

  final DailyRoundState state;
  final VoidCallback onDone;

  void _onDone(WidgetRef ref) {
    ref.read(feedbackProvider).play(PfMoment.complete);
    onDone();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = context.pf;
    final reviewed = state.cards.where((c) => c.grade != null).length;
    // Grades run 0..3; Good and Easy count as recalled.
    final recalled = state.cards.any((c) => (c.grade ?? 0) >= 2);
    // A national stat keyed to the chapter just played, shown only when the
    // player recalled at least one card, so it reads as encouragement.
    final benchmarks = ref.watch(benchmarksProvider).valueOrNull;
    final benchmark = (benchmarks != null && recalled)
        ? benchmarks.forChapter(state.chapterId, dateIso: state.dateIso)
        : null;

    return SafeArea(
      // Scrollable with fixed gaps so content never clips on short screens;
      // the bottom padding keeps the last button clear of the home
      // indicator.
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          PfSpace.page,
          PfSpace.sm,
          PfSpace.page,
          PfSpace.xl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ChapterCompletionStrip(state: state),
            const SizedBox(height: PfSpace.xxl),
            Center(
              child: Icon(
                Icons.check_circle_rounded,
                size: 88,
                color: c.pass,
                semanticLabel: 'Day complete',
              )
                  .animate()
                  .scale(
                    begin: const Offset(0.4, 0.4),
                    end: const Offset(1, 1),
                    duration: 520.ms,
                    curve: Curves.elasticOut,
                  )
                  .fade(duration: 300.ms),
            ),
            const SizedBox(height: PfSpace.lg),
            Text(
              reviewed == 1 ? '1 card reviewed' : '$reviewed cards reviewed',
              style: theme.textTheme.headlineMedium,
              textAlign: TextAlign.center,
            ).animate().fade(delay: 240.ms, duration: 360.ms),
            const SizedBox(height: 6),
            Text(
              'Your memory schedule is updated.',
              style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
              textAlign: TextAlign.center,
            ).animate().fade(delay: 400.ms, duration: 360.ms),
            if (benchmark != null) ...[
              const SizedBox(height: PfSpace.xl),
              _BenchmarkCallout(benchmark: benchmark)
                  .animate()
                  .fade(delay: 560.ms, duration: 420.ms),
            ],
            const SizedBox(height: PfSpace.xl),
            if (state.isFinalDay)
              _ChapterCompleteBanner(
                chapterTitle: state.chapterTitle,
                nextChapterTitle: state.nextChapterTitle,
              ),
            PfButton(
              label: 'Done',
              icon: Icons.check_rounded,
              onPressed: () => _onDone(ref),
            ),
            const SizedBox(height: PfSpace.sm),
            PfButton(
              label: 'Review',
              kind: PfButtonKind.quiet,
              icon: Icons.fact_check_outlined,
              onPressed: () {
                PfHaptics.tap();
                context.push('/round/review');
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// "The Executive · Day 2 of 3 complete" line above the summary.
class _ChapterCompletionStrip extends StatelessWidget {
  const _ChapterCompletionStrip({required this.state});
  final DailyRoundState state;

  @override
  Widget build(BuildContext context) => Text(
        '${state.chapterTitle} · '
        'Day ${state.dayInChapter} of ${state.daysInChapter} complete',
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
        textAlign: TextAlign.center,
      );
}

/// "Did you know" stat block on the reveal: a national survey figure for
/// the chapter just played, plus a short encouragement and the
/// attribution, on the soft accent wash.
class _BenchmarkCallout extends StatelessWidget {
  const _BenchmarkCallout({required this.benchmark});
  final Benchmark benchmark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return PfPanel(
      color: c.accentSoft,
      radius: PfRadius.lg,
      padding: const EdgeInsets.all(PfSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Did you know',
            style: theme.textTheme.labelMedium?.copyWith(
              color: c.ink,
              fontWeight: FontWeight.w700,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            benchmark.stat,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: c.ink,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: PfSpace.xs),
          Text(
            benchmark.youLine,
            style: theme.textTheme.bodySmall?.copyWith(color: c.ink),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            benchmark.attribution,
            style: theme.textTheme.labelSmall?.copyWith(color: c.ink),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// Shown only on a chapter's final day: the unlock moment that makes the
/// season feel sequential instead of silently rolling over. A filled
/// panel with a flag and the words "Chapter complete".
class _ChapterCompleteBanner extends StatelessWidget {
  const _ChapterCompleteBanner({
    required this.chapterTitle,
    required this.nextChapterTitle,
  });
  final String chapterTitle;
  final String? nextChapterTitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final body = nextChapterTitle != null
        ? 'You closed out $chapterTitle. $nextChapterTitle unlocks with tomorrow\'s round.'
        : 'You closed out $chapterTitle. That was the final chapter of the season.';
    return Padding(
      padding: const EdgeInsets.only(bottom: PfSpace.md),
      child: PfPanel(
        color: c.passSoft,
        radius: PfRadius.lg,
        padding: const EdgeInsets.all(PfSpace.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.flag_rounded, color: c.onPassSoft, size: 22),
            const SizedBox(width: PfSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Chapter complete',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: c.onPassSoft,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    body,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: c.onPassSoft,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
