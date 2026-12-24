// The Learn tab's panels and reference screens: branches are told apart
// by an icon and a name (never a colour), labels are sentence case, party
// is a word, and the layouts hold up at twice the text size.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/app/editorial_theme.dart';
import 'package:politiface/app/providers.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/core/switches/app_switches.dart';
import 'package:politiface/features/atlas/application/people_providers.dart';
import 'package:politiface/features/atlas/data/atlas_data_provider.dart';
import 'package:politiface/features/atlas/data/atlas_reference_loader.dart';
import 'package:politiface/features/atlas/data/branch_info_loader.dart';
import 'package:politiface/features/atlas/presentation/atlas_card.dart';
import 'package:politiface/features/atlas/presentation/atlas_screen.dart';
import 'package:politiface/features/atlas/presentation/branch_section.dart';
import 'package:politiface/features/atlas/presentation/congress_directory_screen.dart';
import 'package:politiface/features/atlas/presentation/executive_orders_screen.dart';
import 'package:politiface/features/atlas/presentation/person_screen.dart';
import 'package:politiface/features/atlas/presentation/recent_laws_screen.dart';
import 'package:politiface/features/atlas/presentation/vocabulary_screen.dart';
import 'package:politiface/features/curriculum/domain/curriculum.dart';
import 'package:politiface/features/decks/application/deck_providers.dart';
import 'package:politiface/features/decks/presentation/deck_browser_screen.dart';
import 'package:politiface/features/shared/widgets/mastery_stars.dart';
import 'package:politiface/features/shared/widgets/pf/pf_kit.dart';
import 'package:politiface/features/shared/widgets/photo_zoom_modal.dart';

AtlasCardData _card(
  String name, {
  double mastery = 0,
  bool locked = false,
}) =>
    AtlasCardData(
      cardId: name,
      nodeId: 'n1',
      name: name,
      title: 'Speaker of the House of Representatives',
      photoUrl: null,
      lqipBase64: null,
      masteryFraction: mastery,
      isLocked: locked,
    );

AtlasBranch _branch(List<AtlasCardData> cards) => AtlasBranch(
      id: 'atlas-legislative',
      title: 'Legislative',
      subtitle: 'Who writes the laws.',
      icon: Icons.account_balance_outlined,
      cards: cards,
    );

LocalDeck _deck(String id, String name, {bool subscribed = false}) => LocalDeck(
      id: id,
      externalId: id,
      name: name,
      tierOrder: 1,
      isPremium: false,
      status: 'published',
      cardCount: 29,
      updatedAt: 0,
      isSubscribed: subscribed,
      category: 'delegation',
    );

const _person = Person(
  id: 'P000001',
  name: 'Alexandra Montgomery-Fitzgerald',
  personType: 'member',
  chamber: 'house',
  state: 'FL',
  district: 7,
  party: 'Independent',
  birthday: '1970-01-01',
  currentRole: 'U.S. Representative for Florida, district 7',
  termEnd: '2027-01-03',
  officialUrl: 'https://example.house.gov',
  terms: '[{"type":"rep","start":"2019-01-03","end":"2021-01-03",'
      '"state":"FL","district":7,"party":"Independent"},'
      '{"type":"rep","start":"2021-01-03","end":"2027-01-03",'
      '"state":"FL","district":7,"party":"Independent"}]',
  committees: '[{"name":"Committee on Appropriations","title":"Chair"},'
      '{"name":"Committee on Rules"}]',
  citations: '["https://www.congress.gov/member/x"]',
  extras: '{"sponsored_count":12,"cosponsored_count":140,'
      '"leadership":[{"type":"Minority Whip","congress":118}]}',
);

const _reference = AtlasReference(
  orders: [
    ExecutiveOrder(
      number: 14200,
      title: 'Establishing a council on a long and descriptive subject',
      president: 'The President',
      signingDate: '2025-02-01',
      url: 'https://www.federalregister.gov/d/1',
    ),
  ],
  terms: [
    CivicTerm(
      id: 'veto',
      term: 'Veto',
      definition: 'The power of an executive to refuse to sign a bill.',
      citation: 'https://www.archives.gov/founding-docs',
    ),
  ],
  laws: [
    RecentLaw(
      lawNumber: '119-4',
      title: 'An act to do a long and carefully described thing',
      bill: 'HR 100',
      enactedDate: '2025-03-01',
      url: 'https://www.congress.gov/bill/1',
      sponsorBioguide: 'P000001',
      sponsorName: 'Alexandra Montgomery-Fitzgerald',
    ),
  ],
  bills: [],
  ordersUpdated: '2025-02-02',
  lawsCongress: 119,
);

