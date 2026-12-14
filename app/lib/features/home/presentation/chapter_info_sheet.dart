import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/database/drift/app_database.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../curriculum/data/chapter_deck_progress.dart';
import '../../curriculum/domain/curriculum.dart';
import '../../round/application/daily_round_controller.dart';
import '../../session/application/session_controller.dart';
import '../../shared/widgets/pf/pf_kit.dart';

/// Detail sheet for a chapter in the season spine. Opens when the user taps
/// a chapter row. Top to bottom: drag handle, the chapter number with a
/// status pill, the title, the one action, then progress, decks, lessons
/// and branches as quiet sections.
///
/// The status is never colour alone: the pill carries a word and an icon
/// that match the glyph on the season spine row (check, play, lock).
class ChapterInfoSheet extends ConsumerWidget {
  const ChapterInfoSheet({
    required this.chapter,
    required this.entry,
    required this.currentOrder,
    super.key,
    this.scrollController,
  });

  final Chapter chapter;
  final ChapterProgressEntry? entry;

  /// The order of the chapter the player is on right now. Lets the sheet
  /// distinguish "not yet started but next up" (current) from "blocked by
  /// earlier chapters" (locked) without depending on entry presence alone.
  final int currentOrder;

  final ScrollController? scrollController;

  static Future<void> show(
    BuildContext context, {
    required Chapter chapter,
    required ChapterProgressEntry? entry,
    required int currentOrder,
  }) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.35,
          maxChildSize: 0.9,
          expand: false,
          builder: (_, controller) => ChapterInfoSheet(
            chapter: chapter,
            entry: entry,
            currentOrder: currentOrder,
            scrollController: controller,
          ),
        ),
      );

  bool get _isCompleted => entry?.completedAt != null;
  bool get _isCurrent => chapter.order == currentOrder && !_isCompleted;
  bool get _isLocked => chapter.order > currentOrder;

  String get _statusLabel {
    if (_isCompleted) return 'Completed';
    if (_isCurrent) return 'In progress';
    return 'Locked';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = context.pf;
    final curriculum = ref.watch(curriculumProvider).valueOrNull;
    final branchIds = curriculum == null
        ? const <String>[]
        : curriculum.branchIdsForChapter(chapter);
    final branches = <Branch>[];
    if (curriculum != null) {
      for (final id in branchIds) {
        final b = curriculum.branchById(id);
        if (b != null) branches.add(b);
      }
    }

    final playedToday =
        ref.watch(todayRoundPlayedProvider).valueOrNull ?? false;
    final reviewRunId = ref.watch(todayRoundRunIdProvider).valueOrNull;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Drag handle.
        Container(
          width: 36,
          height: 4,
          margin: const EdgeInsets.only(top: 10, bottom: 4),
          decoration: BoxDecoration(
            color: c.lineStrong,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(
              PfSpace.page,
              PfSpace.lg,
              PfSpace.page,
              PfSpace.xxl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Eyebrow: the chapter number and its status.
                Row(
                  children: [
                    Expanded(child: PfEyebrow('Chapter ${chapter.order}')),
                    PfPill(
                      label: _statusLabel,
                      icon: _isCompleted
                          ? Icons.check_rounded
                          : _isCurrent
                              ? Icons.play_arrow_rounded
                              : Icons.lock_outline_rounded,
                      tone: _isCompleted
                          ? PfTone.pass
                          : _isCurrent
                              ? PfTone.accent
                              : PfTone.neutral,
                    ),
                  ],
                ),
                const SizedBox(height: PfSpace.sm),
                Semantics(
                  header: true,
                  child: Text(
                    chapter.title,
                    style: theme.textTheme.headlineLarge,
                  ),
                ),
                const SizedBox(height: PfSpace.xs),
                Text(
                  chapter.subtitle,
                  style: theme.textTheme.bodyLarge?.copyWith(color: c.ink2),
                ),
                const SizedBox(height: PfSpace.xl),
                // The action first: the sheet opens with it visible instead
                // of hiding it below the fold.
                _ChapterCta(
                  isCompleted: _isCompleted,
                  isCurrent: _isCurrent,
                  isLocked: _isLocked,
                  playedToday: playedToday,
                  currentOrder: currentOrder,
                  onContinue: () {
                    Navigator.of(context).pop();
                    PfHaptics.tap();
                    context.go('/round');
                  },
                  // Today's round is already done — open its review instead of
                  // /round, which would see phase==done and bounce home.
                  onReview: () {
                    Navigator.of(context).pop();
                    PfHaptics.tap();
                    context.push(
                      reviewRunId != null
                          ? '/round/review?runId=$reviewRunId'
                          : '/round/review',
                    );
                  },
                  onReplay: () => _startReplay(context, ref),
                ),
                const SizedBox(height: PfSpace.xxl),
                const PfSectionTitle('Progress'),
                const SizedBox(height: PfSpace.md),
                _ProgressRow(
                  total: chapter.days,
                  filled: _isCompleted
                      ? chapter.days
                      : _isCurrent && entry != null
                          ? (entry!.dayInChapter - 1).clamp(0, chapter.days)
                          : 0,
                ),
                if (chapter.decks.isNotEmpty) ...[
                  const SizedBox(height: PfSpace.xxl),
                  const PfSectionTitle('Decks'),
                  const SizedBox(height: PfSpace.md),
                  _DeckSection(chapterId: chapter.id, isLocked: _isLocked),
                ],
                if (chapter.lessons.isNotEmpty) ...[
                  const SizedBox(height: PfSpace.xxl),
                  const PfSectionTitle('Lessons'),
                  const SizedBox(height: PfSpace.md),
                  _RaisedGroup(
                    children: [
                      for (final lesson in chapter.lessons)
                        _LessonRow(
                          lesson: lesson,
                          encountered: _lessonEncountered(lesson),
                        ),
                    ],
                  ),
                ],
                if (branches.isNotEmpty) ...[
                  const SizedBox(height: PfSpace.xxl),
                  const PfSectionTitle('Branches covered'),
                  const SizedBox(height: PfSpace.md),
                  Wrap(
                    spacing: PfSpace.sm,
                    runSpacing: PfSpace.sm,
                    children: [
                      for (final b in branches) PfPill(label: b.title),
                    ],
                  ),
                  const SizedBox(height: PfSpace.sm),
                  Text(
                    'Groundwork for the FCLE domains you see on Home.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: PfSpace.md),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// A lesson is "encountered" once its chapter day has been played:
  /// completed chapters expose everything, the in-progress chapter exposes
  /// days before the current one, locked chapters expose nothing.
  bool _lessonEncountered(Lesson lesson) {
    if (_isCompleted) return true;
    if (_isLocked || entry == null) return false;
    return lesson.day < entry!.dayInChapter;
  }

  /// Replay a completed chapter as a practice session over its card pool.
  /// Grading rides the normal FSRS pipeline: due cards get real reviews,
  /// same-day repeats route to the practice path, so replaying is always
  /// safe for the memory model (and still earns XP).
  Future<void> _startReplay(BuildContext context, WidgetRef ref) async {
    final sampler = ref.read(chapterContentSamplerProvider);
    final now = DateTime.now();
    final today = '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    final sample = await sampler.sampleCards(
      chapter: chapter,
      count: DailyRoundController.cardsPerRound * 2,
      // Distinct seed salt from today's round so a replay right after the
      // daily round isn't the identical card set.
      dateIso: '$today/replay',
    );
    if (!context.mounted) return;
    if (sample.isEmpty) {
      PfHaptics.notice();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No cards available to replay yet.'),
          duration: Duration(seconds: 3),
        ),
      );
      return;
    }
    PfHaptics.tap();
    ref.read(activeSessionDeckIdProvider.notifier).state = null;
    ref.read(activeSessionCardIdsProvider.notifier).state =
        sample.cards.map((c) => c.id).toList();
    ref.read(sessionControllerProvider.notifier).reset();
    Navigator.of(context).pop();
    context.go('/session');
  }
}

/// A group of rows on the sheet: a raised tile with inset hairlines
/// between its children. The sheet is already a panel, so the group steps
/// up to the raised surface to stay visible.
class _RaisedGroup extends StatelessWidget {
  const _RaisedGroup({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    return PfPanel(
      color: c.raised,
      radius: PfRadius.lg,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i != children.length - 1)
              Divider(height: 1, indent: 18, endIndent: 18, color: c.line),
          ],
        ],
      ),
    );
  }
}

