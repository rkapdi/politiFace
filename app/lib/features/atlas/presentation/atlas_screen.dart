import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/providers.dart';
import '../../../core/database/drift/app_database.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../../core/switches/app_switches.dart';
import '../../home/presentation/guided_tour.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/state_views.dart';
import '../data/atlas_data_provider.dart';
import '../data/atlas_reference_loader.dart';
import 'branch_section.dart';
import 'chapter_spotlight.dart';

/// Full-roster people search behind the Atlas search bar. The branch
/// sections only hold the curated face cards; this reaches all 537
/// members in the local people table, offline.
final _peopleSearchProvider =
    FutureProvider.autoDispose.family<List<Person>, String>((ref, q) {
  if (q.length < 2) return Future.value(const <Person>[]);
  return ref.watch(databaseProvider).peopleDao.directory(query: q, limit: 24);
});

/// The Learn tab, reframed as the Atlas: a vertical scroll through the
/// territory rather than a free-form graph. Replaces the previous
/// pan/zoom org chart for the same `/map` route.
///
/// Structure (top to bottom):
///   - Search field (filters every branch's cards in-place).
///   - A group of shortcuts (Washington, Memory, Endless), then the
///     Reference group (Congress, laws, executive orders, vocabulary).
///     Both are hidden while a search is active.
///   - Chapter Spotlight panel (links the Atlas to the player's current
///     round chapter; tap to open the chapter's progress sheet).
///   - One BranchSection panel per top-level branch (Legislative,
///     Executive, Judicial, State and Local). Each renders all of its
///     face cards in an alphabetized two-column grid with mastery rings.
///   - Bottom summary: "X of Y mastered."
class AtlasScreen extends ConsumerStatefulWidget {
  const AtlasScreen({super.key});

  @override
  ConsumerState<AtlasScreen> createState() => _AtlasScreenState();
}

class _AtlasScreenState extends ConsumerState<AtlasScreen> {
  /// One key per atlas branch id so ChapterSpotlight can scroll the
  /// corresponding section into view via Scrollable.ensureVisible.
  final Map<String, GlobalKey> _branchKeys = {};
  final TextEditingController _searchCtl = TextEditingController();
  String _query = '';

  GlobalKey _keyFor(String branchId) =>
      _branchKeys.putIfAbsent(branchId, GlobalKey.new);

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final atlasAsync = ref.watch(atlasViewProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Learn'),
      ),
      body: atlasAsync.when(
        loading: () => const AppLoadingView(label: 'Loading the Atlas…'),
        error: (e, _) => AppErrorView(
          title: 'Failed to load Atlas',
          message: '$e',
          onRetry: () => ref.invalidate(atlasViewProvider),
        ),
        data: (view) => _AtlasBody(
          view: view,
          keyFor: _keyFor,
          searchController: _searchCtl,
          query: _query,
          onQueryChanged: (q) => setState(() => _query = q),
        ),
      ),
    );
  }
}

class _AtlasBody extends ConsumerWidget {
  const _AtlasBody({
    required this.view,
    required this.keyFor,
    required this.searchController,
    required this.query,
    required this.onQueryChanged,
  });

  final AtlasView view;
  final GlobalKey Function(String branchId) keyFor;
  final TextEditingController searchController;
  final String query;
  final ValueChanged<String> onQueryChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spotlightedIds = _spotlightedAtlasBranchIds(ref);
    final filteredBranches = _applySortAndFilter(view.branches, query);
    final totalAfter =
        filteredBranches.fold<int>(0, (sum, b) => sum + b.cards.length);
    final needle = query.trim().toLowerCase();
    final searching = needle.isNotEmpty;
    final showSpotlight = !searching;

