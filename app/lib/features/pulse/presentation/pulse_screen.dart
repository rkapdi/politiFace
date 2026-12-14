// lib/features/pulse/presentation/pulse_screen.dart
//
// The Washington feed (Pulse in the code): one scrollable feed of what
// the federal government actually did. Executive orders, laws enacted,
// and the latest bill actions, merged chronologically, newest first, with
// the notifications this device delivered pinned on top so an alert is
// always findable here.
//
// Every row says what kind of item it is in words, on a pill with an
// icon, so the kind never depends on colour.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/providers.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../atlas/data/atlas_reference_loader.dart';
import '../../notifications/domain/alert_log.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../today/presentation/washington_card.dart' show shortDay;
import '../data/pulse_live_service.dart';
import '../domain/order_document.dart';
import 'action_detail_screen.dart';
import 'bill_detail_screen.dart';
import 'order_reader_screen.dart';

enum _PulseKind { people, order, action, law, bill }

class _PulseItem {
  const _PulseItem({
    required this.kind,
    required this.date,
    required this.title,
    required this.detail,
    required this.url,
    this.sponsorBioguide,
    this.sponsorName,
    this.bill,
    this.action,
    this.originDetail,
    this.congress,
    this.summary,
    this.summaryVersion,
    this.summaryDate,
    this.summaryTruncated = false,
    this.whKind,
    this.orderNumber,
    this.president,
    this.abstractText,
    this.eventDetail,
  });

  final _PulseKind kind;
  final String date; // ISO
  final String title;
  final String detail;
  final String url;
  final String? sponsorBioguide;
  final String? sponsorName;
  final String? bill; // e.g. HR 8121 (bill and law rows)
  final String? action; // congress.gov latest-action text, verbatim
  final String? originDetail; // law rows: "Became Public Law 119-100"
  final int? congress;
  final String? summary; // CRS summary carried from the bundle
  final String? summaryVersion;
  final String? summaryDate;
  final bool summaryTruncated;

  /// White House action rows: executive_order | proclamation | memorandum.
  final String? whKind;

  /// Executive order rows: what the in-app reader shows above the text.
  final int? orderNumber;
  final String? president;
  final String? abstractText;

  /// People rows from the breaking desk: the editor's context, shown on
  /// the event's own screen.
  final String? eventDetail;

  /// An executive order whose full text the app can show itself.
  bool get opensReader =>
      kind == _PulseKind.order && orderTextUri(url) != null;

  /// Bill, law, and White House action rows open a detail screen.
  bool get opensDetail =>
      kind == _PulseKind.people ||
      kind == _PulseKind.bill ||
      kind == _PulseKind.action ||
      (kind == _PulseKind.law && (summary != null || congress != null));
}

/// The live layer of the feed. Public so a test can stand in for the
/// network.
final pulseLiveProvider = FutureProvider.autoDispose<LivePulse>(
  (ref) => PulseLiveService().fetch(),
);

/// Washington notifications this device delivered in the last 7 days,
/// newest first. Pinned so "the notification said X" is always findable
/// here regardless of live-feed churn. Each entry carries the full detail
/// of every item it covered (see alert_log.dart).
final _alertLogProvider = FutureProvider.autoDispose<List<AlertLogEntry>>(
  (ref) async {
    final raw = await ref.watch(databaseProvider).metaDao.get(kAlertLogKey);
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    return [
      for (final e in parseAlertLog(raw))
        if (e.at.isAfter(cutoff)) e,
    ];
  },
);

class _PulseFeed {
  const _PulseFeed({
    required this.items,
    required this.liveOrders,
    required this.liveBills,
  });

  final List<_PulseItem> items;
  final bool liveOrders;
  final bool liveBills;
}

