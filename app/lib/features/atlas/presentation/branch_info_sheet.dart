import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../curriculum/domain/curriculum.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../data/atlas_data_provider.dart';
import '../data/branch_info_loader.dart';

/// The round badge that identifies a branch: its icon in ink on the soft
/// accent wash. The same for every branch, so the icon does the telling.
class BranchBadge extends StatelessWidget {
  const BranchBadge({required this.icon, this.size = 44, super.key});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: c.accentSoft, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: Icon(icon, size: size * 0.5, color: c.ink),
      ),
    );
  }
}

/// Library-style detail sheet for a branch. Opens when the user taps the
/// branch header in the Atlas. Read-only, scannable, links into the
/// chapters of the round where the branch shows up.
class BranchInfoSheet extends ConsumerWidget {
  const BranchInfoSheet({
    required this.branch,
    super.key,
    this.scrollController,
  });

  final AtlasBranch branch;
  final ScrollController? scrollController;

  // Surface colour and corner radius come from the theme's sheet style.
  static Future<void> show(BuildContext context, AtlasBranch branch) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => DraggableScrollableSheet(
          initialChildSize: 0.7,
          minChildSize: 0.4,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, controller) => BranchInfoSheet(
            branch: branch,
            scrollController: controller,
          ),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pf;
    final infoAsync = ref.watch(branchInfoLibraryProvider);
    final curriculumAsync = ref.watch(curriculumProvider);

    final info = infoAsync.valueOrNull?.forId(branch.id);
    final curriculum = curriculumAsync.valueOrNull;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Drag handle.
        Container(
          width: 36,
          height: 4,
          margin: const EdgeInsets.only(top: PfSpace.md, bottom: PfSpace.xs),
          decoration: BoxDecoration(
            color: c.lineStrong,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(
              PfSpace.page,
              PfSpace.lg,
              PfSpace.page,
              PfSpace.xxl,
            ),
            child: info == null
                ? _Loading(branch: branch)
                : _Body(
                    branch: branch,
                    info: info,
                    curriculum: curriculum,
                  ),
          ),
        ),
      ],
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading({required this.branch});
  final AtlasBranch branch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          BranchBadge(icon: branch.icon),
          const SizedBox(height: PfSpace.md),
          Text(
            branch.title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: PfSpace.lg),
          const CircularProgressIndicator(strokeWidth: 2),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.branch,
    required this.info,
    required this.curriculum,
  });

  final AtlasBranch branch;
  final BranchInfo info;
  final Curriculum? curriculum;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final related = <Chapter>[];
    if (curriculum != null) {
      for (final id in info.relatedChapterIds) {
        final ch = curriculum!.chapterById(id);
        if (ch != null) related.add(ch);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The branch's badge, then eyebrow and title.
        Align(
          alignment: Alignment.centerLeft,
          child: BranchBadge(icon: branch.icon, size: 52),
        ),
        const SizedBox(height: PfSpace.md),
        const PfEyebrow('The branch'),
        const SizedBox(height: PfSpace.xs),
        Semantics(
          header: true,
          child: Text(info.title, style: theme.textTheme.headlineMedium),
        ),
        const SizedBox(height: PfSpace.xs),
        Text(
          info.short,
          style: theme.textTheme.titleMedium?.copyWith(color: c.ink2),
        ),
        const SizedBox(height: PfSpace.lg),
        // Summary paragraph.
        Text(info.summary, style: theme.textTheme.bodyLarge),
        const SizedBox(height: PfSpace.xxl),
        const _SectionHeader(label: 'Quick facts'),
        const SizedBox(height: PfSpace.md),
        for (final fact in info.quickFacts)
          Padding(
            padding: const EdgeInsets.only(bottom: PfSpace.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 8, right: 10),
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: c.ink3,
                    shape: BoxShape.circle,
                  ),
                ),
                Expanded(
                  child: Text(fact, style: theme.textTheme.bodyMedium),
                ),
              ],
            ),
          ),
        if (related.isNotEmpty) ...[
          const SizedBox(height: PfSpace.lg),
          const _SectionHeader(label: 'In the round'),
          const SizedBox(height: PfSpace.md),
          for (final ch in related)
            Padding(
              padding: const EdgeInsets.only(bottom: PfSpace.sm),
              child: Container(
                padding: const EdgeInsets.all(PfSpace.lg),
                decoration: BoxDecoration(
                  color: c.raised,
                  borderRadius: BorderRadius.circular(PfRadius.lg),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PfPill(label: 'Chapter ${ch.order}'),
                    const SizedBox(height: PfSpace.sm),
                    Text(ch.title, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      ch.subtitle,
                      style: theme.textTheme.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// A section heading inside the sheet.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Text(label, style: Theme.of(context).textTheme.titleMedium),
      );
}
