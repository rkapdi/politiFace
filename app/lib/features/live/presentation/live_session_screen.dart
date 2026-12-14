// lib/features/live/presentation/live_session_screen.dart
//
// The student side of a live class session. Four faces, one screen:
// lobby (waiting for the professor), question (countdown + lock a choice,
// zero correctness shown), reveal (my verdict, the correct answer, the
// explanation, per-option counts, standings), and ended (podium + my
// rank). Leaving mid-session asks first; sounds respect the ringer and
// skip appear-timed effects under VoiceOver.
//
// Nothing here reads by colour alone. The countdown is a number as well
// as a bar; a locked choice is an outlined tile with a filled badge and a
// label; the reveal marks right and wrong with an icon and words; the
// student's own standing carries a "You" label.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/feedback/pf_feedback.dart';
import '../../shared/widgets/feedback_motion.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../application/live_session_controller.dart';
import '../data/live_session_api.dart';

class LiveSessionScreen extends ConsumerStatefulWidget {
  const LiveSessionScreen({required this.args, super.key});

  final LiveSessionArgs args;

  @override
  ConsumerState<LiveSessionScreen> createState() => _LiveSessionScreenState();
}

class _LiveSessionScreenState extends ConsumerState<LiveSessionScreen> {
  /// The question id whose reveal already played its sound, so a rebuild
  /// or late standings refresh never replays it.
  String? _revealSoundedFor;

  Future<bool> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave the live session?'),
        content: const Text(
          'You can rejoin while it is running, but questions do not wait.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Stay'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    return leave ?? false;
  }

  void _exit() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/leaderboard');
    }
  }

  void _onSessionStarting() {
    // Lobby → first question: a cue that the wait is over. PfFeedback
    // keeps the sound off under VoiceOver; the haptic still plays.
    ref.read(feedbackProvider).play(PfMoment.joined);
  }

  /// The last seconds of a question, for a student who has not locked an
  /// answer in: ticks that speed up as time runs out. Felt, not heard, and
  /// quieter than the rest of the app: a classroom of phones should not
  /// all sound at once. Stops the moment an answer is locked.
  void _maybeCountDown(LiveSessionState state) {
    final feedback = ref.read(feedbackProvider);
    if (state.phase != LivePhase.question ||
        state.lockedKey != null ||
        state.questionSeconds <= PfFeedback.countdownSeconds * 2) {
      feedback.resetCountdown();
      return;
    }
    feedback.countdown(remainingSeconds: state.remainingSeconds);
  }

  void _onRevealData(LiveSessionState state) {
    final reveal = state.reveal;
    if (reveal == null || _revealSoundedFor == reveal.questionId) return;
    _revealSoundedFor = reveal.questionId;
    final outcome = state.outcome;
    // Only mark an actual verdict. LiveOutcome.unanswered (time ran out)
    // stays silent and still, never the missed-answer feedback, which
    // would falsely tell a student they answered wrong. PfFeedback keeps
    // the sound off under VoiceOver so it never lands on top of the
    // announcement below; the haptic plays either way, so the reveal is
    // felt even with the phone on silent.
    if (outcome == LiveOutcome.correct || outcome == LiveOutcome.incorrect) {
      ref
          .read(feedbackProvider)
          .reveal(correct: outcome == LiveOutcome.correct);
    }
    final answer = reveal.correctKey.toUpperCase();
    unawaited(
      SemanticsService.announce(
        switch (outcome) {
          LiveOutcome.correct => 'Correct. The answer is $answer.',
          LiveOutcome.incorrect => 'Incorrect. The answer is $answer.',
          _ => 'Time ran out. The answer is $answer.',
        },
        TextDirection.ltr,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final api = ref.watch(liveSessionApiProvider);
    if (api == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Live session')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(PfSpace.xxl),
            child: Text(
              'Live sessions are not available in this build.',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyLarge
                  ?.copyWith(color: context.pf.ink2),
            ),
          ),
        ),
      );
    }

    final state = ref.watch(liveSessionControllerProvider(widget.args));
    ref.listen(liveSessionControllerProvider(widget.args), (previous, next) {
      if (previous?.phase == LivePhase.lobby &&
          next.phase == LivePhase.question) {
        _onSessionStarting();
      }
      if (next.reveal != null &&
          previous?.reveal?.questionId != next.reveal!.questionId) {
        _onRevealData(next);
      }
      _maybeCountDown(next);
      // The session ended while this student was in it: the podium moment.
      final was = previous?.phase;
      if (next.phase == LivePhase.ended &&
          (was == LivePhase.question || was == LivePhase.reveal)) {
        final rank = next.myStanding?.rank;
        ref.read(feedbackProvider).play(
              rank != null && rank <= 3
                  ? PfMoment.milestone
                  : PfMoment.complete,
            );
      }
    });

    final ended = state.phase == LivePhase.ended;
    return PopScope(
      canPop: ended,
      onPopInvoked: (didPop) async {
        if (didPop) return;
        final router = GoRouter.of(context);
        if (await _confirmLeave() && mounted) router.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(state.title),
          leading: IconButton(
            tooltip: ended ? 'Exit' : 'Leave session',
            icon: const CloseButtonIcon(),
            onPressed: () async {
              if (ended) {
                _exit();
                return;
              }
              final router = GoRouter.of(context);
              if (await _confirmLeave() && mounted) router.pop();
            },
          ),
        ),
        body: switch (state.phase) {
          LivePhase.connecting =>
            const Center(child: CircularProgressIndicator()),
          LivePhase.lobby => _LobbyView(sessionId: widget.args.sessionId),
          LivePhase.question => _QuestionView(
              state: state,
              onChoose: (key) {
                ref.read(feedbackProvider).play(PfMoment.answerLocked);
                unawaited(
                  ref
                      .read(liveSessionControllerProvider(widget.args).notifier)
                      .selectAnswer(key),
                );
              },
            ),
          LivePhase.reveal => _RevealView(state: state),
          LivePhase.ended => _EndedView(state: state, onExit: _exit),
        },
      ),
    );
  }
}

