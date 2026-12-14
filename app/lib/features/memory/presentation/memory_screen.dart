// lib/features/memory/presentation/memory_screen.dart
//
// Memory: how well the cards you have reviewed are holding. Top to bottom:
//   brain strength (one score out of 100 and the stage it puts you in)
//   three headline numbers
//   the memory field (every reviewed card, placed by how long it lasts)
//   mastery distribution (cards per star level, and how close each is to
//   the next one)
//   your strongest cards (the accessible way into each card's detail)
//
// A level is never shown by colour alone: it is a star count, a word and
// a shape (see MemoryMark in memory_field.dart).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../home/presentation/guided_tour.dart';
import '../../session/domain/mastery.dart';
import '../../shared/widgets/card_avatar.dart';
import '../../shared/widgets/mastery_stars.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/state_views.dart';
import '../data/memory_service.dart';
import 'memory_field.dart';

final memoryServiceProvider = Provider<MemoryService>(
  (ref) => MemoryService(ref.watch(databaseProvider)),
);

final memoryStatsProvider = FutureProvider<MemoryStats>((ref) async {
  // Refetch after every grade so stats stay current.
  ref.watch(sessionTickProvider);
  return ref.watch(memoryServiceProvider).load();
});

class MemoryScreen extends ConsumerWidget {
  const MemoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(memoryStatsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Memory'),
        // Opened over the tabs. A deep link arrives with nothing to pop.
        leading: IconButton(
          tooltip: 'Back',
          icon: const BackButtonIcon(),
          onPressed: () => context.canPop() ? context.pop() : context.go('/'),
        ),
        actions: [
          IconButton(
            tooltip: 'History',
            icon: const Icon(Icons.history),
            onPressed: () => context.push('/memory/history'),
          ),
        ],
      ),
      body: async.when(
        loading: () => const AppLoadingView(),
        error: (e, _) => AppErrorView(
          title: 'Failed to load stats',
          message: '$e',
          onRetry: () => ref.invalidate(memoryStatsProvider),
        ),
        data: (stats) => _MemoryView(stats: stats),
      ),
    );
  }
}

class _MemoryView extends StatelessWidget {
  const _MemoryView({required this.stats});
  final MemoryStats stats;

  @override
  Widget build(BuildContext context) {
    if (stats.totalReviewed == 0) {
      return KeyedSubtree(
        key: GuidedTour.memoryKey,
        child: const AppEmptyView(
          icon: Icons.memory_outlined,
          title: 'No memory data yet',
          body: "Review a few cards and we'll show you how your memory is "
              'growing.',
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        PfSpace.page,
        PfSpace.sm,
        PfSpace.page,
        PfSpace.xxl,
      ),
      children: [
        KeyedSubtree(
          key: GuidedTour.memoryKey,
          child: _BrainStrengthHero(stats: stats),
        ),
        const SizedBox(height: PfSpace.md),
        _HeadlineRow(stats: stats),
        const SizedBox(height: PfSpace.xxl),
        const PfSectionTitle('Memory field'),
        const SizedBox(height: PfSpace.md),
        PfPanel(
          padding: const EdgeInsets.all(PfSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MemoryField(
                orbits: stats.orbits,
                onCardTap: (id) => context.push('/memory/card/$id'),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(
                  PfSpace.sm,
                  PfSpace.md,
                  PfSpace.sm,
                  PfSpace.sm,
                ),
                child: _FieldLegend(),
              ),
            ],
          ),
        ),
        const SizedBox(height: PfSpace.xxl),
        const PfSectionTitle('Mastery distribution'),
        const SizedBox(height: PfSpace.md),
        _TierDistribution(stats: stats),
        const SizedBox(height: PfSpace.xxl),
        const PfSectionTitle('Your strongest cards'),
        if (stats.topCards.isNotEmpty) ...[
          const SizedBox(height: PfSpace.md),
          PfGroup(
            children: [
              for (final c in stats.topCards) _TopCardRow(entry: c),
            ],
          ),
        ],
      ],
    );
  }
}

