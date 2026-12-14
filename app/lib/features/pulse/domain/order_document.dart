// lib/features/pulse/domain/order_document.dart
//
// The full text of an executive order, as the in-app reader shows it.
//
// The Federal Register publishes every order's text as a small HTML
// fragment beside its public page. This file turns that fragment into a
// plain list of blocks (section headings, paragraphs, lettered items) so
// the reader can set it in the app's own type. Pure, so the parsing is
// tested without the network.

/// What a block of an order is.
enum OrderBlockKind {
  /// "Section 1. Purpose".
  heading,

  /// Running text.
  paragraph,

  /// A lettered or numbered sub-item: "(a) The Director shall...".
  item,
}

class OrderBlock {
  const OrderBlock(this.kind, this.text);

  final OrderBlockKind kind;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is OrderBlock && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);

  @override
  String toString() => '${kind.name}: $text';
}

class OrderDocument {
  const OrderDocument({required this.blocks, this.signedLine});

  final List<OrderBlock> blocks;

  /// Where and when it was signed: "The White House, October 22, 2026."
  final String? signedLine;

  bool get isEmpty => blocks.isEmpty;
}

final _publicPage = RegExp(
  r'^https://www\.federalregister\.gov/documents/'
  r'(\d{4})/(\d{2})/(\d{2})/([0-9A-Za-z-]+)(?:/[^?#]*)?$',
);

/// The address of an order's full text, worked out from its public
/// Federal Register page. Null for any other address, so the reader never
/// fetches from a host it does not know.
Uri? orderTextUri(String publicUrl) {
  final m = _publicPage.firstMatch(publicUrl.trim());
  if (m == null) return null;
  return Uri.parse(
    'https://www.federalregister.gov/documents/full_text/html/'
    '${m[1]}/${m[2]}/${m[3]}/${m[4]}.html',
  );
}

final _whiteHousePage = RegExp(
  r'^https://www\.whitehouse\.gov/presidential-actions/'
  r'[0-9A-Za-z/_-]+/?$',
);

/// The address of a White House action's text: its own page, and only a
/// page under whitehouse.gov/presidential-actions. Null for anything else.
Uri? whiteHouseTextUri(String publicUrl) {
  final url = publicUrl.trim();
  return _whiteHousePage.hasMatch(url) ? Uri.parse(url) : null;
}

/// Whether the app can show the document at [publicUrl] in its own reader.
bool hasReadableText(String publicUrl) =>
    orderTextUri(publicUrl) != null || whiteHouseTextUri(publicUrl) != null;

final _paragraph = RegExp(
  r'<p\b([^>]*)>(.*?)</p>',
  dotAll: true,
  caseSensitive: false,
);
final _tag = RegExp('<[^>]*>');
final _space = RegExp(r'\s+');

/// Any character reference: numeric (&#8217; or &#x2019;) or named (&rsquo;).
final _entity = RegExp('&(?:#(x?)([0-9a-fA-F]+)|([A-Za-z][A-Za-z0-9]{1,31}));');
final _sectionHead = RegExp(
  r'^\s*<strong>\s*(Sec(?:tion)?\.?\s*\d+[A-Za-z]?)\s*</strong>'
  r'\s*\.?\s*(?:<em>(.*?)</em>)?',
  dotAll: true,
  caseSensitive: false,
);
final _itemStart = RegExp(r'^\((?:[a-z]{1,4}|[A-Z]{1,2}|\d{1,2})\)\s');

