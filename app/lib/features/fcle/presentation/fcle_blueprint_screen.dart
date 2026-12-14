// lib/features/fcle/presentation/fcle_blueprint_screen.dart
//
// The FCLE "blueprint": what is on the exam (the 32 objectives across the four
// competencies) and where the student stands on each, drawn from their own
// practice history. Positioning rule (see CLAUDE.md): this reports coverage
// and qualitative readiness only. It NEVER shows a predicted score or a single
// "% ready" number, because practice does not predict the real exam.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/haptics/pf_haptics.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../application/objective_readiness.dart';
import '../domain/fcle_question.dart';
import '../domain/objective.dart';

class FcleBlueprintScreen extends ConsumerWidget {
  const FcleBlueprintScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = context.pf;
    final objectivesAsync = ref.watch(objectivesProvider);
    final readinessAsync = ref.watch(objectiveReadinessProvider);
    final examAsync = ref.watch(examReadinessProvider);
    final objectives = objectivesAsync.valueOrNull;
    final readiness = readinessAsync.valueOrNull;
    final exam = examAsync.valueOrNull;
    final hasError = objectivesAsync.hasError ||
        readinessAsync.hasError ||
        examAsync.hasError;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Exam blueprint'),
        leading: IconButton(
          tooltip: 'Back to FCLE prep',
          icon: const BackButtonIcon(),
          onPressed: () => context.go('/fcle'),
        ),
      ),
      body: hasError
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'The exam blueprint could not load.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge,
                    ),
                    const SizedBox(height: PfSpace.lg),
                    PfButton(
                      kind: PfButtonKind.outline,
                      expand: false,
                      label: 'Try again',
                      onPressed: () {
                        ref
                          ..invalidate(objectivesProvider)
                          ..invalidate(objectiveReadinessProvider)
                          ..invalidate(examReadinessProvider);
                      },
                    ),
                  ],
                ),
              ),
            )
          : (objectives == null || readiness == null || exam == null)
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
                      "What's on the exam, and where you stand",
                      style: theme.textTheme.headlineMedium,
                    ),
                    const SizedBox(height: PfSpace.sm),
                    Text(
                      'The FCLE draws on 32 objectives across four competencies. '
                      'This shows how much of each you have practiced. It reports '
                      'coverage, not a predicted score.',
                      style:
                          theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
                    ),
                    const SizedBox(height: PfSpace.xl),
                    _VerdictCard(exam: exam),
                    for (final domain in FcleDomain.values) ...[
                      const SizedBox(height: PfSpace.xxl),
                      _CompetencySection(
                        domain: domain,
                        objectives: [
                          for (final o in objectives)
                            if (o.domain == domain) o,
                        ],
                        readiness: readiness,
                      ),
                    ],
                  ],
                ),
    );
  }
}

String overallStateWords(ExamOverallState state) {
  switch (state) {
    case ExamOverallState.justStarting:
      return 'Just starting. Answer a few questions to map where you stand.';
    case ExamOverallState.buildingCoverage:
      return 'Building coverage. You have touched some objectives; keep '
          'widening across the four competencies.';
    case ExamOverallState.mostAreasCovered:
      return 'Most areas covered. You have practiced across the exam; firm up '
          'the objectives still marked needs work.';
    case ExamOverallState.strongAcrossTheBoard:
      return 'Strong across the board. Every competency has objectives you are '
          'solid on. Keep them warm.';
  }
}

class _VerdictCard extends StatelessWidget {
  const _VerdictCard({required this.exam});

  final ExamReadiness exam;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final focus = exam.focusNext;
    return PfPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${exam.covered} of ${exam.total} objectives practiced',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: PfSpace.sm),
          Text(
            overallStateWords(exam.overallState),
            style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
          ),
          const SizedBox(height: PfSpace.md),
          Wrap(
            spacing: PfSpace.sm,
            runSpacing: PfSpace.sm,
            children: [
              PfPill(
                label: '${exam.solid} solid',
                icon: Icons.check_circle_rounded,
                tone: PfTone.pass,
              ),
              PfPill(
                label: '${exam.needsWork} needs work',
                icon: Icons.arrow_downward_rounded,
                tone: PfTone.risk,
              ),
              PfPill(
                label: '${exam.unseen} not yet seen',
                icon: Icons.circle_outlined,
              ),
            ],
          ),
          if (focus != null) ...[
            const SizedBox(height: PfSpace.lg),
            _FocusNextCta(focus: focus),
          ],
        ],
      ),
    );
  }
}

/// The screen's one accent fill: the objective to practice next.
class _FocusNextCta extends StatelessWidget {
  const _FocusNextCta({required this.focus});

