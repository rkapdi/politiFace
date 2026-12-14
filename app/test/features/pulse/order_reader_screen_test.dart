import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:politiface/app/router.dart';
import 'package:politiface/app/theme/pf_theme.dart';
import 'package:politiface/core/haptics/pf_haptics.dart';
import 'package:politiface/features/atlas/data/atlas_reference_loader.dart';
import 'package:politiface/features/atlas/presentation/executive_orders_screen.dart';
import 'package:politiface/features/pulse/domain/order_document.dart';
import 'package:politiface/features/pulse/presentation/order_reader_screen.dart';
import 'package:politiface/features/today/application/today_providers.dart';

const _url = 'https://www.federalregister.gov/documents/2031/03/04/2031-00001/'
    'improving-something-for-everyone';

const _args = OrderReaderArgs(
  title: 'Improving Something for Everyone',
  url: _url,
  number: 14999,
  president: 'Pat Example',
  signingDate: '2031-03-03',
  abstractText: 'A short official summary of the order.',
);

const _doc = OrderDocument(
  blocks: [
    OrderBlock(OrderBlockKind.paragraph, 'It is hereby ordered:'),
    OrderBlock(OrderBlockKind.heading, 'Section 1. Purpose'),
    OrderBlock(OrderBlockKind.paragraph, 'Clear roads matter to every town.'),
    OrderBlock(OrderBlockKind.item, '(a) The Secretary shall report.'),
  ],
  signedLine: 'The White House, March 3, 2031.',
);

const _reference = AtlasReference(
  orders: [
    ExecutiveOrder(
      number: 14999,
      title: 'Improving Something for Everyone',
      president: 'Pat Example',
      signingDate: '2031-03-03',
      url: _url,
    ),
  ],
  terms: [],
  laws: [],
  bills: [],
  ordersUpdated: '2031-03-05',
  lawsCongress: 122,
);

