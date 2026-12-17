import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/providers.dart';
import '../../../core/database/drift/app_database.dart';
import '../../../core/reports/content_report.dart';
import '../../shared/widgets/card_avatar.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/report_problem_button.dart';
import '../../shared/widgets/state_views.dart';

/// Library-style detail page for a single politician (card).
///
/// Atlas converts from "tap to study" into "tap to learn about this
/// person": the same widget powers locked and unlocked cards. The "study
/// this node" action stays available through the round and
/// NodeDetailScreen.
///
/// Content sources:
///   - card fields (name, title, party, jurisdiction, photo, source)
///     from LocalCards
///   - Wikipedia bio via [politicianBioProvider] (cached, async)
///   - "Also in": query LocalCards by normalized name across all decks
///
/// The name, role, party and jurisdiction are data. Party is shown as a
/// word, never as a colour.
class PoliticianDetailScreen extends ConsumerWidget {
  const PoliticianDetailScreen({required this.cardId, super.key});

  final String cardId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cardAsync = ref.watch(_cardByIdProvider(cardId));

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const BackButtonIcon(),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/map');
            }
          },
        ),
        title: const Text('Politician'),
        actions: [
          ReportProblemButton(
            target: ContentReportTarget(
              type: ReportContentType.member,
              id: cardId,
              surface: 'politician',
            ),
          ),
          const SizedBox(width: PfSpace.sm),
        ],
      ),
      body: cardAsync.when(
        loading: () => const AppLoadingView(),
        error: (e, _) => AppErrorView(
          title: 'Failed to load',
          message: '$e',
          onRetry: () => ref.invalidate(_cardByIdProvider(cardId)),
        ),
        data: (card) {
          if (card == null) {
            return AppEmptyView(
              icon: Icons.help_outline,
              title: 'Card not found',
              body: 'This card no longer exists in the local database.',
              action: PfButton(
                label: 'Back to Atlas',
                expand: false,
                onPressed: () => context.go('/map'),
              ),
            );
          }
          return _DetailBody(card: card);
        },
      ),
    );
  }
}

class _DetailBody extends ConsumerWidget {
  const _DetailBody({required this.card});

