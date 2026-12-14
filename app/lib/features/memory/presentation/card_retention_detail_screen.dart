// lib/features/memory/presentation/card_retention_detail_screen.dart
//
// One card's memory: the forgetting curve across its whole review history,
// six plain numbers, and every review it has had.
//
// Nothing here is told by colour alone. On the chart each review is a
// shape (hollow ring, diamond, dot or star, the same marks as the memory
// field), "now" is a solid line and "due" a dashed one, and both carry a
// word. Status and grades are pills with an icon and a word.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/database/drift/app_database.dart';
import '../../session/domain/fsrs_algorithm.dart';
import '../../session/domain/mastery.dart';
import '../../shared/widgets/card_avatar.dart';
import '../../shared/widgets/mastery_stars.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/state_views.dart';
import 'memory_field.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Oct 22, 2026" for a moment given in seconds since the epoch.
String _readableDay(int unixSeconds) {
  final d = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000);
  return '${_months[d.month - 1]} ${d.day}, ${d.year}';
}

String _days(int n) => '$n ${n == 1 ? 'day' : 'days'}';

/// Per-card retention detail: plots the FSRS forgetting curve across the
/// card's whole review history (a "sawtooth" that dips as memory fades and
/// jumps back up each time you review), marks where you are today and when
/// the next review is due, and shows plain-language strength stats.
///
/// All FSRS jargon (stability, difficulty, retrievability) is translated to
/// days, percentages and plain words; the learner never sees the raw terms.
class CardRetentionDetailScreen extends ConsumerWidget {
  const CardRetentionDetailScreen({required this.cardId, super.key});

  final String cardId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(_cardRetentionProvider(cardId));
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const BackButtonIcon(),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/memory');
            }
          },
        ),
        title: const Text('Memory'),
      ),
      body: async.when(
        loading: () => const AppLoadingView(),
        error: (e, _) => AppErrorView(
          title: 'Failed to load',
          message: '$e',
          onRetry: () => ref.invalidate(_cardRetentionProvider(cardId)),
        ),
        data: (data) {
          final card = data.card;
          if (card == null) {
            return AppEmptyView(
              icon: Icons.help_outline,
              title: 'Card not found',
              body: 'This card no longer exists in the local database.',
              action: PfButton(
                label: 'Back to memory',
                expand: false,
                onPressed: () => context.go('/memory'),
              ),
            );
          }
          return _RetentionBody(data: data);
        },
      ),
    );
  }
}

class _RetentionBody extends StatelessWidget {
  const _RetentionBody({required this.data});
  final _CardRetention data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final card = data.card!;
    final state = data.state;
    final logs = data.logs;

    // A card needs at least one real review to have a curve worth showing.
    final hasHistory = state != null && !state.isNew && logs.isNotEmpty;

    final displayName =
        card.politicianName.isNotEmpty ? card.politicianName : card.title;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        PfSpace.page,
        PfSpace.sm,
        PfSpace.page,
        PfSpace.xxl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header: avatar, name and title.
          Row(
            children: [
              CardAvatar(
                name: displayName,
                radius: 28,
                photoUrl: card.photoUrl,
                lqipBase64: card.lqipBase64,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        displayName,
                        style: theme.textTheme.headlineSmall,
                      ),
                    ),
                    if (card.title.isNotEmpty && card.title != displayName)
                      Text(
                        card.title,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: context.pf.ink2,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: PfSpace.xl),
          if (!hasHistory)
            _TooEarly(reviewCount: state?.reviewCount ?? 0)
          else
            _CurveSection(state: state, logs: logs),
        ],
      ),
    );
  }
}

