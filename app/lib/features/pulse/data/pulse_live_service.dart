// lib/features/pulse/data/pulse_live_service.dart
//
// The live layer over the bundled feed. Two sources, both optional:
//
//   1. Federal Register (keyless, public): executive orders signed in the
//      last ~60 days, fetched straight from the device. No API key, no
//      user data in the request.
//   2. The `pulse` Edge Function (when a backend is configured): fresh
//      congress.gov bills and laws, proxied server-side because the
//      congress.gov key cannot ship inside a public client.
//
// Both fail soft: offline or unconfigured, the feed falls back to the
// bundled content and says so.

import 'dart:convert';
import 'dart:io';

import '../../../core/sync/supabase_config.dart';
import '../domain/order_document.dart';

class LiveOrder {
  const LiveOrder({
    required this.number,
    required this.title,
    required this.president,
    required this.signingDate,
    required this.url,
  });

  final int number;
  final String title;
  final String president;
  final String signingDate;
  final String url;
}

class LiveBillAction {
  const LiveBillAction({
    required this.bill,
    required this.title,
    required this.actionDate,
    required this.action,
    required this.url,
    this.congress,
    this.sponsorId,
    this.sponsorName,
  });

  final String bill;
  final String title;
  final String actionDate;
  final String action;
  final String url;
  final int? congress;

  /// The sponsor's bioguide id and name, when the server sends them (it
  /// looks them up for bills that have moved, not for every bill).
  final String? sponsorId;
  final String? sponsorName;
}

/// Parses the `pulse` bills payload. Pure, so the shape contract with the
/// server is unit-testable without HTTP.
List<LiveBillAction> parseLiveBills(Map<String, dynamic> data) => [
      for (final b in data['bills'] as List? ?? const [])
        LiveBillAction(
          bill: b['bill'] as String? ?? '',
          title: (b['title'] as String? ?? '').trim(),
          actionDate: b['action_date'] as String? ?? '',
          action: (b['action'] as String? ?? '').trim(),
          url: b['url'] as String? ?? '',
          congress: b['congress'] as int?,
          sponsorId: _nonEmpty(b['sponsor_bioguide']),
          sponsorName: _nonEmpty(b['sponsor_name']),
        ),
    ];

String? _nonEmpty(Object? v) =>
    v is String && v.trim().isNotEmpty ? v.trim() : null;

/// A CRS bill summary served by the `pulse` Edge Function.
class LiveBillSummary {
  const LiveBillSummary({
    required this.text,
    required this.version,
    required this.date,
    required this.truncated,
  });

  final String text;
  final String version; // e.g. "Introduced in House"
  final String date; // ISO yyyy-mm-dd
  final bool truncated;
}

/// A White House presidential action from the fast lane (posted same-day
/// on whitehouse.gov; the Federal Register publishes days later).
class LiveWhAction {
  const LiveWhAction({
    required this.guid,
    required this.title,
    required this.url,
    required this.publishedAt,
    required this.kind,
  });

  final String guid;
  final String title;
  final String url;
  final String publishedAt; // ISO timestamp
  final String kind; // executive_order | proclamation | memorandum | ...

  String get kindLabel => switch (kind) {
        'executive_order' => 'EXECUTIVE ORDER',
        'proclamation' => 'PROCLAMATION',
        'memorandum' => 'MEMORANDUM',
        'nomination' => 'NOMINATION',
        _ => 'PRESIDENTIAL ACTION',
      };
}

/// Something that happened to a person in Washington: a nominee was
/// confirmed, rejected or withdrawn, or the House voted on an impeachment
/// resolution. Detected on the server from official records (see
/// supabase/functions/_shared/people.ts); the headline is already a full
/// sentence that says exactly what the record says.
class LivePersonEvent {
  const LivePersonEvent({
    required this.guid,
    required this.kind,
    required this.title,
    required this.url,
    required this.publishedAt,
    this.person = '',
    this.office = '',
    this.major = false,
    this.reported = false,
    this.detail,
  });

  final String guid;

  /// From an official record: confirmed | rejected | withdrawn | impeached
  /// | impeachment_tabled | impeachment_introduced.
  /// From the breaking desk: removed | resigned | appointed | died | other.
  final String kind;
  final String title;
  final String url;
  final String publishedAt; // ISO timestamp
  final String person;
  final String office;

  /// Whether the server judged it worth a notification.
  final bool major;

  /// True when an editor published it at the breaking desk. [url] is then
  /// the source the editor cited, not an official record.
  final bool reported;

  /// A sentence or two of context from the editor, when given.
  final String? detail;

  /// yyyy-mm-dd.
  String get day =>
      publishedAt.length >= 10 ? publishedAt.substring(0, 10) : publishedAt;
}

