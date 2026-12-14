import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/database/drift/app_database.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../curriculum/domain/curriculum.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import 'chapter_info_sheet.dart';

/// Vertical strip showing the entire season at a glance — one row per
/// chapter, with status glyph + title + day dots. Lives at the bottom of
/// home as a "where am I in the bigger picture" anchor.
///
/// Status per chapter:
///   - **completed**: solid check, full row of filled dots.
///   - **current**: solid filled dot, partial dots reflecting `dayInChapter`.
///   - **locked**: hollow circle, hollow dots, muted text.
class SeasonSpine extends ConsumerWidget {
  const SeasonSpine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final curriculumAsync = ref.watch(curriculumProvider);
    final progressAsync = ref.watch(seasonProgressProvider);

    final curriculum = curriculumAsync.valueOrNull;
    final entries = progressAsync.valueOrNull ?? const <ChapterProgressEntry>[];
    if (curriculum == null) return const SizedBox.shrink();

    final byId = <String, ChapterProgressEntry>{
      for (final e in entries) e.chapterId: e,
    };

    // Determine the "current" chapter order — the first chapter that isn't
    // yet completed. Defaults to chapter 1 for a fresh user with no entries,
    // so chapter 1 always reads as available rather than locked.
    final currentOrder = resolveCurrentOrder(
      chapters: curriculum.chapters,
      byId: byId,
    );

    return PfPanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < curriculum.chapters.length; i++) ...[
            _ChapterRow(
              chapter: curriculum.chapters[i],
              entry: byId[curriculum.chapters[i].id],
              currentOrder: currentOrder,
            ),
            if (i != curriculum.chapters.length - 1)
              Divider(
                height: 1,
                indent: 58,
                endIndent: 18,
                color: context.pf.line,
              ),
          ],
        ],
      ),
    );
  }

  /// First chapter (by `order`) that hasn't been completed yet. Returns the
  /// last chapter's order when the whole season is done. Public so other
  /// surfaces resolve the same resume point.
  static int resolveCurrentOrder({
    required List<Chapter> chapters,
    required Map<String, ChapterProgressEntry> byId,
  }) {
    for (final c in chapters) {
      final e = byId[c.id];
      if (e == null || e.completedAt == null) return c.order;
    }
    return chapters.isEmpty ? 1 : chapters.last.order;
  }
}

class _ChapterRow extends StatelessWidget {
  const _ChapterRow({
    required this.chapter,
    required this.entry,
    required this.currentOrder,
  });

  final Chapter chapter;
  final ChapterProgressEntry? entry;

  /// Order of the chapter the player is on right now. Drives current/locked
  /// status without relying solely on entry presence, so chapter 1 reads as
  /// available even before its progress row gets seeded.
  final int currentOrder;

  bool get _isCompleted => entry?.completedAt != null;
  bool get _isCurrent => chapter.order == currentOrder && !_isCompleted;
  bool get _isLocked => chapter.order > currentOrder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final status = _isCompleted
        ? 'Complete'
        : _isCurrent
            ? 'In progress'
            : _isLocked
                ? 'Locked'
                : 'Open';
    final filled = _isCompleted
        ? chapter.days
        : _isCurrent && entry != null
            ? (entry!.dayInChapter - 1).clamp(0, chapter.days)
            : 0;

    return Semantics(
      button: true,
      label: 'Chapter ${chapter.order}, ${chapter.title}, $status, '
          '$filled of ${chapter.days} days done',
      child: InkWell(
        onTap: () {
          PfHaptics.select();
          ChapterInfoSheet.show(
            context,
            chapter: chapter,
            entry: entry,
            currentOrder: currentOrder,
          );
        },
        child: ExcludeSemantics(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Row(
                children: [
                  _StatusGlyph(
                    isCompleted: _isCompleted,
                    isCurrent: _isCurrent,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          chapter.title,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: _isLocked ? c.ink2 : c.ink,
                            fontWeight:
                                _isCurrent ? FontWeight.w700 : FontWeight.w600,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Chapter ${chapter.order} · $status',
                          style: theme.textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  _DayDots(total: chapter.days, filled: filled),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusGlyph extends StatelessWidget {
  const _StatusGlyph({required this.isCompleted, required this.isCurrent});
  final bool isCompleted;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (isCompleted) {
      return Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(color: c.pass, shape: BoxShape.circle),
        child: Icon(
          Icons.check_rounded,
          size: 16,
          color: dark ? c.onAccent : c.panel,
        ),
      );
    }
    if (isCurrent) {
      return Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
        child: Icon(Icons.play_arrow_rounded, size: 16, color: c.onAccent),
      );
    }
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: c.fieldLine, width: 1.5),
      ),
      child: Icon(Icons.lock_outline_rounded, size: 13, color: c.ink3),
    );
  }
}

class _DayDots extends StatelessWidget {
  const _DayDots({required this.total, required this.filled});
  final int total;
  final int filled;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < total; i++) ...[
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < filled ? c.ink : null,
              border: i >= filled
                  ? Border.all(color: c.fieldLine, width: 1.5)
                  : null,
            ),
          ),
          if (i != total - 1) const SizedBox(width: 4),
        ],
      ],
    );
  }
}
