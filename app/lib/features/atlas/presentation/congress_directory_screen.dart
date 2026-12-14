// lib/features/atlas/presentation/congress_directory_screen.dart
//
// Every member of Congress, offline. Search + chamber/party filters + a
// persisted home-state picker ("your delegation" is one tap). Rows open
// the full person page. Party is always a word, in the filters and on
// each row; it is never shown as a colour.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/content/us_states.dart';
import '../../../core/database/drift/app_database.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../decks/application/deck_providers.dart';
import '../../decks/presentation/deck_browser_screen.dart';
import '../../shared/widgets/card_avatar.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../application/people_providers.dart';

class CongressDirectoryScreen extends ConsumerStatefulWidget {
  const CongressDirectoryScreen({super.key});

  @override
  ConsumerState<CongressDirectoryScreen> createState() =>
      _CongressDirectoryScreenState();
}

class _CongressDirectoryScreenState
    extends ConsumerState<CongressDirectoryScreen> {
  @override
  void initState() {
    super.initState();
    // Default the directory to the chosen home state on entry.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final home = await ref.read(homeStateProvider.future);
      if (home != null && mounted) {
        ref.read(directoryFilterProvider.notifier).update(
              (f) => f.copyWith(state: () => home),
            );
      }
    });
  }

  Future<void> _pickState() async {
    final states = await ref.read(availableStatesProvider.future);
    if (!mounted) return;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => ListView(
        children: [
          ListTile(
            title: const Text('All states'),
            onTap: () => Navigator.of(context).pop('__all__'),
          ),
          for (final s in states)
            ListTile(
              title: Text(s),
              onTap: () => Navigator.of(context).pop(s),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    final state = chosen == '__all__' ? null : chosen;
    ref
        .read(directoryFilterProvider.notifier)
        .update((f) => f.copyWith(state: () => state));
    if (state != null) {
      // Remember it: this is the "your delegation" personalization.
      await ref.read(databaseProvider).metaDao.set(kHomeStateMetaKey, state);
      ref.read(homeStateTickProvider.notifier).state++;
      await _maybePromptDelegation(state);
    }
  }

  /// One-time prompt to add the just-picked home state's delegation deck.
  /// Shown at most once per state, and only while that deck is unsubscribed.
  Future<void> _maybePromptDelegation(String state) async {
    final db = ref.read(databaseProvider);
    final deck = await db.decksDao.deckById(delegationDeckId(state));
    if (deck == null || deck.isSubscribed) return;
    final promptKey = 'decks.delegation_prompted.$state';
    if (await db.metaDao.get(promptKey) != null) return;
    await db.metaDao.set(promptKey, '1');
    if (!mounted) return;
    final add = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Practice your delegation?'),
        content: Text(
          'Add the ${usStateName(state)} delegation (${deck.cardCount} '
          'members) to your daily reviews. You can change this anytime '
          'under Decks.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Not now'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Add deck'),
          ),
        ],
      ),
    );
    if (add != true || !mounted) return;
    await setDeckSubscribed(ref, deckId: deck.id, subscribed: true);
    if (!mounted) return;
    PfHaptics.notice();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(kDeckAddedSnackBar),
        duration: Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final filter = ref.watch(directoryFilterProvider);
    final results = ref.watch(directoryResultsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Members of Congress')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              PfSpace.page,
              PfSpace.sm,
              PfSpace.page,
              0,
            ),
            child: TextField(
              onChanged: (v) => ref
                  .read(directoryFilterProvider.notifier)
                  .update((f) => f.copyWith(query: v)),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Search by name or state',
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: PfSpace.sm, bottom: PfSpace.xs),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: PfSpace.page),
              child: Row(
                children: [
                  ChoiceChip(
                    label: Text(filter.state ?? 'All states'),
                    avatar: Icon(
                      Icons.place_outlined,
                      size: 16,
                      color: filter.state != null ? c.onStrong : c.ink2,
                    ),
                    selected: filter.state != null,
                    onSelected: (_) => _pickState(),
                  ),
                  const SizedBox(width: 8),
                  for (final (label, value) in [
                    ('Senate', 'senate'),
                    ('House', 'house'),
                  ]) ...[
                    ChoiceChip(
                      label: Text(label),
                      avatar: _selectedCheck(c, filter.chamber == value),
                      selected: filter.chamber == value,
                      onSelected: (sel) {
                        PfHaptics.select();
                        ref.read(directoryFilterProvider.notifier).update(
                              (f) => f.copyWith(
                                chamber: () => sel ? value : null,
                              ),
                            );
                      },
                    ),
                    const SizedBox(width: 8),
                  ],
                  for (final party in [
                    'Democrat',
                    'Republican',
                    'Independent',
                  ]) ...[
                    ChoiceChip(
                      label: Text(party),
                      avatar: _selectedCheck(c, filter.party == party),
                      selected: filter.party == party,
                      onSelected: (sel) {
                        PfHaptics.select();
                        ref.read(directoryFilterProvider.notifier).update(
                              (f) => f.copyWith(
                                party: () => sel ? party : null,
                              ),
                            );
                      },
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
          Expanded(
            child: results.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) =>
                  const Center(child: Text('Could not load the directory.')),
              data: (people) => people.isEmpty
                  ? Center(
                      child: Text(
                        'No members match.',
                        style:
                            theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(
                        PfSpace.page,
                        PfSpace.sm,
                        PfSpace.page,
                        PfSpace.xxl,
                      ),
                      itemCount: people.length,
                      itemBuilder: (context, i) =>
                          _MemberRow(person: people[i]),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// A selected filter chip gains a check as well as its ink fill, so the
  /// state does not rest on the fill alone.
  Widget? _selectedCheck(PfColors c, bool selected) => selected
      ? Icon(Icons.check_rounded, size: 16, color: c.onStrong)
      : null;
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.person});

  final Person person;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final seat = person.chamber == 'senate'
        ? 'Senator · ${person.state}'
        : 'House · ${person.state}'
            '${person.district == null || person.district == 0 ? '' : '-${person.district}'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: PfSpace.sm),
      child: PfPanel(
        radius: PfRadius.lg,
        padding: const EdgeInsets.symmetric(
          horizontal: PfSpace.lg,
          vertical: PfSpace.md,
        ),
        onTap: () => context.push('/person/${person.id}'),
        child: Row(
          children: [
            CardAvatar(
              name: person.name,
              radius: 22,
              photoUrl: person.portraitAsset,
            ),
            const SizedBox(width: PfSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    person.name,
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$seat · ${person.party ?? ''}',
                    style: theme.textTheme.bodySmall?.copyWith(color: c.ink3),
                  ),
                ],
              ),
            ),
            const SizedBox(width: PfSpace.sm),
            ExcludeSemantics(
              child: Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: c.ink3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
