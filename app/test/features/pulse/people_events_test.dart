// People events in the app: the payload contract with the server, the
// rows in the Washington feed, and the screen that explains one.

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:politiface/app/providers.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/core/haptics/pf_haptics.dart';
import 'package:politiface/features/atlas/data/atlas_reference_loader.dart';
import 'package:politiface/features/pulse/data/pulse_live_service.dart';
import 'package:politiface/features/pulse/presentation/action_detail_screen.dart';
import 'package:politiface/features/pulse/presentation/pulse_screen.dart';

const _confirmed = LivePersonEvent(
  guid: 'people:pn:122:PN345:confirmed',
  kind: 'confirmed',
  title: 'The Senate confirmed Pat Example as Secretary of Labor.',
  url: 'https://www.congress.gov/nomination/122th-congress/345',
  publishedAt: '2031-03-03T21:14:00.000Z',
  person: 'Pat Example',
  office: 'Secretary of Labor',
  major: true,
);

void main() {
  group('parsePeopleEvents', () {
    test('reads an event the server sent', () {
      final events = parsePeopleEvents({
        'people': [
          {
            'guid': 'people:pn:122:PN345:confirmed',
            'kind': 'confirmed',
            'title': ' The Senate confirmed Pat Example as Secretary of '
                'Labor. ',
            'person': 'Pat Example',
            'office': 'Secretary of Labor',
            'url': 'https://www.congress.gov/nomination/122th-congress/345',
            'published_at': '2031-03-03T21:14:00.000Z',
            'major': true,
          },
        ],
      });
      expect(events, hasLength(1));
      expect(events.single.title, _confirmed.title);
      expect(events.single.major, isTrue);
      expect(events.single.day, '2031-03-03');
    });

    test('drops anything without an id, a headline or a known kind', () {
      expect(
        parsePeopleEvents({
          'people': [
            {'guid': '', 'kind': 'confirmed', 'title': 'No id'},
            {'guid': 'g', 'kind': 'confirmed', 'title': '  '},
            {'guid': 'g', 'kind': 'fired', 'title': 'A kind from the future'},
            'nonsense',
          ],
        }),
        isEmpty,
      );
      expect(parsePeopleEvents({}), isEmpty);
    });

    test('an editor\'s item is marked as reported and keeps its context',
        () {
      final events = parsePeopleEvents({
        'people': [
          {
            'guid': 'people:desk:0b6f0a52',
            'kind': 'resigned',
            'title': 'The Secretary of Examples resigned today.',
            'detail': ' She will leave at the end of the month. ',
            'url': 'https://www.example.test/statement',
            'published_at': '2031-03-06T15:02:11.000Z',
            'major': true,
            'reported': true,
          },
          {
            'guid': 'people:desk:1c7a1b63',
            'kind': 'other',
            'title': 'Something else happened today.',
            'detail': '',
            'url': 'https://www.example.test/b',
            'published_at': '2031-03-06T16:00:00.000Z',
          },
        ],
      });
      expect(events.first.reported, isTrue);
      expect(events.first.detail, 'She will leave at the end of the month.');
      expect(personEventLabel(events.first.kind), 'Resigned');
      // A desk kind is a report even if an older server omits the flag.
      expect(events.last.reported, isTrue);
      expect(events.last.detail, isNull);
      expect(isDeskEventKind('confirmed'), isFalse);
    });

    test('major is false unless the server says true', () {
      final events = parsePeopleEvents({
        'people': [
          {'guid': 'g', 'kind': 'withdrawn', 'title': 'T'},
        ],
      });
      expect(events.single.major, isFalse);
    });
  });

  group('the screen for one event', () {
    Future<void> pump(WidgetTester tester, String kind, String title) =>
        tester.pumpWidget(
          MaterialApp(
            home: ActionDetailScreen(
              args: ActionDetailArgs(
                title: title,
                url: 'https://www.congress.gov/bill/122th-congress/'
                    'house-resolution/77',
                kind: kind,
                date: '2031-03-05T12:00:00.000Z',
              ),
            ),
          ),
        );

    testWidgets('a confirmation: the fact, the date, what it means, the '
        'record', (tester) async {
      await pump(tester, 'confirmed', _confirmed.title);
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text(_confirmed.title), findsOneWidget);
      expect(find.text('Recorded Mar 5, 2031'), findsOneWidget);
      expect(find.text('What this means'), findsOneWidget);
      expect(find.textContaining('A majority vote confirms'), findsOneWidget);
      expect(find.text('See the official record'), findsOneWidget);
      expect(find.textContaining('not from news reports'), findsOneWidget);
    });

    testWidgets('an editor\'s report says it is a report, with its source',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ActionDetailScreen(
            args: ActionDetailArgs(
              title: 'The Secretary of Examples resigned today.',
              url: 'https://www.example.test/statement',
              kind: 'resigned',
              date: '2031-03-06T15:02:11.000Z',
              detail: 'She will leave at the end of the month.',
            ),
          ),
        ),
      );
      expect(find.text('Resigned'), findsOneWidget);
      expect(find.text('Reported Mar 6, 2031'), findsOneWidget);
      expect(
        find.text('She will leave at the end of the month.'),
        findsOneWidget,
      );
      expect(find.text('What this means'), findsOneWidget);
      expect(find.text('See the source'), findsOneWidget);
      expect(find.text('See the official record'), findsNothing);
      expect(
        find.textContaining('Reported by Politiface from example.test'),
        findsOneWidget,
      );
      expect(
        find.textContaining('not yet in an official record'),
        findsOneWidget,
      );
    });

    testWidgets('a report of some other kind explains nothing it cannot',
        (tester) async {
      await pump(tester, 'other', 'Something else happened today.');
      expect(find.text('Breaking'), findsOneWidget);
      expect(find.text('What this means'), findsNothing);
      expect(find.text('See the source'), findsOneWidget);
    });

    test('a notification link can carry the context', () {
      final args = ActionDetailArgs.fromQuery(const {
        't': 'The Secretary of Examples resigned today.',
        'u': 'https://www.example.test/statement',
        'k': 'resigned',
        'd': '2031-03-06T15:02:11.000Z',
        'x': 'She will leave at the end of the month.',
      });
      expect(args.detail, 'She will leave at the end of the month.');
      expect(args.kindLabel, 'Resigned');
      expect(ActionDetailArgs.fromQuery(const {}).detail, isNull);
    });

    testWidgets('an introduced resolution says the official has NOT been '
        'impeached', (tester) async {
      await pump(
        tester,
        'impeachment_introduced',
        'A resolution to impeach Pat Example, Secretary of Labor, was '
            'introduced in the House. It has not been voted on.',
      );
      expect(find.text('Impeachment resolution'), findsOneWidget);
      expect(
        find.textContaining('The official has not been impeached'),
        findsOneWidget,
      );
    });

    testWidgets('an impeachment vote explains that it does not remove '
        'anyone', (tester) async {
      await pump(
        tester,
        'impeached',
        'The House voted to impeach Pat Example, Secretary of Labor.',
      );
      expect(find.text('Impeached'), findsOneWidget);
      expect(find.textContaining('It does not remove them'), findsOneWidget);
    });
  });

  group('the Washington feed', () {
    late AppDatabase db;
    setUp(() {
      PfHaptics.resetForTest();
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });
    tearDown(() async => db.close());

    testWidgets('people events are rows, with their own filter',
        (tester) async {
      final router = GoRouter(
        initialLocation: '/pulse',
        routes: [
          GoRoute(path: '/pulse', builder: (_, __) => const PulseScreen()),
          GoRoute(
            path: '/pulse/action',
            builder: (_, state) => Scaffold(
              body: Text(
                'EVENT ${(state.extra! as ActionDetailArgs).kind}',
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            atlasReferenceProvider.overrideWith(
              (ref) => const AtlasReference(
                orders: [
                  ExecutiveOrder(
                    number: 14999,
                    title: 'An order about roads',
                    president: 'The President',
                    signingDate: '2031-03-01',
                    url: 'https://www.federalregister.gov/d/1',
                  ),
                ],
                terms: [],
                laws: [],
                bills: [],
                ordersUpdated: null,
                lawsCongress: null,
              ),
            ),
            pulseLiveProvider.overrideWith(
              (ref) async => const LivePulse(
                orders: [],
                bills: [],
                people: [_confirmed],
              ),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }

      // Newest first: the confirmation is above the older order.
      expect(find.text(_confirmed.title), findsOneWidget);
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text('An order about roads'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'People'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(_confirmed.title), findsOneWidget);
      expect(find.text('An order about roads'), findsNothing);
      expect(find.text('Who is in and who is out'), findsOneWidget);

      await tester.tap(find.text(_confirmed.title));
      await tester.pumpAndSettle();
      expect(find.text('EVENT confirmed'), findsOneWidget);

      await tester.runAsync(() => db.metaDao.get('flush'));
    });
  });
}