class _TooEarly extends StatelessWidget {
  const _TooEarly({required this.reviewCount});
  final int reviewCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return PfPanel(
      child: Column(
        children: [
          Icon(Icons.show_chart_rounded, size: 40, color: c.ink3),
          const SizedBox(height: PfSpace.md),
          Text(
            'Too early to chart',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            reviewCount == 0
                ? 'Review this card in a daily round and your memory curve '
                    'will start to take shape here.'
                : "You've reviewed this once. A couple more reviews and the "
                    'forgetting curve will appear.',
            style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _CurveSection extends StatelessWidget {
  const _CurveSection({required this.state, required this.logs});
  final CardMemoryState state;
  final List<ReviewLog> logs;

  static const _fsrs = FSRS();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final nowS = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    final t0 = logs.first.reviewedAt;
    final lastReviewedAt = logs.last.reviewedAt;
    final lastStability = logs.last.stability;
    final dueS = state.nextReviewAt;

    // Plot domain: from the first review to a little past whichever is later,
    // "now" or the due date, so both markers are always visible with margin.
    final endAnchor = math.max(dueS, nowS);
    final spanSeconds = math.max(endAnchor - t0, 1);
    final endS = endAnchor + (spanSeconds * 0.08).round();
    final xMaxDays = math.max((endS - t0) / 86400.0, 0.001);

    double dayOf(int unixS) => (unixS - t0) / 86400.0;

    // Sawtooth segments: one per review, each decaying with that review's
    // resulting stability until the next review (or the chart's end).
    final segments = <_Segment>[];
    for (var i = 0; i < logs.length; i++) {
      final startDay = dayOf(logs[i].reviewedAt);
      final endDay =
          i < logs.length - 1 ? dayOf(logs[i + 1].reviewedAt) : xMaxDays;
      segments.add(
        _Segment(
          startDay: startDay,
          endDay: endDay,
          stability: logs[i].stability,
        ),
      );
    }

    // Review marks: each plotted at the retention it had decayed to right
    // before that review (the bottom of the dip), shaped by the grade
    // given. The first review starts fresh, so it sits at the top.
    final dots = <_ReviewDot>[];
    for (var i = 0; i < logs.length; i++) {
      final x = dayOf(logs[i].reviewedAt);
      double r;
      if (i == 0) {
        r = 1;
      } else {
        final elapsed = (logs[i].reviewedAt - logs[i - 1].reviewedAt) / 86400.0;
        r = _fsrs.retrievabilityCurve(elapsed, logs[i - 1].stability);
      }
      dots.add(_ReviewDot(day: x, retention: r, grade: logs[i].grade));
    }

    final rNow = _fsrs.retrievabilityCurve(
      (nowS - lastReviewedAt) / 86400.0,
      lastStability,
    );
    final strength = (rNow * 100).round();
    final level = masteryLevelFromStability(
      isNewCard: false,
      stability: state.stability,
    );
    final status = _Status.of(rNow, dueS, nowS);

    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Strength and status.
        Row(
          children: [
            MasteryStars(level: level),
            const Spacer(),
            _StatusPill(status: status),
          ],
        ),
        const SizedBox(height: PfSpace.md),
        // The curve.
        PfPanel(
          padding: const EdgeInsets.fromLTRB(
            PfSpace.md,
            PfSpace.lg,
            PfSpace.md,
            PfSpace.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: AspectRatio(
                  aspectRatio: 1.5,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 900),
                    curve: Curves.easeOutCubic,
                    builder: (context, t, _) => CustomPaint(
                      painter: _RetentionCurvePainter(
                        segments: segments,
                        dots: dots,
                        xMaxDays: xMaxDays,
                        nowDay: dayOf(nowS),
                        dueDay: dayOf(dueS),
                        rNow: rNow,
                        targetRetention: 0.9,
                        progress: t,
                        colors: c,
                        labelStyle: theme.textTheme.labelSmall!,
                        textScaler: MediaQuery.textScalerOf(context),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: PfSpace.md),
              const _CurveLegend(),
              const SizedBox(height: PfSpace.sm),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: PfSpace.sm),
                child: Text(
                  'The line is the chance you would recall this card. It '
                  'slides down between reviews; reviewing near the due date '
                  'pushes it back up.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: PfSpace.md),
        // Plain-language stats.
        _StatGrid(
          strengthPct: strength,
          dueLabel: _formatDue(dueS, nowS),
          reviewCount: state.reviewCount,
          lapses: state.lapses,
          durabilityDays: state.stability,
          difficulty: state.difficulty,
        ),
        const SizedBox(height: PfSpace.md),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: PfSpace.xs),
          child: Text(
            _explainer(strength, status),
            style: theme.textTheme.bodySmall,
          ),
        ),
        const SizedBox(height: PfSpace.xxl),
        _HistorySection(logs: logs),
      ],
    );
  }

  String _explainer(int strength, _Status status) {
    switch (status) {
      case _Status.strong:
        return "Solid. You'd recall this about $strength% of the time right "
            "now; it won't need a refresh for a while.";
      case _Status.holding:
        return 'Holding steady at about $strength% recall. Each review '
            'stretches the gap before it fades.';
      case _Status.fading:
        return 'Starting to fade: around $strength% recall. A review soon '
            'will lock it back in.';
      case _Status.atRisk:
        return 'This one has slipped to about $strength% recall. Review it in '
            'your next round to rescue it.';
    }
  }

  static String _formatDue(int dueS, int nowS) {
    final days = (dueS - nowS) / 86400.0;
    if (days <= -1.5) return 'Overdue by ${_days((-days).round())}';
    if (days < 0.5) return 'Due today';
    if (days < 1.5) return 'Due tomorrow';
    return 'In ${_days(days.round())}';
  }
}

enum _Status {
  strong('Strong'),
  holding('Holding'),
  fading('Fading'),
  atRisk('At risk');

  const _Status(this.label);
  final String label;

  static _Status of(double rNow, int dueS, int nowS) {
    if (nowS > dueS && rNow < 0.9) {
      // Past due: bias toward urgency.
      if (rNow < 0.5) return _Status.atRisk;
      if (rNow < 0.75) return _Status.fading;
    }
    if (rNow >= 0.9) return _Status.strong;
    if (rNow >= 0.75) return _Status.holding;
    if (rNow >= 0.5) return _Status.fading;
    return _Status.atRisk;
  }
}

/// The status as a word with an icon: a filled check when strong, an
/// outlined pill with a hollow ring when at risk.
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});
  final _Status status;