/// The named entities official documents use. Executive Order 14441 wrote
/// its quotation marks as &ldquo; and &rdquo;, which the reader once showed
/// as raw text. An unknown name is left as it is rather than guessed at.
const _namedEntities = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
  'ensp': ' ',
  'emsp': ' ',
  'thinsp': ' ',
  'shy': '',
  // The order's own punctuation is kept exactly: this is the official
  // text, not the app's copy.
  'mdash': '\u2014',
  'ndash': '\u2013',
  'ldquo': '\u201c',
  'rdquo': '\u201d',
  'lsquo': '\u2018',
  'rsquo': '\u2019',
  'sbquo': '\u201a',
  'bdquo': '\u201e',
  'laquo': '\u00ab',
  'raquo': '\u00bb',
  'hellip': '\u2026',
  'bull': '\u2022',
  'middot': '\u00b7',
  'prime': '\u2032',
  'Prime': '\u2033',
  'sect': '\u00a7',
  'para': '\u00b6',
  'dagger': '\u2020',
  'Dagger': '\u2021',
  'deg': '\u00b0',
  'plusmn': '\u00b1',
  'times': '\u00d7',
  'divide': '\u00f7',
  'frac14': '\u00bc',
  'frac12': '\u00bd',
  'frac34': '\u00be',
  'cent': '\u00a2',
  'pound': '\u00a3',
  'euro': '\u20ac',
  'yen': '\u00a5',
  'copy': '\u00a9',
  'reg': '\u00ae',
  'trade': '\u2122',
  'aacute': '\u00e1',
  'eacute': '\u00e9',
  'iacute': '\u00ed',
  'oacute': '\u00f3',
  'uacute': '\u00fa',
  'Aacute': '\u00c1',
  'Eacute': '\u00c9',
  'Iacute': '\u00cd',
  'Oacute': '\u00d3',
  'Uacute': '\u00da',
  'ntilde': '\u00f1',
  'Ntilde': '\u00d1',
  'uuml': '\u00fc',
  'Uuml': '\u00dc',
  'ouml': '\u00f6',
  'auml': '\u00e4',
  'ccedil': '\u00e7',
  'egrave': '\u00e8',
  'agrave': '\u00e0',
};

/// Tags out, entities decoded, runs of white space collapsed.
String _plain(String html) {
  var s = html.replaceAll(_tag, ' ');
  // One pass over every reference, so "&amp;ldquo;" becomes the literal
  // text "&ldquo;" and is never decoded a second time.
  s = s.replaceAllMapped(_entity, (m) {
    final name = m[3];
    if (name != null) return _namedEntities[name] ?? m[0]!;
    final code = int.tryParse(m[2]!, radix: m[1]!.isEmpty ? 10 : 16);
    return code == null || code <= 0 || code > 0x10FFFF
        ? ''
        : String.fromCharCode(code);
  });
  s = s.replaceAll(_space, ' ').trim();
  // The markup puts a space before the full stop after a section number.
  return s.replaceAll(' .', '.').replaceAll(' ,', ',').replaceAll(' ;', ';');
}

/// "Section 1" and "Sec. 2" both read as "Section N".
String _sectionLabel(String raw) {
  final number = RegExp(r'\d+[A-Za-z]?').firstMatch(raw)?.group(0) ?? '';
  return 'Section $number';
}

/// Turns the Federal Register's full-text fragment into blocks.
///
/// Only numbered body paragraphs (`<p id="p-N">`) are read: the page
/// markers, the order's own title line and the filing notes at the end are
/// left out, since the reader shows the title and date itself.
OrderDocument parseOrderHtml(String html) {
  final blocks = <OrderBlock>[];
  String? place;
  String? signed;

  for (final m in _paragraph.allMatches(html)) {
    final attrs = m[1]!;
    final inner = m[2]!;
    if (attrs.contains('signature-place')) {
      place = _plain(inner);
      continue;
    }
    if (attrs.contains('signature-date')) {
      signed = _plain(inner);
      continue;
    }
    if (!RegExp(r'''id=["']p-\d+["']''').hasMatch(attrs)) continue;

    final head = _sectionHead.firstMatch(inner);
    if (head != null) {
      final title = _plain(head[2] ?? '').replaceAll(RegExp(r'\.$'), '');
      final label = _sectionLabel(head[1]!);
      blocks.add(
        OrderBlock(
          OrderBlockKind.heading,
          title.isEmpty ? label : '$label. $title',
        ),
      );
      final rest = _plain(inner.substring(head.end));
      if (rest.isNotEmpty) blocks.add(_body(rest));
      continue;
    }
    final text = _plain(inner);
    if (text.isNotEmpty) blocks.add(_body(text));
  }

  String? signedLine;
  if (place != null || signed != null) {
    final where = (place ?? '').replaceAll(RegExp(r'[,\s]+$'), '');
    signedLine = [
      // "THE WHITE HOUSE" is printed in capitals; say it in sentence case.
      if (where.isNotEmpty)
        where == where.toUpperCase() ? _titleCase(where) : where,
      if (signed != null && signed.isNotEmpty) signed,
    ].join(', ');
    if (!signedLine.endsWith('.')) signedLine = '$signedLine.';
  }
  return OrderDocument(blocks: blocks, signedLine: signedLine);
}

