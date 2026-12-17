// lib/features/pulse/presentation/order_reader_screen.dart
//
// The in-app reader for official documents: an executive order from the
// Federal Register, or a proclamation, memorandum or other presidential
// action from the White House. The full text is set in the app's own
// type, so nobody has to leave for a website to read it.
//
// [OfficialTextReader] is the shared screen. [OrderReaderScreen] is its
// executive-order face; ActionDetailScreen (action_detail_screen.dart) is
// its White House face.
//
// The text is the official one, shown word for word (see
// domain/order_document.dart). The reader adds only structure: section
// headings stand out, lettered items are indented, and civic terms can be
// tapped for their definition. Above it sits "In short", a digest taken
// from the document itself (domain/order_digest.dart). When the text
// cannot be loaded the screen says so, shows the bundled abstract if there
// is one, and offers the official page instead.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/haptics/pf_haptics.dart';
import '../../../core/reports/content_report.dart';
import '../../atlas/data/atlas_reference_loader.dart';
import '../../shared/widgets/card_avatar.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/report_problem_button.dart';
import '../../today/application/today_providers.dart';
import '../data/pulse_live_service.dart';
import '../domain/order_digest.dart';
import '../domain/order_document.dart';
import 'vocab_rich_text.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Oct 22, 2026" from an ISO date; the raw text when it is not one.
String _readableDay(String iso) {
  final day = iso.length >= 10 ? iso.substring(0, 10) : iso;
  final d = DateTime.tryParse(day);
  return d == null ? day : '${_months[d.month - 1]} ${d.day}, ${d.year}';
}

class OrderReaderArgs {
  const OrderReaderArgs({
    required this.title,
    required this.url,
    this.number,
    this.president,
    this.signingDate = '',
    this.abstractText,
  });

  final String title;

  /// The order's public Federal Register page.
  final String url;
  final int? number;
  final String? president;

  /// ISO yyyy-mm-dd.
  final String signingDate;

  /// A short official summary, when the bundled content has one. Shown
  /// while the full text loads and when it cannot be loaded.
  final String? abstractText;
}

/// Fetches a document's full text from its public page. A provider so a
/// test can stand in for the network, and so a document read once stays
/// loaded for the session.
final officialTextProvider = FutureProvider.family<OrderDocument, String>(
  (ref, publicUrl) => PulseLiveService().fetchOfficialText(publicUrl),
);

class OrderReaderScreen extends StatelessWidget {
  const OrderReaderScreen({required this.args, super.key});

  final OrderReaderArgs args;

  @override
  Widget build(BuildContext context) {
    final president = args.president;
    return OfficialTextReader(
      screenTitle: 'Executive order',
      pillLabel: args.number == null
          ? 'Executive order'
          : 'Executive Order ${args.number}',
      title: args.title,
      url: args.url,
      byline: [
        if (president != null && president.isNotEmpty) 'Signed by $president',
        if (args.signingDate.isNotEmpty) _readableDay(args.signingDate),
      ].join(', '),
      portraitName: president,
      abstractText: args.abstractText,
      reportTarget: ContentReportTarget(
        type: ReportContentType.executiveOrder,
        id: args.number?.toString() ?? args.url,
        surface: 'order_reader',
        version: args.signingDate.isEmpty ? null : args.signingDate,
      ),
      sourceNote: 'Source: Federal Register. This is the official text, '
          'word for word.',
    );
  }
}

/// The reader itself: what the document is, an "In short" digest, the
/// full text, and where it came from.
class OfficialTextReader extends ConsumerWidget {
  const OfficialTextReader({
    required this.screenTitle,
    required this.pillLabel,
    required this.title,
    required this.url,
    required this.sourceNote,
    this.byline = '',
    this.portraitName,
    this.abstractText,
    this.reportTarget,
    super.key,
  });

  /// The app bar title: the kind of document.
  final String screenTitle;

  /// The pill above the title ("Executive Order 14438", "Proclamation").
  final String pillLabel;
  final String title;

  /// The document's public page, which is also where its text comes from.
  final String url;

  /// One quiet line under the title: who signed it and when.
  final String byline;

  /// Whose portrait to show beside the byline, when the app has one.
  final String? portraitName;
  final String? abstractText;

  /// Where the text comes from, in a sentence.
  final String sourceNote;

  /// What the "Report a problem" flag reports. No flag when null.
  final ContentReportTarget? reportTarget;

