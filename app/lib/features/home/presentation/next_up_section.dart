import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../memory/data/memory_service.dart';
import '../../memory/presentation/memory_screen.dart';
import '../../shared/widgets/card_avatar.dart';
import '../../shared/widgets/mastery_stars.dart';
import '../../shared/widgets/pf/pf_kit.dart';

final approachingMasteryProvider =
    FutureProvider<List<TopCardEntry>>((ref) async {
  // Refetch after every grade so the list stays current.
  ref.watch(memoryStatsProvider);
  return ref.watch(memoryServiceProvider).approachingMastery();
});

/// "Almost there": the cards closest to full mastery, as a quiet grouped
/// list under a section title. Renders nothing when there are none.
class NextUpSection extends ConsumerWidget {
  const NextUpSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(approachingMasteryProvider);
    final cards = async.valueOrNull ?? const <TopCardEntry>[];
    if (cards.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PfSectionTitle(
          'Almost there',
          trailing: PfPill(
            label: 'See all',
            onPanel: false,
            onTap: () => context.go('/memory'),
          ),
        ),
        const SizedBox(height: PfSpace.sm),
        PfGroup(
          children: [
            for (final entry in cards) _CardRow(entry: entry),
          ],
        ),
      ],
    );
  }
}

class _CardRow extends StatelessWidget {
  const _CardRow({required this.entry});
  final TopCardEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final stabilityLabel = entry.stability >= 10
        ? '${entry.stability.round()} d'
        : '${entry.stability.toStringAsFixed(1)} d';
    final remaining = 5 - entry.level;
    final progressLabel =
        remaining == 1 ? '1 review to ★5' : '$remaining reviews to ★5';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        children: [
          CardAvatar(
            name: entry.politicianName,
            radius: 22,
            photoUrl: entry.photoUrl,
          ),
          const SizedBox(width: PfSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.politicianName,
                  style: theme.textTheme.titleSmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  progressLabel,
                  style: theme.textTheme.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: PfSpace.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              MasteryStars(level: entry.level, size: 14, compact: true),
              const SizedBox(height: 2),
              Text(
                stabilityLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: c.ink2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
