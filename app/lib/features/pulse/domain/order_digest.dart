// lib/features/pulse/domain/order_digest.dart
//
// "In short": the gist of an official document for someone without time
// to read all of it.
//
// Everything here is TAKEN from the document, never rewritten. The app
// does not paraphrase a legal text on the device: a paraphrase can be
// wrong, and this is civic reference material. So the digest is
//   - one sentence in the document's own words that states what it is for,
//   - the titles of its sections (what it covers),
//   - the offices it gives tasks to (who it directs),
//   - how long it takes to read.
// A list of nominations sent to the Senate has none of those, so its
// digest is how many people it names and its first few entries.
// Pure, so every rule below is tested.

import 'order_document.dart';

class OrderDigest {
  const OrderDigest({
    required this.minutes,
    required this.sections,
    this.inItsOwnWords,
    this.covers = const [],
    this.orders = const [],
    this.directs = const [],
    this.nominees = const [],
    this.nominations = 0,
    this.withdrawals = 0,
  });

  /// Reading time for the whole text, at least one minute.
  final int minutes;

  /// How many numbered sections the text has (0 for a proclamation that
  /// has none).
  final int sections;

  /// The sentence that best states what the document is for, verbatim
  /// (shortened with an ellipsis when very long).
  final String? inItsOwnWords;

  /// Section titles, in order, without their numbers.
  final List<String> covers;

  /// For a text with no section titles (most proclamations): its first few
  /// operative sentences, the ones that say something "shall" happen,
  /// verbatim and shortened.
  final List<String> orders;

  /// Offices the text gives tasks to ("the Secretary of Commerce").
  final List<String> directs;

  /// For a list of nominations sent to the Senate: its first few entries,
  /// verbatim ("Pat Example, of Ohio, to be ...").
  final List<String> nominees;

  /// How many people such a list nominates, and how many earlier
  /// nominations it withdraws. Both 0 for any other document.
  final int nominations;
  final int withdrawals;

  bool get hasGist =>
      inItsOwnWords != null ||
      covers.isNotEmpty ||
      orders.isNotEmpty ||
      directs.isNotEmpty ||
      nominees.isNotEmpty;
}

const _wordsPerMinute = 220;
const _longestQuote = 300;

// A full stop after one of these does not end a sentence.
final _abbreviation = RegExp(
  r'(?:\b(?:U\.S|U\.S\.C|No|Sec|Pub|Stat|Fed|Reg|Mr|Mrs|Ms|Dr|Jr|Sr|St|Inc|Co|'
  r'Corp|Ltd|Art|Cl|Ch|Pt|Vol|et al|i\.e|e\.g|[A-Z])|\d)$',
);

/// Splits running text into sentences. Conservative: it would rather keep
/// two sentences together than cut one in half after "U.S." or "No.".
List<String> splitSentences(String text) {
  final out = <String>[];
  var start = 0;
  final ends = RegExp(r'[.?!]["”’)]?\s+(?=[A-Z(“"])');
  for (final m in ends.allMatches(text)) {
    final upToStop = text.substring(start, m.start);
    if (text[m.start] == '.' && _abbreviation.hasMatch(upToStop)) continue;
    final sentence = text.substring(start, m.end).trim();
    if (sentence.isNotEmpty) out.add(sentence);
    start = m.end;
  }
  final rest = text.substring(start).trim();
  if (rest.isNotEmpty) out.add(rest);
  return out;
}

String _shorten(String sentence) {
  if (sentence.length <= _longestQuote) return sentence;
  // Cut at the last clause break that fits, else at a word.
  final head = sentence.substring(0, _longestQuote);
  final clause = head.lastIndexOf(RegExp('[;,:]'));
  final cut = clause > _longestQuote ~/ 2 ? clause : head.lastIndexOf(' ');
  return '${head.substring(0, cut).trimRight()}…';
}

final _lettering = RegExp(r'^\((?:[a-z]{1,4}|[A-Z]{1,2}|\d{1,2})\)\s+');
final _numbering = RegExp(r'^\d{1,2}\.\s+');
final _boilerplate = RegExp(
  '^(By the authority vested|IN WITNESS WHEREOF|NOW, THEREFORE)',
  caseSensitive: false,
);

/// The sentence that states the purpose, or null.
String? _purpose(OrderDocument doc) {
  final sentences = <String>[
    for (final b in doc.blocks)
      if (b.kind != OrderBlockKind.heading)
        ...splitSentences(
          b.text.replaceFirst(_lettering, '').replaceFirst(_numbering, ''),
        ),
  ];
  String? find(bool Function(String s) test) {
    for (final s in sentences) {
      if (test(s)) return s;
    }
    return null;
  }

  // Orders usually say it outright.
  final policy = find((s) => s.startsWith('It is the policy of'));
  if (policy != null) return _shorten(policy);

  // A proclamation's operative sentence, unless it only points onward
  // ("do hereby proclaim as follows:").
  final proclaims = find(
    (s) => s.contains('do hereby proclaim') && !s.trimRight().endsWith(':'),
  );
  if (proclaims != null) {
    final at = proclaims.indexOf('do hereby proclaim');
    // The words between "I" and "do hereby" are the President's name and
    // the authority cited; the ellipsis marks that they are left out.
    return _shorten('I \u2026 ${proclaims.substring(at)}');
  }

  // A memorandum's direction.
  final directs = find(
    (s) => s.startsWith('I hereby direct') || s.startsWith('I direct'),
  );
  // Nothing states the purpose outright: say nothing rather than pass off
  // an opening recital as the point of the document.
  return directs == null ? null : _shorten(directs);
}

