// lib/features/onboarding/presentation/onboarding_screen.dart
//
// The diagnostic cold open (Readiness Engine, Move 1). First launch opens
// into VALUE, not a feature tour: "Could you pass the FCLE right now?
// 5 quick questions." The diagnostic's answers feed the same local answer
// log that powers readiness, so the student lands on Home with the band
// already alive (endowed progress). The score shows first, then a
// required account step (email code), then two optional commitment
// questions disguised as setup: exam date, class code. Founder decisions,
// 2026-10-04: the quiz cannot be skipped, and every student who finishes
// onboarding has an account, so they exist for their professor and for
// analytics. Value still comes before the ask: nothing gates the quiz or
// the score. Supplemental-practice framing holds.

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/feedback/pf_feedback.dart';
import '../../../core/sync/sign_in_sheet.dart';
import '../../fcle/application/fcle_providers.dart';
import '../../fcle/data/question_bank_loader.dart';
import '../../fcle/domain/fcle_question.dart';
import '../../fcle/domain/readiness_projection.dart';
import '../../home/application/home_providers.dart';
import '../../home/presentation/home_screen.dart';
import '../../settings/presentation/account_section.dart';
import '../../shared/widgets/feedback_motion.dart';
import '../../shared/widgets/pf/pf_kit.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  static const doneFlagKey = 'onboarding.done';

  /// Chosen exam date, ISO yyyy-mm-dd, or unset. The readiness hero and
  /// notification scheduling read this.
  static const examDateKey = 'fcle.exam_date';

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

/// True when onboarding must ask for an account before the plan: online
/// accounts are configured and nobody is signed in. A build without them
/// (no auth service) never asks, so it can never trap a student.
final onboardingNeedsAccountProvider = Provider<bool>((ref) {
  ref.watch(authStateProvider);
  final auth = ref.watch(authServiceProvider);
  return auth != null && !auth.isSignedIn;
});

enum _Phase { invite, quiz, result, account }

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  _Phase _phase = _Phase.invite;
  List<FcleQuestion> _questions = const [];
  int _index = 0;
  int _correct = 0;
  String? _chosenKey; // answered state for the current question
  DateTime? _examDate;
  bool _starting = false;

  Future<void> _finish(String route) async {
    final db = ref.read(databaseProvider);
    await db.metaDao.set(OnboardingScreen.doneFlagKey, '1');
    // The guided tour deliberately stays UNfamiliar here: it fires on the
    // first Home landing, after the diagnostic delivered value.
    if (_examDate != null) {
      await db.metaDao.set(
        OnboardingScreen.examDateKey,
        _examDate!.toIso8601String().substring(0, 10),
      );
    }
    if (!mounted) return;
    context.go(route);
  }

  Future<void> _startDiagnostic() async {
    // Chokepoint bank: a brand-new user is unlikely to have hold-outs, but
    // a re-onboarding student in a cohort must not see reserved items.
    if (_starting) return;
    setState(() => _starting = true);
    final bank = await ref.read(practiceBankProvider.future);
    if (!mounted) return;
    if (bank.all.isEmpty) {
      // Bank not shipped in this build: never promise a test we cannot
      // give (DEF-02). Fall through to the app itself.
      await _finish('/');
      return;
    }
    final picked = pickDiagnosticQuestions(bank, Random());
    setState(() {
      _questions = picked;
      _phase = _Phase.quiz;
      _index = 0;
      _correct = 0;
      _chosenKey = null;
    });
  }

  Future<void> _answer(String key) async {
    if (_chosenKey != null) return;
    final q = _questions[_index];
    final correct = q.isCorrect(key);
    ref.read(feedbackProvider).answer(correct: correct);
    setState(() {
      _chosenKey = key;
      if (correct) _correct++;
    });
    // Feed the readiness log: the diagnostic IS the first drill.
    await ref
        .read(fcleAnswerRecorderProvider)
        .record(question: q, chosenKey: key, inMock: false);
  }

  void _next() {
    if (_index + 1 >= _questions.length) {
      setState(() => _phase = _Phase.result);
    } else {
      setState(() {
        _index++;
        _chosenKey = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: switch (_phase) {
            _Phase.invite => _InviteView(
                onStart: _startDiagnostic,
                starting: _starting,
              ),
            _Phase.quiz => _QuizView(
                question: _questions[_index],
                index: _index,
                total: _questions.length,
                chosenKey: _chosenKey,
                onChoose: _answer,
                onNext: _next,
              ),
            _Phase.result => _ResultView(
                correct: _correct,
                total: _questions.length,
                examDate: _examDate,
                onPickDate: () async {
                  final now = DateTime.now();
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: now.add(const Duration(days: 30)),
                    firstDate: now,
                    lastDate: now.add(const Duration(days: 365)),
                    // The picker header is one line; keep this short so
                    // "FCLE" never gets cut off.
                    helpText: 'When is your FCLE?',
                  );
                  if (picked != null) setState(() => _examDate = picked);
                },
                onClassCode: () => _finish('/leaderboard'),
                onDone: () => _finish('/'),
                needsAccount: ref.watch(onboardingNeedsAccountProvider),
                onCreateAccount: () => setState(() => _phase = _Phase.account),
              ),
            _Phase.account => _AccountView(
                onSignedIn: () async {
                  await completeAccountSignIn(context, ref);
                  if (!mounted) return;
                  // Back to the result, which now offers the plan; if the
                  // account-switch guard was cancelled, it asks again.
                  setState(() => _phase = _Phase.result);
                },
              ),
          },
        ),
      );
}

