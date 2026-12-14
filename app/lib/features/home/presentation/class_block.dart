import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../leaderboard/application/leaderboard_providers.dart';
import '../../shared/widgets/pf/pf_kit.dart';

/// The classroom on Home (Move 9). Cohort members get the MY CLASS card.
/// Everyone else gets one slim "Joining a class?" row instead of class
/// scaffolding, which keeps Home quiet for solo students (persona P2) while
/// still giving a student whose phone already finished onboarding a way to
/// reach the class code screen.
class ClassBlock extends ConsumerWidget {
  const ClassBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(myCohortsProvider);
    // No flash of the join row while membership is still loading.
    if (!async.hasValue) return const SizedBox.shrink();
    final cohorts = async.value ?? const [];
    if (cohorts.isEmpty) {
      return PfGroup(
        children: [
          PfListRow(
            icon: Icons.groups_2_outlined,
            title: 'Joining a class?',
            subtitle: 'Enter your class code',
            chevron: true,
            onTap: () => context.go('/leaderboard'),
          ),
        ],
      );
    }
    // Honor the class picked on the leaderboard; newest-joined otherwise.
    final selectedId = ref.watch(selectedCohortIdProvider).valueOrNull;
    final cohort = cohorts.firstWhere(
      (c) => c.id == selectedId,
      orElse: () => cohorts.first,
    );

    return PfPanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PfEyebrow('My class'),
                const SizedBox(height: 2),
                Text(
                  cohort.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          ),
          PfListRow(
            icon: Icons.mail_outline_rounded,
            title: 'Class messages',
            chevron: true,
            onTap: () => context.push('/class'),
          ),
          Divider(
            height: 1,
            indent: 18,
            endIndent: 18,
            color: context.pf.line,
          ),
          PfListRow(
            icon: Icons.leaderboard_outlined,
            title: 'Leaderboard and live games',
            chevron: true,
            onTap: () => context.go('/leaderboard'),
          ),
        ],
      ),
    );
  }
}