    // Search reaches beyond the curated face cards: the full people
    // table, the vocabulary, executive orders, and recent laws.
    final peopleAsync =
        searching ? ref.watch(_peopleSearchProvider(needle)) : null;
    final people = peopleAsync?.valueOrNull ?? const <Person>[];
    final referenceAsync =
        searching ? ref.watch(atlasReferenceProvider) : null;
    final reference = referenceAsync?.valueOrNull;
    final terms = reference == null
        ? const <CivicTerm>[]
        : [
            for (final t in reference.terms)
              if (t.term.toLowerCase().contains(needle) ||
                  t.definition.toLowerCase().contains(needle))
                t,
          ].take(6).toList();
    final orders = reference == null
        ? const <ExecutiveOrder>[]
        : [
            for (final o in reference.orders)
              if (o.title.toLowerCase().contains(needle)) o,
          ].take(5).toList();
    final laws = reference == null
        ? const <RecentLaw>[]
        : [
            for (final l in reference.laws)
              if (l.title.toLowerCase().contains(needle) ||
                  l.bill.toLowerCase().contains(needle) ||
                  l.lawNumber.toLowerCase().contains(needle))
                l,
          ].take(5).toList();
    final searchStillLoading = searching &&
        ((peopleAsync?.isLoading ?? false) ||
            (referenceAsync?.isLoading ?? false));
    final nothingAnywhere = searching &&
        !searchStillLoading &&
        totalAfter == 0 &&
        people.isEmpty &&
        terms.isEmpty &&
        orders.isEmpty &&
        laws.isEmpty;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          PfSpace.page,
          PfSpace.sm,
          PfSpace.page,
          PfSpace.xxl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KeyedSubtree(
              key: GuidedTour.atlasKey,
              child: _SearchField(
                controller: searchController,
                onChanged: onQueryChanged,
              ),
            ),
            const SizedBox(height: PfSpace.lg),
            if (showSpotlight) ...[
              PfGroup(
                children: [
                  PfListRow(
                    icon: Icons.account_balance_outlined,
                    title: 'Washington',
                    subtitle: 'What Congress and the President just did',
                    chevron: true,
                    onTap: () => context.push('/pulse'),
                  ),
                  PfListRow(
                    icon: Icons.insights_outlined,
                    title: 'Memory',
                    subtitle: 'What is strong, what is fading',
                    chevron: true,
                    onTap: () => context.push('/memory'),
                  ),
                  if (!ref.watch(switchesOffProvider).contains(AppSwitch.duel))
                    PfListRow(
                      icon: Icons.bolt_rounded,
                      title: 'Duel',
                      subtitle: 'Best of three against Quill, a practice bot',
                      chevron: true,
                      onTap: () => context.push('/duel'),
                    ),
                  PfListRow(
                    icon: Icons.all_inclusive_rounded,
                    title: 'Endless',
                    subtitle: 'Just for fun. It never costs you your streak',
                    chevron: true,
                    onTap: () => context.go('/endless'),
                  ),
                ],
              ),
              const SizedBox(height: PfSpace.xxl),
              const _ReferenceSection(),
              const SizedBox(height: PfSpace.xl),
              const ChapterSpotlight(),
              const SizedBox(height: PfSpace.md),
            ],
            if (nothingAnywhere)
              _NoResults(query: query)
            else
              for (final branch in filteredBranches) ...[
                if (branch.cards.isNotEmpty) ...[
                  KeyedSubtree(
                    key: keyFor(branch.id),
                    child: BranchSection(
                      branch: branch,
                      spotlighted: spotlightedIds.contains(branch.id),
                    ),
                  ),
                  const SizedBox(height: PfSpace.md),
                ],
              ],
            if (searching && people.isNotEmpty)
              _SearchResults(
                title: 'Members of Congress',
                rows: [
                  for (final p in people)
                    _SearchResultRow(
                      title: p.name,
                      subtitle: p.currentRole,
                      onTap: () => context.push('/person/${p.id}'),
                    ),
                ],
              ),
            if (searching && terms.isNotEmpty)
              _SearchResults(
                title: 'Civic vocabulary',
                rows: [
                  for (final t in terms)
                    _SearchResultRow(
                      title: t.term,
                      subtitle: t.definition,
                      onTap: () => context.push('/atlas/vocabulary'),
                    ),
                ],
              ),
            if (searching && orders.isNotEmpty)
              _SearchResults(
                title: 'Executive orders',
                rows: [
                  for (final o in orders)
                    _SearchResultRow(
                      title: o.title,
                      subtitle:
                          'Executive Order ${o.number} · ${o.signingDate}',
                      onTap: () => launchUrl(
                        Uri.parse(o.url),
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                ],
              ),
            if (searching && laws.isNotEmpty)
              _SearchResults(
                title: 'Recent laws',
                rows: [
                  for (final l in laws)
                    _SearchResultRow(
                      title: l.title,
                      subtitle:
                          'Public Law ${l.lawNumber} · started as ${l.bill}',
                      onTap: () => context.push('/atlas/laws'),
                    ),
                ],
              ),
            const SizedBox(height: PfSpace.md),
            _MasterySummary(view: view),
          ],
        ),
      ),
    );
  }

  /// Which atlas branch ids the current chapter touches. Empty when the
  /// curriculum hasn't loaded or the season is complete.
  Set<String> _spotlightedAtlasBranchIds(WidgetRef ref) {
    final curriculum = ref.watch(curriculumProvider).valueOrNull;
    final progress = ref.watch(currentChapterProgressProvider).valueOrNull;
    if (curriculum == null || progress == null) return const {};
    final chapter = curriculum.chapterById(progress.chapterId);
    if (chapter == null) return const {};
    final curriculumBranchIds = curriculum.branchIdsForChapter(chapter);
    return {
      for (final id in curriculumBranchIds)
        if (curriculumBranchToAtlasBranch[id] != null)
          curriculumBranchToAtlasBranch[id]!,
    };
  }

  /// Returns a copy of [branches] with each branch's cards alphabetized by
  /// politician name, optionally filtered by [query] (case-insensitive
  /// match on name + title).
  List<AtlasBranch> _applySortAndFilter(
    List<AtlasBranch> branches,
    String query,
  ) {
    final needle = query.trim().toLowerCase();
    return [
      for (final b in branches)
        AtlasBranch(
          id: b.id,
          title: b.title,
          subtitle: b.subtitle,
          icon: b.icon,
          cards: [
            for (final c in b.cards)
              if (needle.isEmpty ||
                  c.name.toLowerCase().contains(needle) ||
                  c.title.toLowerCase().contains(needle))
                c,
          ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
        ),
    ];
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  // Fill, outline and focus ring all come from the theme's input style.
  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Search politicians or roles',
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
        ),
      );
}

