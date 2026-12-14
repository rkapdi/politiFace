// lib/features/today/domain/washington_story.dart
//
// "Today in Washington" on the Today screen: one lead story, picked from
// the same sources as the Washington feed (bundled reference content,
// overlaid with whatever is live).
//
// Pure, so the choice of story can be tested without the network.
//
// A story names the person it is tied to when the data says who that is:
// the president for an executive action, the sponsor for a bill or a law.
// The card shows that person's portrait when the app bundles one, and a
// plain icon card when it does not. Nothing here guesses a person.

import '../../atlas/data/atlas_reference_loader.dart';
import '../../pulse/data/pulse_live_service.dart';

enum WashingtonKind { law, executive, bill }

class WashingtonStory {
  const WashingtonStory({
    required this.kind,
    required this.title,
    required this.date,
    required this.step,
    this.url = '',
    this.personId,
    this.personName,
    this.bill,
    this.congress,
    this.action,
    this.actionKind,
    this.orderNumber,
    this.abstractText,
  });

  final WashingtonKind kind;
  final String title;

  /// ISO date (yyyy-mm-dd) or timestamp of the latest step.
  final String date;

  /// What happened, in a few plain words ("Passed the House").
  final String step;
  final String url;

  /// Bioguide id of the person tied to the story, when known.
  final String? personId;

  /// Their name, when known. Used to find a bundled portrait and for the
  /// screen-reader label.
  final String? personName;

  // What the detail screens need.
  final String? bill;
  final int? congress;
  final String? action;
  final String? actionKind;

  /// Executive orders: the number, and the bundled abstract when there is
  /// one. The in-app reader shows both.
  final int? orderNumber;
  final String? abstractText;

  /// The short label shown on the card. Words, so the kind never depends
  /// on colour.
  String get tag => switch (kind) {
        WashingtonKind.law => 'New law',
        WashingtonKind.executive => 'Executive',
        WashingtonKind.bill => 'Bill moved',
      };

  /// The first ten characters of [date]: yyyy-mm-dd.
  String get day => date.length >= 10 ? date.substring(0, 10) : date;
}

/// A congress.gov action line in a few plain words.
String plainBillStep(String action) {
  final a = action.toLowerCase();
  if (a.contains('became public law')) return 'Signed into law';
  if (a.contains('presented to president')) return 'Sent to the President';
  if (a.contains('signed by president')) return 'Signed by the President';
  if (a.contains('vetoed')) return 'Vetoed by the President';
  final house = a.contains('house');
  final senate = a.contains('senate');
  if (a.contains('passed') || a.contains('agreed to')) {
    if (senate && !house) return 'Passed the Senate';
    if (house && !senate) return 'Passed the House';
    return 'Passed a vote in Congress';
  }
  if (a.contains('failed')) return 'Failed a vote in Congress';
  if (a.contains('reported')) return 'Sent on by a committee';
  return 'Moved in Congress';
}

String _plainActionKind(String kind) => switch (kind) {
      'executive_order' => 'Executive order',
      'proclamation' => 'Proclamation',
      'memorandum' => 'Presidential memorandum',
      _ => 'Presidential action',
    };