/// Bundled content overlaid with whatever is live right now. Executive
/// orders come straight from the Federal Register (keyless); bill actions
/// go live once the backend proxy exists. De-duped: live wins.
final _pulseFeedProvider = FutureProvider.autoDispose<_PulseFeed>((ref) async {
  final reference = await ref.watch(atlasReferenceProvider.future);
  final live = await ref.watch(pulseLiveProvider.future);

  final ordersByNumber = <int, _PulseItem>{
    for (final o in reference.orders)
      o.number: _PulseItem(
        kind: _PulseKind.order,
        date: o.signingDate,
        title: o.title,
        detail: 'Executive Order ${o.number}, signed by ${o.president}',
        url: o.url,
        orderNumber: o.number,
        president: o.president,
        abstractText: o.abstractText,
      ),
  };
  for (final o in live.orders) {
    ordersByNumber[o.number] = _PulseItem(
      kind: _PulseKind.order,
      date: o.signingDate,
      title: o.title,
      detail: 'Executive Order ${o.number}, signed by ${o.president}',
      url: o.url,
      orderNumber: o.number,
      president: o.president,
      // The live record has no abstract; keep the bundled one.
      abstractText: ordersByNumber[o.number]?.abstractText,
    );
  }

  final billsById = <String, _PulseItem>{
    for (final b in reference.bills)
      b.bill: _PulseItem(
        kind: _PulseKind.bill,
        date: b.actionDate,
        title: b.title.isEmpty ? b.bill : b.title,
        detail: '${b.bill}: ${b.action}',
        url: b.url,
        bill: b.bill,
        action: b.action,
        congress: b.congress,
        summary: b.summary,
        summaryVersion: b.summaryVersion,
        summaryDate: b.summaryDate,
        summaryTruncated: b.summaryTruncated,
      ),
  };
  // Bundled laws, keyed for dedupe against the live feed: a bill that
  // already appears in recent_laws.yaml must not render twice.
  final bundledLawBills = <String>{for (final l in reference.laws) l.bill};
  final bundledLawNumbers = <String>{
    for (final l in reference.laws) l.lawNumber,
  };

  final liveLaws = <_PulseItem>[];
  for (final b in live.bills) {
    // Same classifier as the Washington watch notifier: an enacted bill is
    // a LAW here too, or a "New law" notification opens a feed where the
    // law is filed under "Bill actions" and hidden by the "New laws"
    // filter.
    if (isEnactedLaw(b)) {
      final lawNumber = publicLawNumberOf(b);
      final dupe = bundledLawBills.contains(b.bill) ||
          (lawNumber != null && bundledLawNumbers.contains(lawNumber));
      if (!dupe) {
        billsById.remove(b.bill); // never also listed as a bill action
        liveLaws.add(
          _PulseItem(
            kind: _PulseKind.law,
            date: b.actionDate,
            title: b.title.isEmpty ? b.bill : b.title,
            detail: lawNumber == null
                ? '${b.bill}: ${b.action}'
                : 'Became Public Law $lawNumber (started as ${b.bill})',
            url: b.url,
            bill: b.bill,
            action: b.action,
            originDetail:
                lawNumber == null ? b.action : 'Became Public Law $lawNumber',
            congress: b.congress,
          ),
        );
      }
      continue;
    }
    // Live wins on freshness, but a bundled CRS summary carries forward
    // so going online never deletes a summary.
    final prior = billsById[b.bill];
    billsById[b.bill] = _PulseItem(
      kind: _PulseKind.bill,
      date: b.actionDate,
      title: b.title.isEmpty ? b.bill : b.title,
      detail: '${b.bill}: ${b.action}',
      url: b.url,
      bill: b.bill,
      action: b.action,
      congress: b.congress ?? prior?.congress,
      summary: prior?.summary,
      summaryVersion: prior?.summaryVersion,
      summaryDate: prior?.summaryDate,
      summaryTruncated: prior?.summaryTruncated ?? false,
    );
  }

  // White House fast lane: same-day presidential actions. Skip any the
  // Federal Register already covers (that entry is richer: EO number).
  final whItems = <_PulseItem>[
    for (final a in live.actions)
      if (!whActionCoveredByOrder(a, [
        ...live.orders,
        ...reference.orders.map(
          (o) => LiveOrder(
            number: o.number,
            title: o.title,
            president: o.president,
            signingDate: o.signingDate,
            url: o.url,
          ),
        ),
      ]))
        _PulseItem(
          // A nominations notice is about people, not a document.
          kind: a.kind == 'nomination'
              ? _PulseKind.people
              : _PulseKind.action,
          date: a.publishedAt.length >= 10
              ? a.publishedAt.substring(0, 10)
              : a.publishedAt,
          title: a.title,
          detail: a.kind == 'nomination'
              ? 'Sent to the Senate by the White House.'
              : 'Announced by the White House. '
                  'Federal Register publication pending.',
          url: a.url,
          whKind: a.kind,
        ),
  ];

  final peopleItems = <_PulseItem>[
    for (final e in live.people)
      _PulseItem(
        kind: _PulseKind.people,
        date: e.day,
        title: e.title,
        detail: e.reported
            ? 'Reported by Politiface. Source: ${pfSourceHost(e.url)}.'
            : e.kind.startsWith('impeach')
                ? 'From the House record on congress.gov.'
                : 'From the Senate record on congress.gov.',
        url: e.url,
        whKind: e.kind,
        eventDetail: e.detail,
      ),
  ];

  final items = <_PulseItem>[
    ...peopleItems,
    ...whItems,
    ...ordersByNumber.values,
    ...liveLaws,
    for (final l in reference.laws)
      _PulseItem(
        kind: _PulseKind.law,
        date: l.enactedDate,
        title: l.title,
        detail: 'Became Public Law ${l.lawNumber} (started as ${l.bill})',
        url: l.url,
        sponsorBioguide: l.sponsorBioguide,
        sponsorName: l.sponsorName,
        bill: l.bill,
        originDetail: 'Became Public Law ${l.lawNumber}',
        congress: reference.lawsCongress,
        summary: l.summary,
        summaryVersion: l.summaryVersion,
        summaryDate: l.summaryDate,
        summaryTruncated: l.summaryTruncated,
      ),
    ...billsById.values,
  ]..sort((a, b) => b.date.compareTo(a.date));

  return _PulseFeed(
    items: items,
    liveOrders: live.orders.isNotEmpty,
    liveBills: live.bills.isNotEmpty,
  );
});