/// One titled group of search results from beyond the face cards.
class _SearchResults extends StatelessWidget {
  const _SearchResults({required this.title, required this.rows});

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: PfSpace.md, bottom: PfSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PfSectionTitle(title),
            const SizedBox(height: PfSpace.md),
            PfGroup(children: rows),
          ],
        ),
      );
}

/// A search hit. Shaped like a [PfListRow], but it trims a long title or
/// subtitle (a full vocabulary definition, an order's official title) to
/// two lines so the list stays scannable.
class _SearchResultRow extends StatelessWidget {
  const _SearchResultRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return InkWell(
      onTap: () {
        PfHaptics.tap();
        onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style:
                            theme.textTheme.bodySmall?.copyWith(color: c.ink3),
                      ),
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
      ),
    );
  }
}

class _NoResults extends StatelessWidget {
  const _NoResults({required this.query});
  final String query;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          ExcludeSemantics(
            child: Icon(Icons.search_off_rounded, color: c.ink3, size: 36),
          ),
          const SizedBox(height: PfSpace.md),
          Text(
            'No matches for "$query".',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(color: c.ink2),
          ),
        ],
      ),
    );
  }
}

/// Entry rows for the reference layer beyond the face cards: the full
/// roster of Congress, recent laws, executive orders (Federal Register)
/// and the cited civic vocabulary.
class _ReferenceSection extends StatelessWidget {
  const _ReferenceSection();

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PfSectionTitle('Reference'),
          const SizedBox(height: PfSpace.md),
          PfGroup(
            children: [
              PfListRow(
                icon: Icons.how_to_vote_outlined,
                title: 'Members of Congress',
                subtitle: 'All 537 members, offline. Find your delegation.',
                chevron: true,
                onTap: () => context.push('/atlas/congress'),
              ),
              PfListRow(
                icon: Icons.article_outlined,
                title: 'Recent laws',
                subtitle:
                    'What actually became law this Congress, with sponsors.',
                chevron: true,
                onTap: () => context.push('/atlas/laws'),
              ),
              PfListRow(
                icon: Icons.gavel_outlined,
                title: 'Executive orders',
                subtitle: 'Every order of the current administration, '
                    'from the Federal Register.',
                chevron: true,
                onTap: () => context.push('/atlas/orders'),
              ),
              PfListRow(
                icon: Icons.menu_book_outlined,
                title: 'Civic vocabulary',
                subtitle: 'Key terms, defined and cited to primary sources.',
                chevron: true,
                onTap: () => context.push('/atlas/vocabulary'),
              ),
            ],
          ),
        ],
      );
}

class _MasterySummary extends StatelessWidget {
  const _MasterySummary({required this.view});
  final AtlasView view;

  @override
  Widget build(BuildContext context) => Text(
        'Your Atlas · ${view.masteredCards} of ${view.totalCards} mastered',
        textAlign: TextAlign.center,
        style: Theme.of(context)
            .textTheme
            .labelMedium
            ?.copyWith(color: context.pf.ink3),
      );
}
