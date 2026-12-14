import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/database/drift/app_database.dart';
import '../../session/application/session_controller.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/state_views.dart';
import '../application/node_detail_data.dart';

/// A node type as a sentence-case label: the stored value is a lowercase
/// slug ("political-party"), which reads as "Political party".
String nodeTypeLabel(String nodeType) {
  final words = nodeType.replaceAll(RegExp('[-_]+'), ' ').trim();
  if (words.isEmpty) return words;
  return '${words[0].toUpperCase()}${words.substring(1)}';
}

class NodeDetailScreen extends ConsumerWidget {
  const NodeDetailScreen({required this.nodeId, super.key});
  final String nodeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(nodeDetailProvider(nodeId));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Node'),
        leading: IconButton(
          tooltip: 'Back to map',
          icon: const BackButtonIcon(),
          onPressed: () => context.go('/map'),
        ),
      ),
      body: async.when(
        loading: () => const AppLoadingView(),
        error: (e, _) => AppErrorView(
          title: 'Failed to load node',
          message: '$e',
          onRetry: () => ref.invalidate(nodeDetailProvider(nodeId)),
        ),
        data: (detail) {
          if (detail == null) {
            return const AppEmptyView(
              icon: Icons.search_off,
              title: 'Node not found',
              body: 'This node might have been removed.',
            );
          }
          return _NodeView(detail: detail);
        },
      ),
    );
  }
}

class _NodeView extends ConsumerWidget {
  const _NodeView({required this.detail});
  final NodeDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = context.pf;
    final n = detail.node;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        PfSpace.page,
        PfSpace.sm,
        PfSpace.page,
        PfSpace.xxl,
      ),
      children: [
        PfEyebrow(nodeTypeLabel(n.nodeType)),
        const SizedBox(height: PfSpace.xs),
        Semantics(
          header: true,
          child: Text(n.name, style: theme.textTheme.headlineMedium),
        ),
        if (n.description != null && n.description!.isNotEmpty) ...[
          const SizedBox(height: PfSpace.md),
          Text(
            n.description!,
            style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
          ),
        ],
        const SizedBox(height: PfSpace.xxl),
        const PfSectionTitle('Decks'),
        const SizedBox(height: PfSpace.md),
        if (detail.decks.isEmpty)
          const _EmptyDecks()
        else
          PfGroup(
            children: [
              for (final d in detail.decks)
                _DeckRow(
                  deck: d,
                  onTap: () {
                    ref.read(activeSessionDeckIdProvider.notifier).state = d.id;
                    ref.read(activeSessionCardIdsProvider.notifier).state =
                        null;
                    ref.invalidate(sessionControllerProvider);
                    context.go('/session');
                  },
                ),
            ],
          ),
      ],
    );
  }
}

class _DeckRow extends StatelessWidget {
  const _DeckRow({required this.deck, required this.onTap});
  final LocalDeck deck;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PfListRow(
        title: deck.name,
        subtitle: '${deck.cardCount} cards',
        trailing: PfButton(
          label: 'Start',
          kind: PfButtonKind.quiet,
          expand: false,
          onPressed: onTap,
        ),
      );
}

class _EmptyDecks extends StatelessWidget {
  const _EmptyDecks();

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    return PfPanel(
      child: Row(
        children: [
          Icon(Icons.hourglass_empty_rounded, color: c.ink3),
          const SizedBox(width: PfSpace.md),
          Expanded(
            child: Text(
              'No decks yet for this node. Content coming soon.',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: c.ink2),
            ),
          ),
        ],
      ),
    );
  }
}
