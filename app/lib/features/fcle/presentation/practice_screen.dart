// lib/features/fcle/presentation/practice_screen.dart
//
// Weak-area / per-domain practice: immediate feedback with the explanation
// and the primary-source citation after every answer. Recently missed
// questions come first, then unseen ones.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/providers.dart';
import '../../../core/feedback/pf_feedback.dart';
import '../../../core/reports/content_report.dart';
import '../../shared/widgets/feedback_motion.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/report_problem_button.dart';
import '../application/fcle_providers.dart';
import '../domain/fcle_question.dart';

class PracticeScreen extends ConsumerStatefulWidget {
  const PracticeScreen({required this.domainCode, this.objective, super.key});

  final String domainCode;

  /// When set, practice is scoped to a single FCLE objective (competency).
  final String? objective;

  @override
  ConsumerState<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends ConsumerState<PracticeScreen> {
  List<FcleQuestion>? _questions;
  int _index = 0;
  int _correct = 0;
  String? _chosenKey; // non-null = feedback showing
  bool _finished = false;

  FcleDomain get _domain =>
      FcleDomain.fromCode(widget.domainCode) ?? FcleDomain.values.first;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // The chokepoint bank: hold-out items reserved for a scheduled
    // retention check never surface in practice.
    final bank = await ref.read(practiceBankProvider.future);
    final questions = await buildPracticeSet(
      bank: bank,
      dao: ref.read(databaseProvider).fcleAnswersDao,
      domain: _domain,
      objective: widget.objective,
    );
    if (!mounted) return;
    setState(() => _questions = questions);
  }

  Future<void> _choose(String key) async {
    if (_chosenKey != null) return; // already answered
    final q = _questions![_index];
    final correct = q.isCorrect(key);
    // Sound and haptic first, then the announcement: all non-blocking,
    // and the short quiet effect mixes under the utterance.
    ref.read(feedbackProvider).answer(correct: correct);
    setState(() {
      _chosenKey = key;
      if (correct) _correct++;
    });
    // Screen-reader users hear the verdict without hunting for the icons.
    unawaited(
      SemanticsService.announce(
        correct
            ? 'Correct. ${q.explanation}'
            : 'Incorrect. The answer is ${q.answerKey.toUpperCase()}. '
                '${q.explanation}',
        TextDirection.ltr,
      ),
    );
    await ref.read(fcleAnswerRecorderProvider).record(
          question: q,
          chosenKey: key,
          inMock: false,
        );
  }

  void _next() {
    if (_index + 1 < _questions!.length) {
      setState(() {
        _index++;
        _chosenKey = null;
      });
    } else {
      setState(() => _finished = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final questions = _questions;

    if (questions == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (questions.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(_domain.label)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              widget.objective != null
                  ? 'No published questions for this objective yet.'
                  : 'No published questions in this domain yet.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
          ),
        ),
      );
    }
    if (_finished) {
      return _SummaryView(
        domain: _domain,
        correct: _correct,
        total: questions.length,
      );
    }

    final q = questions[_index];
    final answered = _chosenKey != null;
    final wasCorrect = answered && q.isCorrect(_chosenKey!);

    return Scaffold(
      appBar: AppBar(
        title: Text(_domain.label),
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
                      value: (_index + (answered ? 1 : 0)) / questions.length,
                      height: 8,
                      onPanel: false,
                    ),
                  ),
                ),
                const SizedBox(width: PfSpace.md),
                Text(
                  '${_index + 1} of ${questions.length}',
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
                Text(q.stem, style: theme.textTheme.headlineSmall),
                const SizedBox(height: PfSpace.xl),
                for (final option in q.options)
                  _FeedbackOptionTile(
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
                        surface: 'practice',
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
                  label: _index + 1 == questions.length ? 'Finish' : 'Next',
                  onPressed: _next,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FeedbackOptionTile extends StatelessWidget {
  const _FeedbackOptionTile({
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
    // Only the chosen tile reacts; the correct tile that the student did
    // NOT pick stays visually highlighted but does not pop.
    final reactionKind = !answered || !isChosen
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
      kind: reactionKind,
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

class _SummaryView extends StatelessWidget {
  const _SummaryView({
    required this.domain,
    required this.correct,
    required this.total,
  });

  final FcleDomain domain;
  final int correct;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Practice complete'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            PfSpace.page,
            PfSpace.xl,
            PfSpace.page,
            PfSpace.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              const PfEyebrow('You answered'),
              const SizedBox(height: PfSpace.sm),
              Text(
                '$correct of $total',
                style: theme.textTheme.displayLarge,
              ),
              const SizedBox(height: PfSpace.sm),
              Text(
                domain.label,
                style:
                    theme.textTheme.bodyLarge?.copyWith(color: context.pf.ink2),
              ),
              const Spacer(flex: 2),
              PfButton(
                label: 'Back to FCLE prep',
                onPressed: () => context.go('/fcle'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