/// What the marks in the field mean, in shapes and words, then how to use
/// it.
class _FieldLegend extends StatelessWidget {
  const _FieldLegend();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget item(MemoryMark mark, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MemoryMarkIcon(mark),
            const SizedBox(width: 6),
            Flexible(child: Text(label, style: theme.textTheme.labelSmall)),
          ],
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: PfSpace.lg,
          runSpacing: 6,
          children: [
            item(MemoryMark.hollow, 'Learning or familiar'),
            item(MemoryMark.dot, 'Strong or solid'),
            item(MemoryMark.star, 'Mastered'),
          ],
        ),
        const SizedBox(height: PfSpace.sm),
        Text(
          "Each mark is a card you've reviewed. The closer to the center, "
          'the sooner you forget it. Tap a mark to see its memory curve, '
          'or press and hold to peek.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// The score (0 to 100), the stage it puts you in, and one line about that
/// stage. The number counts up on first show unless motion is reduced.
class _BrainStrengthHero extends StatelessWidget {
  const _BrainStrengthHero({required this.stats});
  final MemoryStats stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final stage = stats.brainStage;
    final target = stats.brainStrength.clamp(0, 100).toDouble();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return PfPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: reduceMotion ? target : 0, end: target),
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 1000),
            curve: Curves.easeOutCubic,
            builder: (context, animated, _) => Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const PfEyebrow('Brain strength'),
                      const SizedBox(height: PfSpace.xs),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${animated.round()}',
                              style: theme.textTheme.displayMedium,
                            ),
                            TextSpan(
                              text: ' of 100',
                              style: theme.textTheme.labelMedium
                                  ?.copyWith(color: c.ink3),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: PfSpace.md),
                ExcludeSemantics(
                  child: CustomPaint(
                    size: const Size.square(72),
                    painter: _RingPainter(
                      value: animated,
                      color: c.progress,
                      background: c.control,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: PfSpace.md),
          Text(stage.label, style: theme.textTheme.titleLarge),
          const SizedBox(height: PfSpace.xs),
          Text(
            stage.copy,
            style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.value,
    required this.color,
    required this.background,
  });

  final double value; // 0..100
  final Color color;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const strokeWidth = 8.0;
    final radius = size.shortestSide / 2 - strokeWidth / 2;
    final bg = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth
      ..color = background;
    canvas.drawCircle(center, radius, bg);

    final sweep = (value.clamp(0, 100) / 100) * 2 * 3.141592653589793;
    if (sweep <= 0) return;
    final fg = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth
      ..color = color;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -3.141592653589793 / 2,
      sweep,
      false,
      fg,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.value != value || old.color != color || old.background != background;
}

/// Three headline numbers in one panel: side by side, or one per line once
/// the text is large enough that three columns would break words.
class _HeadlineRow extends StatelessWidget {
  const _HeadlineRow({required this.stats});
  final MemoryStats stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cells = <(String, String)>[
      ('${stats.totalReviewed}', 'Cards practiced'),
      ('${stats.masteredCount}', 'Mastered'),
      (
        stats.avgStabilityDays >= 10
            ? stats.avgStabilityDays.round().toString()
            : stats.avgStabilityDays.toStringAsFixed(1),
        'Avg memory, days',
      ),
    ];
    final number = theme.textTheme.headlineSmall?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.35;

