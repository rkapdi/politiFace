// lib/features/atlas/presentation/vocabulary_screen.dart
//
// Civic vocabulary: cited definitions, alphabetical, expandable. Every
// definition links to its primary public source.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/reports/content_report.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/report_problem_button.dart';
import '../data/atlas_reference_loader.dart';

class VocabularyScreen extends ConsumerWidget {
  const VocabularyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final reference = ref.watch(atlasReferenceProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Civic vocabulary')),
      body: reference.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) =>
            const Center(child: Text('Could not load the vocabulary.')),
        data: (data) => ListView(
          padding: const EdgeInsets.fromLTRB(
            PfSpace.page,
            PfSpace.sm,
            PfSpace.page,
            PfSpace.xxl,
          ),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'Original definitions, each linked to a primary public '
                'source.',
                style: theme.textTheme.bodySmall,
              ),
            ),
            const SizedBox(height: PfSpace.md),
            for (final term in data.terms) _TermTile(term: term),
          ],
        ),
      ),
    );
  }
}

class _TermTile extends StatelessWidget {
  const _TermTile({required this.term});

  final CivicTerm term;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return Padding(
      padding: const EdgeInsets.only(bottom: PfSpace.sm),
      child: PfPanel(
        padding: EdgeInsets.zero,
        radius: PfRadius.lg,
        child: ExpansionTile(
          // No rules above or below the open tile: the panel is the edge.
          shape: const Border(),
          collapsedShape: const Border(),
          iconColor: c.ink,
          collapsedIconColor: c.ink2,
          textColor: c.ink,
          collapsedTextColor: c.ink,
          tilePadding: const EdgeInsets.symmetric(horizontal: PfSpace.lg),
          title: Text(
            term.term,
            style: theme.textTheme.bodyLarge
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(
            PfSpace.lg,
            0,
            PfSpace.lg,
            PfSpace.sm,
          ),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              term.definition,
              style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
            ),
            const SizedBox(height: PfSpace.xs),
            Row(
              children: [
                Expanded(child: _SourceLink(term: term)),
                ReportProblemButton(
                  target: ContentReportTarget(
                    type: ReportContentType.vocabulary,
                    id: term.id,
                    surface: 'vocabulary',
                    version: contentHash([term.term, term.definition]),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SourceLink extends StatelessWidget {
  const _SourceLink({required this.term});

  final CivicTerm term;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return Semantics(
      link: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(PfRadius.sm),
        onTap: () => launchUrl(
          Uri.parse(term.citation),
          mode: LaunchMode.externalApplication,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Icon(Icons.link_rounded, size: 16, color: c.ink2),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Source: ${pfSourceHost(term.citation)}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: c.ink,
                    decoration: TextDecoration.underline,
                    decorationColor: c.fieldLine,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