OrderBlock _body(String text) => OrderBlock(
      _itemStart.hasMatch(text)
          ? OrderBlockKind.item
          : OrderBlockKind.paragraph,
      text,
    );

String _titleCase(String s) => s
    .toLowerCase()
    .split(' ')
    .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
    .join(' ');

final _plainSection = RegExp(
  r'^(Section|Sec\.)\s*(\d+[A-Za-z]?)\.\s+(.*)$',
  dotAll: true,
);
final _dateLine = RegExp(r'^[A-Z][a-z]+ \d{1,2}, \d{4}\.?$');

bool _allCaps(String s) => s == s.toUpperCase() && RegExp('[A-Z]').hasMatch(s);

/// Turns a White House presidential-action page into blocks.
///
/// The body is the page's block paragraphs (`<p class="... wp-block-
/// paragraph">`); everything else on the page is site furniture. The
/// centred caption ("A PROCLAMATION") is left out, since the reader shows
/// the kind and title itself, and the closing name and place become the
/// signed line.
OrderDocument parseWhiteHouseHtml(String html) {
  final blocks = <OrderBlock>[];
  final closing = <String>[];

  for (final m in _paragraph.allMatches(html)) {
    final attrs = m[1]!;
    if (!attrs.contains('wp-block-paragraph')) continue;
    final text = _plain(m[2]!);
    if (text.isEmpty) continue;
    if (attrs.contains('has-text-align-center') && _allCaps(text)) continue;

    // The name under the text, the place, and the date beside it.
    if ((_allCaps(text) && text.length <= 60) || _dateLine.hasMatch(text)) {
      closing.add(text.replaceAll(RegExp(r'[,.\s]+$'), ''));
      continue;
    }
    if (closing.isNotEmpty) {
      // Not the end after all: those short lines were part of the body.
      blocks
          .addAll(closing.map((t) => OrderBlock(OrderBlockKind.paragraph, t)));
      closing.clear();
    }

    final section = _plainSection.firstMatch(text);
    if (section != null) {
      final label = 'Section ${section[2]}';
      final rest = section[3]!.trim();
      // "Purpose. The policy is..." has a title; "The Secretary shall..."
      // does not.
      final title = RegExp(r'^([A-Z][^.]{2,90})\.\s+(\S.*)$', dotAll: true)
          .firstMatch(rest);
      final titled = title != null &&
          title[1]!.split(' ').length <= 12 &&
          !title[1]!.contains(' shall ');
      if (titled) {
        blocks
          ..add(OrderBlock(OrderBlockKind.heading, '$label. ${title[1]}'))
          ..add(_body(title[2]!.trim()));
      } else if (RegExp(r'^[A-Z][^.]{2,90}\.$').hasMatch(rest) &&
          rest.split(' ').length <= 8 &&
          !rest.contains(' shall ')) {
        // A heading on a line of its own.
        blocks.add(
          OrderBlock(
            OrderBlockKind.heading,
            '$label. ${rest.substring(0, rest.length - 1)}',
          ),
        );
      } else {
        blocks.add(OrderBlock(OrderBlockKind.heading, label));
        if (rest.isNotEmpty) blocks.add(_body(rest));
      }
      continue;
    }
    blocks.add(_body(text));
  }

  final signedLine = closing.isEmpty
      ? null
      : '${closing.map((t) => _allCaps(t) ? _titleCase(t) : t).join(', ')}.';
  return OrderDocument(blocks: blocks, signedLine: signedLine);
}