Curriculum _curriculum() => Curriculum(
      version: 1,
      locale: 'en-US',
      season: const Season(
        id: 's1',
        title: 'Season one',
        subtitle: 'The basics',
        totalChapters: 1,
        estimatedDays: 7,
      ),
      chapters: const [
        Chapter(
          id: 'ch1',
          order: 1,
          title: 'How a bill becomes law',
          subtitle: 'From committee to the President\'s desk',
          days: 3,
          itemIds: [],
        ),
      ],
      branches: const [],
    );

AtlasView _view() => AtlasView(
      branches: [
        _branch([_card('Ada Adams', mastery: 1), _card('Ben Brown')]),
        const AtlasBranch(
          id: 'atlas-judicial',
          title: 'Judicial',
          subtitle: 'Who interprets the laws.',
          icon: Icons.balance_outlined,
          cards: [],
        ),
      ],
    );

class _Switches extends SwitchesOff {
  _Switches(this.off);
  final Set<AppSwitch> off;

  @override
  Set<AppSwitch> build() => off;
}

List<Override> _atlasOverrides() => [
      atlasViewProvider.overrideWith((ref) async => _view()),
      atlasReferenceProvider.overrideWith((ref) async => _reference),
      curriculumProvider.overrideWith((ref) async => _curriculum()),
      currentChapterProgressProvider.overrideWith((ref) async => null),
    ];

/// Hosts [child] in the light theme on a small phone, at [textScale].
Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double textScale = 1,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: buildLightTheme(),
        builder: (context, inner) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: inner!,
        ),
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _scrolling(Widget child) => Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(PfSpace.page),
        child: child,
      ),
    );