    return PfPanel(
      child: stacked
          ? Column(
              children: [
                for (final (i, cell) in cells.indexed) ...[
                  if (i > 0) const SizedBox(height: PfSpace.md),
                  MergeSemantics(
                    child: Row(
                      children: [
                        Expanded(child: PfEyebrow(cell.$2)),
                        const SizedBox(width: PfSpace.md),
                        Text(cell.$1, style: number),
                      ],
                    ),
                  ),
                ],
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, cell) in cells.indexed) ...[
                  if (i > 0) const SizedBox(width: PfSpace.md),
                  Expanded(
                    child: MergeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(cell.$1, style: number),
                          const SizedBox(height: PfSpace.xs),
                          PfEyebrow(cell.$2),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class _TierDistribution extends StatelessWidget {
  const _TierDistribution({required this.stats});
  final MemoryStats stats;

  /// FSRS stability range per tier; matches masteryLevelFromStability.
  static const _tierRanges = <int, ({double lo, double hi})>{
    1: (lo: 0, hi: 3),
    2: (lo: 3, hi: 7),
    3: (lo: 7, hi: 14),
    4: (lo: 14, hi: 30),
    5: (lo: 30, hi: 90), // open-ended, capped for visualization
  };

  @override
  Widget build(BuildContext context) {
    // Bucket the cards by tier so each row has its own list.
    final byTier = <int, List<OrbitalCard>>{};
    for (final o in stats.orbits) {
      byTier.putIfAbsent(o.level, () => []).add(o);
    }
    return PfPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var level = 5; level >= 1; level--) ...[
            if (level < 5) const SizedBox(height: PfSpace.lg),
            _TierRow(
              level: level,
              count: stats.tierDistribution[level],
              range: _tierRanges[level]!,
              cards: byTier[level] ?? const [],
            ),
          ],
        ],
      ),
    );
  }
}

/// One star level: its stars and name, how many cards sit in it, and a
/// track showing where each of them is on the way to the next level.
class _TierRow extends StatelessWidget {
  const _TierRow({
    required this.level,
    required this.count,
    required this.range,
    required this.cards,
  });

  final int level;
  final int count;
  final ({double lo, double hi}) range;
  final List<OrbitalCard> cards;

  /// Cards whose stability is at least 75% of the way through their tier:
  /// about to graduate to the next.
  int get _readyToAdvance {
    if (level == 5) return 0; // already top tier
    final threshold = range.lo + (range.hi - range.lo) * 0.75;
    return cards.where((c) => c.stability >= threshold).length;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final ready = _readyToAdvance;
    final name = masteryLabelFor(level);
    final readyLine = '$ready close to the next level';
    return Semantics(
      label: [
        'Level $level, $name:',
        '$count ${count == 1 ? 'card' : 'cards'}.',
        if (ready > 0) '$readyLine.',
      ].join(' '),
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                MasteryStars(level: level, size: 14, compact: true),
                const SizedBox(width: PfSpace.sm),
                Expanded(
                  child: Text(
                    name,
                    style:
                        theme.textTheme.labelMedium?.copyWith(color: c.ink2),
                  ),
                ),
                const SizedBox(width: PfSpace.sm),
                Text(
                  '$count',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: 18,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _TierTrack(level: level, range: range, cards: cards),
            if (ready > 0)
              Padding(
                padding: const EdgeInsets.only(top: PfSpace.xs),
                child: Text(readyLine, style: theme.textTheme.labelSmall),
              ),
          ],
        ),
      ),
    );
  }
}

/// A tier's track with one mark per card, placed by where the card sits in
/// the tier's stability range. Marks in the last quarter are about to move
/// up a level.
class _TierTrack extends StatelessWidget {
  const _TierTrack({
    required this.level,
    required this.range,
    required this.cards,
  });

  final int level;
  final ({double lo, double hi}) range;
  final List<OrbitalCard> cards;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      height: 22,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: reduceMotion ? 1 : 0, end: 1),
        duration:
            reduceMotion ? Duration.zero : const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (context, t, _) => CustomPaint(
          painter: _TrackPainter(
            level: level,
            range: range,
            cards: cards,
            colors: context.pf,
            entrance: t,
          ),
          size: const Size.fromHeight(22),
        ),
      ),
    );
  }
}