  @override
  Widget build(BuildContext context) {
    final (icon, tone) = switch (status) {
      _Status.strong => (Icons.check_circle_rounded, PfTone.pass),
      _Status.holding => (Icons.trending_flat_rounded, PfTone.neutral),
      _Status.fading => (Icons.trending_down_rounded, PfTone.neutral),
      _Status.atRisk => (
          Icons.radio_button_unchecked_rounded,
          PfTone.risk,
        ),
    };
    return PfPill(
      label: status.label,
      icon: icon,
      tone: tone,
      onPanel: false,
    );
  }
}

/// What each review mark on the chart means.
class _CurveLegend extends StatelessWidget {
  const _CurveLegend();

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall;
    Widget item(MemoryMark mark, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MemoryMarkIcon(mark),
            const SizedBox(width: 5),
            Flexible(child: Text(label, style: style)),
          ],
        );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: PfSpace.lg,
      runSpacing: 6,
      children: [
        item(MemoryMark.hollow, 'Forgot'),
        item(MemoryMark.diamond, 'Hard'),
        item(MemoryMark.dot, 'Recalled'),
        item(MemoryMark.star, 'Easy'),
      ],
    );
  }
}

class _StatGrid extends StatelessWidget {
  const _StatGrid({
    required this.strengthPct,
    required this.dueLabel,
    required this.reviewCount,
    required this.lapses,
    required this.durabilityDays,
    required this.difficulty,
  });

  final int strengthPct;
  final String dueLabel;
  final int reviewCount;
  final int lapses;
  final double durabilityDays;
  final double difficulty;