class _InviteView extends StatelessWidget {
  const _InviteView({required this.onStart, required this.starting});

  final VoidCallback onStart;
  final bool starting;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Politiface',
            style: theme.textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const Spacer(),
          const Align(
            alignment: Alignment.centerLeft,
            child: PfPill(
              label: 'FCLE diagnostic',
              icon: Icons.fact_check_outlined,
              onPanel: false,
            ),
          ),
          const SizedBox(height: PfSpace.lg),
          Text(
            'Could you pass the FCLE right now?',
            style: theme.textTheme.displaySmall,
          ),
          const SizedBox(height: PfSpace.lg),
          Text(
            'Florida requires the Civic Literacy Exam to graduate. '
            '5 quick questions, about a minute, and you will know where '
            'you stand. Every question is cited to a primary source. '
            'Nothing partisan. Free.',
            style: theme.textTheme.bodyLarge?.copyWith(color: c.ink2),
          ),
          const Spacer(flex: 2),
          PfButton(
            label: 'Start the diagnostic',
            caption: '5 questions · about a minute',
            loading: starting,
            onPressed: onStart,
          ),
        ],
      ),
    );
  }
}

class _QuizView extends StatelessWidget {
  const _QuizView({
    required this.question,
    required this.index,
    required this.total,
    required this.chosenKey,
    required this.onChoose,
    required this.onNext,
  });

