import 'dart:math' as math;

import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/feedback/pf_feedback.dart';
import '../../government/application/gov_map_data.dart';
import '../../government/application/node_detail_data.dart';
import '../../settings/presentation/account_nudge_card.dart';
import '../../shared/widgets/feedback_motion.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../application/session_controller.dart';
import 'session_map_summary.dart';

class SummaryScreen extends ConsumerStatefulWidget {
  const SummaryScreen({super.key});

  @override
  ConsumerState<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends ConsumerState<SummaryScreen> {
  late final ConfettiController _confetti;

  @override
  void initState() {
    super.initState();
    _confetti = ConfettiController(duration: const Duration(seconds: 2));
    // Delay play() so the map fly-to widget has time to lay out — otherwise
    // the confetti emits before the screen is settled and particles
    // sometimes hang at the top instead of raining down.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The "complete" moment lands when the accuracy has finished
      // counting up (see _onCounted). This is the safety net if the count
      // never runs.
      Future.delayed(const Duration(milliseconds: 1200), _onCounted);
      Future.delayed(const Duration(milliseconds: 250), () {
        if (mounted) _confetti.play();
      });
    });
  }

  bool _completePlayed = false;

  /// The session is done and its number has landed. PfFeedback keeps the
  /// sound off under VoiceOver so it never lands on top of the screen
  /// announcement.
  void _onCounted() {
    if (_completePlayed || !mounted) return;
    _completePlayed = true;
    ref.read(feedbackProvider).play(PfMoment.complete);
  }

  @override
  void dispose() {
    _confetti.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final async = ref.watch(sessionControllerProvider);
    final state = async.value;
    final profile = ref.watch(profileProvider).valueOrNull;

    final completed = state?.completed ?? 0;
    final correct = state?.correct ?? 0;
    final again = state?.again ?? 0;
    final accuracyPct =
        completed == 0 ? 0 : ((correct / completed) * 100).round();
    final isPerfect = completed > 0 && again == 0;
    final reviewedCardIds = state?.reviewedCardIds ?? const <String>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Summary'),
        automaticallyImplyLeading: false,
      ),
      body: Stack(
        children: [
          SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      PfSpace.page,
                      PfSpace.sm,
                      PfSpace.page,
                      0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SessionMapSummary(reviewedCardIds: reviewedCardIds)
                            .animate()
                            .fade(duration: 380.ms)
                            .slideY(
                              begin: 0.04,
                              end: 0,
                              duration: 420.ms,
                              curve: Curves.easeOutCubic,
                            ),
                        const SizedBox(height: PfSpace.xl),
                        Semantics(
                          header: true,
                          child: Text(
                            isPerfect ? 'Flawless!' : 'Nice work',
                            style: theme.textTheme.headlineMedium,
                            textAlign: TextAlign.center,
                          ),
                        ).animate().fade(duration: 380.ms, delay: 1400.ms),
                        const SizedBox(height: PfSpace.lg),
                        PfPanel(
                          child: Column(
                            children: [
                              Center(
                                child: _AccuracyRing(
                                  percent: accuracyPct.toDouble(),
                                  onCounted: _onCounted,
                                ),
                              ),
                              const SizedBox(height: PfSpace.xl),
                              _Row(
                                label: 'Cards reviewed',
                                value: '$completed',
                              ),
                              const SizedBox(height: PfSpace.md),
                              _Row(label: 'Correct', value: '$correct'),
                              const SizedBox(height: PfSpace.md),
                              _Row(label: 'Again', value: '$again'),
                              if (profile != null) ...[
                                Divider(height: 28, color: c.line),
                                _Row(
                                  label: 'Streak',
                                  value:
                                      '${profile.streakDays} day${profile.streakDays == 1 ? "" : "s"}',
                                ),
                                const SizedBox(height: PfSpace.md),
                                _Row(
                                  label: 'XP',
                                  value: '${profile.xpTotal}',
                                ),
                                const SizedBox(height: PfSpace.md),
                                _Row(
                                  label: 'Level',
                                  value: '${profile.level}',
                                ),
                              ],
                            ],
                          ),
                        )
                            .animate()
                            .fade(duration: 380.ms, delay: 1500.ms)
                            .slideY(
                              begin: 0.06,
                              end: 0,
                              delay: 1500.ms,
                              duration: 380.ms,
                              curve: Curves.easeOutCubic,
                            ),
                        const SizedBox(height: PfSpace.lg),
                        // Optional-account nudge: renders only when a
                        // backend is configured, the user is signed out,
                        // and it was never dismissed.
                        const AccountNudgeCard()
                            .animate()
                            .fade(duration: 380.ms, delay: 1650.ms),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    PfSpace.page,
                    PfSpace.sm,
                    PfSpace.page,
                    PfSpace.md,
                  ),
                  child: PfButton(
                    label: 'Done',
                    onPressed: () {
                      ref.read(activeSessionDeckIdProvider.notifier).state =
                          null;
                      ref.read(activeSessionCardIdsProvider.notifier).state =
                          null;
                      ref.read(sessionControllerProvider.notifier).reset();
                      ref.invalidate(govMapDataProvider);
                      ref.invalidate(nodeDetailProvider);
                      context.go('/');
                    },
                  ),
                ),
              ],
            ),
          ),
          // Confetti rains down from the top center. Positioned (not Align)
          // so it has explicit bounds and isn't sized by its child's natural
          // size — keeps particles from being clipped to the emitter point.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConfettiWidget(
                confettiController: _confetti,
                blastDirection: math.pi / 2, // down
                maxBlastForce: 18,
                minBlastForce: 6,
                emissionFrequency: 0.04,
                numberOfParticles: isPerfect ? 30 : 15,
                gravity: 0.25,
                colors: [
                  c.accent,
                  c.accentTrack,
                  c.accentSoft,
                  c.pass,
                  c.borderline,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The session's accuracy as a ring that fills while the number counts up.
/// The ring is one colour at every score: the number carries the result.
class _AccuracyRing extends StatelessWidget {
  const _AccuracyRing({required this.percent, required this.onCounted});
  final double percent; // 0..100
  final VoidCallback onCounted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    // The ring grows with the text size so a large number still fits
    // inside it.
    final size =
        MediaQuery.textScalerOf(context).scale(140).clamp(140.0, 220.0);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: percent.clamp(0, 100)),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: size,
              height: size,
              child: CircularProgressIndicator(
                value: value / 100,
                strokeWidth: 10,
                strokeCap: StrokeCap.round,
                backgroundColor: c.control,
                valueColor: AlwaysStoppedAnimation(c.progress),
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CountUpText(
                  value: percent.clamp(0, 100).round(),
                  format: (n) => '$n%',
                  // Felt as it counts up; the "complete" moment is the
                  // last beat.
                  hapticTicks: true,
                  finalBeat: false,
                  onCounted: onCounted,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text('accuracy', style: theme.textTheme.labelSmall),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: context.pf.ink2,
              ),
            ),
          ),
          const SizedBox(width: PfSpace.md),
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
