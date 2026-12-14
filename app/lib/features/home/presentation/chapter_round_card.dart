import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../curriculum/domain/curriculum.dart';
import '../../shared/widgets/pf/pf_kit.dart';

/// The primary home-screen CTA in the chapter-aware world. Replaces the
/// old DailyChallengeCard. Three top-level states:
///
///   - **Active chapter, not played**: "Play today's round" as the primary
///     button.
///   - **Active chapter, already played today**: a "Played" pill with a
///     check, and an outlined "Review today" button.
///   - **Season complete**: a quiet "Season complete" panel with no button;
///     new chapters will land later.
///
/// Reads:
///   - [curriculumProvider] for chapter metadata (title, subtitle, days).
///   - [currentChapterProgressProvider] for which chapter the player is on
///     and which day inside it.
///   - [todayRoundPlayedProvider] for the played-today gate.
///
/// Deliberately does NOT watch [dailyRoundControllerProvider] — that
/// would sample + persist today's round just from visiting home, which
/// we want to defer until the user actually taps Play.
class ChapterRoundCard extends ConsumerWidget {
  const ChapterRoundCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final curriculumAsync = ref.watch(curriculumProvider);
    final progressAsync = ref.watch(currentChapterProgressProvider);
    final playedAsync = ref.watch(todayRoundPlayedProvider);

    if (curriculumAsync.isLoading || progressAsync.isLoading) {
      return const _PlaceholderCard();
    }
    final curriculum = curriculumAsync.value;
    if (curriculum == null) {
      // Error loading curriculum — hide gracefully (don't block home).
      return const SizedBox.shrink();
    }

    final progress = progressAsync.value;
    if (progress == null) {
      return const _SeasonCompleteCard();
    }

    final chapter = curriculum.chapterById(progress.chapterId);
    if (chapter == null) {
      // Persisted chapterId not in curriculum — should not happen but
      // surface as season-complete rather than crashing home.
      return const _SeasonCompleteCard();
    }

    final played = playedAsync.value ?? false;
    return _ActiveChapterCard(
      chapter: chapter,
      dayInChapter: progress.dayInChapter,
      playedToday: played,
      reviewRunId: ref.watch(todayRoundRunIdProvider).value,
      totalChapters: curriculum.season.totalChapters,
      nextChapterTitle: curriculum.chapterAfter(chapter.id)?.title,
      roundsCompleted: progress.roundsCompleted,
    );
  }
}

// ── Active chapter (the dominant state) ─────────────────────────────────────

class _ActiveChapterCard extends StatelessWidget {
  const _ActiveChapterCard({
    required this.chapter,
    required this.dayInChapter,
    required this.playedToday,
    required this.reviewRunId,
    required this.totalChapters,
    required this.nextChapterTitle,
    required this.roundsCompleted,
  });

  final Chapter chapter;
  final int dayInChapter;
  final bool playedToday;
  final String? reviewRunId;
  final int totalChapters;

  /// Title of the chapter after this one, or null on the season's last
  /// chapter. Drives the final-day unlock line.
  final String? nextChapterTitle;

  /// Rounds completed inside this chapter. Zero right after a chapter
  /// unlocks, which drives the "first round arrives tomorrow" copy.
  final int roundsCompleted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final progressPct = chapter.days == 0
        ? 0.0
        : ((dayInChapter - (playedToday ? 0 : 1)) / chapter.days)
            .clamp(0.0, 1.0);
    final isFinalDay = dayInChapter >= chapter.days;
    final statusLine = playedToday
        ? (roundsCompleted == 0
            ? 'Chapter unlocked. Your first round here arrives tomorrow.'
            : 'Round complete. Next chapter day unlocks tomorrow.')
        : (isFinalDay && nextChapterTitle != null
            ? "Final day of this chapter. $nextChapterTitle unlocks after today's round."
            : "Today's round: 5 cards, about 2 minutes.");
    final lessons = chapter.lessonsForDay(dayInChapter);
    final focus = lessons.isEmpty
        ? 'Review and reinforcement'
        : lessons.map((l) => l.title).join(' · ');

    return PfPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: PfEyebrow('Chapter ${chapter.order} of $totalChapters'),
              ),
              if (playedToday)
                const PfPill(
                  label: 'Played',
                  icon: Icons.check_rounded,
                  tone: PfTone.pass,
                ),
            ],
          ),
          const SizedBox(height: PfSpace.sm),
          Text(chapter.title, style: theme.textTheme.headlineMedium),
          const SizedBox(height: 6),
          Text(
            chapter.subtitle,
            style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
          ),
          const SizedBox(height: PfSpace.sm),
          Text(
            'Today: $focus',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: c.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: PfSpace.lg),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Day $dayInChapter of ${chapter.days}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: c.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Text(
                '${(progressPct * 100).round()}%',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ExcludeSemantics(child: PfProgressBar(value: progressPct)),
          const SizedBox(height: PfSpace.md),
          Text(statusLine, style: theme.textTheme.bodySmall),
          const SizedBox(height: PfSpace.lg),
          if (playedToday)
            PfButton(
              label: 'Review today',
              kind: PfButtonKind.outline,
              onPressed: () {
                PfHaptics.tap();
                // Open the review of today's completed run — NOT
                // /round, which sees phase==done and bounces
                // straight back home (the "nothing happens" loop).
                // push (not go) so Back returns to home.
                final id = reviewRunId;
                context.push(
                  id != null ? '/round/review?runId=$id' : '/round/review',
                );
              },
            )
          else
            PfButton(
              label: "Play today's round",
              icon: Icons.play_arrow_rounded,
              onPressed: () {
                PfHaptics.tap();
                context.go('/round');
              },
            ),
        ],
      ),
    );
  }
}

// ── Season complete (terminal but rare) ─────────────────────────────────────

class _SeasonCompleteCard extends StatelessWidget {
  const _SeasonCompleteCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PfPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PfPill(
            label: 'Season complete',
            icon: Icons.flag_rounded,
            tone: PfTone.pass,
          ),
          const SizedBox(height: PfSpace.md),
          Text(
            "You've walked the season.",
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: 6),
          Text(
            'New chapters land soon, your streak is safe until then.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

// ── Loading placeholder (roughly the card's height, to soften the jump) ─────

class _PlaceholderCard extends StatelessWidget {
  const _PlaceholderCard();

  @override
  Widget build(BuildContext context) => PfPanel(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 180),
          child: const Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          ),
        ),
      );
}
