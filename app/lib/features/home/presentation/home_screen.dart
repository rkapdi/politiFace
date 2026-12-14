// lib/features/home/presentation/home_screen.dart
//
// Today. The first tab answers "what should I do right now?" Composition,
// top to bottom:
//   header (the day, a greeting, streak, account)
//   Breaking (only while something just happened to a person in Washington)
//   the main card (the one loud thing: today's 5 while it is waiting to be
//     played, otherwise the ladder-picked next step)
//   today's 5 in one line, once it is played
//   Today in Washington (the lead story, with a portrait when there is one)
//   two tiles (memory, exam readiness)
//   class block (cohort members only; solo users see one slim row)
//   the season (the long-arc narrative, below the fold)
//
// The full readiness panel lives on the Prep tab (readiness_hero.dart).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../daily_five/application/daily_five_providers.dart';
import '../../daily_five/presentation/daily_five_result_screen.dart';
import '../../fcle/domain/readiness_projection.dart';
import '../../profile/data/profile_service.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../today/presentation/breaking_card.dart';
import '../../today/presentation/washington_card.dart';
import '../application/home_providers.dart';
import 'class_block.dart';
import 'guided_tour.dart';
import 'readiness_hero.dart';
import 'season_spine.dart';
import 'streak_hero.dart';
import 'streak_milestone_chime.dart';

export 'readiness_hero.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider).valueOrNull ?? UserProfile.empty;

    // First-visit tour, plus the Settings "show me around" replay. The
    // request flag is CHECKED post-frame rather than listened to:
    // navigating to /settings unmounts Home (top-level route), so a
    // change listener would never see the flag flip.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      if (ref.read(tourRequestProvider)) {
        ref.read(tourRequestProvider.notifier).state = false;
        GuidedTour.start(context, ref);
      } else {
        GuidedTour.maybeShow(context, ref);
      }
    });

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            PfSpace.page,
            PfSpace.sm,
            PfSpace.page,
            PfSpace.xxl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(profile: profile),
              const SizedBox(height: PfSpace.lg),
              // Takes no room unless something just happened.
              const BreakingCard(),
              KeyedSubtree(
                key: GuidedTour.buttonKey,
                child: const _MainCard(),
              ),
              // Once today's five is played, its result in one line.
              const _DailyFivePlayedRow(),
              const SizedBox(height: PfSpace.md),
              KeyedSubtree(
                key: GuidedTour.washingtonKey,
                child: const WashingtonCard(),
              ),
              const SizedBox(height: PfSpace.md),
              const _Tiles(),
              const SizedBox(height: PfSpace.md),
              const ClassBlock(),
              const SizedBox(height: PfSpace.xl),
              const PfSectionTitle('The season'),
              const SizedBox(height: PfSpace.md),
              const SeasonSpine(),
            ],
          ),
        ),
      ),
    );
  }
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

/// The greeting for an hour of the day (0 to 23).
String greetingFor(int hour) {
  if (hour < 5) return 'Still up?';
  if (hour < 12) return 'Good morning';
  if (hour < 18) return 'Good afternoon';
  return 'Good evening';
}

class _Header extends StatelessWidget {
  const _Header({required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                greetingFor(now.hour),
                style: theme.textTheme.labelMedium,
              ),
              const SizedBox(height: 2),
              Semantics(
                header: true,
                child: Text(
                  _weekdays[now.weekday - 1],
                  style: theme.textTheme.headlineLarge,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: PfSpace.sm),
        _StreakChip(profile: profile),
        const StreakMilestoneChime(),
        const SizedBox(width: PfSpace.sm),
        PfIconButton(
          icon: Icons.person_outline_rounded,
          tooltip: 'Settings and account',
          onPressed: () => context.go('/settings'),
        ),
      ],
    );
  }
}