/// The short label for a people event or a nominations notice, in words.
String personEventLabel(String kind) => switch (kind) {
      'confirmed' => 'Confirmed',
      'rejected' => 'Rejected',
      'withdrawn' => 'Nomination withdrawn',
      'impeached' => 'Impeached',
      'impeachment_tabled' => 'Impeachment set aside',
      'impeachment_introduced' => 'Impeachment resolution',
      'nomination' => 'Nominated',
      'removed' => 'Removed from office',
      'resigned' => 'Resigned',
      'appointed' => 'Appointed',
      'died' => 'Died in office',
      'other' => 'Breaking',
      _ => 'People',
    };

/// True for the kinds an editor publishes at the breaking desk. These are
/// reports with a cited source, not entries read off an official record.
bool isDeskEventKind(String kind) =>
    const {'removed', 'resigned', 'appointed', 'died', 'other'}.contains(kind);

/// True for the kinds [personEventLabel] names: people events and the
/// White House's nominations notices.
bool isPersonEventKind(String kind) =>
    const {
      'confirmed',
      'rejected',
      'withdrawn',
      'impeached',
      'impeachment_tabled',
      'impeachment_introduced',
      'nomination',
    }.contains(kind) ||
    isDeskEventKind(kind);

/// Parses the `pulse?feed=people` payload. Pure, so the shape contract
/// with the server is unit-testable without HTTP. Anything without an id,
/// a headline or a kind this build knows is dropped.
List<LivePersonEvent> parsePeopleEvents(Map<String, dynamic> data) => [
      for (final e in data['people'] as List? ?? const [])
        if (e is Map &&
            (e['guid'] as String? ?? '').isNotEmpty &&
            (e['title'] as String? ?? '').trim().isNotEmpty &&
            isPersonEventKind(e['kind'] as String? ?? ''))
          LivePersonEvent(
            guid: e['guid'] as String,
            kind: e['kind'] as String,
            title: (e['title'] as String).trim(),
            url: e['url'] as String? ?? '',
            publishedAt: e['published_at'] as String? ?? '',
            person: e['person'] as String? ?? '',
            office: e['office'] as String? ?? '',
            major: e['major'] == true,
            reported:
                e['reported'] == true || isDeskEventKind(e['kind'] as String),
            detail: (e['detail'] as String?)?.trim().isEmpty ?? true
                ? null
                : (e['detail'] as String).trim(),
          ),
    ];

/// Parses the `pulse?feed=actions` payload. Pure, so the shape contract
/// with the server is unit-testable without HTTP.
List<LiveWhAction> parseWhActions(Map<String, dynamic> data) => [
      for (final a in data['actions'] as List? ?? const [])
        if ((a['title'] as String? ?? '').isNotEmpty)
          LiveWhAction(
            guid: a['guid'] as String? ?? a['url'] as String? ?? '',
            title: (a['title'] as String).trim(),
            url: a['url'] as String? ?? '',
            publishedAt: a['published_at'] as String? ?? '',
            kind: a['kind'] as String? ?? 'presidential_action',
          ),
    ];

/// True when a Federal Register order already covers this White House
/// action (the FR entry is richer: it carries the EO number), so the
/// feed should show only one of the two.
bool whActionCoveredByOrder(LiveWhAction action, Iterable<LiveOrder> orders) {
  String norm(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), '').trim();
  final a = norm(action.title);
  if (a.isEmpty) return false;
  return orders.any((o) {
    final b = norm(o.title);
    return b.isNotEmpty && (a.startsWith(b) || b.startsWith(a));
  });
}

class LivePulse {
  const LivePulse({
    required this.orders,
    required this.bills,
    this.actions = const [],
    this.people = const [],
  });

  final List<LiveOrder> orders;
  final List<LiveBillAction> bills;
  final List<LiveWhAction> actions;
  final List<LivePersonEvent> people;

  bool get isEmpty =>
      orders.isEmpty && bills.isEmpty && actions.isEmpty && people.isEmpty;
}

/// True when a congress.gov bill action means the bill was enacted.
/// Single source of truth for "is this a law": the Washington watch
/// notifier, the Pulse feed, and Atlas &gt; Recent laws must all agree, or a
/// "New law" notification points at an item filed under a different name.
bool isEnactedLaw(LiveBillAction b) =>
    b.action.toLowerCase().contains('became public law');