class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.level,
    required this.range,
    required this.cards,
    required this.colors,
    required this.entrance,
  });

  final int level;
  final ({double lo, double hi}) range;
  final List<OrbitalCard> cards;
  final PfColors colors;
  final double entrance; // 0..1 entrance tween

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    final track = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, size.height / 2 - 3, size.width, 6),
      radius,
    );
    canvas.drawRRect(track, Paint()..color = colors.control);

    // Promotion zone: the last quarter is a shade stronger and starts at a
    // tick, so "about to move up" is visible even on an empty tier. Level
    // 5 has no next tier.
    if (level != 5) {
      final x75 = size.width * 0.75;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(x75, size.height / 2 - 3, size.width - x75, 6),
          topRight: radius,
          bottomRight: radius,
        ),
        Paint()..color = colors.lineStrong,
      );
      canvas.drawLine(
        Offset(x75, size.height / 2 - 7),
        Offset(x75, size.height / 2 + 7),
        Paint()
          ..color = colors.ink3
          ..strokeWidth = 1.5,
      );
    }

    if (cards.isEmpty) return;

    // Compute (x, y) per card with vertical jitter to keep overlapping
    // marks visible. Sort by progress so we process left to right; if a
    // candidate would land inside another mark's footprint, deflect it up
    // or down.
    final mark = memoryMarkForLevel(level);
    final sorted = [...cards]
      ..sort((a, b) => a.stability.compareTo(b.stability));
    final placed = <Offset>[];
    const dotR = 4.0;
    const collisionR = dotR * 2.4;
    final maxJitter = (size.height / 2) - dotR - 1;
    for (final c in sorted) {
      final raw = (c.stability - range.lo) / (range.hi - range.lo);
      final progress = raw.clamp(0.0, 1.0);
      final x = progress * size.width * entrance;
      var y = size.height / 2;
      // Start from base y; alternate up and down with growing offset until
      // there is no overlap. Capped by the track height.
      for (var step = 1; step < 6; step++) {
        final collides = placed.any((p) {
          final dx = p.dx - x;
          final dy = p.dy - y;
          return (dx * dx + dy * dy) < (collisionR * collisionR);
        });
        if (!collides) break;
        final sign = step.isOdd ? 1 : -1;
        final magnitude = ((step + 1) ~/ 2) * 5.0;
        y = (size.height / 2) + sign * magnitude.clamp(0.0, maxJitter);
      }
      placed.add(Offset(x, y));
      paintMemoryMark(canvas, Offset(x, y), dotR, mark, colors);
    }
  }

  @override
  bool shouldRepaint(covariant _TrackPainter old) =>
      old.cards != cards || old.colors != colors || old.entrance != entrance;
}

/// One of the strongest cards: opens that card's memory detail.
class _TopCardRow extends StatelessWidget {
  const _TopCardRow({required this.entry});
  final TopCardEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final daysLabel = entry.stability >= 10
        ? '${entry.stability.round()} days'
        : '${entry.stability.toStringAsFixed(1)} days';
    // Beside the name, or under it once the text is large enough that the
    // name would be squeezed into broken words.
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.35;
    final stars = MasteryStars(level: entry.level, size: 14, compact: true);
    final days = Text(daysLabel, style: theme.textTheme.labelSmall);
    return InkWell(
      onTap: () {
        PfHaptics.select();
        context.push('/memory/card/${entry.id}');
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(
            children: [
              CardAvatar(
                name: entry.politicianName,
                radius: 22,
                photoUrl: entry.photoUrl,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.politicianName,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        entry.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style:
                            theme.textTheme.bodySmall?.copyWith(color: c.ink3),
                      ),
                    ),
                    if (stacked)
                      Padding(
                        padding: const EdgeInsets.only(top: PfSpace.xs),
                        child: Wrap(
                          spacing: PfSpace.sm,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [stars, days],
                        ),
                      ),
                  ],
                ),
              ),
              if (!stacked) ...[
                const SizedBox(width: PfSpace.md),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [stars, const SizedBox(height: 2), days],
                ),
              ],
              const SizedBox(width: PfSpace.sm),
              Icon(Icons.chevron_right_rounded, size: 22, color: c.ink3),
            ],
          ),
        ),
      ),
    );
  }
}