// ── lobby ───────────────────────────────────────────────────────────────────

class _LobbyView extends ConsumerStatefulWidget {
  const _LobbyView({required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<_LobbyView> createState() => _LobbyViewState();
}

class _LobbyViewState extends ConsumerState<_LobbyView> {
  /// Headcount of public.live_participants, polled rather than pushed:
  /// Realtime is optional here and a 5-second poll is plenty responsive
  /// for a number nobody is staring at a countdown for.
  int? _count;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _fetchCount());
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _fetchCount());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _fetchCount() async {
    final api = ref.read(liveSessionApiProvider);
    if (api == null || !mounted) return;
    try {
      final count = await api.participantCount(widget.sessionId);
      if (mounted) setState(() => _count = count);
    } catch (_) {
      // Offline blip: keep the last known count; the next tick retries.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final count = _count;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(PfSpace.xxl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ExcludeSemantics(
              child: Container(
                width: 72,
                height: 72,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.sensors_rounded, size: 32, color: c.ink),
              ),
            ),
            const SizedBox(height: PfSpace.xl),
            Text(
              'Waiting for your professor to start',
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: PfSpace.md),
            const _AnimatedDots(),
            if (count != null) ...[
              const SizedBox(height: PfSpace.lg),
              PfPill(
                label: '$count in the lobby',
                icon: Icons.group_outlined,
                onPanel: false,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Three dots breathing in sequence. Subtle by design; stands still when
/// the platform asks for reduced animations.
class _AnimatedDots extends StatefulWidget {
  const _AnimatedDots();

  @override
  State<_AnimatedDots> createState() => _AnimatedDotsState();
}

class _AnimatedDotsState extends State<_AnimatedDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dot = context.pf.ink3;
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
      _controller.stop();
    }
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Opacity(
                  opacity: 0.25 +
                      0.75 *
                          (1 - ((_controller.value * 3 - i) % 3).clamp(0, 1)),
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: dot,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ── question ────────────────────────────────────────────────────────────────

/// "Question 2 of 5", the quiet line above a stem.
class _QuestionCount extends StatelessWidget {
  const _QuestionCount({required this.state});

  final LiveSessionState state;

  @override
  Widget build(BuildContext context) =>
      PfEyebrow('Question ${state.index + 1} of ${state.total}');
}

/// The time left on a question: a bar and the number beside it, so the
/// time is readable at a glance and never only as a length. In the last
/// ten seconds the bar thickens and turns hollow, and the number beats
/// once a second until the student locks an answer in.
class _Countdown extends StatelessWidget {
  const _Countdown({required this.state});

  final LiveSessionState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locked = state.lockedKey != null;
    final fraction = state.questionSeconds == 0
        ? 0.0
        : (state.remainingSeconds / state.questionSeconds).clamp(0.0, 1.0);
    // Absolute seconds, not a fraction, so a 60-second question and a
    // 30-second question feel the same at the end.
    final urgent = state.remainingSeconds <= 10 && state.remainingSeconds > 0;
    final seconds = state.remainingSeconds.ceil();
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    final number = Text(
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
      style: theme.textTheme.titleLarge?.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

    return Semantics(
      label: '$seconds seconds left',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            PfSpace.page,
            PfSpace.xs,
            PfSpace.page,
            0,
          ),
          child: Row(
            children: [
              Expanded(
                child: PfProgressBar(
                  value: fraction,
                  height: urgent ? 12 : 8,
                  below: urgent,
                  onPanel: false,
                ),
              ),
              const SizedBox(width: PfSpace.md),
              Icon(Icons.timer_outlined, size: 18, color: context.pf.ink2),
              const SizedBox(width: PfSpace.xs),
              if (urgent && !locked && !reduceMotion)
                TweenAnimationBuilder<double>(
                  key: ValueKey(seconds),
                  tween: Tween(begin: 1.25, end: 1),
                  duration: const Duration(milliseconds: 350),
                  builder: (context, scale, child) =>
                      Transform.scale(scale: scale, child: child),
                  child: number,
                )
              else
                number,
            ],
          ),
        ),
      ),
    );
  }
}

