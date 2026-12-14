import 'package:flutter/material.dart';

import '../../profile/data/profile_service.dart';
import '../../shared/widgets/pf/pf_kit.dart';

/// The streak summary shown in the streak sheet: the day count large, then
/// XP and level as two quiet tiles.
class StreakHero extends StatelessWidget {
  const StreakHero({required this.profile, super.key});
  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final active = profile.streakDays > 0;
    final dayCount = profile.streakDays;
    final dayLabel = dayCount == 1 ? 'day' : 'days';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PfEyebrow(active ? 'Active streak' : 'Streak'),
        const SizedBox(height: PfSpace.sm),
        MergeSemantics(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('$dayCount', style: theme.textTheme.displayLarge),
              const SizedBox(width: PfSpace.sm),
              Text(
                dayLabel,
                style: theme.textTheme.titleLarge?.copyWith(color: c.ink3),
              ),
            ],
          ),
        ),
        const SizedBox(height: PfSpace.xs),
        Text(
          _subtitleFor(profile.streakDays),
          style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
        ),
        const SizedBox(height: PfSpace.lg),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _Metric(
                  label: 'XP',
                  value: profile.xpTotal,
                  progress: profile.xpForNextLevel == 0
                      ? null
                      : profile.xpInLevel / profile.xpForNextLevel,
                ),
              ),
              const SizedBox(width: PfSpace.sm),
              Expanded(
                child: _Metric(
                  label: 'Level',
                  value: profile.level,
                  progress: null,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _subtitleFor(int streak) {
    if (streak == 0) return 'Start your streak today.';
    if (streak == 1) return "Don't break the chain.";
    if (streak < 7) return 'Going strong, keep showing up.';
    if (streak < 30) return 'On fire.';
    return 'Legend.';
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    required this.progress,
  });
  final String label;
  final int value;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PfPanel(
      color: context.pf.raised,
      radius: PfRadius.lg,
      padding: const EdgeInsets.all(PfSpace.lg),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PfEyebrow(label),
            const SizedBox(height: PfSpace.xs),
            Text(
              '$value',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (progress != null) ...[
              const SizedBox(height: PfSpace.sm),
              ExcludeSemantics(child: PfProgressBar(value: progress!)),
            ],
          ],
        ),
      ),
    );
  }
}
