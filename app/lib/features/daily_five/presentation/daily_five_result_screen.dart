// lib/features/daily_five/presentation/daily_five_result_screen.dart
//
// The result of Today's 5: the score, a mark for each question, how it
// compares, the class's best three, and each question with its answer.
//
// Right and wrong are never colour alone: a right answer is a filled
// circle with a check and the word "Correct", a miss is a hollow circle
// with a cross and the word "Missed".

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/feedback/pf_feedback.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../../core/reports/content_report.dart';
import '../../fcle/domain/fcle_question.dart';
import '../../fcle/domain/server_ids.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/report_problem_button.dart';
import '../application/daily_five_providers.dart';
import '../data/daily_five_api.dart';

class DailyFiveResultArgs {
  const DailyFiveResultArgs({required this.five, this.fresh = false});

  final DailyFive five;

  /// True when the student has just finished: the screen marks the moment
  /// once. False when they come back to look.
  final bool fresh;
}

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// "tomorrow at noon", "today at 9 AM": when the next five arrive, in the
/// phone's own time.
String nextFiveLabel(DateTime closesAt, DateTime now) {
  final at = closesAt.toLocal();
  final local = now.toLocal();
  final sameDay =
      at.year == local.year && at.month == local.month && at.day == local.day;
  final String time;
  if (at.minute == 0 && at.hour == 12) {
    time = 'noon';
  } else if (at.minute == 0 && at.hour == 0) {
    time = 'midnight';
  } else {
    final hour = at.hour % 12 == 0 ? 12 : at.hour % 12;
    final minute = at.minute == 0 ? '' : ':${at.minute.toString().padLeft(2, '0')}';
    time = '$hour$minute ${at.hour < 12 ? 'AM' : 'PM'}';
  }
  return '${sameDay ? 'today' : 'tomorrow'} at $time';
}

/// The line under the score that says how it compares.
String comparisonHeadline(DailyFiveState s) {
  final beat = s.beatPercent;
  if (beat != null) {
    return s.campus
        ? 'You beat $beat% of your campus today'
        : 'You beat $beat% of everyone who played today';
  }
  final others = s.everyonePlayed - 1;
  if (others <= 0) return 'You are the first to play today';
  return others == 1
      ? '1 other person has played today'
      : '$others other people have played today';
}

/// Where the viewer stands in their class, and how much of it has played.
String classLine(DailyFiveClass c) {
  final rank = c.rank;
  final played = '${c.played} of ${c.members} classmates have played.';
  return rank == null
      ? played
      : '${ordinal(rank)} of ${c.played} in your class so far. $played';
}

/// What gets shared: the score and the pattern of marks, never a name.
String shareText(DailyFiveResult me) {
  final marks = me.answers.map((a) => a.correct ? '✓' : '✗').join(' ');
  return "Today's 5 on Politiface: ${me.score} of 5 in "
      '${clockLabel(me.seconds)}.\n$marks';
}

class DailyFiveResultScreen extends ConsumerStatefulWidget {
  const DailyFiveResultScreen({required this.args, super.key});

  final DailyFiveResultArgs args;

  @override
  ConsumerState<DailyFiveResultScreen> createState() =>
      _DailyFiveResultScreenState();
}

