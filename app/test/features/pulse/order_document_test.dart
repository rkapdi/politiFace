import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/features/pulse/domain/order_document.dart';

// The shape of the Federal Register's full-text fragment, with invented
// wording.
const _html = '''
  <span class="printed-page-inline unprinted-element document-markup" data-page="100">
    (<svg class="svg-icon"><use xlink:href="/assets/fr-icons.svg#doc"></use></svg> printed page 100)
  </span>
  <p><a href="/executive-order/14999" class="eo">Executive Order 14999</a> of March 3, 2031</p>
  <h1 id="h-1">Improving Something for Everyone</h1>
  <p id="p-1" data-page="100">By the authority vested in me as President, it is hereby ordered:</p>
  <p id="p-2" data-page="100">
      <strong>Section 1</strong>
      .
      <em>Purpose.</em>
       Clear roads matter to every town &amp; city; it is the policy of my Administration to keep them clear.
  </p>
  <p id="p-3" data-page="100">
      <strong>Sec. 2</strong>
      .
      <em>Reports.</em>
       (a) The Secretary shall report within 90 days&mdash;and yearly after that.
  </p>
  <p id="p-4" data-page="101">(b) Nothing here changes existing law&#8217;s reach under <a class="usc external" href="https://example.test">5 U.S.C. 101</a>.</p>
  <p id="p-5" data-page="101"><strong>Sec. 3</strong>. <em>General Provisions.</em></p>
  <p id="p-6" data-page="101">(i) This order creates no right.</p>
  <div class="signature">
    <p class="document-graphic"><a href="https://example.test/sig.png"><img src="https://example.test/sig.png"></a></p>
    <p class="signature-place">THE WHITE HOUSE,</p>
    <p class="signature-date">March 3, 2031.</p>
  </div>
  <div class="end-matter">
    <p class="frdoc">[<a href="/d/2031-00001">FR Doc. 2031-00001</a> </p>
    <p class="filed">Filed 3-4-31; 8:45 am]</p>
  </div>
''';

// The shape of a White House presidential-action page, with invented
// wording.
const _whiteHouse = '''
  <nav class="site-nav"><p id="a11y-speak-intro-text" hidden>Notifications</p></nav>
  <p class="has-text-align-center wp-block-paragraph">BY THE PRESIDENT OF THE UNITED STATES OF AMERICA</p>
  <p class="has-text-align-center wp-block-paragraph">A PROCLAMATION</p>
  <p class="wp-block-paragraph">1. &nbsp;The Secretary of Commerce (Secretary) sent me a report on imports of widgets.&nbsp; It found a risk.</p>
  <p class="wp-block-paragraph">&nbsp;&nbsp;&nbsp;&nbsp; NOW, THEREFORE, I, PAT EXAMPLE, President of the United States of America, do hereby proclaim as follows:</p>
  <p class="wp-block-paragraph">(1)&nbsp; Imports of widgets shall carry a 10 percent duty.</p>
  <p class="wp-block-paragraph"><span style="text-decoration: underline">Sec</span>. 2.  <span style="text-decoration: underline">Reports</span>.  The Secretary shall report every year.</p>
  <p class="wp-block-paragraph">Sec. 3.  The Secretary shall publish this proclamation.</p>
  <p class="wp-block-paragraph">&nbsp;&nbsp;&nbsp;&nbsp; IN WITNESS WHEREOF, I have hereunto set my hand this third day of March.</p>
  <p class="wp-block-paragraph">&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp; PAT EXAMPLE</p>
  <p class="wp-block-paragraph">THE WHITE HOUSE,</p>
  <p class="wp-block-paragraph">March 3, 2031.</p>
  <p>The post <a href="https://example.test">A Proclamation</a> appeared first on The White House.</p>
''';