void main() {
  group('BranchSection', () {
    testWidgets('names the branch in sentence case with its icon',
        (tester) async {
      await _pump(
        tester,
        _scrolling(
          BranchSection(
            branch: _branch([
              _card('Ada Adams', mastery: 1),
              _card('Ben Brown'),
              _card('Cy Clark', locked: true),
            ]),
            spotlighted: false,
          ),
        ),
      );

      expect(find.text('Legislative'), findsOneWidget);
      expect(find.text('LEGISLATIVE'), findsNothing);
      expect(find.byIcon(Icons.account_balance_outlined), findsOneWidget);
      expect(find.text('Study deck · 3 faces'), findsOneWidget);
      expect(find.text('1 of 3 mastered'), findsOneWidget);
      expect(find.text('In your chapter'), findsNothing);
    });

    testWidgets('lays an odd number of cards out in pairs', (tester) async {
      await _pump(
        tester,
        _scrolling(
          BranchSection(
            branch: _branch([
              _card('Ada Adams'),
              _card('Ben Brown'),
              _card('Cy Clark'),
            ]),
            spotlighted: false,
          ),
        ),
      );

      expect(find.byType(AtlasCard), findsNWidgets(3));
      final a = tester.getRect(find.widgetWithText(AtlasCard, 'Ada Adams'));
      final b = tester.getRect(find.widgetWithText(AtlasCard, 'Ben Brown'));
      final c = tester.getRect(find.widgetWithText(AtlasCard, 'Cy Clark'));
      // The first two share a row and a height; the third starts a new
      // row under the first, at the same width.
      expect(a.top, b.top);
      expect(a.height, b.height);
      expect(b.left, greaterThan(a.right));
      expect(c.top, greaterThan(a.bottom));
      expect(c.left, a.left);
      expect(c.width, a.width);
    });

    testWidgets('a single face is counted in the singular', (tester) async {
      await _pump(
        tester,
        _scrolling(
          BranchSection(
            branch: _branch([_card('Ada Adams')]),
            spotlighted: false,
          ),
        ),
      );
      expect(find.text('Study deck · 1 face'), findsOneWidget);
    });

    testWidgets('marks a spotlighted branch with a worded pill',
        (tester) async {
      await _pump(
        tester,
        _scrolling(
          BranchSection(
            branch: _branch([_card('Ada Adams')]),
            spotlighted: true,
          ),
        ),
      );
      expect(find.text('In your chapter'), findsOneWidget);
    });

    testWidgets('a locked card carries a labelled padlock', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        _scrolling(
          BranchSection(
            branch: _branch([_card('Cy Clark', locked: true)]),
            spotlighted: false,
          ),
        ),
      );
      expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
      // The label rides on the card's own node, next to the name.
      expect(
        find.bySemanticsLabel(RegExp('Not unlocked yet')),
        findsWidgets,
      );
      handle.dispose();
    });

    testWidgets('holds up at twice the text size', (tester) async {
      await _pump(
        tester,
        _scrolling(
          BranchSection(
            branch: _branch([
              _card('Alexandra Montgomery-Fitzgerald', mastery: 0.5),
              _card('Ben Brown', locked: true),
              _card('Cy Clark'),
            ]),
            spotlighted: true,
          ),
        ),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(AtlasCard), findsNWidgets(3));
    });
  });

  group('AtlasScreen', () {
    testWidgets('sentence case sections, branches by name and icon',
        (tester) async {
      await _pump(tester, const AtlasScreen(), overrides: _atlasOverrides());

      expect(find.text('Learn'), findsOneWidget);
      expect(find.text('Washington'), findsOneWidget);
      expect(find.text('Reference'), findsOneWidget);
      expect(find.text('REFERENCE'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Your Atlas · 1 of 2 mastered'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Legislative'), findsOneWidget);
      // A branch with no cards is left out, as before.
      expect(find.text('Judicial'), findsNothing);
    });

    for (final off in [false, true]) {
      testWidgets('Duel is ${off ? 'gone when switched off' : 'offered'}',
          (tester) async {
        await _pump(
          tester,
          const AtlasScreen(),
          overrides: [
            ..._atlasOverrides(),
            switchesOffProvider
                .overrideWith(() => _Switches({if (off) AppSwitch.duel})),
          ],
        );
        expect(find.text('Endless'), findsOneWidget);
        expect(find.text('Duel'), off ? findsNothing : findsOneWidget);
      });
    }

    testWidgets('search reaches the reference layer', (tester) async {
      await _pump(tester, const AtlasScreen(), overrides: _atlasOverrides());

      await tester.enterText(find.byType(TextField), 'veto');
      await tester.pumpAndSettle();
      expect(find.text('Reference'), findsNothing);
      expect(find.text('Civic vocabulary'), findsOneWidget);
      expect(find.text('Veto'), findsOneWidget);
      expect(find.byTooltip('Clear search'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'zzzz');
      await tester.pumpAndSettle();
      expect(find.text('No matches for "zzzz".'), findsOneWidget);
    });

    testWidgets('holds up at twice the text size', (tester) async {
      await _pump(
        tester,
        const AtlasScreen(),
        textScale: 2,
        overrides: _atlasOverrides(),
      );
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('Your Atlas · 1 of 2 mastered'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a branch header opens its info sheet', (tester) async {
      await _pump(
        tester,
        _scrolling(
          BranchSection(
            branch: _branch([_card('Ada Adams')]),
            spotlighted: false,
          ),
        ),
        textScale: 2,
        overrides: [
          curriculumProvider.overrideWith((ref) async => _curriculum()),
          branchInfoLibraryProvider.overrideWith(
            (ref) async => const BranchInfoLibrary({
              'atlas-legislative': BranchInfo(
                id: 'atlas-legislative',
                title: 'The Legislative Branch',
                short: 'Congress writes the laws.',
                summary: 'Two chambers, the House and the Senate.',
                quickFacts: ['435 representatives', '100 senators'],
                relatedChapterIds: ['ch1'],
              ),
            }),
          ),
        ],
      );

      await tester.tap(find.text('Legislative'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('The branch'), findsOneWidget);
      expect(find.text('The Legislative Branch'), findsOneWidget);
      expect(find.text('Quick facts'), findsOneWidget);
    });
  });

  group('PhotoZoomModal', () {
    testWidgets('shows the name and a labelled close button', (tester) async {
      await _pump(
        tester,
        const PhotoZoomModal(heroTag: 't', name: 'Ada Adams', photoUrl: null),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Ada Adams'), findsOneWidget);
      expect(find.byTooltip('Close'), findsOneWidget);
    });
  });

  group('MasteryStars', () {
    testWidgets('earned stars are filled, the rest outlined', (tester) async {
      await _pump(
        tester,
        const Scaffold(
          body: Center(child: MasteryStars(level: 2, showLabel: true)),
        ),
      );
      expect(find.byIcon(Icons.star_outline_rounded), findsNWidgets(5));
      expect(find.byIcon(Icons.star_rounded), findsNWidgets(2));
      expect(find.text('Familiar'), findsOneWidget);
    });
  });

  group('reference screens at twice the text size', () {
    testWidgets('civic vocabulary', (tester) async {
      await _pump(
        tester,
        const VocabularyScreen(),
        textScale: 2,
        overrides: [
          atlasReferenceProvider.overrideWith((ref) async => _reference),
        ],
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Veto'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Source: archives.gov'), findsOneWidget);
    });

    // Tapping a row opens the in-app reader, which has its own tests in
    // test/features/pulse/order_reader_screen_test.dart.
    testWidgets('executive orders, list', (tester) async {
      await _pump(
        tester,
        const ExecutiveOrdersScreen(),
        textScale: 2,
        overrides: [
          atlasReferenceProvider.overrideWith((ref) async => _reference),
        ],
      );
      expect(tester.takeException(), isNull);
      expect(find.text('EO 14200 · 2025-02-01'), findsOneWidget);
    });

    testWidgets('recent laws, list and detail sheet', (tester) async {
      await _pump(
        tester,
        const RecentLawsScreen(),
        textScale: 2,
        overrides: [
          atlasReferenceProvider.overrideWith((ref) async => _reference),
        ],
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Public Law 119-4 · 2025-03-01'), findsOneWidget);

      await tester.tap(find.text('Public Law 119-4 · 2025-03-01'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Public Law 119-4'), findsOneWidget);
      expect(
        find.text('Sponsor: Alexandra Montgomery-Fitzgerald'),
        findsOneWidget,
      );
      expect(find.text('Read at congress.gov'), findsOneWidget);
    });

    testWidgets('congress directory shows party as a word', (tester) async {
      await _pump(
        tester,
        const CongressDirectoryScreen(),
        textScale: 2,
        overrides: [
          homeStateProvider.overrideWith((ref) async => null),
          directoryResultsProvider.overrideWith((ref) async => [_person]),
        ],
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Alexandra Montgomery-Fitzgerald'), findsOneWidget);
      expect(find.text('House · FL-7 · Independent'), findsOneWidget);
      // The party filter is a worded chip.
      expect(find.widgetWithText(ChoiceChip, 'Independent'), findsOneWidget);
    });

    testWidgets('person page shows party as a word', (tester) async {
      await _pump(
        tester,
        const PersonScreen(personId: 'P000001'),
        textScale: 2,
        overrides: [
          personProvider('P000001').overrideWith((ref) async => _person),
          delegationDeckForStateProvider('FL').overrideWith(
            (ref) async => _deck('delegation-fl', 'Florida delegation'),
          ),
        ],
      );
      expect(tester.takeException(), isNull);
      expect(find.widgetWithText(PfPill, 'Independent'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Sources'), 200);
      expect(tester.takeException(), isNull);
    });

    testWidgets('deck browser', (tester) async {
      await _pump(
        tester,
        const DeckBrowserScreen(),
        textScale: 2,
        overrides: [
          deckBrowserProvider.overrideWith(
            (ref) async => DeckBrowserData(
              curated: [_deck('core', 'Federal leaders', subscribed: true)],
              delegations: [
                _deck(delegationDeckId('FL'), 'Florida delegation'),
                _deck(delegationDeckId('GA'), 'Georgia delegation'),
              ],
              homeState: 'FL',
            ),
          ),
        ],
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Core decks'), findsOneWidget);
      expect(find.text('CORE DECKS'), findsNothing);
      await tester.scrollUntilVisible(find.text('Your state'), 200);
      expect(tester.takeException(), isNull);
      expect(find.text('Your state'), findsOneWidget);
    });
  });
}
