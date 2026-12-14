import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/state_views.dart';
import '../application/daily_round_controller.dart';
import '../domain/round_state.dart';
import 'round_briefing_phase.dart';
import 'round_cards_phase.dart';
import 'round_reveal_phase.dart';

/// Top-level screen for the chapter-aware daily round. Switches between
/// phase widgets based on [DailyRoundState.phase].
///
/// Phase 3 scope: wired but home doesn't drive it yet. Route is `/round`;
/// reachable via the temporary home tile added in this phase + via the
/// final Phase 4 home redesign that replaces the Daily Challenge card.
class DailyRoundScreen extends ConsumerStatefulWidget {
  const DailyRoundScreen({super.key});

  @override
  ConsumerState<DailyRoundScreen> createState() => _DailyRoundScreenState();
}

class _DailyRoundScreenState extends ConsumerState<DailyRoundScreen> {
  @override
  Widget build(BuildContext context) {
    final async = ref.watch(dailyRoundControllerProvider);

    // Auto-navigate home once the round finishes its done-phase transition.
    ref.listen<AsyncValue<DailyRoundState>>(
      dailyRoundControllerProvider,
      (prev, next) {
        final wasDone = prev?.value?.phase == RoundPhase.done;
        final isDone = next.value?.phase == RoundPhase.done;
        if (!wasDone && isDone) {
          // No feedback here: the button that finished the round already
          // marked the moment (PfMoment.complete in RoundRevealPhase).
          // Defer one frame so the listener doesn't fire during build.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) context.go('/');
          });
        }
      },
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text("Today's round"),
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => context.go('/'),
        ),
      ),
      body: async.when(
        loading: () => const AppLoadingView(label: 'Building your round…'),
        error: (e, _) => _RoundErrorView(error: e, ref: ref),
        data: (state) => _RoundBody(state: state),
      ),
    );
  }
}

class _RoundBody extends ConsumerWidget {
  const _RoundBody({required this.state});
  final DailyRoundState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ChapterHeader(state: state),
          const SizedBox(height: PfSpace.md),
          Expanded(child: _phaseBody(context, ref)),
        ],
      );

  Widget _phaseBody(BuildContext context, WidgetRef ref) {
    switch (state.phase) {
      case RoundPhase.briefing:
        if (state.lessons.isEmpty) {
          // Defensive — the controller only opens on briefing when lessons
          // exist, but a stale persisted phase must never strand the user.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            ref.read(dailyRoundControllerProvider.notifier).completeBriefing();
          });
          return const SizedBox.shrink();
        }
        return RoundBriefingPhase(state: state);
      case RoundPhase.cards:
        return RoundCardsPhase(state: state);
      case RoundPhase.reveal:
        return RoundRevealPhase(
          state: state,
          onDone: () async {
            await ref
                .read(dailyRoundControllerProvider.notifier)
                .completeRound();
          },
        );
      case RoundPhase.done:
        // The parent's listener bounces home on the cards→done transition,
        // but if the user opens /round when the round is *already* done
        // (e.g. tapping "Review today" after completing the round), the
        // listener never fires because there's no transition. Schedule the
        // bounce from here so the user doesn't get stuck on the saving
        // loader. Once Wave 3's history screen ships this becomes the
        // entry point to the run review instead.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = context;
          if (ctx.mounted) ctx.go('/');
        });
        return const AppLoadingView(label: 'Round complete, heading home…');
    }
  }
}

/// Tells the player where they are inside the chapter and the round: the
/// chapter title, then the current phase as a pill beside the day. Always
/// visible across all phases.
class _ChapterHeader extends StatelessWidget {
  const _ChapterHeader({required this.state});
  final DailyRoundState state;

  String get _phaseLabel {
    switch (state.phase) {
      case RoundPhase.briefing:
        return 'Briefing';
      case RoundPhase.cards:
        return 'Cards';
      case RoundPhase.reveal:
        return 'Complete';
      case RoundPhase.done:
        return 'Done';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        PfSpace.page,
        PfSpace.xs,
        PfSpace.page,
        0,
      ),
      // The title gets the full width and the phase pill sits under it, so
      // a long chapter name or large text never squeezes into a narrow
      // column beside the pill.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              state.chapterTitle,
              style: theme.textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: PfSpace.sm,
            runSpacing: PfSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              PfPill(label: _phaseLabel, onPanel: false),
              Text(
                'Day ${state.dayInChapter} of ${state.daysInChapter}',
                style: theme.textTheme.labelMedium?.copyWith(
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

class _RoundErrorView extends StatelessWidget {
  const _RoundErrorView({required this.error, required this.ref});
  final Object error;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    if (isSeasonCompleteError(error)) {
      return AppEmptyView(
        icon: Icons.flag_outlined,
        title: 'Season complete',
        body: "You've walked through every chapter we have. New content's "
            'on the way, your streak is safe until then.',
        action: PfButton(
          label: 'Home',
          expand: false,
          onPressed: () => context.go('/'),
        ),
      );
    }
    if (isNoContentError(error)) {
      return AppEmptyView(
        icon: Icons.menu_book_outlined,
        title: "Today's chapter is loading",
        body: "Today's chapter doesn't have playable cards yet; the content's "
            'being authored. Check back tomorrow.',
        action: PfButton(
          label: 'Home',
          expand: false,
          onPressed: () => context.go('/'),
        ),
      );
    }
    return AppErrorView(
      title: 'Failed to load round',
      message: '$error',
      onRetry: () => ref.invalidate(dailyRoundControllerProvider),
    );
  }
}