/// Every story worth leading with, newest first. Live items win over the
/// bundled copy of the same item. Routine bill steps (a referral to
/// committee, a calendar placement) are left out.
List<WashingtonStory> washingtonStories({
  AtlasReference? reference,
  LivePulse? live,
}) {
  final stories = <WashingtonStory>[];

  // Executive orders: bundled, then live over the top.
  final orders = <int, WashingtonStory>{};
  String? president;
  for (final o in reference?.orders ?? const <ExecutiveOrder>[]) {
    orders[o.number] = WashingtonStory(
      kind: WashingtonKind.executive,
      title: o.title,
      date: o.signingDate,
      step: 'Executive order',
      url: o.url,
      personName: o.president.isEmpty ? null : o.president,
      actionKind: 'executive_order',
      orderNumber: o.number,
      abstractText: o.abstractText,
    );
  }
  for (final o in live?.orders ?? const <LiveOrder>[]) {
    orders[o.number] = WashingtonStory(
      kind: WashingtonKind.executive,
      title: o.title,
      date: o.signingDate,
      step: 'Executive order',
      url: o.url,
      personName: o.president.isEmpty ? null : o.president,
      actionKind: 'executive_order',
      orderNumber: o.number,
      abstractText: orders[o.number]?.abstractText,
    );
  }
  final sortedOrders = orders.values.toList()
    ..sort((a, b) => b.date.compareTo(a.date));
  if (sortedOrders.isNotEmpty) president = sortedOrders.first.personName;
  stories.addAll(sortedOrders);

  // White House actions posted today, unless an order already covers one.
  // They carry no name; the newest order says who the president is.
  final knownOrders = [
    ...?live?.orders,
    for (final o in reference?.orders ?? const <ExecutiveOrder>[])
      LiveOrder(
        number: o.number,
        title: o.title,
        president: o.president,
        signingDate: o.signingDate,
        url: o.url,
      ),
  ];
  for (final a in live?.actions ?? const <LiveWhAction>[]) {
    if (whActionCoveredByOrder(a, knownOrders)) continue;
    stories.add(
      WashingtonStory(
        kind: WashingtonKind.executive,
        title: a.title,
        date: a.publishedAt,
        step: _plainActionKind(a.kind),
        url: a.url,
        personName: president,
        actionKind: a.kind,
      ),
    );
  }

  // Laws: bundled (these carry the sponsor), then live enactments.
  final lawBills = <String>{};
  for (final l in reference?.laws ?? const <RecentLaw>[]) {
    lawBills.add(l.bill);
    stories.add(
      WashingtonStory(
        kind: WashingtonKind.law,
        title: l.title,
        date: l.enactedDate,
        step: 'Signed into law',
        url: l.url,
        personId: l.sponsorBioguide,
        personName: l.sponsorName,
        bill: l.bill,
        action: 'Became Public Law ${l.lawNumber}',
      ),
    );
  }

  // Bills: bundled, then live over the top.
  final bills = <String, WashingtonStory>{};
  for (final b in reference?.bills ?? const <RecentBillAction>[]) {
    if (lawBills.contains(b.bill) || !isMeaningfulBillAction(b.action)) {
      continue;
    }
    bills[b.bill] = WashingtonStory(
      kind: WashingtonKind.bill,
      title: b.title.isEmpty ? b.bill : b.title,
      date: b.actionDate,
      step: plainBillStep(b.action),
      url: b.url,
      bill: b.bill,
      congress: b.congress,
      action: b.action,
    );
  }
  for (final b in live?.bills ?? const <LiveBillAction>[]) {
    if (lawBills.contains(b.bill)) continue;
    if (!isMeaningfulBillAction(b.action)) {
      // The live feed has moved this bill on to a routine step.
      bills.remove(b.bill);
      continue;
    }
    bills[b.bill] = WashingtonStory(
      kind: isEnactedLaw(b) ? WashingtonKind.law : WashingtonKind.bill,
      title: b.title.isEmpty ? b.bill : b.title,
      date: b.actionDate,
      step: plainBillStep(b.action),
      url: b.url,
      personId: b.sponsorId,
      personName: b.sponsorName,
      bill: b.bill,
      congress: b.congress ?? bills[b.bill]?.congress,
      action: b.action,
    );
  }
  stories.addAll(bills.values);

  stories
    ..removeWhere((s) => s.title.trim().isEmpty || s.date.isEmpty)
    ..sort((a, b) {
      final byDay = b.day.compareTo(a.day);
      if (byDay != 0) return byDay;
      return a.kind.index.compareTo(b.kind.index);
    });
  return stories;
}

/// The story Today leads with: the newest. On the same day a story with a
/// portrait leads, then a new law, then an executive action, then a bill.
WashingtonStory? pickLeadStory(
  List<WashingtonStory> stories, {
  bool Function(WashingtonStory story)? hasPortrait,
}) {
  if (stories.isEmpty) return null;
  final newestDay = stories
      .map((s) => s.day)
      .reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
  final today = [
    for (final s in stories)
      if (s.day == newestDay) s,
  ];
  if (hasPortrait != null) {
    for (final s in today) {
      if (hasPortrait(s)) return s;
    }
  }
  return today.first;
}