/// One lesson title row. Encountered lessons get a check mark and reopen
/// as a readable sheet; future lessons show a hollow circle and stay
/// locked (no spoilers, and the briefing should be the first read).
class _LessonRow extends StatelessWidget {
  const _LessonRow({required this.lesson, required this.encountered});
  final Lesson lesson;
  final bool encountered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return PfListRow(
      title: lesson.title,
      icon: encountered
          ? Icons.check_circle_rounded
          : Icons.radio_button_unchecked_rounded,
      titleColor: encountered ? null : c.ink3,
      trailing: Text(
        'Day ${lesson.day}',
        style: theme.textTheme.labelSmall?.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      chevron: encountered,
      onTap: encountered ? () => _read(context) : null,
    );
  }

  void _read(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              PfSpace.page,
              0,
              PfSpace.page,
              PfSpace.xxl,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    lesson.title,
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                const SizedBox(height: PfSpace.md),
                Flexible(
                  child: SingleChildScrollView(
                    child: Text(
                      lesson.body,
                      style: theme.textTheme.bodyLarge?.copyWith(height: 1.55),
                    ),
                  ),
                ),
                if (lesson.source != null) ...[
                  const SizedBox(height: PfSpace.md),
                  Text(
                    'Source: ${Uri.tryParse(lesson.source!)?.host ?? lesson.source!}',
                    style: theme.textTheme.labelMedium,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The chapter's days as a row of segments, filled for each day done, with
/// the count beside it.
class _ProgressRow extends StatelessWidget {
  const _ProgressRow({required this.total, required this.filled});
  final int total;
  final int filled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return Semantics(
      label: '$filled of $total days done',
      child: ExcludeSemantics(
        child: Row(
          children: [
            for (var i = 0; i < total; i++) ...[
              Expanded(
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(
                    color: i < filled ? c.progress : c.control,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              if (i != total - 1) const SizedBox(width: PfSpace.xs),
            ],
            const SizedBox(width: PfSpace.md),
            Text(
              '$filled of $total',
              style: theme.textTheme.labelMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChapterCta extends StatelessWidget {
  const _ChapterCta({
    required this.isCompleted,
    required this.isCurrent,
    required this.isLocked,
    required this.playedToday,
    required this.currentOrder,
    required this.onContinue,
    required this.onReview,
    required this.onReplay,
  });
  final bool isCompleted;
  final bool isCurrent;
  final bool isLocked;
  final bool playedToday;
  final int currentOrder;
  final VoidCallback onContinue;
  final VoidCallback onReview;
  final VoidCallback onReplay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    if (isLocked) {
      return PfPanel(
        color: c.raised,
        radius: PfRadius.lg,
        padding: const EdgeInsets.all(PfSpace.lg),
        child: Row(
          children: [
            Icon(Icons.lock_outline_rounded, color: c.ink2, size: 20),
            const SizedBox(width: PfSpace.md),
            Expanded(
              child: Text(
                'Locked. Finish Chapter $currentOrder to unlock this one.',
                style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
              ),
            ),
          ],
        ),
      );
    }
    if (isCompleted) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PfPanel(
            color: c.passSoft,
            radius: PfRadius.lg,
            padding: const EdgeInsets.all(PfSpace.lg),
            child: Row(
              children: [
                Icon(
                  Icons.check_circle_rounded,
                  color: c.onPassSoft,
                  size: 20,
                ),
                const SizedBox(width: PfSpace.md),
                Expanded(
                  child: Text(
                    'Completed. Replay anytime: reviews always count.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: c.onPassSoft,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: PfSpace.md),
          PfButton(
            label: 'Replay this chapter',
            icon: Icons.replay_rounded,
            onPressed: onReplay,
          ),
        ],
      );
    }
    // Current chapter — review today's round if it's already done, otherwise
    // continue/play it. (Routing to /round when done bounces home.)
    return PfButton(
      label: playedToday ? "Review today's round" : "Continue today's round",
      icon: playedToday ? Icons.fact_check_outlined : Icons.play_arrow_rounded,
      onPressed: playedToday ? onReview : onContinue,
    );
  }
}

/// Per-deck progress rows: the chapter's constituent decks with studied
/// counts. Locked chapters show names only; planned decks show an
/// "In production" pill.
class _DeckSection extends ConsumerWidget {
  const _DeckSection({required this.chapterId, required this.isLocked});
  final String chapterId;
  final bool isLocked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(chapterDeckProgressProvider(chapterId));
    final decks = async.valueOrNull;
    if (decks == null) return const SizedBox(height: 24);
    return _RaisedGroup(
      children: [
        for (final d in decks) _DeckRow(progress: d, isLocked: isLocked),
      ],
    );
  }
}

class _DeckRow extends StatelessWidget {
  const _DeckRow({required this.progress, required this.isLocked});
  final ChapterDeckProgress progress;
  final bool isLocked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final planned = progress.ref.planned || !progress.isAvailable;
    final countStyle = theme.textTheme.labelSmall?.copyWith(
      color: c.ink2,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // A Wrap, so the count drops under a long deck name (or large
          // text) instead of squeezing it.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: PfSpace.md,
            runSpacing: PfSpace.xs,
            children: [
              Text(
                progress.deckName,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: planned || isLocked ? c.ink2 : c.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (planned)
                const PfPill(
                  label: 'In production',
                  icon: Icons.schedule_rounded,
                )
              else if (!isLocked)
                Text(
                  '${progress.studiedCards} of ${progress.totalCards} studied',
                  style: countStyle,
                )
              else
                Text('${progress.totalCards} cards', style: countStyle),
            ],
          ),
          if (!planned && !isLocked) ...[
            const SizedBox(height: PfSpace.sm),
            ExcludeSemantics(
              child: PfProgressBar(
                value: progress.studiedFraction,
                height: 6,
              ),
            ),
            if (progress.strongCards > 0) ...[
              const SizedBox(height: PfSpace.xs),
              Text('${progress.strongCards} strong', style: countStyle),
            ],
          ],
        ],
      ),
    );
  }
}