/// Routine procedural steps that say nothing about where a bill stands:
/// being introduced, being sent to a committee or subcommittee, calendar
/// placement, hearings, and chamber housekeeping. Matched against the
/// congress.gov action text, lower-cased.
final _routineBillAction = RegExp(
  '^introduced in '
  '|referred to '
  '|^sponsor introductory remarks'
  '|^placed on '
  '|hearings held'
  '|mark-up session held'
  '|^forwarded by subcommittee'
  '|^received in the '
  '|^held at the desk'
  '|^message on '
  '|^star print'
  '|^cloture motion .* presented'
  '|^motion to proceed',
);

/// True when a congress.gov bill action is worth telling someone about:
/// anything that is not a routine procedural step (see
/// [_routineBillAction]). Floor votes, committee reports, presidential
/// action and enactment all pass; a referral to committee does not.
///
/// This only decides what a notification counts. The Pulse feed still
/// lists every action, routine or not.
bool isMeaningfulBillAction(String action) {
  final text = action.trim().toLowerCase();
  if (text.isEmpty) return false;
  return !_routineBillAction.hasMatch(text);
}

/// Extracts the public-law number ("119-102") from an enacted bill's
/// action text, or null when the text carries none.
String? publicLawNumberOf(LiveBillAction b) =>
    RegExp(r'[Pp]ublic [Ll]aw(?:\s+No\.?)?\s+(\d+-\d+)')
        .firstMatch(b.action)
        ?.group(1);

class PulseLiveService {
  PulseLiveService({HttpClient? client}) : _client = client ?? HttpClient();

  final HttpClient _client;

  static const _userAgent = 'politiface-app (+https://politiface.app)';

  // The timeout wraps the whole request, not just `close()`: a black-holed
  // connection can hang on `getUrl` (connect) or on reading the response
  // body just as easily as on close, and either would otherwise make the
  // live path wait forever.
  Future<dynamic> _getJson(Uri uri, {Map<String, String>? headers}) =>
      _fetchJson(uri, headers).timeout(const Duration(seconds: 12));

