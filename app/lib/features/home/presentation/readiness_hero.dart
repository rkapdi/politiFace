// lib/features/home/presentation/readiness_hero.dart
//
// The readiness panel: projected range, stage track, domain bars. It
// lives at the top of the Prep tab; Today carries a one-line version of
// it that links here.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../fcle/domain/fcle_question.dart';
import '../../fcle/domain/readiness_projection.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../application/home_providers.dart';

/// The readiness panel: projected range, stage track, domain bars.
/// Before enough signal exists it becomes an honest invitation instead of
/// a fake number.
class ReadinessHero extends ConsumerWidget {
  const ReadinessHero({this.showDomains = true, super.key});

  /// Whether the four domain bars are part of the panel. The Prep tab
  /// lists the domains itself, right below.
  final bool showDomains;

  static ReadinessStage stageFor(ReadinessSummary s) {
    if (s.low >= 58) return ReadinessStage.lockedIn;
    if (s.low >= 48) return ReadinessStage.ready;
    if (s.high >= 48) return ReadinessStage.onTrack;
    return ReadinessStage.notYet;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = context.pf;
    final summary = ref.watch(readinessSummaryProvider).valueOrNull;
    final recent = ref.watch(recentFcleAnswerCountProvider).valueOrNull ?? 0;

    return PfPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Expanded(child: PfEyebrow('FCLE readiness')),
              PfPill(
                label: 'Pass line 48 of 80',
                icon: Icons.flag_outlined,
              ),
            ],
          ),
          const SizedBox(height: PfSpace.md),
          if (summary == null && recent > 0) ...[
            Text(
              '$recent of $kMinAnswersForProjection answers',
              style: theme.textTheme.headlineMedium,
            ),
            const SizedBox(height: PfSpace.md),
            ExcludeSemantics(
              child: PfProgressBar(
                value: recent / kMinAnswersForProjection,
              ),
            ),
            const SizedBox(height: PfSpace.md),
            Text(
              'Answer ${kMinAnswersForProjection - recent} more exam '
              'questions to unlock your projected score. Practice on the '
              'Prep tab is the fastest way there.',
              style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
            ),
          ] else if (summary == null) ...[
            Text('No signal yet', style: theme.textTheme.headlineMedium),
            const SizedBox(height: PfSpace.sm),
            Text(
              'Answer a few exam questions and this becomes your '
              'projected score. Practice on the Prep tab is the fastest '
              'way there.',
              style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
            ),
          ] else ...[
            MergeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '${summary.low} to ${summary.high}',
                    style: theme.textTheme.displayMedium,
                  ),
                  const SizedBox(width: PfSpace.sm),
                  Flexible(
                    child: Text(
                      'projected of 80',
                      style:
                          theme.textTheme.bodyMedium?.copyWith(color: c.ink3),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: PfSpace.lg),
            PfStageTrack(active: stageFor(summary)),
            if (showDomains) ...[
              const SizedBox(height: PfSpace.lg),
              Divider(color: c.line),
              const SizedBox(height: PfSpace.lg),
              _DomainBars(perDomain: summary.perDomain),
            ],
          ],
          const SizedBox(height: PfSpace.md),
          Text(
            'Florida Civic Literacy Exam. A practice projection, not an '
            'official score.',
            style: theme.textTheme.labelSmall,
          ),
        ],
      ),
    );
  }
}

class _DomainBars extends StatelessWidget {
  const _DomainBars({required this.perDomain});

  final Map<FcleDomain, double?> perDomain;

  static const _shortLabels = {
    FcleDomain.americanDemocracy: 'Democracy',
    FcleDomain.usConstitution: 'Constitution',
    FcleDomain.foundingDocuments: 'Founding documents',
    FcleDomain.landmarkImpact: 'Landmark cases',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return Column(
      children: [
        for (final d in FcleDomain.values)
          Builder(
            builder: (context) {
              final v = perDomain[d];
              final below = v != null && v < 0.6;
              final label = _shortLabels[d] ?? d.label;
              return Padding(
                padding: const EdgeInsets.only(bottom: PfSpace.md),
                child: Semantics(
                  label: v == null
                      ? '$label, no data yet'
                      : '$label, ${(v * 100).round()} percent, '
                          '${below ? 'below' : 'at or above'} the pass line',
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                label,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight:
                                      below ? FontWeight.w700 : FontWeight.w600,
                                ),
                              ),
                            ),
                            if (below) ...[
                              Icon(
                                Icons.arrow_downward_rounded,
                                size: 14,
                                color: c.risk,
                              ),
                              const SizedBox(width: 3),
                            ],
                            Text(
                              v == null ? 'No data' : '${(v * 100).round()}%',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: v == null ? c.ink3 : c.ink,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        PfProgressBar(
                          value: v ?? 0,
                          target: 0.6,
                          below: below,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