Widget _app(
  Future<OrderDocument> Function() load, {
  String start = '/reader',
  ThemeData? theme,
}) {
  final router = GoRouter(
    initialLocation: start,
    routes: [
      GoRoute(
        path: '/reader',
        builder: (_, __) => const OrderReaderScreen(args: _args),
      ),
      GoRoute(
        path: '/atlas/orders',
        builder: (_, __) => const ExecutiveOrdersScreen(),
      ),
      argsRoute<OrderReaderArgs>(
        path: '/pulse/order',
        fallback: '/atlas/orders',
        builder: (args) => OrderReaderScreen(args: args),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      officialTextProvider.overrideWith((ref, url) => load()),
      atlasReferenceProvider.overrideWith((ref) async => _reference),
      portraitIndexProvider.overrideWith((ref) async => PortraitIndex.empty),
    ],
    child: MaterialApp.router(
      theme: theme ?? buildLightTheme(),
      routerConfig: router,
    ),
  );
}

void main() {
  setUp(PfHaptics.resetForTest);

  testWidgets('shows the order: number, title, who signed it, and the text',
      (tester) async {
    await tester.pumpWidget(_app(() async => _doc));
    await tester.pumpAndSettle();

    expect(find.text('Executive Order 14999'), findsOneWidget);
    expect(find.text('Improving Something for Everyone'), findsOneWidget);
    expect(find.text('Signed by Pat Example, Mar 3, 2031'), findsOneWidget);
    expect(find.text('Section 1. Purpose'), findsOneWidget);
    expect(
      find.textContaining('Clear roads matter', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('(a) The Secretary', findRichText: true),
      findsOneWidget,
    );
    // The end of the page is further down than the test screen is tall.
    await tester.scrollUntilVisible(
      find.textContaining('official text'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('The White House, March 3, 2031.'), findsOneWidget);
    expect(find.textContaining('official text'), findsOneWidget);
    // The abstract is a stand-in; it steps aside for the real thing.
    expect(find.text('A short official summary of the order.'), findsNothing);
  });

  testWidgets('In short sits above the text, in the document\'s own words',
      (tester) async {
    const doc = OrderDocument(
      blocks: [
        OrderBlock(OrderBlockKind.heading, 'Section 1. Purpose'),
        OrderBlock(
          OrderBlockKind.paragraph,
          'Roads matter. It is the policy of my Administration to keep '
              'every road clear.',
        ),
        OrderBlock(OrderBlockKind.heading, 'Section 2. Clearing Roads'),
        OrderBlock(
          OrderBlockKind.item,
          '(a) The Secretary of Transportation (Secretary) shall report '
              'within 90 days.',
        ),
        OrderBlock(OrderBlockKind.heading, 'Section 3. General Provisions'),
        OrderBlock(OrderBlockKind.item, '(a) This order creates no right.'),
      ],
    );
    await tester.pumpWidget(_app(() async => doc));
    await tester.pumpAndSettle();

    expect(find.text('In short'), findsOneWidget);
    expect(find.text('1 minute read, 3 sections'), findsOneWidget);
    expect(
      find.text(
        '\u201CIt is the policy of my Administration to keep every road '
        'clear.\u201D',
      ),
      findsOneWidget,
    );
    expect(find.text('What it covers'), findsOneWidget);
    expect(find.text('Clearing Roads'), findsOneWidget);
    expect(find.text('General Provisions'), findsNothing, reason: 'filler');
    expect(find.text('The Secretary of Transportation.'), findsOneWidget);
    expect(find.textContaining('not rewritten'), findsOneWidget);

    // Above the full text, not below it.
    final inShort = tester.getTopLeft(find.text('In short')).dy;
    final body = tester.getTopLeft(find.text('Section 2. Clearing Roads')).dy;
    expect(inShort, lessThan(body));
  });

  testWidgets('a list of nominations says how many and who comes first',
      (tester) async {
    const doc = OrderDocument(
      blocks: [
        OrderBlock(OrderBlockKind.paragraph, 'NOMINATIONS SENT TO THE SENATE:'),
        OrderBlock(
          OrderBlockKind.paragraph,
          'Pat Example, of Ohio, to be Director of the Office of Examples.',
        ),
        OrderBlock(
          OrderBlockKind.paragraph,
          'Sam Sample, of Texas, to be a Member of the Board of Something.',
        ),
        OrderBlock(
          OrderBlockKind.paragraph,
          'Alex Madeup, of Maine, to be Administrator of Placeholders.',
        ),
        OrderBlock(
          OrderBlockKind.paragraph,
          'Jo Invented, of Utah, to be Commissioner of Illustrations.',
        ),
        OrderBlock(OrderBlockKind.paragraph, 'WITHDRAWALS SENT TO THE SENATE:'),
        OrderBlock(
          OrderBlockKind.paragraph,
          'Lee Placeholder, of Iowa, to be Archivist of Samples, which was '
              'sent to the Senate on March 3, 2031.',
        ),
      ],
    );
    await tester.pumpWidget(_app(() async => doc));
    await tester.pumpAndSettle();

    expect(find.text('In short'), findsOneWidget);
    expect(
      find.text('1 minute read, 4 nominations, 1 withdrawal'),
      findsOneWidget,
    );
    expect(find.text('Who it nominates'), findsOneWidget);
    // The first three are in the card and in the text below it; the
    // fourth is only in the text.
    expect(
      find.text(
        'Pat Example, of Ohio, to be Director of the Office of Examples.',
      ),
      findsNWidgets(2),
    );
    expect(
      find.text('Jo Invented, of Utah, to be Commissioner of Illustrations.'),
      findsOneWidget,
    );
    expect(find.text('And 1 more in the full text.'), findsOneWidget);
    expect(find.textContaining('not rewritten'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a text with no gist shows its length, not an empty card',
      (tester) async {
    const doc = OrderDocument(
      blocks: [
        OrderBlock(OrderBlockKind.paragraph, 'A short note about a visit.'),
      ],
    );
    await tester.pumpWidget(_app(() async => doc));
    await tester.pumpAndSettle();

    expect(find.text('In short'), findsNothing);
    expect(find.text('The full text is below.'), findsNothing);
    expect(find.text('1 minute read'), findsOneWidget);
    expect(
      find.textContaining('A short note about a visit', findRichText: true),
      findsWidgets,
    );
  });

  testWidgets('a page the app has no text source for offers the official '
      'page and nothing to retry', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          atlasReferenceProvider.overrideWith((ref) async => _reference),
          portraitIndexProvider
              .overrideWith((ref) async => PortraitIndex.empty),
        ],
        child: MaterialApp(
          theme: buildLightTheme(),
          home: const OfficialTextReader(
            screenTitle: 'Presidential action',
            pillLabel: 'Proclamation',
            title: 'A proclamation',
            url: 'https://example.test/somewhere-else',
            sourceNote: 'Source: The White House.',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('not available in the app'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Open the official page'), findsOneWidget);
  });

  testWidgets('section headings are headings for a screen reader',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(() async => _doc));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.text('Section 1. Purpose')),
      matchesSemantics(isHeader: true, label: 'Section 1. Purpose'),
    );
    handle.dispose();
  });

  testWidgets('offline: the abstract, a plain message, retry and the '
      'official page', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      _app(() async {
        calls++;
        if (calls == 1) throw Exception('offline');
        return _doc;
      }),
    );
    await tester.pumpAndSettle();

    expect(find.text('A short official summary of the order.'), findsOneWidget);
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    expect(find.text('Open the official page'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Section 1. Purpose'), findsOneWidget);
    expect(find.textContaining('could not be loaded'), findsNothing);
  });

  testWidgets('nothing overflows at twice the text size, in dark',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(_app(() async => _doc, theme: buildDarkTheme()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('an order in the Learn list opens in the reader, not a browser',
      (tester) async {
    await tester.pumpWidget(_app(() async => _doc, start: '/atlas/orders'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Improving Something for Everyone'));
    await tester.pumpAndSettle();
    expect(find.byType(OrderReaderScreen), findsOneWidget);
    expect(find.text('Section 1. Purpose'), findsOneWidget);
  });
}
