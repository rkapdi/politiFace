import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../curriculum/domain/curriculum.dart';
import '../../home/presentation/chapter_info_sheet.dart';
import '../../shared/widgets/pf/pf_kit.dart';

/// The Atlas's highlighted panel. Shows the player's current chapter;
/// tapping it opens the chapter's progress sheet (same sheet as the season
/// spine on Home), so the Atlas links straight to where the player
/// actually is.
///
/// Renders nothing (zero height) until both the curriculum and the
/// progress lookup complete, which keeps the Atlas head from jumping.
class ChapterSpotlight extends ConsumerWidget {
  const ChapterSpotlight({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final curriculumAsync = ref.watch(curriculumProvider);
    final progressAsync = ref.watch(currentChapterProgressProvider);

    final curriculum = curriculumAsync.valueOrNull;
    final progress = progressAsync.valueOrNull;
    if (curriculum == null) return const SizedBox.shrink();
    if (progress == null) {
      return _SeasonCompletePanel();
    }
    final chapter = curriculum.chapterById(progress.chapterId);
    if (chapter == null) return const SizedBox.shrink();

    final curriculumBranchIds = curriculum.branchIdsForChapter(chapter);
    final highlightLabel = _highlightLabel(curriculum, curriculumBranchIds);

    return _SpotlightPanel(
      title: 'You\'re learning',
      subtitle: 'Chapter ${chapter.order} · ${chapter.title}',
      hint: highlightLabel,
      onTap: () => ChapterInfoSheet.show(
        context,
        chapter: chapter,
        entry: progress,
        currentOrder: chapter.order,
      ),
    );
  }

  String _highlightLabel(Curriculum curriculum, List<String> branchIds) {
    if (branchIds.isEmpty) {
      return 'No face cards in today\'s chapter.';
    }
    final names = branchIds.map((id) {
      final branch = curriculum.branchById(id);
      return branch?.title ?? id;
    }).toList();
    if (names.length == 1) {
      return 'Highlights: ${names.first}';
    }
    if (names.length == 2) {
      return 'Highlights: ${names.first} + ${names.last}';
    }
    return 'Highlights: ${names.take(names.length - 1).join(', ')} + ${names.last}';
  }
}

/// A panel on the soft accent wash, with ink text throughout. Tappable
/// (with a chevron) when [onTap] is given.
class _SpotlightPanel extends StatelessWidget {
  const _SpotlightPanel({
    required this.title,
    required this.subtitle,
    required this.hint,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return Semantics(
      button: onTap != null,
      child: PfPanel(
        color: c.accentSoft,
        onTap: onTap,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: c.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: PfSpace.xs),
                  Text(subtitle, style: theme.textTheme.titleLarge),
                  const SizedBox(height: PfSpace.xs),
                  Text(
                    hint,
                    style: theme.textTheme.bodySmall?.copyWith(color: c.ink),
                  ),
                ],
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: PfSpace.sm),
              ExcludeSemantics(
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 22,
                  color: c.ink,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SeasonCompletePanel extends StatelessWidget {
  @override
  Widget build(BuildContext context) => const _SpotlightPanel(
        title: 'You\'re learning',
        subtitle: 'Season complete',
        hint: "You've walked the season. New chapters coming.",
        onTap: null,
      );
}