class PulseScreen extends ConsumerStatefulWidget {
  const PulseScreen({this.alertId, super.key});

  /// Set when the screen is opened from a notification tap
  /// ('/pulse?alert=<id>'): the id of the alert-log entry to open straight
  /// away, so a digest lands on the list of what it covered instead of on
  /// the plain feed.
  final String? alertId;

  @override
  ConsumerState<PulseScreen> createState() => _PulseScreenState();
}

class _PulseScreenState extends ConsumerState<PulseScreen> {
  _PulseKind? _filter;

  @override
  void initState() {
    super.initState();
    _openAlertFromRoute(widget.alertId);
  }

  @override
  void didUpdateWidget(PulseScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The Pulse tab stays alive in the shell, so a notification tapped
    // while it is already built arrives as a new alertId, not a new State.
    if (widget.alertId != oldWidget.alertId) {
      _openAlertFromRoute(widget.alertId);
    }
  }

  /// Opens the alert a notification tap named. The log is re-read first:
  /// the entry was written moments ago (possibly by the background
  /// refresh isolate), after this screen last loaded it.
  void _openAlertFromRoute(String? alertId) {
    if (alertId == null || alertId.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      ref.invalidate(_alertLogProvider);
      final List<AlertLogEntry> alerts;
      try {
        alerts = await ref.read(_alertLogProvider.future);
      } catch (_) {
        return; // unreadable log: the plain feed is still a fine landing
      }
      if (!mounted) return;
      AlertLogEntry? alert;
      for (final a in alerts) {
        if (a.id == alertId) {
          alert = a;
          break;
        }
      }
      if (alert == null) return;
      // Never wait on the network to show what a notification said: the
      // entry is self-contained. The feed only enriches, if it is loaded.
      final feed = ref.read(_pulseFeedProvider).valueOrNull?.items ?? const [];
      _openAlert(alert, feed, fromNotification: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final feed = ref.watch(_pulseFeedProvider);
    final alerts = ref.watch(_alertLogProvider).valueOrNull ?? const [];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Washington'),
        // Opened over the tabs. A notification arrives with nothing to
        // pop, so the button falls back to the Learn tab.
        leading: IconButton(
          tooltip: 'Back',
          icon: const BackButtonIcon(),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/map'),
        ),
      ),
      body: feed.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const Center(child: Text('Could not load the feed.')),
        data: (data) {
          final visible = _filter == null
              ? data.items
              : [
                  for (final i in data.items)
                    if (i.kind == _filter) i,
                ];
          // What sits above the first row: the context box (delivered
          // notifications, or an explainer for the active filter) and the
          // line saying where the data came from. It scrolls with the
          // feed so large text never squeezes the rows.
          final header = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (alerts.isNotEmpty || _filter != null) ...[
                _PulseInfoCard(
                  filter: _filter,
                  alerts: alerts,
                  onAlertTap: (a) => _openAlert(a, data.items),
                ),
                const SizedBox(height: PfSpace.md),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: PfSpace.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        data.liveOrders
                            ? Icons.bolt_rounded
                            : Icons.inventory_2_outlined,
                        size: 16,
                        color: c.ink2,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        data.liveOrders
                            ? 'Executive orders live from the Federal '
                                'Register${data.liveBills ? '; bills live' : '; bills from the latest content update'}.'
                            : 'Offline: showing the latest content update. '
                                'Pull to refresh.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: PfSpace.md),
            ],
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(
                  PfSpace.page,
                  PfSpace.xs,
                  PfSpace.page,
                  PfSpace.xs,
                ),
                child: Row(
                  children: [
                    for (final (label, kind) in [
                      ('All', null),
                      ('People', _PulseKind.people),
                      ('Executive orders', _PulseKind.order),
                      ('White House', _PulseKind.action),
                      ('New laws', _PulseKind.law),
                      ('Bill actions', _PulseKind.bill),
                    ]) ...[
                      // The check mark carries "selected" as well as the
                      // fill.
                      ChoiceChip(
                        label: Text(label),
                        selected: _filter == kind,
                        showCheckmark: true,
                        checkmarkColor: c.onStrong,
                        onSelected: (_) {
                          PfHaptics.select();
                          setState(() => _filter = kind);
                        },
                      ),
                      const SizedBox(width: PfSpace.sm),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(pulseLiveProvider);
                    await ref.read(_pulseFeedProvider.future);
                  },
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(
                      PfSpace.page,
                      PfSpace.sm,
                      PfSpace.page,
                      PfSpace.xxl,
                    ),
                    itemCount: visible.length + 2,
                    itemBuilder: (context, i) {
                      if (i == 0) return header;
                      if (i == visible.length + 1) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(
                            PfSpace.xs,
                            PfSpace.xs,
                            PfSpace.xs,
                            0,
                          ),
                          child: Text(
                            'From the Federal Register and congress.gov. '
                            'Every item links to the official record.',
                            style: theme.textTheme.bodySmall,
                          ),
                        );
                      }
                      return _PulseTile(item: visible[i - 1]);
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Opens one delivered alert.
  ///
  /// An alert about a single item opens that item; a digest opens a sheet
  /// listing every item it covered. Both are built from what the log entry
  /// stored at send time, never from what the live feed happens to hold
  /// now. Entries from older builds stored only keys and fall back to
  /// matching the feed.
  void _openAlert(
    AlertLogEntry alert,
    List<_PulseItem> feed, {
    bool fromNotification = false,
  }) {
    if (!fromNotification) PfHaptics.tap();
    if (alert.items.length == 1) {
      final item = alert.items.single;
      // Arriving from a notification, do not throw the reader straight out
      // to the browser for an executive order: show what the alert said,
      // with the order one tap away.
      final leavesApp = item.kind == AlertItem.kindOrder;
      if (!(fromNotification && leavesApp)) {
        _openAlertItem(item, feed);
        return;
      }
    }
    if (alert.items.isEmpty) {
      final key = alert.legacyItemKey;
      final item = key == null ? null : _itemForKey(key, feed);
      if (item != null) {
        _openPulseItem(context, item);
        return;
      }
    }
    _showAlertDetail(alert, feed);
  }

  /// Opens one stored item: bills and laws on the detail screen (with the
  /// exact action the alert was about), executive orders on the official
  /// record.
  void _openAlertItem(AlertItem item, List<_PulseItem> feed) {
    if (item.kind == AlertItem.kindOrder) {
      if (item.url.isEmpty) return;
      if (orderTextUri(item.url) != null) {
        // The feed row for the same order knows who signed it.
        _PulseItem? inFeed;
        for (final i in feed) {
          if (i.kind == _PulseKind.order && i.url == item.url) {
            inFeed = i;
            break;
          }
        }
        context.push(
          '/pulse/order',
          extra: OrderReaderArgs(
            title: item.title,
            url: item.url,
            number: item.number ?? inFeed?.orderNumber,
            president: inFeed?.president,
            signingDate: item.date,
            abstractText: inFeed?.abstractText,
          ),
        );
        return;
      }
      launchUrl(Uri.parse(item.url), mode: LaunchMode.externalApplication);
      return;
    }
    final isLaw = item.kind == AlertItem.kindLaw;
    final action = item.action ?? '';
    // A CRS summary the feed already holds for this bill carries over; the
    // action and date always come from the alert itself.
    _PulseItem? inFeed;
    for (final i in feed) {
      if (i.bill != null && i.bill == item.bill) {
        inFeed = i;
        break;
      }
    }
    String? originDetail;
    if (isLaw) {
      // Same reading of the action text as the feed's own law rows.
      final lawNumber = publicLawNumberOf(
        LiveBillAction(
          bill: item.bill ?? '',
          title: item.title,
          actionDate: item.date,
          action: action,
          url: item.url,
        ),
      );
      originDetail = lawNumber == null
          ? (action.isEmpty ? null : action)
          : 'Became Public Law $lawNumber';
    }
    context.push(
      '/pulse/bill',
      extra: BillDetailArgs(
        bill: item.bill ?? '',
        congress: item.congress ?? inFeed?.congress,
        title: item.title,
        action: isLaw ? '' : action,
        actionDate: item.date,
        url: item.url,
        originDetail: originDetail,
        summary: inFeed?.summary,
        summaryVersion: inFeed?.summaryVersion,
        summaryDate: inFeed?.summaryDate,
        summaryTruncated: inFeed?.summaryTruncated ?? false,
      ),
    );
  }

  /// Legacy entries only: finds the feed item a stored key points at. A
  /// bill key carries the action date, which is preferred so two actions
  /// on one bill do not resolve to the same row when both are in the feed.
  _PulseItem? _itemForKey(String key, List<_PulseItem> items) {
    final parts = key.split(':');
    if (parts.length < 2) return null;
    if (parts[0] == 'eo') {
      final prefix = 'Executive Order ${parts[1]},';
      for (final i in items) {
        if (i.kind == _PulseKind.order && i.detail.startsWith(prefix)) {
          return i;
        }
      }
      return null;
    }
    if (parts[0] == 'law' || parts[0] == 'bill') {
      final date = parts.length >= 3 ? parts.last : null;
      _PulseItem? sameBill;
      for (final i in items) {
        if (i.bill != parts[1]) continue;
        if (date != null && i.date == date) return i;
        sameBill ??= i;
      }
      return sameBill;
    }
    return null;
  }

  /// Legacy entries only: the items a digest covered, exact when the entry
  /// stored keys, approximated by delivery-date window for the oldest.
  (List<_PulseItem>, bool) _legacyCoveredItems(
    AlertLogEntry alert,
    List<_PulseItem> items,
  ) {
    if (alert.legacyItemKeys.isNotEmpty) {
      final covered = <_PulseItem>[];
      for (final k in alert.legacyItemKeys) {
        final m = _itemForKey(k, items);
        if (m != null && !covered.contains(m)) covered.add(m);
      }
      if (covered.isNotEmpty) return (covered, false);
    }
    String iso(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    final hi = iso(alert.at);
    final lo = iso(alert.at.subtract(const Duration(days: 3)));
    return (
      [
        for (final i in items)
          if (i.date.compareTo(lo) >= 0 && i.date.compareTo(hi) <= 0) i,
      ].take(12).toList(),
      true,
    );
  }

  void _showAlertDetail(AlertLogEntry alert, List<_PulseItem> items) {
    final at = alert.at;
    String two(int n) => n.toString().padLeft(2, '0');
    final delivered =
        '${shortDay('${at.year}-${two(at.month)}-${two(at.day)}')} at '
        '${two(at.hour)}:${two(at.minute)}';
    // Stored items are the record of what the alert covered: every one is
    // listed, in the order it was sent. Only an entry from an older build
    // (keys only) is reconstructed from the feed.
    final stored = alert.items;
    final (legacy, approximate) = stored.isNotEmpty
        ? (const <_PulseItem>[], false)
        : _legacyCoveredItems(alert, items);
    final hasRows = stored.isNotEmpty || legacy.isNotEmpty;
    final rows = <Widget>[
      for (final i in stored)
        _CoveredItemRow(
          kind: switch (i.kind) {
            AlertItem.kindOrder => _PulseKind.order,
            AlertItem.kindLaw => _PulseKind.law,
            _ => _PulseKind.bill,
          },
          title: i.title.isEmpty ? (i.bill ?? '') : i.title,
          date: i.date,
          // What happened, verbatim: tells two actions on the same bill
          // apart.
          detail: i.kind == AlertItem.kindOrder
              ? (i.number == null ? null : 'Executive Order ${i.number}')
              : [
                  if (i.bill != null) i.bill!,
                  if ((i.action ?? '').isNotEmpty) i.action!,
                ].join(': '),
          onTap: () {
            Navigator.of(context).pop();
            _openAlertItem(i, items);
          },
        ),
      for (final i in legacy)
        _CoveredItemRow(
          kind: i.kind,
          whKind: i.whKind,
          title: i.title,
          date: i.date,
          onTap: () {
            Navigator.of(context).pop();
            _openPulseItem(context, i);
          },
        ),
    ];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final c = ctx.pf;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              PfSpace.page,
              PfSpace.xl,
              PfSpace.page,
              PfSpace.xl,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.7,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PfEyebrow('Delivered $delivered'),
                  const SizedBox(height: PfSpace.sm),
                  Semantics(
                    header: true,
                    child: Text(
                      alert.title,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  if (alert.body.isNotEmpty) ...[
                    const SizedBox(height: PfSpace.sm),
                    Text(
                      alert.body,
                      style:
                          theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
                    ),
                  ],
                  if (hasRows) ...[
                    const SizedBox(height: PfSpace.lg),
                    PfEyebrow(
                      approximate
                          ? 'From the feed around that day'
                          : 'What it covered',
                    ),
                    const SizedBox(height: 6),
                    // Every row is built, visible or not: a digest is a
                    // short list, and what it covered must not depend on
                    // how much of it fits on screen.
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final (n, row) in rows.indexed) ...[
                              if (n > 0) Divider(height: 1, color: c.line),
                              row,
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: PfSpace.sm),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The kind of a feed item in words, with the icon that goes with it.
(String, IconData) _kindWords(_PulseKind kind, String? whKind) =>
    switch (kind) {
      _PulseKind.people => (
          personEventLabel(whKind ?? ''),
          switch (whKind) {
            'confirmed' => Icons.how_to_reg_rounded,
            'nomination' => Icons.person_add_alt_1_rounded,
            'withdrawn' || 'rejected' || 'removed' || 'resigned' =>
              Icons.person_off_rounded,
            'appointed' => Icons.person_add_alt_1_rounded,
            'died' || 'other' => Icons.bolt_rounded,
            _ => Icons.gavel_rounded,
          },
        ),
      _PulseKind.order => ('Executive order', Icons.account_balance_rounded),
      _PulseKind.action => (
          switch (whKind) {
            'executive_order' => 'Executive order',
            'proclamation' => 'Proclamation',
            'memorandum' => 'Memorandum',
            _ => 'White House',
          },
          Icons.account_balance_rounded,
        ),
      _PulseKind.law => ('New law', Icons.gavel_rounded),
      _PulseKind.bill => ('Bill action', Icons.description_outlined),
    };

/// One compact row in the alert-detail sheet: the kind in words, the date,
/// the title, and (when given) a line saying what happened. Tap opens the
/// item.
class _CoveredItemRow extends StatelessWidget {
  const _CoveredItemRow({
    required this.kind,
    required this.title,
    required this.date,
    required this.onTap,
    this.whKind,
    this.detail,
  });

  final _PulseKind kind;
  final String? whKind;
  final String title;
  final String date;
  final String? detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, icon) = _kindWords(kind, whKind);
    final detail = this.detail;
    return InkWell(
      borderRadius: BorderRadius.circular(PfRadius.md),
      onTap: () {
        PfHaptics.tap();
        onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: PfSpace.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: PfPill(label: label, icon: icon),
                    ),
                  ),
                  const SizedBox(width: PfSpace.sm),
                  Text(shortDay(date), style: theme.textTheme.labelMedium),
                ],
              ),
              const SizedBox(height: PfSpace.xs),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (detail != null && detail.isNotEmpty)
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shared open behavior for a feed item: bill and law rows push the detail
/// screen, executive orders open the in-app reader, and anything the app
/// cannot show itself opens the official record.
void _openPulseItem(BuildContext context, _PulseItem item) {
  if (item.kind == _PulseKind.people) {
    context.push(
      '/pulse/action',
      extra: ActionDetailArgs(
        title: item.title,
        url: item.url,
        kind: item.whKind ?? 'presidential_action',
        date: item.date,
        detail: item.eventDetail,
      ),
    );
    return;
  }
  if (item.opensReader) {
    context.push(
      '/pulse/order',
      extra: OrderReaderArgs(
        title: item.title,
        url: item.url,
        number: item.orderNumber,
        president: item.president,
        signingDate: item.date,
        abstractText: item.abstractText,
      ),
    );
    return;
  }
  if (item.kind == _PulseKind.action) {
    context.push(
      '/pulse/action',
      extra: ActionDetailArgs(
        title: item.title,
        url: item.url,
        kind: item.whKind ?? 'presidential_action',
        date: item.date,
      ),
    );
    return;
  }
  if (item.opensDetail) {
    context.push(
      '/pulse/bill',
      extra: BillDetailArgs(
        bill: item.bill ?? '',
        congress: item.congress,
        title: item.title,
        action: item.kind == _PulseKind.bill ? (item.action ?? '') : '',
        actionDate: item.date,
        url: item.url,
        originDetail: item.originDetail,
        summary: item.summary,
        summaryVersion: item.summaryVersion,
        summaryDate: item.summaryDate,
        summaryTruncated: item.summaryTruncated,
      ),
    );
    return;
  }
  launchUrl(
    Uri.parse(item.url),
    mode: LaunchMode.externalApplication,
  );
}

/// One feed row, as a panel: the kind on a pill, a readable date, the
/// title, and one quiet line of detail.
class _PulseTile extends StatelessWidget {
  const _PulseTile({required this.item});

  final _PulseItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final (label, icon) = _kindWords(item.kind, item.whKind);
    return Padding(
      padding: const EdgeInsets.only(bottom: PfSpace.md),
      child: PfPanel(
        padding: EdgeInsets.zero,
        child: InkWell(
          onTap: () {
            if (item.opensDetail || item.opensReader) PfHaptics.tap();
            _openPulseItem(context, item);
          },
          child: Padding(
            padding: const EdgeInsets.all(PfSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: PfPill(label: label, icon: icon),
                      ),
                    ),
                    const SizedBox(width: PfSpace.sm),
                    Text(
                      shortDay(item.date),
                      style: theme.textTheme.labelMedium,
                    ),
                    const SizedBox(width: PfSpace.xs),
                    // A chevron for rows that open in the app; an arrow
                    // out for rows that open the official record.
                    ExcludeSemantics(
                      child: Icon(
                        (item.opensDetail || item.opensReader)
                            ? Icons.chevron_right_rounded
                            : Icons.open_in_new_rounded,
                        size: (item.opensDetail || item.opensReader) ? 20 : 16,
                        color: c.ink3,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: PfSpace.md),
                Text(
                  item.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(fontSize: 18),
                ),
                const SizedBox(height: PfSpace.xs),
                Text(
                  item.detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
                if (item.sponsorBioguide != null)
                  Semantics(
                    link: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(PfRadius.sm),
                      onTap: () {
                        PfHaptics.tap();
                        context.push('/person/${item.sponsorBioguide}');
                      },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          widthFactor: 1,
                          child: Text(
                            'Sponsor: '
                            '${item.sponsorName ?? item.sponsorBioguide}',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: c.ink,
                              decoration: TextDecoration.underline,
                              decorationColor: c.fieldLine,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The context box above the feed. On "All" it holds the notifications
/// this device delivered, verbatim and tappable, so "the alert said X"
/// always has a home here even after the live window churns. With a
/// filter active it becomes a short explainer of that instrument.
class _PulseInfoCard extends StatelessWidget {
  const _PulseInfoCard({
    required this.filter,
    required this.alerts,
    required this.onAlertTap,
  });

  final _PulseKind? filter;
  final List<AlertLogEntry> alerts;
  final void Function(AlertLogEntry) onAlertTap;

  static const _orderExplainer =
      'An executive order is a written directive from the President that '
      'manages how the federal government operates. Orders draw their '
      'force from Article II of the Constitution and from powers Congress '
      'delegates by statute. They do not need a vote in Congress, but '
      'they cannot override the Constitution or existing law, courts can '
      'strike them down, and a later President can amend or revoke them. '
      'Each order is numbered and published in the Federal Register.';

  static const _lawExplainer =
      'A bill becomes a law after both chambers of Congress pass '
      'identical text and the President signs it, or Congress overrides a '
      'veto with a two thirds vote in each chamber. Each new statute '
      'receives a Public Law number and is published by the Office of the '
      'Federal Register.';

  static const _billExplainer =
      "A bill action is any recorded step in a bill's life on "
      'congress.gov: introduction, committee referral, floor votes, '
      'passage in either chamber, and presidential action. Most bills '
      'never become law; the trail of actions shows where a bill '
      'actually stands.';

  static const _peopleExplainer =
      'The President nominates people for the top jobs in government and '
      'the Senate votes to confirm or reject them. The House can impeach '
      'an official by a majority vote; the Senate then holds a trial. '
      'Everything here is read from the official record, so it shows up '
      'when Congress or the White House records it.';

  static const _actionExplainer =
      'Presidential actions are executive orders, proclamations, and '
      'memoranda as announced by the White House, often days before the '
      'Federal Register publishes the official numbered text. Items here '
      'update automatically once that publication happens.';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final (header, explainer) = switch (filter) {
      _PulseKind.people => ('Who is in and who is out', _peopleExplainer),
      _PulseKind.order => ('What is an executive order?', _orderExplainer),
      _PulseKind.action => ('What are presidential actions?', _actionExplainer),
      _PulseKind.law => ('How a bill becomes a law', _lawExplainer),
      _PulseKind.bill => ('What are bill actions?', _billExplainer),
      null => ('From your notifications', null),
    };
    // The list of alerts scrolls inside the box once it is long; the cap
    // grows with the text size so two rows always fit.
    final textScale =
        MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);

    // Soft accent wash: the text on it is ink.
    return PfPanel(
      color: c.accentSoft,
      padding: const EdgeInsets.fromLTRB(
        PfSpace.lg,
        PfSpace.lg,
        PfSpace.lg,
        PfSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              header,
              style: theme.textTheme.titleMedium?.copyWith(color: c.ink),
            ),
          ),
          const SizedBox(height: PfSpace.xs),
          if (explainer != null)
            Padding(
              padding: const EdgeInsets.only(bottom: PfSpace.xs),
              child: Text(
                explainer,
                style: theme.textTheme.bodyMedium?.copyWith(color: c.ink),
              ),
            )
          else
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: 180 * textScale),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final a in alerts) _alertRow(context, a),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _alertRow(BuildContext context, AlertLogEntry alert) {
    final theme = Theme.of(context);
    final c = context.pf;
    final body = theme.textTheme.bodyMedium?.copyWith(color: c.ink);
    return InkWell(
      borderRadius: BorderRadius.circular(PfRadius.sm),
      onTap: () => onAlertTap(alert),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: PfSpace.xs),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: alert.body.isEmpty
                            ? alert.title
                            : '${alert.title}: ',
                        style: body?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(text: alert.body, style: body),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: PfSpace.xs),
            ExcludeSemantics(
              child: Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: c.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
