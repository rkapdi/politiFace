import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:politiface/app/theme/pf_theme.dart';
import 'package:politiface/core/haptics/pf_haptics.dart';
import 'package:politiface/features/pulse/presentation/action_detail_screen.dart';
import 'package:politiface/features/pulse/presentation/bill_detail_screen.dart';
import 'package:politiface/features/today/application/today_providers.dart';
import 'package:politiface/features/today/domain/washington_story.dart';
import 'package:politiface/features/today/presentation/washington_art.dart';
import 'package:politiface/features/today/presentation/washington_card.dart';

const _bill = WashingtonStory(
  kind: WashingtonKind.bill,
  title: 'A bill to fund highway repairs',
  date: '2026-11-14',
  step: 'Passed the House',
  url: 'https://example.test/bill',
  bill: 'HR 7',
  congress: 119,
  action: 'Passed House.',
);

const _order = WashingtonStory(
  kind: WashingtonKind.executive,
  title: 'An order on federal hiring',
  date: '2026-11-14',
  step: 'Executive order',
  url: 'https://example.test/eo',
  personName: 'Pat Example',
  actionKind: 'executive_order',
);

Object? _pushedExtra;

Widget _app(WashingtonLead? lead, {ThemeData? theme}) {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => const Scaffold(
          body: SingleChildScrollView(child: WashingtonCard()),
        ),
      ),
      GoRoute(
        path: '/pulse/bill',
        builder: (_, state) {
          _pushedExtra = state.extra;
          return const Text('BILL DETAIL');
        },
      ),
      GoRoute(
        path: '/pulse/action',
        builder: (_, state) {
          _pushedExtra = state.extra;
          return const Text('ACTION DETAIL');
        },
      ),
    ],
  );
  return ProviderScope(
    overrides: [washingtonLeadProvider.overrideWith((ref) => lead)],
    child: MaterialApp.router(
      theme: theme ?? buildLightTheme(),
      routerConfig: router,
    ),
  );
}

void main() {
  setUp(() {
    _pushedExtra = null;
    PfHaptics.resetForTest();
  });

  testWidgets('no story: the card takes no room', (tester) async {
    await tester.pumpWidget(_app(null));
    await tester.pump();
    expect(find.text('Today in Washington'), findsNothing);
    expect(tester.getSize(find.byType(WashingtonCard)).height, 0);
  });

  testWidgets('a story says its kind in words', (tester) async {
    await tester.pumpWidget(
      _app(const WashingtonLead(story: _bill, storiesToday: 3)),
    );
    await tester.pump();

    expect(find.text('Today in Washington'), findsOneWidget);
    expect(find.text('Bill moved'), findsOneWidget);
    expect(find.text('A bill to fund highway repairs'), findsOneWidget);
    expect(find.text('Passed the House, Nov 14, and 2 more'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('it is one button for a screen reader, and names no one',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        const WashingtonLead(
          story: _order,
          storiesToday: 1,
        ),
      ),
    );
    await tester.pump();

    final node = tester.getSemantics(find.byType(WashingtonStoryCard));
    final data = node.getSemanticsData();
    expect(data.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(
      data.label,
      'Today in Washington. Executive. An order on federal hiring. '
      'Executive order, Nov 14. Opens the story.',
    );
    handle.dispose();
  });

  testWidgets(
      'every story gets the drawn building, never a photo, in both '
      'themes', (tester) async {
    for (final theme in [buildLightTheme(), buildDarkTheme()]) {
      for (final story in [_bill, _order]) {
        await tester.pumpWidget(
          _app(WashingtonLead(story: story, storiesToday: 1), theme: theme),
        );
        await tester.pump();
        expect(find.byType(WashingtonArt), findsOneWidget);
        expect(find.byType(Image), findsNothing);
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('tapping a bill opens its detail screen', (tester) async {
    await tester.pumpWidget(
      _app(const WashingtonLead(story: _bill, storiesToday: 1)),
    );
    await tester.pump();
    await tester.tap(find.byType(WashingtonStoryCard));
    await tester.pumpAndSettle();

    expect(find.text('BILL DETAIL'), findsOneWidget);
    final args = _pushedExtra! as BillDetailArgs;
    expect(args.bill, 'HR 7');
    expect(args.congress, 119);
    expect(args.actionDate, '2026-11-14');
  });

  testWidgets('tapping an executive action opens its detail screen',
      (tester) async {
    await tester.pumpWidget(
      _app(
        const WashingtonLead(story: _order, storiesToday: 1),
      ),
    );
    await tester.pump();
    await tester.tap(find.byType(WashingtonStoryCard));
    await tester.pumpAndSettle();

    expect(find.text('ACTION DETAIL'), findsOneWidget);
    final args = _pushedExtra! as ActionDetailArgs;
    expect(args.kind, 'executive_order');
    expect(args.url, 'https://example.test/eo');
  });

  testWidgets('at the largest text size nothing overflows', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      _app(const WashingtonLead(story: _bill, storiesToday: 2)),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