  void _openOfficial() {
    final uri = Uri.tryParse(url);
    if (uri == null || url.isEmpty) return;
    launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = context.pf;
    final readable = hasReadableText(url);
    final doc = readable ? ref.watch(officialTextProvider(url)) : null;
    final terms =
        ref.watch(atlasReferenceProvider).valueOrNull?.terms ?? const [];
    final name = portraitName;
    final portrait = name == null || name.isEmpty
        ? null
        : ref.watch(portraitIndexProvider).valueOrNull?.officialFor(name);

    return Scaffold(
      appBar: AppBar(
        title: Text(screenTitle),
        actions: [
          if (url.isNotEmpty)
            IconButton(
              tooltip: 'Open the official page',
              icon: const Icon(Icons.open_in_new_rounded, size: 20),
              onPressed: () {
                PfHaptics.tap();
                _openOfficial();
              },
            ),
          if (reportTarget case final target?)
            ReportProblemButton(target: target),
          const SizedBox(width: PfSpace.sm),
        ],
      ),
      body: SelectionArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            PfSpace.page,
            PfSpace.sm,
            PfSpace.page,
            PfSpace.xxl,
          ),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: PfPill(
                label: pillLabel,
                icon: Icons.account_balance_rounded,
                onPanel: false,
              ),
            ),
            const SizedBox(height: PfSpace.md),
            Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.headlineMedium),
            ),
            if (byline.isNotEmpty) ...[
              const SizedBox(height: PfSpace.md),
              Row(
                children: [
                  if (portrait != null && name != null) ...[
                    CardAvatar(name: name, radius: 18, photoUrl: portrait),
                    const SizedBox(width: PfSpace.sm),
                  ],
                  Expanded(
                    child: Text(
                      byline,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: c.ink2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: PfSpace.xl),
            if (doc == null)
              _Unavailable(
                abstractText: abstractText,
                onRetry: null,
                onOpenOfficial: url.isEmpty ? null : _openOfficial,
              )
            else
              ...doc.when(
                loading: () => [_Waiting(abstractText: abstractText)],
                error: (_, __) => [
                  _Unavailable(
                    abstractText: abstractText,
                    onRetry: () => ref.invalidate(officialTextProvider(url)),
                    onOpenOfficial: _openOfficial,
                  ),
                ],
                data: (d) => [
                  _InShort(digest: digestOf(d)),
                  const SizedBox(height: PfSpace.md),
                  _FullText(document: d, terms: terms),
                ],
              ),
            const SizedBox(height: PfSpace.lg),
            Text(sourceNote, style: theme.textTheme.labelSmall),
          ],
        ),
      ),
    );
  }
}

/// "In short": the gist, taken from the document's own words.
class _InShort extends StatelessWidget {
  const _InShort({required this.digest});

  final OrderDigest digest;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final label = theme.textTheme.labelMedium?.copyWith(
      color: c.ink,
      fontWeight: FontWeight.w700,
    );
    final text = theme.textTheme.bodyMedium?.copyWith(height: 1.5);
    final minutes = digest.minutes;
    final sections = digest.sections;
    final nominations = digest.nominations;
    final withdrawals = digest.withdrawals;
    final length = [
      '$minutes minute read',
      if (sections > 0) '$sections ${sections == 1 ? 'section' : 'sections'}',
      if (nominations > 0)
        '$nominations ${nominations == 1 ? 'nomination' : 'nominations'}',
      if (withdrawals > 0)
        '$withdrawals ${withdrawals == 1 ? 'withdrawal' : 'withdrawals'}',
    ].join(', ');
    final quote = digest.inItsOwnWords;
    final moreNominees = nominations - digest.nominees.length;

    // Nothing in the text states its point: say how long it is and leave
    // it at that, rather than show a summary card with no summary in it.
    if (!digest.hasGist) return Text(length, style: label);

    Widget points(List<String> items) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(top: PfSpace.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8, right: 10),
                        child: Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: c.ink,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                    Expanded(child: Text(item, style: text)),
                  ],
                ),
              ),
          ],
        );

    return PfPanel(
      color: c.accentSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('In short', style: theme.textTheme.titleLarge),
                ),
              ),
              Text(length, style: label),
            ],
          ),
          if (quote != null) ...[
            const SizedBox(height: PfSpace.md),
            Text('In its own words', style: label),
            const SizedBox(height: PfSpace.xs),
            Text('\u201C$quote\u201D', style: text),
          ],
          if (digest.covers.isNotEmpty) ...[
            const SizedBox(height: PfSpace.md),
            Text('What it covers', style: label),
            points(digest.covers),
          ],
          if (digest.orders.isNotEmpty) ...[
            const SizedBox(height: PfSpace.md),
            Text('What it orders', style: label),
            points(digest.orders),
          ],
          if (digest.directs.isNotEmpty) ...[
            const SizedBox(height: PfSpace.md),
            Text('Who it gives tasks to', style: label),
            const SizedBox(height: PfSpace.xs),
            Text(_sentenceList(digest.directs), style: text),
          ],
          if (digest.nominees.isNotEmpty) ...[
            const SizedBox(height: PfSpace.md),
            Text('Who it nominates', style: label),
            points(digest.nominees),
            if (moreNominees > 0) ...[
              const SizedBox(height: PfSpace.xs),
              Text('And $moreNominees more in the full text.', style: text),
            ],
          ],
          const SizedBox(height: PfSpace.md),
          Text(
            'Taken from the document itself, not rewritten. The full text '
            'is below.',
            style: theme.textTheme.labelSmall?.copyWith(color: c.ink),
          ),
        ],
      ),
    );
  }
}

