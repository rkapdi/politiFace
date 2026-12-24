// lib/features/duel/presentation/duel_lobby.dart
//
// Where a duel starts: who Quill is, the clock, the record. In the app's
// own theme, since it is a page like any other.

import 'package:flutter/material.dart';

import '../../shared/widgets/pf/pf_kit.dart';
import '../data/duel_store.dart';
import '../domain/duel_rules.dart';
import 'duel_art.dart';

const kDuelFootnote =
    'Duels are for fun. They never cost you your streak and do not count '
    'toward exam readiness.';

class DuelLobby extends StatelessWidget {
  const DuelLobby({
    required this.save,
    required this.pace,
    required this.onPace,
    required this.onStart,
    super.key,
  });

  final DuelSave save;
  final DuelPace pace;
  final ValueChanged<DuelPace> onPace;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return SafeArea(
      top: false,
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                PfSpace.page,
                PfSpace.sm,
                PfSpace.page,
                PfSpace.lg,
              ),
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(PfRadius.xl),
                  child: const CustomPaint(
                    painter: DuelStagePainter(),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(24, 18, 24, 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          DuelFighter(side: DuelSide.you, size: 104),
                          DuelFighter(side: DuelSide.quill, size: 104),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: PfSpace.lg),
                Text('You against Quill', style: theme.textTheme.headlineSmall),
                const SizedBox(height: PfSpace.xs),
                Text(
                  'Quill is a practice bot that adjusts to your level. '
                  'Best of three rounds.',
                  style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
                ),
                if (save.fights > 0) ...[
                  const SizedBox(height: PfSpace.md),
                  Wrap(
                    spacing: PfSpace.sm,
                    runSpacing: PfSpace.sm,
                    children: [
                      PfPill(
                        label: save.fights == 1
                            ? '${save.wins} won of 1 duel'
                            : '${save.wins} won of ${save.fights} duels',
                        icon: Icons.emoji_events_outlined,
                        onPanel: false,
                      ),
                      if (save.bestChain > 1)
                        PfPill(
                          label: 'Best chain ${save.bestChain}',
                          icon: Icons.local_fire_department_outlined,
                          onPanel: false,
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: PfSpace.xl),
                Text('Clock', style: theme.textTheme.titleMedium),
                const SizedBox(height: PfSpace.sm),
                PfGroup(
                  children: [
                    for (final p in DuelPace.values)
                      MergeSemantics(
                        child: Semantics(
                          inMutuallyExclusiveGroup: true,
                          checked: p == pace,
                          child: PfListRow(
                            title: p.label,
                            subtitle: p.detail,
                            trailing: Icon(
                              p == pace
                                  ? Icons.check_circle_rounded
                                  : Icons.circle_outlined,
                              color: p == pace ? c.ink : c.ink3,
                            ),
                            onTap: () => onPace(p),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: PfSpace.xl),
                Text('How it works', style: theme.textTheme.titleMedium),
                const SizedBox(height: PfSpace.sm),
                const _Rule(
                  Icons.bolt_rounded,
                  'A right answer hits Quill. A chain of them hits harder.',
                ),
                const _Rule(
                  Icons.shield_outlined,
                  'A wrong answer breaks your chain. Only Quill’s right '
                  'answers cost you Standing.',
                ),
                const _Rule(
                  Icons.gavel_rounded,
                  'Fill the Gavel, then tap it. Get the next question right '
                  'for one big hit.',
                ),
                const SizedBox(height: PfSpace.md),
                Text(
                  kDuelFootnote,
                  style: theme.textTheme.bodySmall?.copyWith(color: c.ink3),
                ),
              ],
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
              label: 'Start the duel',
              icon: Icons.bolt_rounded,
              onPressed: onStart,
            ),
          ),
        ],
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: PfSpace.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: context.pf.ink2),
            const SizedBox(width: PfSpace.md),
            Expanded(
              child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
            ),
          ],
        ),
      );
}