  final FcleQuestion question;
  final int index;
  final int total;
  final String? chosenKey;
  final ValueChanged<String> onChoose;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final answered = chosenKey != null;
    final wasCorrect = answered && question.isCorrect(chosenKey!);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'The diagnostic',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Text(
                '${index + 1} of $total',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: PfSpace.sm),
          ExcludeSemantics(
            child: PfProgressBar(
              value: (index + (answered ? 1 : 0)) / total,
              height: 8,
              onPanel: false,
            ),
          ),
          const SizedBox(height: PfSpace.lg),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: PfPill(
                      label: question.domain.label,
                      onPanel: false,
                    ),
                  ),
                  const SizedBox(height: PfSpace.md),
                  Text(question.stem, style: theme.textTheme.headlineSmall),
                  const SizedBox(height: PfSpace.xl),
                  for (final (i, opt) in question.options.indexed) ...[
                    _OptionRow(
                      key: Key('diag-opt-$i'),
                      option: opt,
                      state: !answered
                          ? PfOptionState.idle
                          : opt.key == question.answerKey
                              ? PfOptionState.correct
                              : opt.key == chosenKey
                                  ? PfOptionState.wrong
                                  : PfOptionState.dimmed,
                      // Only the chosen tile reacts; every other tile stays
                      // none so the pop/shake never fires on an option the
                      // student did not pick.
                      reactionKind: answered && opt.key == chosenKey
                          ? (wasCorrect
                              ? AnswerReactionKind.correct
                              : AnswerReactionKind.wrong)
                          : AnswerReactionKind.none,
                      onTap: answered ? null : () => onChoose(opt.key),
                    ),
                    const SizedBox(height: PfSpace.sm),
                  ],
                  if (answered) ...[
                    const SizedBox(height: PfSpace.xs),
                    PfAnswerExplanation(
                      correct: wasCorrect,
                      explanation: question.explanation,
                      sourceHost: pfSourceHost(question.citation),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: PfSpace.md),
          if (answered)
            PfButton(
              label: index + 1 >= total ? 'See your result' : 'Next',
              onPressed: onNext,
            ),
        ],
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.option,
    required this.state,
    required this.reactionKind,
    required this.onTap,
    super.key,
  });

  final FcleOption option;
  final PfOptionState state;
  final AnswerReactionKind reactionKind;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => AnswerReaction(
        kind: reactionKind,
        child: PfOptionTile(
          letter: option.key,
          text: option.text,
          state: state,
          onTap: onTap,
        ),
      );
}

class _ResultView extends ConsumerStatefulWidget {
  const _ResultView({
    required this.correct,
    required this.total,
    required this.examDate,
    required this.onPickDate,
    required this.onClassCode,
    required this.onDone,
    required this.needsAccount,
    required this.onCreateAccount,
  });

  final int correct;
  final int total;
  final DateTime? examDate;
  final VoidCallback onPickDate;
  final VoidCallback onClassCode;
  final VoidCallback onDone;

  /// Signed out on an accounts-enabled build: the only way forward is
  /// creating an account (the plan, exam date and class code come after).
  final bool needsAccount;
  final VoidCallback onCreateAccount;

  @override
  ConsumerState<_ResultView> createState() => _ResultViewState();
}

class _ResultViewState extends ConsumerState<_ResultView> {
  @override
  void initState() {
    super.initState();
    // The diagnostic is done, once. PfFeedback keeps the sound off under
    // VoiceOver so it never lands on top of the screen announcement.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(feedbackProvider).play(PfMoment.complete);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    // The diagnostic just wrote its answers, so the shared readiness
    // provider reflects them. Below the projection threshold there is no
    // honest range yet (5 answers < 8): show progress toward it instead.
    final summary = ref.watch(readinessSummaryProvider).valueOrNull;
    final recent =
        ref.watch(recentFcleAnswerCountProvider).valueOrNull ?? widget.total;
    final remaining = (kMinAnswersForProjection - recent).clamp(1, 99);
    final correct = widget.correct;
    final total = widget.total;
    final examDate = widget.examDate;
    final needsAccount = widget.needsAccount;

    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              const PfEyebrow('Your starting point'),
              const SizedBox(height: PfSpace.sm),
              CountUpText(
                value: correct,
                format: (n) => '$n of $total',
                style: theme.textTheme.displayLarge,
              ),
              const SizedBox(height: PfSpace.md),
              if (summary == null)
                Text(
                  'Answer $remaining more questions to unlock your projected '
                  'exam score. The pass line is 48 of 80; the daily loop is '
                  'built to get you there.',
                  style: theme.textTheme.bodyLarge?.copyWith(color: c.ink2),
                )
              else ...[
                Text(
                  'Projected on the real exam: about '
                  '${summary.low} to ${summary.high} of 80. The pass line is 48.',
                  style: theme.textTheme.bodyLarge?.copyWith(color: c.ink2),
                ),
                const SizedBox(height: PfSpace.xl),
                PfPanel(
                  radius: PfRadius.lg,
                  padding: const EdgeInsets.all(PfSpace.lg),
                  child: PfStageTrack(active: ReadinessHero.stageFor(summary)),
                ),
              ],
              const Spacer(),
              if (needsAccount)
                PfButton(
                  label: 'Create your account',
                  caption: 'Keep your plan · about a minute',
                  onPressed: widget.onCreateAccount,
                )
              else ...[
                PfButton(
                  kind: PfButtonKind.outline,
                  icon: Icons.event_outlined,
                  label: examDate == null
                      ? 'When is your exam? Pick a date'
                      : 'Exam date · ${examDate.toIso8601String().substring(0, 10)}',
                  onPressed: widget.onPickDate,
                ),
                const SizedBox(height: PfSpace.sm),
                PfButton(
                  kind: PfButtonKind.outline,
                  icon: Icons.groups_2_outlined,
                  label: 'I have a class code',
                  onPressed: widget.onClassCode,
                ),
                const SizedBox(height: PfSpace.md),
                PfButton(
                  label: 'Start studying',
                  caption: 'Your plan is ready',
                  onPressed: widget.onDone,
                ),
              ],
            ],
          ),
        ),
        // Small burst on arrival: this is the student's starting score,
        // not a pass/fail moment, so it stays modest (big: false).
        const CelebrationBurst(fire: true),
      ],
    );
  }
}

