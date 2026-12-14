// lib/features/decks/presentation/deck_browser_screen.dart
//
// The deck browser: curated decks (always in rotation this release) and
// per-state delegation decks the user can subscribe to. Toggling a deck
// off pauses it; FSRS state is never deleted. A Study affordance opens a
// deck-scoped session whether or not the deck is subscribed
// (try before committing to the daily rotation).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/database/drift/app_database.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../session/application/session_controller.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../application/deck_providers.dart';

const kDeckPausedSnackBar =
    'Paused. Your progress is saved and these cards return when you turn the deck back on.';
const kDeckAddedSnackBar =
    'Added to your rotation. New faces will appear in your daily reviews.';

class DeckBrowserScreen extends ConsumerWidget {
  const DeckBrowserScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(deckBrowserProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Decks')),
      body: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const Center(child: Text('Could not load decks.')),
        data: (view) => ListView(
          padding: const EdgeInsets.fromLTRB(
            PfSpace.page,
            PfSpace.sm,
            PfSpace.page,
            PfSpace.xxl,
          ),
          children: [
            const PfSectionTitle('Core decks'),
            const SizedBox(height: PfSpace.md),
            if (view.curated.isNotEmpty)
              PfGroup(
                children: [
                  for (final deck in view.curated)
                    PfListRow(
                      title: deck.name,
                      subtitle: 'Always in rotation · ${deck.cardCount} cards',
                    ),
                ],
              ),
            const SizedBox(height: PfSpace.xxl),
            const PfSectionTitle('State delegations'),
            const SizedBox(height: PfSpace.md),
            if (view.delegations.isNotEmpty)
              PfGroup(
                children: [
                  for (final deck in view.delegations)
                    _DelegationRow(
                      deck: deck,
                      isHomeState: view.homeState != null &&
                          deck.id == delegationDeckId(view.homeState!),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _DelegationRow extends ConsumerWidget {
  const _DelegationRow({required this.deck, required this.isHomeState});

  final LocalDeck deck;
  final bool isHomeState;

  void _study(BuildContext context, WidgetRef ref) {
    PfHaptics.select();
    ref.read(activeSessionDeckIdProvider.notifier).state = deck.id;
    ref.read(activeSessionCardIdsProvider.notifier).state = null;
    ref.invalidate(sessionControllerProvider);
    context.push('/session');
  }

  Future<void> _toggle(BuildContext context, WidgetRef ref, bool value) async {
    PfHaptics.select();
    await setDeckSubscribed(ref, deckId: deck.id, subscribed: value);
    if (!context.mounted) return;
    PfHaptics.notice();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(value ? kDeckAddedSnackBar : kDeckPausedSnackBar),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
        // Tapping an unsubscribed row previews the deck in a study session.
        onTap: deck.isSubscribed ? null : () => _study(context, ref),
        contentPadding: const EdgeInsets.only(left: 18, right: PfSpace.sm),
        title: Wrap(
          spacing: PfSpace.sm,
          runSpacing: PfSpace.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(deck.name),
            if (isHomeState)
              const PfPill(label: 'Your state', icon: Icons.place_outlined),
          ],
        ),
        subtitle: Text('${deck.cardCount} members'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              onPressed: () => _study(context, ref),
              child: const Text('Study'),
            ),
            Switch(
              value: deck.isSubscribed,
              onChanged: (v) => _toggle(context, ref, v),
            ),
          ],
        ),
      );
}
