import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/haptics/pf_haptics.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../data/atlas_data_provider.dart';
import 'atlas_card.dart';
import 'branch_info_sheet.dart';

/// One branch on the Atlas: a panel with the branch's icon, name and
/// subtitle, a row of quiet pills (deck size, mastered count, and a
/// "In your chapter" pill when the current chapter touches this branch),
/// and a two-column grid of [AtlasCard]s.
///
/// Every branch is drawn in the same colours. The icon and the name tell
/// them apart.
class BranchSection extends StatelessWidget {
  const BranchSection({
    required this.branch,
    required this.spotlighted,
    super.key,
  });

  final AtlasBranch branch;
  final bool spotlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final count = branch.cards.length;
    return PfPanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header: icon, title and subtitle. Tappable: opens the
          // BranchInfoSheet (library-style detail). The card grid stays
          // its own tap target.
          Semantics(
            button: true,
            child: InkWell(
              onTap: () {
                PfHaptics.tap();
                BranchInfoSheet.show(context, branch);
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  PfSpace.xl,
                  PfSpace.xl,
                  PfSpace.xl,
                  PfSpace.lg,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        BranchBadge(icon: branch.icon),
                        const SizedBox(width: PfSpace.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                branch.title,
                                style: theme.textTheme.titleLarge,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                branch.subtitle,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: PfSpace.sm),
                        Icon(
                          Icons.info_outline_rounded,
                          size: 20,
                          color: c.ink3,
                          semanticLabel: 'About this branch',
                        ),
                      ],
                    ),
                    const SizedBox(height: PfSpace.md),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (spotlighted)
                          const PfPill(
                            label: 'In your chapter',
                            icon: Icons.bookmark_rounded,
                            tone: PfTone.accent,
                          ),
                        // These sections are the curated study layer, not
                        // the roster; say so, or they read as incomplete.
                        PfPill(
                          label: 'Study deck · $count '
                              '${count == 1 ? 'face' : 'faces'}',
                        ),
                        PfPill(
                          label: '${branch.masteredCount} of $count mastered',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              PfSpace.lg,
              0,
              PfSpace.lg,
              PfSpace.lg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (branch.cards.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: PfSpace.lg),
                    child: Center(
                      child: Text(
                        'No cards yet.',
                        style:
                            theme.textTheme.bodySmall?.copyWith(color: c.ink3),
                      ),
                    ),
                  )
                else
                  _CardGrid(cards: branch.cards),
                // The deck above is curated; the complete roster lives in
                // Reference. Link it where the incompleteness is felt.
                if (branch.id == 'atlas-legislative') ...[
                  const SizedBox(height: PfSpace.md),
                  _FullRosterLink(
                    label: 'Every member of Congress, all 537',
                    onTap: () => context.push('/atlas/congress'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The face cards in two columns. Each row is as tall as its taller card,
/// so a long name or role, or large text, grows the row instead of being
/// clipped by a fixed cell.
class _CardGrid extends StatelessWidget {
  const _CardGrid({required this.cards});

  final List<AtlasCardData> cards;

  static const double _gap = 10;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          for (var i = 0; i < cards.length; i += 2) ...[
            if (i > 0) const SizedBox(height: _gap),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: AtlasCard(data: cards[i])),
                  const SizedBox(width: _gap),
                  Expanded(
                    child: i + 1 < cards.length
                        ? AtlasCard(data: cards[i + 1])
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ],
        ],
      );
}

/// Link row from a curated study deck to its complete roster.
class _FullRosterLink extends StatelessWidget {
  const _FullRosterLink({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return Material(
      color: c.raised,
      borderRadius: BorderRadius.circular(PfRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          PfHaptics.tap();
          onTap();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: PfSpace.lg,
              vertical: PfSpace.md,
            ),
            child: Row(
              children: [
                Icon(Icons.how_to_vote_outlined, size: 20, color: c.ink2),
                const SizedBox(width: PfSpace.md),
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: PfSpace.sm),
                Icon(Icons.chevron_right_rounded, size: 22, color: c.ink3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
