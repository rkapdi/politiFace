import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/features/atlas/data/atlas_reference_loader.dart';
import 'package:politiface/features/home/application/home_providers.dart';
import 'package:politiface/features/home/presentation/home_screen.dart';
import 'package:politiface/features/pulse/data/pulse_live_service.dart';
import 'package:politiface/features/today/application/today_providers.dart';
import 'package:politiface/features/today/domain/washington_story.dart';

AtlasReference _reference({
  List<ExecutiveOrder> orders = const [],
  List<RecentLaw> laws = const [],
  List<RecentBillAction> bills = const [],
}) =>
    AtlasReference(
      orders: orders,
      terms: const [],
      laws: laws,
      bills: bills,
      ordersUpdated: '2026-11-01',
      lawsCongress: 119,
    );

const _order = ExecutiveOrder(
  number: 14400,
  title: 'An order on federal hiring',
  president: 'Pat Example',
  signingDate: '2026-11-10',
  url: 'https://example.test/eo',
);

void main() {
  group('washingtonStories', () {
    test('routine bill steps never become a story', () {
      final stories = washingtonStories(
        reference: _reference(
          bills: const [
            RecentBillAction(
              bill: 'HR 1',
              title: 'A referred bill',
              actionDate: '2026-11-12',
              action: 'Referred to the House Committee on Rules.',
              url: '',
            ),
            RecentBillAction(
              bill: 'HR 2',
              title: 'A passed bill',
              actionDate: '2026-11-11',
              action: 'Passed House by voice vote.',
              url: '',
            ),
          ],
        ),
      );
      expect(stories.map((s) => s.bill), ['HR 2']);
      expect(stories.single.step, 'Passed the House');
      expect(stories.single.tag, 'Bill moved');
    });

    test('the live feed wins over the bundled copy and carries the sponsor',
        () {
      final stories = washingtonStories(
        reference: _reference(
          bills: const [
            RecentBillAction(
              bill: 'S 5',
              title: 'A water bill',
              actionDate: '2026-11-01',
              action: 'Passed Senate by unanimous consent.',
              url: '',
              congress: 119,
            ),
          ],
        ),
        live: const LivePulse(
          orders: [],
          bills: [
            LiveBillAction(
              bill: 'S 5',
              title: 'A water bill',
              actionDate: '2026-11-13',
              action: 'Passed House on a recorded vote.',
              url: '',
              sponsorId: 'X000001',
              sponsorName: 'Sam Sample',
            ),
          ],
        ),
      );
      expect(stories, hasLength(1));
      expect(stories.single.day, '2026-11-13');
      expect(stories.single.personId, 'X000001');
      expect(stories.single.congress, 119, reason: 'kept from the bundle');
    });

    test('a bill the live feed moved on to a routine step is dropped', () {
      final stories = washingtonStories(
        reference: _reference(
          bills: const [
            RecentBillAction(
              bill: 'S 5',
              title: 'A water bill',
              actionDate: '2026-11-01',
              action: 'Passed Senate by unanimous consent.',
              url: '',
            ),
          ],
        ),
        live: const LivePulse(
          orders: [],
          bills: [
            LiveBillAction(
              bill: 'S 5',
              title: 'A water bill',
              actionDate: '2026-11-13',
              action: 'Received in the House.',
              url: '',
            ),
          ],
        ),
      );
      expect(stories, isEmpty);
    });

    test('a bundled law carries its sponsor and is not also a bill', () {
      final stories = washingtonStories(
        reference: _reference(
          laws: const [
            RecentLaw(
              lawNumber: '119-90',
              title: 'A law renaming a federal building',
              bill: 'HR 9',
              enactedDate: '2026-11-09',
              url: '',
              sponsorBioguide: 'Y000002',
              sponsorName: 'Lee Sample',
            ),
          ],
          bills: const [
            RecentBillAction(
              bill: 'HR 9',
              title: 'A law renaming a federal building',
              actionDate: '2026-11-09',
              action: 'Became Public Law No: 119-90.',
              url: '',
            ),
          ],
        ),
      );
      expect(stories, hasLength(1));
      expect(stories.single.kind, WashingtonKind.law);
      expect(stories.single.tag, 'New law');
      expect(stories.single.personId, 'Y000002');
    });

    test('a White House action takes the president from the newest order',
        () {
      final stories = washingtonStories(
        reference: _reference(orders: const [_order]),
        live: const LivePulse(
          orders: [],
          bills: [],
          actions: [
            LiveWhAction(
              guid: 'g1',
              title: 'A proclamation on a day of service',
              url: 'https://example.test/p',
              publishedAt: '2026-11-14T15:00:00Z',
              kind: 'proclamation',
            ),
          ],
        ),
      );
      final action = stories.first;
      expect(action.day, '2026-11-14');
      expect(action.step, 'Proclamation');
      expect(action.personName, 'Pat Example');
    });
  });

  group('pickLeadStory', () {
    const bill = WashingtonStory(
      kind: WashingtonKind.bill,
      title: 'A bill',
      date: '2026-11-14',
      step: 'Passed the House',
      personId: 'X000001',
    );
    const order = WashingtonStory(
      kind: WashingtonKind.executive,
      title: 'An order',
      date: '2026-11-14',
      step: 'Executive order',
    );
    const olderLaw = WashingtonStory(
      kind: WashingtonKind.law,
      title: 'A law',
      date: '2026-11-10',
      step: 'Signed into law',
    );

    test('nothing to show gives null', () {
      expect(pickLeadStory(const []), isNull);
    });

    test('the newest day leads, whatever the kind', () {
      expect(pickLeadStory(const [olderLaw, order, bill]), order);
    });

    test('on the same day a story with a portrait leads', () {
      final lead = pickLeadStory(
        const [order, bill, olderLaw],
        hasPortrait: (s) => s.personId == 'X000001',
      );
      expect(lead, bill);
    });

    test('an older story never leads because it has a portrait', () {
      final lead = pickLeadStory(
        const [order, bill, olderLaw],
        hasPortrait: (s) => s.kind == WashingtonKind.law,
      );
      expect(lead, order);
    });
  });

  group('plainBillStep', () {
    test('says what happened in a few plain words', () {
      expect(plainBillStep('Passed Senate by Unanimous Consent.'),
          'Passed the Senate',);
      expect(
        plainBillStep('On passage Passed by the Yeas and Nays: 250 - 170.'),
        'Passed a vote in Congress',
      );
      expect(plainBillStep('Presented to President.'), 'Sent to the President');
      expect(plainBillStep('Became Public Law No: 119-90.'), 'Signed into law');
      expect(
        plainBillStep('Reported by the Committee on Finance.'),
        'Sent on by a committee',
      );
    });
  });

  group('parseLiveBills', () {
    test('reads the sponsor when the server sends one', () {
      final bills = parseLiveBills({
        'bills': [
          {
            'bill': 'HR 7',
            'title': ' A bill ',
            'action_date': '2026-11-14',
            'action': 'Passed House.',
            'url': 'u',
            'congress': 119,
            'sponsor_bioguide': 'X000001',
            'sponsor_name': 'Sam Sample',
          },
          {'bill': 'HR 8', 'title': 'Another', 'sponsor_bioguide': ''},
        ],
      });
      expect(bills.first.title, 'A bill');
      expect(bills.first.sponsorId, 'X000001');
      expect(bills.first.sponsorName, 'Sam Sample');
      expect(bills.last.sponsorId, isNull, reason: 'empty means unknown');
    });
  });

  group('PortraitIndex', () {
    const index = PortraitIndex(
      officials: {
        'pat example': 'assets/portraits/pat.jpg',
        'sam q sample': 'assets/portraits/sam.jpg',
        'sam sample': 'assets/portraits/sam.jpg',
      },
      members: {'X000001'},
    );

    WashingtonStory story({String? name, String? id}) => WashingtonStory(
          kind: WashingtonKind.bill,
          title: 't',
          date: '2026-11-14',
          step: 's',
          personName: name,
          personId: id,
        );

    test('a top official gets the large portrait, by name', () {
      final p = index.forStory(story(name: 'Pat Example'))!;
      expect(p.asset, 'assets/portraits/pat.jpg');
      expect(p.large, isTrue);
    });

    test('a middle initial does not hide a match', () {
      expect(index.forStory(story(name: 'Sam J. Sample'))?.large, isTrue);
    });

    test('a member gets the small bundled portrait, by bioguide id', () {
      final p = index.forStory(story(name: 'Not Listed', id: 'X000001'))!;
      expect(p.asset, 'assets/content/portraits/congress/X000001.jpg');
      expect(p.large, isFalse);
    });

    test('nobody known means no portrait', () {
      expect(index.forStory(story()), isNull);
      expect(index.forStory(story(id: 'Z999999')), isNull);
    });
  });

  group('Today copy', () {
    test('the greeting follows the hour', () {
      expect(greetingFor(7), 'Good morning');
      expect(greetingFor(13), 'Good afternoon');
      expect(greetingFor(21), 'Good evening');
      expect(greetingFor(2), 'Still up?');
    });

    test('the main card names the ladder pick', () {
      final review = MainCardCopy.forPick(
        const LadderPick(LadderRung.review, dueCount: 12),
        roundPlayed: false,
      );
      expect(review.headline, '12 cards are fading.');
      expect(review.detail, contains('3 minutes'));
      expect(review.route, '/session');

      final one = MainCardCopy.forPick(
        const LadderPick(LadderRung.review, dueCount: 1),
        roundPlayed: false,
      );
      expect(one.headline, '1 card is fading.');
      expect(one.detail, contains('1 minute '));

      final played = MainCardCopy.forPick(
        const LadderPick(LadderRung.round),
        roundPlayed: true,
      );
      expect(played.headline, 'Done for today.');
      expect(played.route, '/round');
    });
  });
}