  final FocusNext focus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final obj = focus.objective;
    final title = obj != null ? obj.code : focus.domain.label;
    final subtitle = obj != null
        ? obj.description
        : 'The competency with the most objectives you have not touched yet.';
    final target = obj != null
        ? '/fcle/practice?domain=${focus.domain.code}&objective=${obj.code}'
        : '/fcle/practice?domain=${focus.domain.code}';

    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Material(
          color: c.accent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(PfRadius.lg),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              PfHaptics.tap();
              context.push(target);
            },
            child: Padding(
              padding: const EdgeInsets.all(PfSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          Icons.my_location_rounded,
                          size: 20,
                          color: c.onAccent,
                        ),
                      ),
                      const SizedBox(width: PfSpace.sm),
                      Expanded(
                        child: Text(
                          'Focus next: $title',
                          style: theme.textTheme.titleMedium
                              ?.copyWith(color: c.onAccent),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: PfSpace.xs),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: c.onAccent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: PfSpace.md),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          'Practice',
                          style: theme.textTheme.labelLarge
                              ?.copyWith(color: c.onAccent),
                        ),
                      ),
                      ExcludeSemantics(
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: c.onAccent,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompetencySection extends StatelessWidget {
  const _CompetencySection({
    required this.domain,
    required this.objectives,
    required this.readiness,
  });

  final FcleDomain domain;
  final List<Objective> objectives;
  final Map<String, ObjectiveReadiness> readiness;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PfSectionTitle(domain.label),
          if (objectives.isNotEmpty) ...[
            const SizedBox(height: PfSpace.md),
            PfGroup(
              children: [
                for (final o in objectives)
                  _ObjectiveRow(
                    objective: o,
                    readiness: readiness[o.code],
                  ),
              ],
            ),
          ],
        ],
      );
}

/// One objective in a competency's group. Richer than a [PfListRow] (a
/// state pill and two practice figures), so it is laid out here; the whole
/// row is the tap target.
class _ObjectiveRow extends StatelessWidget {
  const _ObjectiveRow({required this.objective, required this.readiness});

  final Objective objective;
  final ObjectiveReadiness? readiness;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final state = readiness?.state ?? ReadinessState.unseen;
    final count = readiness?.count ?? 0;
    final accuracy = readiness?.accuracy;
    final meta = theme.textTheme.bodySmall?.copyWith(color: c.ink3);

    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () {
            PfHaptics.tap();
            context.push(
              '/fcle/practice?domain=${objective.domain.code}'
              '&objective=${objective.code}',
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  objective.description,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: PfSpace.sm),
                _StatePill(state: state),
                const SizedBox(height: PfSpace.sm),
                // A Wrap, so the figures drop to a second line at large
                // text sizes instead of clipping.
                Wrap(
                  spacing: PfSpace.md,
                  runSpacing: 2,
                  children: [
                    Text(
                      objective.code,
                      style: meta?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    if (count > 0) ...[
                      if (accuracy != null)
                        Text(
                          'Recent practice accuracy '
                          '${(accuracy * 100).floor()}%',
                          style: meta,
                        ),
                      Text(
                        '$count attempt${count == 1 ? '' : 's'}',
                        style: meta,
                      ),
                    ] else
                      Text('Not practiced yet', style: meta),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String readinessLabel(ReadinessState state) {
  switch (state) {
    case ReadinessState.unseen:
      return 'Not seen';
    case ReadinessState.practicing:
      return 'Practicing';
    case ReadinessState.needsWork:
      return 'Needs work';
    case ReadinessState.onTrack:
      return 'On track';
    case ReadinessState.solid:
      return 'Solid';
  }
}

/// The readiness state of one objective: a word and an icon on a pill
/// whose shape (filled, soft, outlined or bare) differs by state, so it
/// reads without colour.
class _StatePill extends StatelessWidget {
  const _StatePill({required this.state});

  final ReadinessState state;

  @override
  Widget build(BuildContext context) {
    final label = readinessLabel(state);
    return switch (state) {
      ReadinessState.solid => PfPill(
          label: label,
          icon: Icons.check_circle_rounded,
          tone: PfTone.pass,
        ),
      ReadinessState.onTrack => PfPill(
          label: label,
          icon: Icons.trending_up_rounded,
        ),
      ReadinessState.needsWork => PfPill(
          label: label,
          icon: Icons.arrow_downward_rounded,
          tone: PfTone.risk,
        ),
      ReadinessState.practicing => PfPill(
          label: label,
          icon: Icons.timelapse_rounded,
        ),
      ReadinessState.unseen => PfPill(
          label: label,
          icon: Icons.circle_outlined,
          onPanel: false,
        ),
    };
  }
}