  final LocalCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = context.pf;
    final bioAsync = ref.watch(politicianBioProvider(card.id));
    final alsoAsync = ref.watch(_alsoAppearsInProvider(card.politicianName));

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        PfSpace.page,
        PfSpace.sm,
        PfSpace.page,
        PfSpace.xxl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header: portrait, name, role, facts.
          PfPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: CardAvatar(
                    name: card.politicianName,
                    radius: 60,
                    photoUrl: card.photoUrl,
                    lqipBase64: card.lqipBase64,
                  ),
                ),
                const SizedBox(height: PfSpace.lg),
                Semantics(
                  header: true,
                  child: Text(
                    card.politicianName,
                    style: theme.textTheme.headlineMedium,
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: PfSpace.xs),
                Text(
                  card.title,
                  style: theme.textTheme.bodyLarge?.copyWith(color: c.ink2),
                  textAlign: TextAlign.center,
                ),
                _FactStrip(card: card),
              ],
            ),
          ),
          const SizedBox(height: PfSpace.md),

          // Memory stats (Anki-style: curve, FSRS stats, history).
          PfButton(
            kind: PfButtonKind.quiet,
            label: 'My memory of this card',
            icon: Icons.show_chart_rounded,
            onPressed: () => context.push('/memory/card/${card.id}'),
          ),
          const SizedBox(height: PfSpace.xxl),

          // Bio (Wikipedia lead paragraph).
          const PfSectionTitle('Biography'),
          const SizedBox(height: PfSpace.md),
          PfPanel(child: _BioSection(bioAsync: bioAsync)),
          const SizedBox(height: PfSpace.xxl),

          // Also appears in (deck membership across the app).
          const PfSectionTitle('Also in'),
          const SizedBox(height: PfSpace.md),
          PfPanel(
            child: alsoAsync.when(
              loading: () => const SizedBox(
                height: 32,
                child: Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              ),
              error: (e, _) => Text(
                'Couldn\'t load other decks: $e',
                style: theme.textTheme.bodySmall,
              ),
              data: (decks) {
                if (decks.isEmpty) {
                  return Text(
                    'Only appears in the current deck.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
                  );
                }
                return Wrap(
                  spacing: PfSpace.sm,
                  runSpacing: PfSpace.sm,
                  children: [
                    for (final deck in decks) PfPill(label: deck.name),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: PfSpace.xl),

          // Source link.
          if (card.sourceUrl.isNotEmpty)
            _LinkRow(
              icon: Icons.link_rounded,
              label: 'Official source',
              url: card.sourceUrl,
            ),
          // Wikipedia link (only when bio has loaded).
          bioAsync.maybeWhen(
            data: (bio) {
              final url = bio?.wikipediaUrl;
              if (url == null || url.isEmpty) return const SizedBox.shrink();
              return _LinkRow(
                icon: Icons.public_rounded,
                label: 'Wikipedia',
                url: url,
              );
            },
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// Party and jurisdiction, each a quiet caption over its value. They wrap
/// onto separate lines when they do not fit side by side.
class _FactStrip extends StatelessWidget {
  const _FactStrip({required this.card});
  final LocalCard card;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final facts = <(String, String)>[];
    if ((card.party ?? '').isNotEmpty) facts.add(('Party', card.party!));
    if ((card.jurisdiction ?? '').isNotEmpty) {
      facts.add(('Jurisdiction', card.jurisdiction!));
    }
    if (facts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: PfSpace.lg),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: PfSpace.sm,
        runSpacing: PfSpace.sm,
        children: [
          for (final fact in facts)
            MergeSemantics(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: PfSpace.lg,
                  vertical: PfSpace.md,
                ),
                decoration: BoxDecoration(
                  color: c.raised,
                  borderRadius: BorderRadius.circular(PfRadius.md),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PfEyebrow(fact.$1),
                    const SizedBox(height: 2),
                    Text(
                      fact.$2,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BioSection extends StatelessWidget {
  const _BioSection({required this.bioAsync});

  final AsyncValue<PoliticianBio?> bioAsync;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodyMedium?.copyWith(color: context.pf.ink2);
    return bioAsync.when(
      loading: () => Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: PfSpace.md),
          Expanded(child: Text('Loading bio…', style: quiet)),
        ],
      ),
      error: (e, _) => Text('Bio unavailable.', style: quiet),
      data: (bio) {
        final extract = bio?.bioExtract;
        if (extract == null || extract.isEmpty) {
          final reason = bio?.lastErrorMessage ?? 'Not yet fetched.';
          return Text('Bio not available yet. ($reason)', style: quiet);
        }
        return Text(extract, style: theme.textTheme.bodyLarge);
      },
    );
  }
}

/// An outbound link: an icon and an underlined ink label, at least 44
/// points tall.
class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.icon, required this.label, required this.url});
  final IconData icon;
  final String label;
  final String url;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return Semantics(
      link: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(PfRadius.sm),
        onTap: () =>
            launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Icon(icon, size: 18, color: c.ink2),
                const SizedBox(width: PfSpace.sm),
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: c.ink,
                      fontWeight: FontWeight.w700,
                      decoration: TextDecoration.underline,
                      decorationColor: c.fieldLine,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Providers local to this screen ──────────────────────────────────────

final _cardByIdProvider = FutureProvider.family<LocalCard?, String>(
  (ref, cardId) async {
    final db = ref.watch(databaseProvider);
    return db.cardsDao.cardById(cardId);
  },
);

/// Returns the decks (other than the politician's primary deck) that
/// contain a card with the same politicianName. Used by the "Also in"
/// section to surface cross-deck cameos.
final _alsoAppearsInProvider =
    FutureProvider.family<List<LocalDeck>, String>((ref, name) async {
  final db = ref.watch(databaseProvider);
  final allCards = await db.cardsDao.allActiveCards();
  final matches = allCards.where((c) => c.politicianName == name).toList();
  if (matches.length <= 1) return const [];
  final deckIds = matches.map((c) => c.deckId).toSet();
  final allDecks = await db.decksDao.allDecks();
  return allDecks.where((d) => deckIds.contains(d.id)).toList();
});
