// lib/features/fcle/presentation/fcle_hub_screen.dart
//
// FCLE prep hub: per-domain readiness, Mock FCLE entry, weak-area practice.
// Positioning rule (see CLAUDE.md): supplemental practice students choose,
// never "official prep"; mocks are practice, not predictors.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../home/presentation/guided_tour.dart';
import '../../home/presentation/readiness_hero.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../application/fcle_providers.dart';
import '../data/question_bank_loader.dart';
import '../domain/fcle_question.dart';

class FcleHubScreen extends ConsumerWidget {
  const FcleHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = context.pf;
    // Chokepoint bank, so the mock CTA and bank counts agree with what
    // local assembly can actually deal (hold-outs excluded from both).
    final bank = ref.watch(practiceBankProvider).valueOrNull;
    final readiness = ref.watch(readinessProvider).valueOrNull;
    final weakest = ref.watch(weakestDomainProvider).valueOrNull;

    return Scaffold(
      // A tab root: no back button.
      appBar: AppBar(
        title: const Text('Prep'),
        automaticallyImplyLeading: false,
      ),
      body: bank == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                PfSpace.page,
                PfSpace.sm,
                PfSpace.page,
                PfSpace.xxl,
              ),
              children: [
                Text(
                  'Florida Civic Literacy Exam',
                  style: theme.textTheme.headlineMedium,
                ),
                const SizedBox(height: PfSpace.sm),
                Text(
                  '80 questions, four domains, 60% to pass. This is '
                  'supplemental practice you choose; it is not the official '
                  'exam and does not predict your score.',
                  style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
                ),
                const SizedBox(height: PfSpace.xl),
                KeyedSubtree(
                  key: GuidedTour.prepKey,
                  child: const ReadinessHero(showDomains: false),
                ),
                const SizedBox(height: PfSpace.md),
                _MockCard(bank: bank),
                const SizedBox(height: PfSpace.md),
                PfGroup(
                  children: [
                    PfListRow(
                      icon: Icons.map_outlined,
                      title: "What's on the exam, and where you stand",
                      subtitle:
                          'All 32 objectives across the four competencies, '
                          'with your coverage on each.',
                      chevron: true,
                      onTap: () => context.push('/fcle/blueprint'),
                    ),
                  ],
                ),
                const SizedBox(height: PfSpace.xxl),
                const PfSectionTitle('Readiness by domain'),
                const SizedBox(height: PfSpace.md),
                PfPanel(
                  child: Column(
                    children: [
                      for (final (i, d) in FcleDomain.values.indexed) ...[
                        if (i > 0) const SizedBox(height: PfSpace.lg),
                        _ReadinessRow(
                          domain: d,
                          readiness: readiness?[d],
                          questionCount: bank.countFor(d),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: PfSpace.xxl),
                const PfSectionTitle('Practice'),
                const SizedBox(height: PfSpace.md),
                if (bank.all.isEmpty)
                  PfPanel(
                    child: Text(
                      'The question bank is in editorial review. Practice '
                      'opens as soon as the first reviewed questions are '
                      'published.',
                      style:
                          theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
                    ),
                  )
                else
                  PfGroup(
                    children: [
                      if (weakest != null && bank.countFor(weakest) > 0)
                        PfListRow(
                          icon: Icons.trending_up_rounded,
                          title: 'Weakest area: ${weakest.label}',
                          subtitle: 'Ten questions where you miss the most.',
                          chevron: true,
                          onTap: () => context
                              .push('/fcle/practice?domain=${weakest.code}'),
                        ),
                      for (final d in FcleDomain.values)
                        if (bank.countFor(d) > 0)
                          PfListRow(
                            icon: Icons.quiz_outlined,
                            title: d.label,
                            subtitle:
                                '${bank.countFor(d)} question${bank.countFor(d) == 1 ? '' : 's'} available',
                            chevron: true,
                            onTap: () =>
                                context.push('/fcle/practice?domain=${d.code}'),
                          ),
                    ],
                  ),
              ],
            ),
    );
  }
}

class _MockCard extends StatelessWidget {
  const _MockCard({required this.bank});

  final QuestionBank bank;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return PfPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PfEyebrow('Mock exam'),
          const SizedBox(height: PfSpace.xs),
          Text('A full practice exam', style: theme.textTheme.titleLarge),
          const SizedBox(height: PfSpace.md),
          if (bank.canAssembleMock)
            PfButton(
              label: 'Start mock FCLE',
              icon: Icons.fact_check_outlined,
              onPressed: () => context.push('/fcle/mock'),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.hourglass_top_rounded, color: c.ink3, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'The full 80-question mock unlocks as the question bank '
                    'grows: ${bank.mockBankProgress} of 80 ready.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ReadinessRow extends StatelessWidget {
  const _ReadinessRow({
    required this.domain,
    required this.readiness,
    required this.questionCount,
  });

  final FcleDomain domain;
  final DomainReadiness? readiness;
  final int questionCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final accuracy = readiness?.accuracy;
    final below = accuracy != null && accuracy < 0.6;
    // One semantic node per domain: "American Democracy, readiness 75%".
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  domain.label,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: PfSpace.md),
              if (below) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.arrow_downward_rounded,
                    size: 14,
                    color: c.risk,
                    semanticLabel: 'Below the pass line',
                  ),
                ),
                const SizedBox(width: 3),
              ],
              Text(
                accuracy == null
                    ? 'No data yet'
                    : '${(accuracy * 100).floor()}%',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: accuracy == null ? c.ink3 : c.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ExcludeSemantics(
            child: PfProgressBar(
              value: accuracy ?? 0,
              target: 0.6,
              below: below,
            ),
          ),
        ],
      ),
    );
  }
}
