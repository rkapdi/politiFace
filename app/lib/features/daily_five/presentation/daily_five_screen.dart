// lib/features/daily_five/presentation/daily_five_screen.dart
//
// Playing Today's 5: five exam questions, the same for everyone, one try.
//
// Each answer is saved the moment it is given and cannot be changed, so
// closing the app half-way does not buy a second try: reopening resumes
// at the next unanswered question. The verdict and explanation show after
// every answer, exactly as in practice, and each answer counts toward
// readiness the same way a practice answer does.
//
// When the fifth answer is in, the five choices go to the server, which
// grades them. If they cannot be sent (no connection), they stay saved on
// the phone and the screen offers to try again; the questions are never
// asked a second time.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/feedback/pf_feedback.dart';
import '../../../core/reports/content_report.dart';
import '../../fcle/application/fcle_providers.dart';
import '../../fcle/domain/fcle_question.dart';
import '../../fcle/domain/server_ids.dart';
import '../../leaderboard/application/leaderboard_providers.dart';
import '../../shared/widgets/feedback_motion.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/report_problem_button.dart';
import '../application/daily_five_providers.dart';
import 'daily_five_result_screen.dart';

class DailyFiveScreen extends ConsumerStatefulWidget {
  const DailyFiveScreen({super.key});

  @override
  ConsumerState<DailyFiveScreen> createState() => _DailyFiveScreenState();
}

class _DailyFiveScreenState extends ConsumerState<DailyFiveScreen> {
  DailyFive? _five;
  DailyFiveProgress? _progress;
  bool _loaded = false;

  int _index = 0;
  String? _chosenKey; // non-null: the verdict for this question is showing
  bool _sending = false;
  bool _sendFailed = false;

  // Time on the questions: what was already spent before this visit, plus
  // this visit.
  final _watch = Stopwatch();
  int _secondsBefore = 0;

