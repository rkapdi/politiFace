// lib/features/fcle/presentation/mock_exam_screen.dart
//
// The Mock FCLE: 80 questions in domain order, no feedback until the end,
// mirroring the real exam. The session behind the screen is server-backed
// when signed in (mock_attempts, the efficacy instrument) and local
// otherwise; the screen cannot tell the difference. Answers persist one by
// one, so a backgrounded or killed app loses nothing already given.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/feedback/pf_feedback.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../application/mock_session_provider.dart';
import '../domain/mock_engine.dart';
import '../domain/mock_session.dart';

class MockExamScreen extends ConsumerStatefulWidget {
  const MockExamScreen({super.key});

  @override
  ConsumerState<MockExamScreen> createState() => _MockExamScreenState();
}

class _MockExamScreenState extends ConsumerState<MockExamScreen> {
  int _index = 0;
  String? _selectedKey;
  bool _finishing = false;

  /// Pinned at first load. The provider can rebuild underneath us (any
  /// upstream churn); the exam must keep the session it started with, or
  /// answers land on an abandoned attempt.
  MockSession? _session;

  /// In-flight submits. Advancing never waits on the network, but finish
  /// waits for every answer to settle so finalize cannot race a submit.
  final _pending = <Future<void>>[];

  /// What was chosen for each question, for the review after scoring.
  final _chosen = <String, String>{};

  Future<void> _next(MockSession session) async {
    final chosen = _selectedKey;
    if (chosen == null || _finishing) return;
    final q = session.questions[_index];
    _chosen[q.id] = chosen;

    if (_index + 1 < session.questions.length) {
      setState(() {
        _index++;
        _selectedKey = null;
      });
      _pending.add(
        session.submit(q, chosen).catchError((Object _) {}),
      );
    } else {
      setState(() => _finishing = true);
      // Scoring can take a moment on a weak connection: a soft pulse says
      // the app is working on it. It fades by itself after a few seconds
      // and stops the moment the score is ready.
      final feedback = ref.read(feedbackProvider)..startThinking();
      _pending.add(
        session.submit(q, chosen).catchError((Object _) {}),
      );
      final MockResult result;
      try {
        await Future.wait(_pending);
        result = (await session.finish()).withReview([
          for (final question in session.questions)
            if (_chosen[question.id] case final key?)
              MockReviewItem(question: question, chosenKey: key),
        ]);
      } finally {
        feedback.stopThinking();
      }

      // Count completed mocks. The server counter (baseline decider) only
      // moves for server-backed attempts; local mocks never consume the
      // cohort baseline.
      final meta = ref.read(databaseProvider).metaDao;
      final completed =
          int.tryParse(await meta.get(kCompletedMocksMetaKey) ?? '0') ?? 0;
      await meta.set(kCompletedMocksMetaKey, '${completed + 1}');
      if (session.isServerBacked) {
        final server = int.tryParse(
              await meta.get(kCompletedServerMocksMetaKey) ?? '0',
            ) ??
            0;
        await meta.set(kCompletedServerMocksMetaKey, '${server + 1}');
      }

      if (!mounted) return;
      context.pushReplacement('/fcle/result', extra: result);
    }
  }

  Future<bool> _confirmExit() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave the mock?'),
        content: const Text(
          'Answers so far still count toward your readiness, but this '
          'mock attempt will not be scored.',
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sessionAsync = ref.watch(mockSessionProvider);
    final pinned = _session ??= sessionAsync.valueOrNull;
    if (pinned != null) return _buildExam(context, theme, pinned);

    return sessionAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(title: const Text('Mock FCLE')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              'Could not assemble a mock right now. Check back once more '
              'questions are published.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
          ),
        ),
      ),
      data: (session) => _buildExam(context, theme, session),
    );
  }

  Widget _buildExam(
    BuildContext context,
    ThemeData theme,
    MockSession session,
  ) {
    final q = session.questions[_index];
    final total = session.questions.length;

    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) async {
        if (didPop) return;
        final router = GoRouter.of(context);
        if (await _confirmExit()) router.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('Question ${_index + 1} of $total'),
          leading: IconButton(
            tooltip: 'Leave mock',
            icon: const CloseButtonIcon(),
            onPressed: () async {
              final router = GoRouter.of(context);
              if (await _confirmExit()) router.pop();
            },
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding:
                  const EdgeInsets.fromLTRB(PfSpace.page, 4, PfSpace.page, 0),
              // The app bar title already says "Question 3 of 80".
              child: ExcludeSemantics(
                child: PfProgressBar(
                  value: (_index + 1) / total,
                  height: 8,
                  onPanel: false,
                ),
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
                  Text(q.stem, style: theme.textTheme.headlineSmall),
                  const SizedBox(height: PfSpace.xl),
                  // No feedback until the end, so a tile is only ever idle
                  // or selected.
                  for (final option in q.options)
                    Padding(
                      padding: const EdgeInsets.only(bottom: PfSpace.sm),
                      child: MergeSemantics(
                        child: PfOptionTile(
                          letter: option.key,
                          text: option.text,
                          state: _selectedKey == option.key
                              ? PfOptionState.selected
                              : PfOptionState.idle,
                          onTap: () =>
                              setState(() => _selectedKey = option.key),
                        ),
                      ),
                    ),
                ],
              ),
            ),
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
                  label: _index + 1 == total ? 'Finish mock' : 'Next',
                  loading: _finishing,
                  onPressed: _selectedKey == null || _finishing
                      ? null
                      : () => _next(session),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