/// "The a, the b and the c", starting with a capital.
String _sentenceList(List<String> items) {
  final joined = items.length == 1
      ? items.first
      : '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';
  return '${joined[0].toUpperCase()}${joined.substring(1)}.';
}

/// The order itself, on one long card.
class _FullText extends StatelessWidget {
  const _FullText({required this.document, required this.terms});

  final OrderDocument document;
  final List<CivicTerm> terms;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    // A reading size: a little larger and looser than body text elsewhere.
    final body = theme.textTheme.bodyLarge?.copyWith(
      fontSize: 17,
      height: 1.6,
      fontWeight: FontWeight.w400,
    );
    final children = <Widget>[];
    for (final (i, block) in document.blocks.indexed) {
      switch (block.kind) {
        case OrderBlockKind.heading:
          children.add(
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : PfSpace.xl),
              // Each block is its own stop for a screen reader, so a long
              // order is read a paragraph at a time.
              child: Semantics(
                header: true,
                container: true,
                child: Text(block.text, style: theme.textTheme.titleLarge),
              ),
            ),
          );
        case OrderBlockKind.paragraph:
          children.add(
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : PfSpace.md),
              child: Semantics(
                container: true,
                child: VocabRichText(
                  text: block.text,
                  terms: terms,
                  style: body,
                ),
              ),
            ),
          );
        case OrderBlockKind.item:
          children.add(
            Padding(
              padding: EdgeInsets.only(
                top: i == 0 ? 0 : PfSpace.md,
                left: PfSpace.lg,
              ),
              child: Semantics(
                container: true,
                child: VocabRichText(
                  text: block.text,
                  terms: terms,
                  style: body,
                ),
              ),
            ),
          );
      }
    }
    final signedLine = document.signedLine;
    if (signedLine != null) {
      children
        ..add(const SizedBox(height: PfSpace.xl))
        ..add(Divider(color: c.line))
        ..add(const SizedBox(height: PfSpace.md))
        ..add(
          Semantics(
            container: true,
            child: Text(
              signedLine,
              style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
            ),
          ),
        );
    }
    return PfPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _Abstract extends StatelessWidget {
  const _Abstract(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PfEyebrow('In short'),
        const SizedBox(height: PfSpace.xs),
        Text(
          text,
          style: theme.textTheme.bodyLarge?.copyWith(height: 1.55),
        ),
      ],
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.abstractText});

  final String? abstractText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return PfPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (abstractText != null && abstractText!.isNotEmpty) ...[
            _Abstract(abstractText!),
            const SizedBox(height: PfSpace.lg),
          ],
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: c.ink3,
                  ),
                ),
                const SizedBox(width: PfSpace.md),
                Expanded(
                  child: Text(
                    'Loading the full text',
                    style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({
    required this.abstractText,
    required this.onRetry,
    required this.onOpenOfficial,
  });

  final String? abstractText;

  /// Null when there is nothing to retry (the app has no text source for
  /// this document's address).
  final VoidCallback? onRetry;
  final VoidCallback? onOpenOfficial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return PfPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (abstractText != null && abstractText!.isNotEmpty) ...[
            _Abstract(abstractText!),
            const SizedBox(height: PfSpace.lg),
            Divider(color: c.line),
            const SizedBox(height: PfSpace.lg),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Icon(Icons.cloud_off_rounded, size: 20, color: c.ink),
              ),
              const SizedBox(width: PfSpace.md),
              Expanded(
                child: Text(
                  onRetry == null
                      ? 'The full text is not available in the app for this '
                          'one. You can read it on the official page.'
                      : 'The full text could not be loaded. Check your '
                          'connection and try again, or read it on the '
                          'official page.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: PfSpace.lg),
          if (onRetry != null) ...[
            PfButton(
              label: 'Try again',
              icon: Icons.refresh_rounded,
              onPressed: onRetry,
            ),
            const SizedBox(height: PfSpace.sm),
          ],
          if (onOpenOfficial != null)
            PfButton(
              label: 'Open the official page',
              kind: onRetry == null
                  ? PfButtonKind.primary
                  : PfButtonKind.outline,
              trailingIcon: Icons.open_in_new_rounded,
              onPressed: onOpenOfficial,
            ),
        ],
      ),
    );
  }
}
