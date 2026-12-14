// The node detail screen: the node type reads as a sentence-case label,
// and the page holds up at twice the text size.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/app/editorial_theme.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/features/government/application/node_detail_data.dart';
import 'package:politiface/features/government/presentation/node_detail_screen.dart';

const _node = GovNode(
  id: 'n1',
  governmentId: 'us',
  externalId: 'parties',
  name: 'Political parties',
  description: 'The organisations that nominate candidates.',
  nodeType: 'political-party',
  isHeadOfState: false,
  isHeadOfGovt: false,
  mapShape: 'rect',
  mapLabelPos: 'below',
  tierOrder: 1,
  unlockRequires: '[]',
  isActive: true,
  sortOrder: 0,
);

const _deck = LocalDeck(
  id: 'd1',
  nodeId: 'n1',
  externalId: 'party-leaders',
  name: 'Party leaders',
  tierOrder: 1,
  isPremium: false,
  status: 'published',
  cardCount: 12,
  updatedAt: 0,
  isSubscribed: true,
  category: 'curated',
);

Widget _screen({required List<LocalDeck> decks, double textScale = 1}) =>
    ProviderScope(
      overrides: [
        nodeDetailProvider('n1').overrideWith(
          (ref) async =>
              NodeDetail(node: _node, decks: decks, status: 'unlocked'),
        ),
      ],
      child: MaterialApp(
        theme: buildLightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const NodeDetailScreen(nodeId: 'n1'),
      ),
    );

void main() {
  group('nodeTypeLabel', () {
    test('capitalises a single-word type', () {
      expect(nodeTypeLabel('legislature'), 'Legislature');
      expect(nodeTypeLabel('executive'), 'Executive');
    });

    test('turns a slug into sentence case words', () {
      expect(nodeTypeLabel('political-party'), 'Political party');
      expect(nodeTypeLabel('head_of_state'), 'Head of state');
    });

    test('leaves an empty type empty', () {
      expect(nodeTypeLabel(''), '');
      expect(nodeTypeLabel('-'), '');
    });
  });

  testWidgets('shows the node, its type as a label, and its decks',
      (tester) async {
    await tester.pumpWidget(_screen(decks: const [_deck]));
    await tester.pumpAndSettle();

    expect(find.text('Political parties'), findsOneWidget);
    expect(find.text('Political party'), findsOneWidget);
    expect(find.text('POLITICAL-PARTY'), findsNothing);
    expect(find.text('Party leaders'), findsOneWidget);
    expect(find.text('12 cards'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets('says so when the node has no decks', (tester) async {
    await tester.pumpWidget(_screen(decks: const []));
    await tester.pumpAndSettle();

    expect(
      find.text('No decks yet for this node. Content coming soon.'),
      findsOneWidget,
    );
    expect(find.text('Start'), findsNothing);
  });

  testWidgets('lays out at twice the text size on a small phone',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_screen(decks: const [_deck], textScale: 2));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Start'), 120);
    expect(tester.takeException(), isNull);
    expect(find.text('Start'), findsOneWidget);
  });
}