class _StreakChip extends StatelessWidget {
  const _StreakChip({required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final days = profile.streakDays;
    return Semantics(
      button: true,
      label: 'Streak, $days ${days == 1 ? 'day' : 'days'}. '
          'Opens streak details.',
      child: Material(
        color: c.accentSoft,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            PfHaptics.tap();
            _showDetails(context);
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      // A lit flame for a live streak, an outline for none:
                      // the shape says it, not the colour.
                      days > 0
                          ? Icons.local_fire_department_rounded
                          : Icons.local_fire_department_outlined,
                      size: 18,
                      color: c.ink,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '$days ${days == 1 ? 'day' : 'days'}',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontSize: 13,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showDetails(BuildContext context) {
    final theme = Theme.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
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
              StreakHero(profile: profile),
              const SizedBox(height: PfSpace.md),
              Text(
                'One day with any review keeps the streak alive. Miss a '
                'day and it resets to zero. Play never burns it; '
                'skipping does.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the main card says for a ladder pick.
class MainCardCopy {
  const MainCardCopy({
    required this.eyebrow,
    required this.headline,
    required this.detail,
    required this.action,
    required this.route,
  });

  final String eyebrow;
  final String headline;
  final String detail;
  final String action;
  final String route;

  factory MainCardCopy.forPick(LadderPick? pick, {required bool roundPlayed}) {
    switch (pick?.rung) {
      case LadderRung.review:
        final due = pick!.dueCount;
        final minutes = (due / 5).ceil();
        return MainCardCopy(
          eyebrow: "Today's review",
          headline: due == 1 ? '1 card is fading.' : '$due cards are fading.',
          detail: 'About $minutes ${minutes == 1 ? 'minute' : 'minutes'} '
              'keeps them in your memory.',
          action: 'Start the review',
          route: '/session',
        );
      case LadderRung.drill:
        final domain = pick!.weakest;
        return MainCardCopy(
          eyebrow: 'Your weakest area',
          headline: '${domain?.label ?? 'One area'} needs work.',
          detail: 'Ten questions, below the pass line right now.',
          action: 'Practice it',
          route: '/fcle/practice?domain=${domain?.code ?? ''}',
        );
      case LadderRung.round:
      case null:
        return roundPlayed
            ? const MainCardCopy(
                eyebrow: "Today's round",
                headline: 'Done for today.',
                detail: 'Play it again, or look back at your answers.',
                action: "Open today's round",
                route: '/round',
              )
            : const MainCardCopy(
                eyebrow: "Today's round",
                headline: 'One short round.\nEvery day.',
                detail: 'A few cards and questions from your chapter.',
                action: "Play today's round",
                route: '/round',
              );
    }
  }
}

/// The screen's ONE loud thing: the next step, picked by the approved
/// priority ladder, on the accent colour. Everything else on Today is
/// quiet.
class _MainCard extends ConsumerWidget {
  const _MainCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = context.pf;
    // Today's 5 leads while it is waiting to be played. Once it is played
    // (or when it is not available) the card goes back to the ladder.
    final five = ref.watch(dailyFiveProvider).valueOrNull;
    if (five != null && !five.state.played) {
      return _DailyFiveCard(five: five);
    }
    final pick = ref.watch(ladderPickProvider).valueOrNull;
    final played = ref.watch(homeRoundPlayedProvider).valueOrNull ?? false;
    final copy = MainCardCopy.forPick(pick, roundPlayed: played);

    return PfPanel(
      color: c.accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            copy.eyebrow,
            style: theme.textTheme.labelMedium?.copyWith(
              color: c.onAccent,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: PfSpace.sm),
          Text(
            copy.headline,
            style: theme.textTheme.headlineLarge?.copyWith(
              color: c.onAccent,
              height: 1.05,
            ),
          ),
          const SizedBox(height: PfSpace.sm),
          Text(
            copy.detail,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: c.onAccent,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: PfSpace.lg),
          FilledButton(
            onPressed: () {
              PfHaptics.tap();
              context.go(copy.route);
            },
            style: FilledButton.styleFrom(
              backgroundColor: c.onAccent,
              foregroundColor: c.accent,
            ),
            child: Text(copy.action),
          ),
        ],
      ),
    );
  }
}

/// Today's 5, waiting to be played: the same five for everyone, one try.
class _DailyFiveCard extends ConsumerWidget {
  const _DailyFiveCard({required this.five});

  final DailyFive five;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = context.pf;
    final answered = ref.watch(dailyFiveAnsweredProvider).valueOrNull ?? 0;
    final copy = DailyFiveCardCopy.of(
      five.state,
      answered: answered,
      now: DateTime.now(),
    );
    final label = theme.textTheme.labelMedium?.copyWith(
      color: c.onAccent,
      fontWeight: FontWeight.w700,
    );

    return PfPanel(
      color: c.accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: PfSpace.md,
            runSpacing: 2,
            children: [
              Text("Today's 5", style: label),
              Text(copy.closes, style: label),
            ],
          ),
          const SizedBox(height: PfSpace.sm),
          Text(
            'Five questions.\nOne try.',
            style: theme.textTheme.headlineLarge?.copyWith(
              color: c.onAccent,
              height: 1.05,
            ),
          ),
          const SizedBox(height: PfSpace.sm),
          Text(
            copy.detail,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: c.onAccent,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: PfSpace.lg),
          FilledButton(
            onPressed: () async {
              PfHaptics.tap();
              await context.push('/five');
              // Back from playing, or from leaving half-way.
              ref
                ..invalidate(dailyFiveProvider)
                ..invalidate(dailyFiveAnsweredProvider);
            },
            style: FilledButton.styleFrom(
              backgroundColor: c.onAccent,
              foregroundColor: c.accent,
            ),
            child: Text(copy.action),
          ),
        ],
      ),
    );
  }
}