  String get _durability {
    if (durabilityDays < 1) return 'Under a day';
    if (durabilityDays < 10) {
      return '${durabilityDays.toStringAsFixed(1)} days';
    }
    return '${durabilityDays.round()} days';
  }

  /// FSRS difficulty runs 1-10; students get the plain read.
  String get _difficultyLabel {
    if (difficulty < 4) return 'Easy';
    if (difficulty < 7) return 'Medium';
    return 'Hard';
  }

  @override
  Widget build(BuildContext context) {
    final cells = <(String, String)>[
      ('$strengthPct%', 'Recall now'),
      (dueLabel, 'Next review'),
      (_durability, 'Memory lasts'),
      ('$reviewCount', 'Times reviewed'),
      ('$lapses', 'Times forgotten'),
      // Plain word only: the raw 1-10 FSRS scalar is an internal and
      // stays internal (audit F17).
      (_difficultyLabel, 'Difficulty for you'),
    ];
    // Two columns, or one once the text is large enough that two would
    // break words.
    final columns = MediaQuery.textScalerOf(context).scale(1) > 1.35 ? 1 : 2;
    return PfPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < cells.length; i += columns) ...[
            if (i > 0) const SizedBox(height: PfSpace.lg),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var j = i; j < i + columns && j < cells.length; j++) ...[
                  if (j > i) const SizedBox(width: PfSpace.md),
                  Expanded(
                    child: _StatCell(value: cells[j].$1, label: cells[j].$2),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PfEyebrow(label),
            const SizedBox(height: PfSpace.xs),
            Text(
              value,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
}

// ── Painter ──────────────────────────────────────────────────────────────

class _Segment {
  const _Segment({
    required this.startDay,
    required this.endDay,
    required this.stability,
  });
  final double startDay;
  final double endDay;
  final double stability;
}

class _ReviewDot {
  const _ReviewDot({
    required this.day,
    required this.retention,
    required this.grade,
  });
  final double day;
  final double retention;
  final int grade; // 0 again, 1 hard, 2 good, 3 easy
}

MemoryMark _gradeMark(int grade) {
  switch (grade) {
    case 0:
      return MemoryMark.hollow; // again
    case 1:
      return MemoryMark.diamond; // hard
    case 3:
      return MemoryMark.star; // easy
    case 2:
    default:
      return MemoryMark.dot; // good
  }
}

class _RetentionCurvePainter extends CustomPainter {
  _RetentionCurvePainter({
    required this.segments,
    required this.dots,
    required this.xMaxDays,
    required this.nowDay,
    required this.dueDay,
    required this.rNow,
    required this.targetRetention,
    required this.progress,
    required this.colors,
    required this.labelStyle,
    required this.textScaler,
  });

  final List<_Segment> segments;
  final List<_ReviewDot> dots;
  final double xMaxDays;
  final double nowDay;
  final double dueDay;
  final double rNow;
  final double targetRetention;
  final double progress; // 0..1 entrance reveal
  final PfColors colors;
  final TextStyle labelStyle;
  final TextScaler textScaler;

  static const _fsrs = FSRS();
  static const _padL = 6.0;
  static const _padR = 6.0;
  static const _padT = 8.0;

  TextPainter _label(String text, Color color) => TextPainter(
        text: TextSpan(
          text: text,
          style: labelStyle.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final dueLabel = _label('Due', colors.ink);
    final nowLabel = _label('Now', colors.ink2);
    // Room under the plot for the two labels, at any text size.
    final padB = math.max(dueLabel.height, nowLabel.height) + 8;

    final plotW = size.width - _padL - _padR;
    final plotH = size.height - _padT - padB;
    if (plotW <= 0 || plotH <= 0) return;

    double xToPx(double day) => _padL + (day / xMaxDays) * plotW;
    double yToPx(double r) => _padT + (1 - r.clamp(0.0, 1.0)) * plotH;

    // Horizontal gridlines at 25/50/75/100%.
    final gridPaint = Paint()
      ..color = colors.line
      ..strokeWidth = 1;
    for (final r in [0.25, 0.5, 0.75, 1.0]) {
      final y = yToPx(r);
      canvas.drawLine(
        Offset(_padL, y),
        Offset(size.width - _padR, y),
        gridPaint,
      );
    }

    // Target retention line (90%): dashed, the "review before this" floor.
    _drawDashedLine(
      canvas,
      Offset(_padL, yToPx(targetRetention)),
      Offset(size.width - _padR, yToPx(targetRetention)),
      Paint()
        ..color = colors.ink3
        ..strokeWidth = 1.2,
    );

    // Build the sawtooth curve path by sampling each segment.
    final path = Path();
    var started = false;
    final revealDay = xMaxDays * progress;
    for (final seg in segments) {
      final segStart = seg.startDay;
      final segEnd = math.min(seg.endDay, revealDay);
      if (segEnd < segStart) break;
      const steps = 24;
      for (var i = 0; i <= steps; i++) {
        final day = segStart + (segEnd - segStart) * (i / steps);
        final elapsed = day - seg.startDay;
        final r = _fsrs.retrievabilityCurve(elapsed, seg.stability);
        final p = Offset(xToPx(day), yToPx(r));
        if (!started) {
          path.moveTo(p.dx, p.dy);
          started = true;
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      if (seg.endDay > revealDay) break;
    }

    if (started) {
      // A soft wash under the curve.
      final fill = Path.from(path)
        ..lineTo(xToPx(math.min(revealDay, xMaxDays)), yToPx(0))
        ..lineTo(xToPx(0), yToPx(0))
        ..close();
      canvas.drawPath(
        fill,
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(0, _padT),
            Offset(0, _padT + plotH),
            [colors.ink.withOpacity(0.12), colors.ink.withOpacity(0.01)],
          ),
      );
      // Stroke the curve.
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round
          ..color = colors.ink,
      );
    }

    // Where the two labels go. Each is centered under its line, moved
    // apart when the lines are close, and kept inside the chart.
    final showDue = dueDay >= 0 && dueDay <= xMaxDays;
    final nowInRange = nowDay >= 0 && nowDay <= xMaxDays;
    final xDue = xToPx(dueDay);
    final xNow = xToPx(nowDay);
    var dueLeft = xDue - dueLabel.width / 2;
    var nowLeft = xNow - nowLabel.width / 2;
    if (showDue && nowInRange) {
      const gap = 6.0;
      final nowFirst = xNow <= xDue;
      final firstW = nowFirst ? nowLabel.width : dueLabel.width;
      final secondW = nowFirst ? dueLabel.width : nowLabel.width;
      var first = nowFirst ? nowLeft : dueLeft;
      var second = nowFirst ? dueLeft : nowLeft;
      if (first + firstW + gap > second) {
        final mid = (xNow + xDue) / 2;
        first = mid - gap / 2 - firstW;
        second = mid + gap / 2;
      }
      if (second + secondW > size.width) {
        second = size.width - secondW;
        first = math.min(first, second - gap - firstW);
      }
      if (first < 0) {
        first = 0;
        second = math.max(second, firstW + gap);
      }
      nowLeft = nowFirst ? first : second;
      dueLeft = nowFirst ? second : first;
    } else {
      dueLeft = dueLeft
          .clamp(0.0, math.max(0.0, size.width - dueLabel.width))
          .toDouble();
      nowLeft = nowLeft
          .clamp(0.0, math.max(0.0, size.width - nowLabel.width))
          .toDouble();
    }
    final labelTop = size.height - padB + 6;

    // Due: a dashed vertical line and the word.
    if (showDue) {
      _drawDashedLine(
        canvas,
        Offset(xDue, _padT),
        Offset(xDue, _padT + plotH),
        Paint()
          ..color = colors.ink
          ..strokeWidth = 1.5,
      );
      dueLabel.paint(canvas, Offset(dueLeft, labelTop));
    }

    // Now: a solid vertical line, the word, and the current-recall dot
    // (only once revealed).
    if (nowDay >= 0 && nowDay <= revealDay + 0.0001) {
      canvas.drawLine(
        Offset(xNow, _padT),
        Offset(xNow, _padT + plotH),
        Paint()
          ..color = colors.ink3
          ..strokeWidth = 1.5,
      );
      nowLabel.paint(canvas, Offset(nowLeft, labelTop));
      // The one accent on the chart: where you are right now.
      final dotPos = Offset(xNow, yToPx(rNow));
      canvas.drawCircle(dotPos, 6.5, Paint()..color = colors.accent);
      canvas.drawCircle(
        dotPos,
        6.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = colors.ink,
      );
    }

    // Review marks, shaped by grade, at the dip each review recovered from.
    for (final d in dots) {
      if (d.day > revealDay + 0.0001) continue;
      paintMemoryMark(
        canvas,
        Offset(xToPx(d.day), yToPx(d.retention)),
        4.5,
        _gradeMark(d.grade),
        colors,
      );
    }
  }

  void _drawDashedLine(Canvas canvas, Offset a, Offset b, Paint paint) {
    const dash = 4.0;
    const gap = 3.0;
    final total = (b - a).distance;
    final dir = (b - a) / total;
    var drawn = 0.0;
    while (drawn < total) {
      final start = a + dir * drawn;
      final end = a + dir * math.min(drawn + dash, total);
      canvas.drawLine(start, end, paint);
      drawn += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _RetentionCurvePainter old) =>
      old.progress != progress ||
      old.segments != segments ||
      old.rNow != rNow ||
      old.colors != colors ||
      old.labelStyle != labelStyle ||
      old.textScaler != textScaler;
}

// ── Data + provider ────────────────────────────────────────────────────────

class _CardRetention {
  const _CardRetention({
    required this.card,
    required this.state,
    required this.logs,
  });
  final LocalCard? card;
  final CardMemoryState? state;
  final List<ReviewLog> logs;
}

final _cardRetentionProvider =
    FutureProvider.family<_CardRetention, String>((ref, cardId) async {
  // Refresh whenever a grade is recorded so the curve stays live.
  ref.watch(sessionTickProvider);
  final db = ref.watch(databaseProvider);
  final card = await db.cardsDao.cardById(cardId);
  final state = await db.reviewsDao.stateFor(cardId);
  final logs = await db.reviewsDao.logsForCard(cardId);
  return _CardRetention(card: card, state: state, logs: logs);
});

/// Per-review history: when, how it was graded, and the interval FSRS
/// granted as a result. Newest first.
class _HistorySection extends StatelessWidget {
  const _HistorySection({required this.logs});

  final List<ReviewLog> logs;

  /// The grade as a word with an icon. "Again" is an outlined pill with a
  /// hollow ring; the recalled grades are filled.
  Widget _gradePill(int grade) {
    final (label, icon, tone) = switch (grade.clamp(0, 3)) {
      0 => ('Again', Icons.radio_button_unchecked_rounded, PfTone.risk),
      1 => ('Hard', Icons.trending_flat_rounded, PfTone.neutral),
      3 => ('Easy', Icons.star_rounded, PfTone.pass),
      _ => ('Good', Icons.check_rounded, PfTone.pass),
    };
    return PfPill(label: label, icon: icon, tone: tone);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final rows = logs.reversed.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PfSectionTitle('Review history'),
        const SizedBox(height: PfSpace.md),
        PfPanel(
          padding: const EdgeInsets.symmetric(
            horizontal: PfSpace.xl,
            vertical: PfSpace.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, log) in rows.indexed) ...[
                if (i > 0) Divider(height: 1, color: c.line),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: PfSpace.md),
                  child: MergeSemantics(
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _readableDay(log.reviewedAt),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                log.intervalDays < 1
                                    ? 'Next review the same day'
                                    : 'Next review in '
                                        '${_days(log.intervalDays)}',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: PfSpace.md),
                        _gradePill(log.grade),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