  Future<dynamic> _fetchJson(Uri uri, Map<String, String>? headers) async {
    final request = await _client.getUrl(uri)
      ..headers.set(HttpHeaders.userAgentHeader, _userAgent);
    headers?.forEach(request.headers.set);
    final response = await request.close();
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}', uri: uri);
    }
    return json.decode(await response.transform(utf8.decoder).join());
  }

  Future<String> _fetchText(Uri uri, {String userAgent = _userAgent}) async {
    final request = await _client.getUrl(uri)
      ..headers.set(HttpHeaders.userAgentHeader, userAgent);
    final response = await request.close();
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}', uri: uri);
    }
    return response.transform(utf8.decoder).join();
  }

  /// The full text of an executive order, from the Federal Register page
  /// at [publicUrl]. Keyless and public; no user data in the request.
  /// Throws when the address is not a Federal Register document, when the
  /// request fails, or when the page holds no text.
  Future<OrderDocument> fetchOrderDocument(String publicUrl) async {
    final uri = orderTextUri(publicUrl);
    if (uri == null) {
      throw ArgumentError.value(publicUrl, 'publicUrl', 'not an order page');
    }
    final html = await _fetchText(uri).timeout(const Duration(seconds: 12));
    final doc = parseOrderHtml(html);
    if (doc.isEmpty) throw const FormatException('order text is empty');
    return doc;
  }

  /// The text of the official document at [publicUrl]: an executive order
  /// on the Federal Register, or a presidential action on whitehouse.gov.
  /// Both are public pages fetched without a key and without user data.
  /// Throws for any other address.
  Future<OrderDocument> fetchOfficialText(String publicUrl) async {
    if (orderTextUri(publicUrl) != null) return fetchOrderDocument(publicUrl);
    final uri = whiteHouseTextUri(publicUrl);
    if (uri == null) {
      throw ArgumentError.value(publicUrl, 'publicUrl', 'not a known page');
    }
    // A plain client name: the contact link in [_userAgent] is there
    // for the Federal Register's API and is not sent anywhere else.
    final html = await _fetchText(uri, userAgent: 'politiface-app')
        .timeout(const Duration(seconds: 15));
    final doc = parseWhiteHouseHtml(html);
    if (doc.isEmpty) throw const FormatException('action text is empty');
    return doc;
  }

  /// Executive orders signed since [since], newest first. Keyless.
  Future<List<LiveOrder>> fetchRecentOrders({DateTime? since}) async {
    final gte = (since ?? DateTime.now().subtract(const Duration(days: 60)))
        .toIso8601String()
        .substring(0, 10);
    final uri = Uri.parse(
      'https://www.federalregister.gov/api/v1/documents.json'
      '?conditions%5Btype%5D%5B%5D=PRESDOCU'
      '&conditions%5Bpresidential_document_type%5D%5B%5D=executive_order'
      '&conditions%5Bsigning_date%5D%5Bgte%5D=$gte'
      '&per_page=40&order=newest'
      '&fields%5B%5D=executive_order_number&fields%5B%5D=title'
      '&fields%5B%5D=signing_date&fields%5B%5D=president'
      '&fields%5B%5D=html_url',
    );
    final data = await _getJson(uri) as Map<String, dynamic>;
    return [
      for (final r in data['results'] as List? ?? const [])
        if (r['executive_order_number'] != null)
          LiveOrder(
            number: int.parse(r['executive_order_number'].toString()),
            title: (r['title'] as String? ?? '').trim(),
            president: ((r['president'] as Map?)?['name'] as String?) ?? '',
            signingDate: r['signing_date'] as String? ?? '',
            url: r['html_url'] as String? ?? '',
          ),
    ];
  }

  /// Fresh bill actions via the backend proxy. Returns empty when no
  /// backend is configured.
  Future<List<LiveBillAction>> fetchRecentBills() async {
    if (!SupabaseConfig.isConfigured) return const [];
    final uri = Uri.parse('${SupabaseConfig.url}/functions/v1/pulse');
    final data = await _getJson(
      uri,
      headers: {
        'apikey': SupabaseConfig.anonKey,
        'authorization': 'Bearer ${SupabaseConfig.anonKey}',
      },
    ) as Map<String, dynamic>;
    return parseLiveBills(data);
  }

  /// One bill's CRS summary via the backend proxy. Returns null when no
  /// backend is configured or congress.gov has no summary yet.
  Future<LiveBillSummary?> fetchBillSummary({
    required int congress,
    required String type,
    required String number,
  }) async {
    if (!SupabaseConfig.isConfigured) return null;
    final uri = Uri.parse(
      '${SupabaseConfig.url}/functions/v1/pulse'
      '?bill=$congress/${type.toLowerCase()}/$number',
    );
    final data = await _getJson(
      uri,
      headers: {
        'apikey': SupabaseConfig.anonKey,
        'authorization': 'Bearer ${SupabaseConfig.anonKey}',
      },
    ) as Map<String, dynamic>;
    final summary = data['summary'];
    if (summary is! Map) return null;
    final text = (summary['text'] as String? ?? '').trim();
    if (text.isEmpty) return null;
    return LiveBillSummary(
      text: text,
      version: summary['version'] as String? ?? '',
      date: summary['date'] as String? ?? '',
      truncated: summary['truncated'] == true,
    );
  }

  /// People events (confirmations, withdrawals, impeachment votes) via the
  /// backend. Returns empty when no backend is configured.
  Future<List<LivePersonEvent>> fetchPeopleEvents() async {
    if (!SupabaseConfig.isConfigured) return const [];
    final uri =
        Uri.parse('${SupabaseConfig.url}/functions/v1/pulse?feed=people');
    final data = await _getJson(
      uri,
      headers: {
        'apikey': SupabaseConfig.anonKey,
        'authorization': 'Bearer ${SupabaseConfig.anonKey}',
      },
    ) as Map<String, dynamic>;
    return parsePeopleEvents(data);
  }

  /// White House presidential actions via the backend fast lane (the
  /// push-washington poller refreshes it every ~15 minutes). Returns
  /// empty when no backend is configured.
  Future<List<LiveWhAction>> fetchPresidentialActions() async {
    if (!SupabaseConfig.isConfigured) return const [];
    final uri =
        Uri.parse('${SupabaseConfig.url}/functions/v1/pulse?feed=actions');
    final data = await _getJson(
      uri,
      headers: {
        'apikey': SupabaseConfig.anonKey,
        'authorization': 'Bearer ${SupabaseConfig.anonKey}',
      },
    ) as Map<String, dynamic>;
    return parseWhActions(data);
  }

  /// Everything live that is reachable right now. Sources fail
  /// independently: EOs can be live while bills ride the bundle. The four
  /// requests run at the same time, so the slowest one sets the wait, not
  /// the sum of all four.
  Future<LivePulse> fetch() async {
    Future<List<T>> orNone<T>(Future<List<T>> Function() get) async {
      try {
        return await get();
      } catch (_) {
        // Offline, blocked, no backend yet or an older server: the bundle
        // covers it.
        return <T>[];
      }
    }

    final ordersF = orNone(fetchRecentOrders);
    final billsF = orNone(fetchRecentBills);
    final actionsF = orNone(fetchPresidentialActions);
    final peopleF = orNone(fetchPeopleEvents);
    final orders = await ordersF;
    final bills = await billsF;
    final actions = await actionsF;
    final people = await peopleF;
    return LivePulse(
      orders: orders,
      bills: bills,
      actions: actions,
      people: people,
    );
  }
}