/// The first few sentences that order something, for a text whose
/// sections have no titles to go by.
List<String> _orders(OrderDocument doc) {
  final out = <String>[];
  for (final b in doc.blocks) {
    if (b.kind == OrderBlockKind.heading || _boilerplate.hasMatch(b.text)) {
      continue;
    }
    final body =
        b.text.replaceFirst(_lettering, '').replaceFirst(_numbering, '');
    for (final sentence in splitSentences(body)) {
      if (!sentence.contains(' shall ')) continue;
      out.add(_shorten(sentence));
      break; // one per paragraph, so the three come from three provisions
    }
    if (out.length == 3) break;
  }
  return out;
}

const _offices = 'Secretary|Director|Attorney General|Administrator|'
    'Chairman|Chair|Commissioner|Assistant to the President|'
    'United States Trade Representative|Trade Representative|'
    'Postmaster General|Comptroller|Surgeon General|Archivist';

// What may follow an office's title: "of the Federal Housing Finance
// Agency", "for Economic Policy".
const _officeTail = "(?: (?:of|for|to) (?:the )?[A-Z][A-Za-z&' -]{2,70}?)";

final _directed = RegExp(
  '\\b((?:$_offices)$_officeTail?)'
  r'(?:\s*\([^)]{1,60}\))?,?\s+(?:shall|is (?:hereby )?directed to)\b',
);

final _defined = RegExp(
  '\\b((?:$_offices)$_officeTail)'
  r' \(([A-Z][A-Za-z ]{2,40})\)',
);
final _officeStart = RegExp('^(?:$_offices)\\b');

/// The offices the text gives tasks to, most often named first.
List<String> _directs(OrderDocument doc) {
  final body = [
    for (final b in doc.blocks)
      if (b.kind != OrderBlockKind.heading) b.text,
  ];
  // "the Secretary of Commerce (Secretary)" defines a short name that the
  // rest of the text uses. Count the short name under the full one.
  final fullName = <String, String>{};
  for (final text in body) {
    for (final m in _defined.allMatches(text)) {
      fullName.putIfAbsent(m[2]!, () => m[1]!);
    }
  }
  final counts = <String, int>{};
  for (final text in body) {
    for (final m in _directed.allMatches(text)) {
      // "the Secretary of A and the Secretary of B shall" names two.
      for (final part in m[1]!.split(RegExp(' and (?:the )?'))) {
        final office = part.trim();
        if (!_officeStart.hasMatch(office)) continue;
        final name = fullName[office] ?? office;
        counts[name] = (counts[name] ?? 0) + 1;
      }
    }
  }
  // A bare "Director" with a "Director of ..." elsewhere is the same office.
  final names = counts.keys.toList();
  for (final short in names) {
    for (final long in names) {
      if (long != short && long.startsWith('$short ')) {
        counts[long] = (counts[long] ?? 0) + (counts[short] ?? 0);
        counts.remove(short);
        break;
      }
    }
  }
  final ranked = counts.keys.toList()
    ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  return [for (final o in ranked.take(5)) 'the $o'];
}

// The captions a nominations list is printed under.
final _nominationsCaption = RegExp(
  r'^NOMINATIONS? SENT TO THE SENATE:?$',
  caseSensitive: false,
);
final _withdrawalsCaption = RegExp(
  r'^WITHDRAWALS? SENT TO THE SENATE:?$',
  caseSensitive: false,
);

// How many entries of a nominations list the digest shows.
const _nomineesShown = 3;

/// The entries under each caption of a nominations list: one paragraph a
/// person, each saying what they are "to be". Empty for any other text.
({List<String> nominated, List<String> withdrawn}) _nominationLists(
  OrderDocument doc,
) {
  final nominated = <String>[];
  final withdrawn = <String>[];
  List<String>? list;
  for (final b in doc.blocks) {
    final text = b.text.trim();
    if (_nominationsCaption.hasMatch(text)) {
      list = nominated;
    } else if (_withdrawalsCaption.hasMatch(text)) {
      list = withdrawn;
    } else if (list != null && text.contains(', to be ')) {
      list.add(text);
    }
  }
  return (nominated: nominated, withdrawn: withdrawn);
}

OrderDigest digestOf(OrderDocument doc) {
  final words = doc.blocks
      .map((b) => b.text.trim().split(RegExp(r'\s+')).length)
      .fold<int>(0, (a, b) => a + b);
  final titles = <String>[
    for (final b in doc.blocks)
      if (b.kind == OrderBlockKind.heading)
        b.text.replaceFirst(RegExp(r'^Section \d+[A-Za-z]?\.?\s*'), ''),
  ];
  // Housekeeping sections say nothing about what the document does.
  final covers = [
    for (final t in titles)
      if (t.isNotEmpty &&
          !RegExp(
            '^(General Provisions|Definitions|Severability|Purpose|'
            r'Policy|Purpose and Policy)$',
            caseSensitive: false,
          ).hasMatch(t))
        t,
  ];
  final lists = _nominationLists(doc);
  return OrderDigest(
    minutes: (words / _wordsPerMinute).ceil().clamp(1, 999),
    sections: titles.length,
    inItsOwnWords: _purpose(doc),
    covers: covers,
    orders: covers.isEmpty ? _orders(doc) : const [],
    directs: _directs(doc),
    nominees: lists.nominated.take(_nomineesShown).map(_shorten).toList(),
    nominations: lists.nominated.length,
    withdrawals: lists.withdrawn.length,
  );
}