/// The required account step after the diagnostic. Full screen, no skip:
/// the email-code form from Settings, hosted here so success never pops
/// the onboarding route.
class _AccountView extends ConsumerWidget {
  const _AccountView({required this.onSignedIn});

  final VoidCallback onSignedIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authServiceProvider);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24),
            child: PfEyebrow('One last step'),
          ),
          if (auth != null)
            Expanded(
              child: SignInSheet(
                auth: auth,
                title: 'Create your account',
                intro:
                    'Enter your email. We email you a 6-digit code; there is '
                    'no password. Your plan and progress stay with you on '
                    'any device, and your class can find you.',
                onSignedIn: onSignedIn,
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Create your account',
                style: theme.textTheme.titleLarge,
              ),
            ),
        ],
      ),
    );
  }
}

/// How many questions the onboarding diagnostic deals.
const diagnosticQuestionCount = 5;

/// Reading load of a question: stem plus every option, in characters.
int _readLength(FcleQuestion q) =>
    q.stem.length + q.options.fold(0, (n, o) => n + o.text.length);

/// 5 quick diagnostic questions: one per domain plus one more from a
/// random domain, so the starting projection has signal in every
/// competency. Within each domain only quick items qualify: no longer
/// than the domain's median reading length and difficulty 3 or below.
/// A thin domain tops up with its shortest remaining items. Pure so the
/// hold-out contamination test can assert reserved items never appear.
List<FcleQuestion> pickDiagnosticQuestions(QuestionBank bank, Random r) {
  const domains = FcleDomain.values;
  final extra = r.nextInt(domains.length);
  final picked = <FcleQuestion>[];
  for (var i = 0; i < domains.length; i++) {
    final need = i == extra ? 2 : 1;
    final all = [...?bank.byDomain[domains[i]]]
      ..sort((a, b) => _readLength(a).compareTo(_readLength(b)));
    if (all.isEmpty) continue;
    final median = _readLength(all[(all.length - 1) ~/ 2]);
    final quick = all
        .where((q) => _readLength(q) <= median && q.difficulty <= 3)
        .toList()
      ..shuffle(r);
    final chosen = quick.take(need).toList();
    for (final q in all) {
      if (chosen.length >= need) break;
      if (!chosen.contains(q)) chosen.add(q);
    }
    picked.addAll(chosen);
  }
  picked.shuffle(r);
  return picked;
}
