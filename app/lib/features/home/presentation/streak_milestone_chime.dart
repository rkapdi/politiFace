// Celebrates, once each, the two milestones Home can show: a day-streak
// milestone (3, 7, 14, 30, ... days) and a newly reached readiness stage.
// Both are remembered in AppMeta, so revisiting Home stays quiet. If both
// land on the same visit PfFeedback plays them one after the other.
// Renders nothing.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/audio/streak_sounds.dart';
import '../../../core/feedback/pf_feedback.dart';
import '../../shared/widgets/pf/pf_kit.dart' show ReadinessStage;
import '../application/home_providers.dart';
import 'home_screen.dart' show ReadinessHero;

class StreakMilestoneChime extends ConsumerStatefulWidget {
  const StreakMilestoneChime({super.key});

  @override
  ConsumerState<StreakMilestoneChime> createState() =>
      _StreakMilestoneChimeState();
}

class _StreakMilestoneChimeState extends ConsumerState<StreakMilestoneChime> {
  @override
  void initState() {
    super.initState();
    ref.listenManual(
      profileProvider,
      (_, next) {
        final days = next.valueOrNull?.streakDays;
        if (days != null) unawaited(_maybeCelebrate(days));
      },
      fireImmediately: true,
    );
    ref.listenManual(
      readinessSummaryProvider,
      (_, next) {
        final summary = next.valueOrNull;
        if (summary != null) {
          unawaited(_maybeCelebrateStage(ReadinessHero.stageFor(summary)));
        }
      },
      fireImmediately: true,
    );
  }

  Future<void> _maybeCelebrateStage(ReadinessStage stage) async {
    final meta = ref.read(databaseProvider).metaDao;
    final claimed = await claimStageMilestone(meta, stage.index);
    if (!claimed || !mounted) return;
    ref.read(feedbackProvider).play(PfMoment.milestone);
  }

  Future<void> _maybeCelebrate(int days) async {
    final meta = ref.read(databaseProvider).metaDao;
    final claimed = await claimStreakMilestone(meta, days);
    if (!claimed || !mounted) return;
    ref.read(feedbackProvider).play(PfMoment.streakMilestone);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