/// Today's 5, played: the score and one line of how it compares. Takes no
/// room before it is played or when it is not available.
class _DailyFivePlayedRow extends ConsumerWidget {
  const _DailyFivePlayedRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final five = ref.watch(dailyFiveProvider).valueOrNull;
    final me = five?.state.me;
    if (five == null || me == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: PfSpace.md),
      child: PfGroup(
        children: [
          PfListRow(
            icon: Icons.looks_5_outlined,
            title: "Today's 5: ${me.score} of 5",
            subtitle: dailyFiveSummaryLine(five.state),
            chevron: true,
            onTap: () => context.push(
              '/five/result',
              extra: DailyFiveResultArgs(five: five),
            ),
          ),
        ],
      ),
    );
  }
}

/// Two quiet tiles under the story: what is fading, and where the exam
/// stands.
class _Tiles extends ConsumerWidget {
  const _Tiles();

  static String _stageLabel(ReadinessStage stage) => switch (stage) {
        ReadinessStage.notYet => 'Not yet',
        ReadinessStage.onTrack => 'On track',
        ReadinessStage.ready => 'Ready',
        ReadinessStage.lockedIn => 'Locked in',
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final due = ref.watch(dueReviewCountProvider).valueOrNull ?? 0;
    final summary = ref.watch(readinessSummaryProvider).valueOrNull;
    final recent = ref.watch(recentFcleAnswerCountProvider).valueOrNull ?? 0;
    final minutes = (due / 5).ceil();

    final readiness = summary != null
        ? _stageLabel(ReadinessHero.stageFor(summary))
        : recent > 0
            ? '$recent of $kMinAnswersForProjection answers'
            : 'No signal yet';

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _Tile(
              eyebrow: 'Memory',
              title: due == 0
                  ? 'All caught up'
                  : '$due ${due == 1 ? 'card' : 'cards'} fading',
              action: due == 0 ? 'See your memory' : 'Rescue, $minutes min',
              onTap: () => due == 0
                  ? context.push('/memory')
                  : context.go('/session'),
            ),
          ),
          const SizedBox(width: PfSpace.md),
          Expanded(
            child: KeyedSubtree(
              key: GuidedTour.readinessKey,
              child: _Tile(
                eyebrow: 'Exam readiness',
                title: readiness,
                action: 'Open exam prep',
                onTap: () => context.go('/fcle'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.eyebrow,
    required this.title,
    required this.action,
    required this.onTap,
  });

  final String eyebrow;
  final String title;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: '$eyebrow. $title. $action.',
      child: PfPanel(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        onTap: onTap,
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(eyebrow, style: theme.textTheme.labelMedium),
              const SizedBox(height: 4),
              Text(
                title,
                style: theme.textTheme.titleLarge?.copyWith(fontSize: 18),
              ),
              const SizedBox(height: PfSpace.sm),
              Text(
                action,
                style: theme.textTheme.labelLarge?.copyWith(fontSize: 14),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