  int get _seconds => _secondsBefore + _watch.elapsed.inSeconds;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _watch.stop();
    super.dispose();
  }

  Future<void> _load() async {
    final five = await ref.read(dailyFiveProvider.future);
    if (!mounted) return;
    if (five == null) {
      setState(() => _loaded = true);
      return;
    }
    if (five.state.played) {
      // Already played today: there is only the result to see.
      context.pushReplacement(
        '/five/result',
        extra: DailyFiveResultArgs(five: five),
      );
      return;
    }
    final progress = await ref
        .read(dailyFiveProgressStoreProvider)
        .load(five.state.day);
    if (!mounted) return;
    var index = 0;
    while (index < five.questions.length &&
        progress.answers.containsKey(
          serverUuidForQuestion(five.questions[index].id),
        )) {
      index++;
    }
    setState(() {
      _five = five;
      _progress = progress;
      _secondsBefore = progress.seconds;
      _index = index;
      _loaded = true;
    });
    if (index >= five.questions.length) {
      // All five were answered on an earlier visit but never sent.
      unawaited(_send());
    } else {
      _watch.start();
    }
  }

  Future<void> _choose(String key) async {
    final five = _five;
    final progress = _progress;
    if (five == null || progress == null || _chosenKey != null) return;
    final q = five.questions[_index];
    final correct = q.isCorrect(key);
    ref.read(feedbackProvider).answer(correct: correct);
    final next = progress.answered(serverUuidForQuestion(q.id), key, _seconds);
    setState(() {
      _chosenKey = key;
      _progress = next;
    });
    unawaited(
      SemanticsService.announce(
        correct
            ? 'Correct. ${q.explanation}'
            : 'Incorrect. The answer is ${q.answerKey.toUpperCase()}. '
                '${q.explanation}',
        TextDirection.ltr,
      ),
    );
    // Saved before anything else can happen: this is the one try.
    await ref.read(dailyFiveProgressStoreProvider).save(next);
    await ref.read(fcleAnswerRecorderProvider).record(
          question: q,
          chosenKey: key,
          inMock: false,
        );
  }

  void _next() {
    final five = _five;
    if (five == null) return;
    if (_index + 1 < five.questions.length) {
      setState(() {
        _index++;
        _chosenKey = null;
      });
    } else {
      _watch.stop();
      unawaited(_send());
    }
  }

  Future<void> _send() async {
    final five = _five;
    final progress = _progress;
    final api = ref.read(dailyFiveApiProvider);
    if (five == null || progress == null || _sending) return;
    setState(() {
      _sending = true;
      _sendFailed = false;
    });
    final feedback = ref.read(feedbackProvider)..startThinking();
    try {
      if (api == null) throw StateError('no backend');
      final cohortId = await ref.read(selectedCohortIdProvider.future);
      final state = await api.submit(
        day: five.state.day,
        answers: progress.answers,
        seconds: progress.seconds > _seconds ? progress.seconds : _seconds,
        cohortId: cohortId,
      );
      feedback.stopThinking();
      ref.invalidate(dailyFiveProvider);
      if (!mounted) return;
      context.pushReplacement(
        '/five/result',
        extra: DailyFiveResultArgs(
          five: DailyFive(state: state, questions: five.questions),
          fresh: true,
        ),
      );
    } catch (_) {
      feedback.stopThinking();
      if (!mounted) return;
      setState(() {
        _sending = false;
        _sendFailed = true;
      });
    }
  }

  Future<bool> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Leave today's 5?"),
        content: const Text(
          'The answers you have given are saved and cannot be changed. You '
          'can come back and finish the rest any time before it closes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep going'),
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

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    final five = _five;
    if (!_loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (five == null) return _Unavailable(onClose: _close);
    if (_sending || _sendFailed || _index >= five.questions.length) {
      return _Sending(
        failed: _sendFailed,
        onRetry: _send,
        onClose: _close,
      );
    }

    final theme = Theme.of(context);
    final q = five.questions[_index];
    final total = five.questions.length;
    final answered = _chosenKey != null;
    final wasCorrect = answered && q.isCorrect(_chosenKey!);

    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) async {
        if (didPop) return;
        if (await _confirmLeave() && mounted) _close();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text("Today's 5"),
          leading: IconButton(
            tooltip: "Leave today's 5",
            icon: const Icon(Icons.close_rounded),
            onPressed: () async {
              if (await _confirmLeave() && mounted) _close();
            },
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding:
                  const EdgeInsets.fromLTRB(PfSpace.page, 4, PfSpace.page, 0),
              child: Row(
                children: [
                  Expanded(
                    child: ExcludeSemantics(
                      child: PfProgressBar(
                        value: (_index + (answered ? 1 : 0)) / total,
                        height: 8,
                        onPanel: false,
                      ),
                    ),
                  ),
                  const SizedBox(width: PfSpace.md),
                  Text(
                    'Question ${_index + 1} of $total',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  PfSpace.page,
                  PfSpace.xl,
                  PfSpace.page,
                  PfSpace.xl,
                ),
                children: [
                  PfEyebrow(q.domain.label),
                  const SizedBox(height: PfSpace.sm),
                  Semantics(
                    header: true,
                    child: Text(q.stem, style: theme.textTheme.headlineSmall),
                  ),
                  const SizedBox(height: PfSpace.xl),
                  for (final option in q.options)
                    _OptionTile(
                      option: option,
                      answered: answered,
                      isAnswer: option.key == q.answerKey,
                      isChosen: option.key == _chosenKey,
                      onTap: () => _choose(option.key),
                    ),
                  if (answered) ...[
                    const SizedBox(height: PfSpace.xs),
                    PfAnswerExplanation(
                      correct: wasCorrect,
                      explanation: q.explanation,
                      sourceHost: pfSourceHost(q.citation),
                      onOpenSource: () => launchUrl(
                        Uri.parse(q.citation),
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: ReportProblemButton(
                        target: ContentReportTarget.question(
                          q,
                          surface: 'daily_five',
                          type: ReportContentType.dailyFive,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (answered)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    PfSpace.page,
                    PfSpace.sm,
                    PfSpace.page,
                    PfSpace.md,
                  ),
                  child: PfButton(
                    label:
                        _index + 1 == total ? 'See your result' : 'Next question',
                    onPressed: _next,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One answer choice. The same states and wording as practice.
class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.option,
    required this.answered,
    required this.isAnswer,
    required this.isChosen,
    required this.onTap,
  });

  final FcleOption option;
  final bool answered;
  final bool isAnswer;
  final bool isChosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reaction = !answered || !isChosen
        ? AnswerReactionKind.none
        : isAnswer
            ? AnswerReactionKind.correct
            : AnswerReactionKind.wrong;
    final state = !answered
        ? PfOptionState.idle
        : isAnswer
            ? PfOptionState.correct
            : isChosen
                ? PfOptionState.wrong
                : PfOptionState.dimmed;
    return AnswerReaction(
      kind: reaction,
      child: Padding(
        padding: const EdgeInsets.only(bottom: PfSpace.sm),
        child: MergeSemantics(
          child: Semantics(
            selected: isChosen,
            label: !answered
                ? null
                : isAnswer
                    ? 'Correct answer.'
                    : isChosen
                        ? 'Your choice, incorrect.'
                        : null,
            child: PfOptionTile(
              letter: option.key,
              text: option.text,
              state: state,
              statusLabel: answered && isAnswer && isChosen
                  ? 'Correct, your answer'
                  : null,
              onTap: answered ? null : onTap,
            ),
          ),
        ),
      ),
    );
  }
}

/// Today's 5 cannot be played right now.
class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text("Today's 5")),
      body: Padding(
        padding: const EdgeInsets.all(PfSpace.page),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              "Today's 5 is not available right now",
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: PfSpace.sm),
            Text(
              'It needs a connection and a signed-in account, because '
              'everyone gets the same five and they are graded together.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: context.pf.ink2),
            ),
            const SizedBox(height: PfSpace.xl),
            PfButton(label: 'Back', onPressed: onClose),
          ],
        ),
      ),
    );
  }
}

/// The five answers are on their way to be graded, or could not be sent.
class _Sending extends StatelessWidget {
  const _Sending({
    required this.failed,
    required this.onRetry,
    required this.onClose,
  });

  final bool failed;
  final VoidCallback onRetry;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return Scaffold(
      appBar: AppBar(
        title: const Text("Today's 5"),
        automaticallyImplyLeading: false,
      ),
      body: Padding(
        padding: const EdgeInsets.all(PfSpace.page),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!failed) ...[
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: PfSpace.lg),
              Semantics(
                liveRegion: true,
                child: Text(
                  'Checking your five answers',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
              ),
            ] else ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  'Your answers could not be sent',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall,
                ),
              ),
              const SizedBox(height: PfSpace.sm),
              Text(
                'They are saved on this phone and will not be asked again. '
                'Check your connection and send them before today\'s 5 '
                'closes.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
              ),
              const SizedBox(height: PfSpace.xl),
              PfButton(
                label: 'Try again',
                icon: Icons.refresh_rounded,
                onPressed: onRetry,
              ),
              const SizedBox(height: PfSpace.sm),
              PfButton(
                label: 'Not now',
                kind: PfButtonKind.outline,
                onPressed: onClose,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