class _DailyFiveResultScreenState extends ConsumerState<DailyFiveResultScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.args.fresh) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(feedbackProvider).play(PfMoment.complete);
      });
    }
  }

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final five = widget.args.five;
    final state = five.state;
    final me = state.me;
    if (me == null) {
      // Reached without an attempt (a stale link): nothing to show.
      return Scaffold(
        appBar: AppBar(title: const Text("Today's 5")),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(PfSpace.page),
            child: PfButton(label: 'Back', onPressed: _close),
          ),
        ),
      );
    }

    final day = DateTime.tryParse(state.day);
    final byId = {
      for (final q in five.questions) serverUuidForQuestion(q.id): q,
    };
    final classInfo = state.classInfo;
    final beat = state.beatPercent;

    return Scaffold(
      appBar: AppBar(
        title: const Text("Today's 5"),
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close_rounded),
          onPressed: _close,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          PfSpace.page,
          PfSpace.sm,
          PfSpace.page,
          PfSpace.xxl,
        ),
        children: [
          if (day != null) PfEyebrow(_weekdays[day.weekday - 1]),
          const SizedBox(height: PfSpace.xs),
          Semantics(
            header: true,
            label: '${me.score} of 5 correct, in ${clockLabel(me.seconds)}',
            child: ExcludeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text('${me.score} of 5', style: theme.textTheme.displayLarge),
                  const SizedBox(width: PfSpace.md),
                  Flexible(
                    child: Text(
                      'in ${clockLabel(me.seconds)}',
                      style:
                          theme.textTheme.bodyLarge?.copyWith(color: c.ink2),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: PfSpace.md),
          Wrap(
            spacing: PfSpace.sm,
            runSpacing: PfSpace.sm,
            children: [
              for (final (i, a) in me.answers.indexed)
                _Mark(number: i + 1, correct: a.correct),
            ],
          ),
          const SizedBox(height: PfSpace.xl),
          PfPanel(
            color: c.accentSoft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  comparisonHeadline(state),
                  style: theme.textTheme.headlineSmall,
                ),
                if (beat != null) ...[
                  const SizedBox(height: PfSpace.md),
                  ExcludeSemantics(
                    child: PfProgressBar(value: beat / 100),
                  ),
                ],
                if (classInfo != null) ...[
                  const SizedBox(height: PfSpace.md),
                  Text(
                    classLine(classInfo),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: c.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (classInfo != null && classInfo.top.isNotEmpty) ...[
            const SizedBox(height: PfSpace.xl),
            PfSectionTitle('Top of ${classInfo.name}'),
            const SizedBox(height: PfSpace.md),
            PfPanel(
              padding: const EdgeInsets.symmetric(
                horizontal: PfSpace.lg,
                vertical: PfSpace.xs,
              ),
              child: Column(
                children: [
                  for (final (i, s) in classInfo.top.indexed) ...[
                    if (i > 0) Divider(color: c.line),
                    _StandingRow(place: i + 1, standing: s),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: PfSpace.xl),
          const PfSectionTitle('Your answers'),
          const SizedBox(height: PfSpace.md),
          PfGroup(
            children: [
              for (final (i, a) in me.answers.indexed)
                if (byId[a.questionId] case final q?)
                  PfListRow(
                    icon: a.correct
                        ? Icons.check_circle_rounded
                        : Icons.cancel_outlined,
                    title: q.stem,
                    subtitle: 'Question ${i + 1}, '
                        '${a.correct ? 'correct' : 'missed'}',
                    chevron: true,
                    onTap: () => _showAnswer(context, i + 1, q, a),
                  ),
            ],
          ),
          const SizedBox(height: PfSpace.xl),
          PfButton(
            label: 'Share result',
            kind: PfButtonKind.outline,
            icon: Icons.ios_share_rounded,
            onPressed: () => Share.share(shareText(me)),
          ),
          const SizedBox(height: PfSpace.lg),
          Text(
            'One try a day. The next five arrive '
            '${nextFiveLabel(state.closesAt, DateTime.now())}.',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelMedium,
          ),
        ],
      ),
    );
  }

  void _showAnswer(
    BuildContext context,
    int number,
    FcleQuestion q,
    DailyFiveAnswer a,
  ) {
    PfHaptics.select();
    String optionText(String key) {
      for (final o in q.options) {
        if (o.key == key) return '${o.key.toUpperCase()}. ${o.text}';
      }
      return key.toUpperCase();
    }

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        final theme = Theme.of(context);
        final c = context.pf;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              PfSpace.page,
              0,
              PfSpace.page,
              PfSpace.xl,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: PfEyebrow('Question $number, ${q.domain.label}'),
                    ),
                    ReportProblemButton(
                      target: ContentReportTarget.question(
                        q,
                        surface: 'daily_five_result',
                        type: ReportContentType.dailyFive,
                      ),
                    ),
                  ],
                ),
                Text(q.stem, style: theme.textTheme.titleLarge),
                const SizedBox(height: PfSpace.lg),
                PfEyebrow(
                  a.correct ? 'Your answer, correct' : 'Your answer, missed',
                ),
                const SizedBox(height: 2),
                Text(
                  optionText(a.chosenKey),
                  style: theme.textTheme.bodyLarge,
                ),
                if (!a.correct) ...[
                  const SizedBox(height: PfSpace.md),
                  const PfEyebrow('Correct answer'),
                  const SizedBox(height: 2),
                  Text(
                    optionText(q.answerKey),
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
                const SizedBox(height: PfSpace.lg),
                Text(
                  q.explanation,
                  style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// One question's mark: filled with a check when right, hollow with a
/// cross when missed.
class _Mark extends StatelessWidget {
  const _Mark({required this.number, required this.correct});

  final int number;
  final bool correct;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    return Semantics(
      // Its own stop for a screen reader, so the five marks are read one
      // by one and not as a single run.
      container: true,
      label: 'Question $number, ${correct ? 'correct' : 'missed'}',
      child: ExcludeSemantics(
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: correct ? c.pass : Colors.transparent,
            border: correct ? null : Border.all(color: c.ink, width: 2.5),
          ),
          child: Icon(
            correct ? Icons.check_rounded : Icons.close_rounded,
            size: 24,
            color: correct ? c.canvas : c.ink,
          ),
        ),
      ),
    );
  }
}

class _StandingRow extends StatelessWidget {
  const _StandingRow({required this.place, required this.standing});

  final int place;
  final DailyFiveStanding standing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final s = standing;
    return Semantics(
      label: '${ordinal(place)}, ${s.you ? 'you' : s.handle}, '
          '${s.score} of 5, in ${clockLabel(s.seconds)}',
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              SizedBox(
                width: 28,
                child: Text('$place', style: theme.textTheme.titleMedium),
              ),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        s.handle,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight:
                              s.you ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ),
                    if (s.you) ...[
                      const SizedBox(width: PfSpace.sm),
                      const PfPill(label: 'You', tone: PfTone.strong),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: PfSpace.sm),
              Text(
                '${s.score} of 5, ${clockLabel(s.seconds)}',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: c.ink2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