void main() {
  group('whiteHouseTextUri', () {
    test('accepts only a presidential-action page on whitehouse.gov', () {
      const good = 'https://www.whitehouse.gov/presidential-actions/2026/10/'
          'adjusting-imports-of-widgets/';
      expect(whiteHouseTextUri(good).toString(), good);
      expect(hasReadableText(good), isTrue);
      for (final url in [
        '',
        'https://www.whitehouse.gov/briefings-statements/2026/10/a-statement/',
        'http://www.whitehouse.gov/presidential-actions/2026/10/x/',
        'https://www.whitehouse.gov.evil.example/presidential-actions/x/',
        'https://evil.example/presidential-actions/2026/10/x/',
        'https://www.whitehouse.gov/presidential-actions/x/?next=evil.example',
      ]) {
        expect(whiteHouseTextUri(url), isNull, reason: url);
        expect(hasReadableText(url), isFalse, reason: url);
      }
    });
  });

  group('parseWhiteHouseHtml', () {
    final doc = parseWhiteHouseHtml(_whiteHouse);

    test('reads only the body paragraphs, in order', () {
      expect(doc.blocks, const [
        OrderBlock(
          OrderBlockKind.paragraph,
          '1. The Secretary of Commerce (Secretary) sent me a report on '
          'imports of widgets. It found a risk.',
        ),
        OrderBlock(
          OrderBlockKind.paragraph,
          'NOW, THEREFORE, I, PAT EXAMPLE, President of the United States '
          'of America, do hereby proclaim as follows:',
        ),
        OrderBlock(
          OrderBlockKind.item,
          '(1) Imports of widgets shall carry a 10 percent duty.',
        ),
        OrderBlock(OrderBlockKind.heading, 'Section 2. Reports'),
        OrderBlock(
          OrderBlockKind.paragraph,
          'The Secretary shall report every year.',
        ),
        OrderBlock(OrderBlockKind.heading, 'Section 3'),
        OrderBlock(
          OrderBlockKind.paragraph,
          'The Secretary shall publish this proclamation.',
        ),
        OrderBlock(
          OrderBlockKind.paragraph,
          'IN WITNESS WHEREOF, I have hereunto set my hand this third day '
          'of March.',
        ),
      ]);
    });

    test('the caption and the site furniture are left out', () {
      final all = doc.blocks.map((b) => b.text).join(' ');
      expect(all, isNot(contains('A PROCLAMATION')));
      expect(all, isNot(contains('Notifications')));
      expect(all, isNot(contains('appeared first')));
    });

    test('the closing name, place and date become the signed line', () {
      expect(doc.signedLine, 'Pat Example, The White House, March 3, 2031.');
    });
  });

  group('orderTextUri', () {
    test('works out the full-text address from the public page', () {
      expect(
        orderTextUri(
          'https://www.federalregister.gov/documents/2026/10/28/2026-22051/'
          'decreasing-housing-costs-for-the-american-people',
        ).toString(),
        'https://www.federalregister.gov/documents/full_text/html/'
        '2026/10/28/2026-22051.html',
      );
    });

    test('refuses every other address', () {
      for (final url in [
        '',
        'https://www.federalregister.gov/d/2026-22051',
        'https://www.whitehouse.gov/presidential-actions/2026/10/an-order/',
        'http://www.federalregister.gov/documents/2026/10/28/2026-22051/x',
        'https://evil.example/documents/2026/10/28/2026-22051/x',
        'https://www.federalregister.gov.evil.example/documents/2026/10/28/2026-22051/x',
      ]) {
        expect(orderTextUri(url), isNull, reason: url);
      }
    });
  });

  group('parseOrderHtml', () {
    final doc = parseOrderHtml(_html);

    test('reads the body in order, as headings, paragraphs and items', () {
      expect(doc.blocks, const [
        OrderBlock(
          OrderBlockKind.paragraph,
          'By the authority vested in me as President, it is hereby ordered:',
        ),
        OrderBlock(OrderBlockKind.heading, 'Section 1. Purpose'),
        OrderBlock(
          OrderBlockKind.paragraph,
          'Clear roads matter to every town & city; it is the policy of my '
          'Administration to keep them clear.',
        ),
        OrderBlock(OrderBlockKind.heading, 'Section 2. Reports'),
        OrderBlock(
          OrderBlockKind.item,
          '(a) The Secretary shall report within 90 days—and yearly '
          'after that.',
        ),
        OrderBlock(
          OrderBlockKind.item,
          '(b) Nothing here changes existing law’s reach under '
          '5 U.S.C. 101.',
        ),
        OrderBlock(OrderBlockKind.heading, 'Section 3. General Provisions'),
        OrderBlock(OrderBlockKind.item, '(i) This order creates no right.'),
      ]);
    });

    test('leaves out page markers, the title line and the filing notes', () {
      final all = doc.blocks.map((b) => b.text).join(' ');
      expect(all, isNot(contains('printed page')));
      expect(all, isNot(contains('Executive Order 14999')));
      expect(all, isNot(contains('FR Doc')));
      expect(all, isNot(contains('<')));
    });

    test('says where and when it was signed, in sentence case', () {
      expect(doc.signedLine, 'The White House, March 3, 2031.');
    });

    test('a page with no body text is empty', () {
      expect(parseOrderHtml('<html><p>Not found</p></html>').isEmpty, isTrue);
      expect(parseOrderHtml('').signedLine, isNull);
    });

    // Executive Order 14441 (Dec 2026) wrote its quotation marks as named
    // entities, and the reader showed "&ldquo;Act&rdquo;" as raw text.
    test('decodes named quotation marks and other named entities', () {
      final doc = parseOrderHtml('''
        <p id="p-1">By the authority vested in me as President, including the
        Federal Vacancies Reform Act of 1998 (the &ldquo;Act&rdquo;), it is
        hereby ordered:</p>
        <p id="p-2">(a) The Attorney General&rsquo;s &lsquo;first&rsquo;
        assistant&hellip; may act &para; 2&nbsp;&frac12;&deg;.</p>
      ''');
      final all = doc.blocks.map((b) => b.text).join(' ');
      expect(all, contains('(the “Act”)'));
      expect(all, contains('Attorney General’s ‘first’'));
      expect(all, contains('assistant…'));
      expect(all, contains('¶ 2 ½°'));
      expect(all, isNot(contains('&')));
    });

    test('decodes each entity once, and leaves unknown ones alone', () {
      final doc = parseOrderHtml(
        '<p id="p-1">Write &amp;ldquo; to get a quote; &bogus; stays.</p>',
      );
      expect(doc.blocks.single.text,
          'Write &ldquo; to get a quote; &bogus; stays.');
    });
  });
}