class _QuestionView extends StatelessWidget {
  const _QuestionView({required this.state, required this.onChoose});

  final LiveSessionState state;
  final void Function(String key) onChoose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final question = state.question;
    final locked = state.lockedKey != null;

    return Column(
      children: [
        _Countdown(state: state),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              PfSpace.page,
              PfSpace.lg,
              PfSpace.page,
              PfSpace.xl,
            ),
            children: [
              _QuestionCount(state: state),
              const SizedBox(height: PfSpace.sm),
              if (question != null) ...[
                Text(question.stem, style: theme.textTheme.headlineSmall),
                const SizedBox(height: PfSpace.xl),
                for (final option in question.options)
                  _LiveOptionTile(
                    option: option,
                    locked: locked,
                    isChosen: option.key == state.lockedKey,
                    onTap: () => onChoose(option.key),
                  ),
              ] else
                const Padding(
                  padding: EdgeInsets.only(top: 48),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (locked) ...[
                const SizedBox(height: PfSpace.sm),
                Center(child: _LockedStatus(sending: state.submitting)),
                const SizedBox(height: PfSpace.sm),
                Text(
                  'The answer arrives with the reveal.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ],
              if (state.notice != null) ...[
                const SizedBox(height: PfSpace.md),
                Text(
                  state.notice!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: c.ink2,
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

/// "Sending" while the answer is on its way, then "Locked in" with a lock.
class _LockedStatus extends StatelessWidget {
  const _LockedStatus({required this.sending});

  final bool sending;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: ShapeDecoration(
        color: c.strong,
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (sending)
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: c.onStrong,
              ),
            )
          else
            Icon(Icons.lock_rounded, size: 16, color: c.onStrong),
          const SizedBox(width: PfSpace.sm),
          Flexible(
            child: Text(
              sending ? 'Sending' : 'Locked in',
              style: Theme.of(context)
                  .textTheme
                  .labelLarge
                  ?.copyWith(color: c.onStrong),
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveOptionTile extends StatelessWidget {
  const _LiveOptionTile({
    required this.option,
    required this.locked,
    required this.isChosen,
    required this.onTap,
  });

  final LiveOption option;
  final bool locked;
  final bool isChosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: PfSpace.sm),
        child: MergeSemantics(
          child: Semantics(
            button: true,
            selected: isChosen,
            label: isChosen ? 'Your locked choice.' : null,
            // The tap is taken here rather than by the tile: locking an
            // answer is marked by the screen's one firm pulse, and the
            // tile's own selection tick would land in front of it.
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: locked ? null : onTap,
              // Once a choice is locked the others step back; the chosen
              // tile keeps its outline, filled badge and label. Nothing
              // here says which answer is right.
              child: PfOptionTile(
                letter: option.key,
                text: option.text,
                state: isChosen
                    ? PfOptionState.selected
                    : locked
                        ? PfOptionState.dimmed
                        : PfOptionState.idle,
                statusLabel: isChosen ? 'Your answer' : null,
              ),
            ),
          ),
        ),
      );
}

// ── reveal ──────────────────────────────────────────────────────────────────

class _RevealView extends StatelessWidget {
  const _RevealView({required this.state});

  final LiveSessionState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final question = state.question;
    final reveal = state.reveal;
    if (question == null || reveal == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final outcome = state.outcome;
    final totalAnswers = reveal.counts.values.fold<int>(0, (sum, n) => sum + n);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        PfSpace.page,
        PfSpace.sm,
        PfSpace.page,
        PfSpace.xxl,
      ),
      children: [
        _QuestionCount(state: state),
        const SizedBox(height: PfSpace.sm),
        _OutcomeBanner(outcome: outcome),
        const SizedBox(height: PfSpace.lg),
        Text(question.stem, style: theme.textTheme.headlineSmall),
        const SizedBox(height: PfSpace.lg),
        for (final option in question.options)
          _RevealOptionTile(
            option: option,
            isAnswer: option.key == reveal.correctKey,
            isChosen: option.key == state.lockedKey && state.answerAccepted,
            count: reveal.counts[option.key] ?? 0,
            totalAnswers: totalAnswers,
          ),
        if (reveal.explanation.isNotEmpty) ...[
          const SizedBox(height: PfSpace.xs),
          PfPanel(
            padding: const EdgeInsets.all(PfSpace.lg),
            radius: PfRadius.lg,
            child: Text(
              reveal.explanation,
              style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
            ),
          ),
        ],
        if (state.standings.isNotEmpty) ...[
          const SizedBox(height: PfSpace.xl),
          const PfSectionTitle('Standings'),
          const SizedBox(height: PfSpace.md),
          _StandingsList(standings: state.standings, topCount: 5),
        ],
        const SizedBox(height: PfSpace.lg),
        Text(
          'Next question when your professor moves on.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// The student's verdict for the question, as a shape, an icon and words:
/// a filled card with a check for right, an outlined card with a cross
/// for wrong, a quiet card with an hourglass when time ran out.
class _OutcomeBanner extends StatelessWidget {
  const _OutcomeBanner({required this.outcome});

  final LiveOutcome? outcome;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final (label, icon, fill, ink, iconColor, side) = switch (outcome) {
      LiveOutcome.correct => (
          'Correct',
          Icons.check_circle_rounded,
          c.passSoft,
          c.onPassSoft,
          c.pass,
          BorderSide(color: c.pass, width: 1.5),
        ),
      LiveOutcome.incorrect => (
          'Incorrect',
          Icons.cancel_outlined,
          c.riskSoft,
          c.ink,
          c.risk,
          BorderSide(color: c.riskLine, width: 1.5),
        ),
      _ => (
          'Too late for this one',
          Icons.hourglass_bottom_rounded,
          c.control,
          c.ink,
          c.ink2,
          BorderSide.none,
        ),
    };
    return PfPanel(
      color: fill,
      border: side,
      radius: PfRadius.lg,
      padding: const EdgeInsets.symmetric(
        horizontal: PfSpace.lg,
        vertical: PfSpace.md,
      ),
      child: Row(
        children: [
          Icon(icon, color: iconColor, size: 24),
          const SizedBox(width: PfSpace.md),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.titleLarge?.copyWith(color: ink),
            ),
          ),
        ],
      ),
    );
  }
}

class _RevealOptionTile extends StatelessWidget {
  const _RevealOptionTile({
    required this.option,
    required this.isAnswer,
    required this.isChosen,
    required this.count,
    required this.totalAnswers,
  });

  final LiveOption option;
  final bool isAnswer;
  final bool isChosen;
  final int count;
  final int totalAnswers;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fraction = totalAnswers == 0 ? 0.0 : count / totalAnswers;
    final reactionKind = !isChosen
        ? AnswerReactionKind.none
        : isAnswer
            ? AnswerReactionKind.correct
            : AnswerReactionKind.wrong;

    return AnswerReaction(
      kind: reactionKind,
      child: Padding(
        padding: const EdgeInsets.only(bottom: PfSpace.md),
        child: MergeSemantics(
          child: Semantics(
            label: isAnswer
                ? 'Correct answer. $count answered this.'
                : isChosen
                    ? 'Your choice, incorrect. $count answered this.'
                    : '$count answered this.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Right is a filled tile with a check; the student's wrong
                // pick is an outlined tile with a cross. Each also says so
                // in words.
                PfOptionTile(
                  letter: option.key,
                  text: option.text,
                  state: isAnswer
                      ? PfOptionState.correct
                      : isChosen
                          ? PfOptionState.wrong
                          : PfOptionState.dimmed,
                  statusLabel: isAnswer
                      ? (isChosen ? 'Correct, your answer' : 'Correct answer')
                      : isChosen
                          ? 'Your answer, incorrect'
                          : null,
                ),
                // The class's answer spread: a small bar per option, solid
                // under the right answer and hollow under the others, with
                // the count beside it.
                ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      PfSpace.lg,
                      PfSpace.xs,
                      PfSpace.lg,
                      0,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: PfProgressBar(
                            value: fraction,
                            height: 6,
                            below: !isAnswer,
                            onPanel: false,
                          ),
                        ),
                        const SizedBox(width: PfSpace.md),
                        Text(
                          '$count',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── standings (shared by reveal and ended) ─────────────────────────────────

class _StandingsList extends StatelessWidget {
  const _StandingsList({required this.standings, required this.topCount});

  final List<LiveStanding> standings;
  final int topCount;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    final top = standings.take(topCount).toList();
    final me = standings.where((s) => s.isMe).toList();
    final meOutsideTop = me.isNotEmpty && !top.any((s) => s.isMe);
    return PfPanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, s) in top.indexed) ...[
            if (i > 0)
              Divider(height: 1, indent: 18, endIndent: 18, color: c.line),
            _StandingRow(standing: s),
          ],
          if (meOutsideTop) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: PfSpace.xs),
              child: Text(
                '···',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            _StandingRow(standing: me.first),
          ],
        ],
      ),
    );
  }
}

/// One standing. The student's own row is told apart three ways: a "You"
/// label, a heavier weight and a soft fill.
class _StandingRow extends StatelessWidget {
  const _StandingRow({required this.standing});

  final LiveStanding standing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    const tabular = [FontFeature.tabularFigures()];
    final isMe = standing.isMe;
    return MergeSemantics(
      child: Container(
        color: isMe ? c.accentSoft : null,
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: Row(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 36),
              child: Text(
                '#${standing.rank}',
                style: theme.textTheme.titleMedium?.copyWith(
                  // The top three are heavier and darker, not tinted.
                  fontWeight:
                      standing.rank <= 3 ? FontWeight.w800 : FontWeight.w600,
                  color: standing.rank <= 3 || isMe ? c.ink : c.ink3,
                  fontFeatures: tabular,
                ),
              ),
            ),
            const SizedBox(width: PfSpace.sm),
            Expanded(
              child: Text(
                standing.handle,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: isMe ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
            if (isMe) ...[
              const SizedBox(width: PfSpace.sm),
              const PfPill(label: 'You', tone: PfTone.strong),
            ],
            const SizedBox(width: PfSpace.md),
            Text(
              '${standing.score}',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                fontFeatures: tabular,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── ended ───────────────────────────────────────────────────────────────────

class _EndedView extends StatelessWidget {
  const _EndedView({required this.state, required this.onExit});

  final LiveSessionState state;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final me = state.myStanding;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        PfSpace.page,
        PfSpace.xl,
        PfSpace.page,
        PfSpace.xxl,
      ),
      children: [
        const Center(child: PfEyebrow('Session complete')),
        if (me != null) ...[
          const SizedBox(height: PfSpace.sm),
          Text(
            '#${me.rank}',
            textAlign: TextAlign.center,
            style: theme.textTheme.displayLarge,
          ),
          const SizedBox(height: PfSpace.xs),
          Text(
            '${me.correctCount} correct · ${me.score} points',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(color: c.ink2),
          ),
        ],
        const SizedBox(height: PfSpace.xxl),
        if (state.standings.isNotEmpty) ...[
          const PfSectionTitle('Podium'),
          const SizedBox(height: PfSpace.md),
          _StandingsList(standings: state.standings, topCount: 3),
        ] else
          const Center(child: CircularProgressIndicator()),
        const SizedBox(height: PfSpace.lg),
        Text(
          'Nice work. Scores also count toward your class board.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
        ),
        const SizedBox(height: PfSpace.xl),
        PfButton(label: 'Exit', onPressed: onExit),
      ],
    );
  }
}
