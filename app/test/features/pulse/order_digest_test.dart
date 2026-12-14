import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/features/pulse/domain/order_digest.dart';
import 'package:politiface/features/pulse/domain/order_document.dart';

OrderBlock h(String t) => OrderBlock(OrderBlockKind.heading, t);
OrderBlock p(String t) => OrderBlock(OrderBlockKind.paragraph, t);
OrderBlock i(String t) => OrderBlock(OrderBlockKind.item, t);

void main() {
  group('splitSentences', () {
    test('splits on full stops followed by a capital', () {
      expect(
        splitSentences('Roads matter. Bridges matter too. (a) So do ports.'),
        ['Roads matter.', 'Bridges matter too.', '(a) So do ports.'],
      );
    });

    test('does not cut after an abbreviation, an initial or a number', () {
      for (final s in [
        'The U.S. Government shall act.',
        'See 19 U.S.C. 1862 for the rule.',
        'Signed by Pat J. Example today.',
        'Under Public Law No. 119-90 it applies.',
        'Section 3. The rule stands.',
      ]) {
        expect(splitSentences(s), [s], reason: s);
      }
    });
  });

  group('digestOf an order', () {
    final digest = digestOf(
      OrderDocument(
        blocks: [
          p('By the authority vested in me as President, it is ordered:'),
          h('Section 1. Purpose'),
          p('Homes cost too much. It is the policy of my Administration to '
              'lower the cost of buying a home.'),
          h('Section 2. Cancelling Excess Insurance'),
          i('(a) The Director of the Housing Agency (Director) shall begin '
              'a pilot within 30 days.'),
          i('(b) The Director shall report on the pilot.'),
          h('Section 3. Loan Rates'),
          p('The Secretary of Agriculture and the Secretary of Veterans '
              'Affairs shall review their loan rates.'),
          h('Section 4. General Provisions'),
          i('(a) This order shall be implemented consistent with law.'),
        ],
      ),
    );

    test('quotes the policy sentence, word for word', () {
      expect(
        digest.inItsOwnWords,
        'It is the policy of my Administration to lower the cost of buying '
        'a home.',
      );
    });

    test('lists what it covers, without numbers or housekeeping', () {
      expect(digest.covers, ['Cancelling Excess Insurance', 'Loan Rates']);
      expect(digest.sections, 4);
      expect(digest.orders, isEmpty, reason: 'the titles already say it');
    });

    test('names the offices it gives tasks to, by their full names', () {
      expect(digest.directs, [
        'the Director of the Housing Agency',
        'the Secretary of Agriculture',
        'the Secretary of Veterans Affairs',
      ]);
    });

    test('gives a reading time of at least a minute', () {
      expect(digest.minutes, 1);
    });
  });

  group('digestOf a proclamation with no section titles', () {
    final digest = digestOf(
      OrderDocument(
        blocks: [
          p('1. The Secretary of Commerce (Secretary) sent me a report on '
              'imports of widgets.'),
          p('NOW, THEREFORE, I, PAT EXAMPLE, President of the United States, '
              'do hereby proclaim as follows:'),
          i('(1) Imports of widgets shall carry a 10 percent duty.'),
          i('(2) The Secretary shall monitor imports. The Secretary may ask '
              'for help.'),
          i('(3) Nothing here limits other law.'),
          i('(4) The Trade Representative shall open talks.'),
          i('(5) This proclamation shall take effect at once.'),
        ],
      ),
    );

    test('does not pass an opening recital off as the purpose', () {
      expect(digest.inItsOwnWords, isNull);
    });

    test('lists the first three things it orders, verbatim', () {
      expect(digest.covers, isEmpty);
      expect(digest.orders, [
        'Imports of widgets shall carry a 10 percent duty.',
        'The Secretary shall monitor imports.',
        'The Trade Representative shall open talks.',
      ]);
    });

    test('expands a defined short name to the full office', () {
      expect(
        digest.directs,
        containsAll([
          'the Secretary of Commerce',
          'the Trade Representative',
        ]),
      );
    });
  });

  group('digestOf other shapes', () {
    test('a ceremonial proclamation quotes what it proclaims', () {
      final digest = digestOf(
        OrderDocument(
          blocks: [
            p('Every year we honor teachers.'),
            p('NOW, THEREFORE, I, PAT EXAMPLE, President of the United '
                'States, do hereby proclaim May 2031 as Teachers Month.'),
          ],
        ),
      );
      expect(
        digest.inItsOwnWords,
        'I … do hereby proclaim May 2031 as Teachers Month.',
      );
    });

    test('a very long sentence is cut at a clause, with an ellipsis', () {
      final long = 'It is the policy of my Administration to ${[
        for (var n = 0; n < 30; n++) 'do one more necessary thing number $n',
      ].join('; ')}.';
      final quote = digestOf(OrderDocument(blocks: [p(long)])).inItsOwnWords!;
      expect(quote.length, lessThanOrEqualTo(301));
      expect(quote, endsWith('…'));
      expect(long, startsWith(quote.substring(0, quote.length - 1)));
    });

    test('a text with nothing to go on still has a reading time', () {
      final digest = digestOf(OrderDocument(blocks: [p('A short note.')]));
      expect(digest.hasGist, isFalse);
      expect(digest.minutes, 1);
      expect(digest.nominations, 0);
      expect(digest.withdrawals, 0);
    });
  });

  group('digestOf a list of nominations', () {
    const first = 'Pat Example, of Ohio, to be Ambassador Extraordinary and '
        'Plenipotentiary of the United States of America to the Republic '
        'of Somewhere.';
    const second = 'Sam Q. Sample, Jr., of Texas, to be United States '
        'District Judge for the Northern District of Texas, vice Lee R. '
        'Placeholder, retired.';
    const third = 'Alex Madeup, of Maine, to be a Member of the Board of '
        'Something for a term expiring June 5, 2031.';
    const fourth = 'Jo Invented, of Utah, to be Director of the Office of '
        'Examples.';

    test('counts the people and quotes the first three, word for word', () {
      final digest = digestOf(
        OrderDocument(
          blocks: [
            p('NOMINATIONS SENT TO THE SENATE:'),
            p(first),
            p(second),
            p(third),
            p(fourth),
          ],
        ),
      );
      expect(digest.hasGist, isTrue);
      expect(digest.nominations, 4);
      expect(digest.withdrawals, 0);
      expect(digest.nominees, [first, second, third]);
      // Nothing else is read into a list of names.
      expect(digest.inItsOwnWords, isNull);
      expect(digest.covers, isEmpty);
      expect(digest.orders, isEmpty);
      expect(digest.directs, isEmpty);
    });

    test('counts withdrawals apart from nominations', () {
      final digest = digestOf(
        OrderDocument(
          blocks: [
            p('NOMINATIONS SENT TO THE SENATE:'),
            p(first),
            p('WITHDRAWALS SENT TO THE SENATE:'),
            p('Jo Invented, of Utah, to be Director of the Office of '
                'Examples, which was sent to the Senate on March 3, 2031.'),
          ],
        ),
      );
      expect(digest.nominations, 1);
      expect(digest.withdrawals, 1);
      expect(digest.nominees, [first]);
    });

    test('a single nomination under a singular caption counts', () {
      final digest = digestOf(
        OrderDocument(
          blocks: [p('Nomination Sent to the Senate'), p(fourth)],
        ),
      );
      expect(digest.nominations, 1);
      expect(digest.nominees, [fourth]);
    });

    test('"to be" outside a nominations list is not a nomination', () {
      final digest = digestOf(
        OrderDocument(
          blocks: [
            p('I designate Pat Example, of Ohio, to be Chair of the Board.'),
          ],
        ),
      );
      expect(digest.nominations, 0);
      expect(digest.nominees, isEmpty);
    });
  });
}
