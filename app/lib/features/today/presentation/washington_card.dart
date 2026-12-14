// lib/features/today/presentation/washington_card.dart
//
// "Today in Washington" on the Today screen: the lead story as one large,
// tappable card.
//
// Three faces, chosen by what picture the app has for the story:
//   - a large official portrait fills the card, with the headline over a
//     dark band at the bottom of it;
//   - a small member portrait sits inset on a soft card;
//   - no portrait at all gets an icon for the kind of story.
//
// The headline over a photo is always light text on a near-black band, in
// both themes, so its contrast never depends on the photo.

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/haptics/pf_haptics.dart';
import '../../pulse/domain/order_document.dart';
import '../../pulse/presentation/action_detail_screen.dart';
import '../../pulse/presentation/bill_detail_screen.dart';
import '../../pulse/presentation/order_reader_screen.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../application/today_providers.dart';
import '../domain/washington_story.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Nov 14" from an ISO date; the raw text when it is not one.
String shortDay(String isoDay) {
  final d = DateTime.tryParse(isoDay);
  return d == null ? isoDay : '${_months[d.month - 1]} ${d.day}';
}

class WashingtonCard extends ConsumerWidget {
  const WashingtonCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(washingtonLeadProvider);
    if (async.isLoading && !async.hasValue) return const _Placeholder();
    final lead = async.valueOrNull;
    if (lead == null) return const SizedBox.shrink();
    return WashingtonStoryCard(lead: lead);
  }
}

/// Holds the card's place while the story loads, so the page does not
/// jump when it arrives.
class _Placeholder extends StatelessWidget {
  const _Placeholder();

  @override
  Widget build(BuildContext context) => PfPanel(
        color: context.pf.accentSoft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 140),
          child: Align(
            alignment: Alignment.topLeft,
            child: Text(
              'Today in Washington',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: context.pf.ink,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        ),
      );
}

class WashingtonStoryCard extends StatelessWidget {
  const WashingtonStoryCard({required this.lead, super.key});

  final WashingtonLead lead;

  void _open(BuildContext context) {
    PfHaptics.select();
    final s = lead.story;
    if (s.bill != null) {
      context.push(
        '/pulse/bill',
        extra: BillDetailArgs(
          bill: s.bill!,
          title: s.title,
          action: s.action ?? '',
          actionDate: s.day,
          url: s.url,
          congress: s.congress,
          originDetail: s.kind == WashingtonKind.law ? s.action : null,
        ),
      );
    } else if (s.orderNumber != null && orderTextUri(s.url) != null) {
      // An executive order opens in the app's own reader.
      context.push(
        '/pulse/order',
        extra: OrderReaderArgs(
          title: s.title,
          url: s.url,
          number: s.orderNumber,
          president: s.personName,
          signingDate: s.day,
          abstractText: s.abstractText,
        ),
      );
    } else if (s.actionKind != null && s.url.isNotEmpty) {
      context.push(
        '/pulse/action',
        extra: ActionDetailArgs(
          title: s.title,
          url: s.url,
          kind: s.actionKind!,
          date: s.date,
        ),
      );
    } else {
      context.push('/pulse');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = lead.story;
    final portrait = lead.portrait;
    final more = lead.storiesToday - 1;
    final meta = '${s.step}, ${shortDay(s.day)}';
    final label = [
      'Today in Washington.',
      '${s.tag}.',
      '${s.title}.',
      '$meta.',
      if (portrait != null && s.personName != null)
        'Pictured: ${s.personName}.',
      if (more > 0) '$more more ${more == 1 ? 'story' : 'stories'} that day.',
      'Opens the story.',
    ].join(' ');

    final face = portrait != null && portrait.large
        ? _PhotoFace(story: s, asset: portrait.asset, meta: meta, more: more)
        : _PlainFace(story: s, asset: portrait?.asset, meta: meta, more: more);

    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PfRadius.xl),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _open(context),
          child: ExcludeSemantics(child: face),
        ),
      ),
    );
  }
}

/// The small label that sits on a card: words on a solid fill.
class _Chip extends StatelessWidget {
  const _Chip(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: ShapeDecoration(color: c.panel, shape: const StadiumBorder()),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: c.ink,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

/// A large portrait fills the card; the headline sits on a dark band over
/// the bottom of it.
class _PhotoFace extends StatelessWidget {
  const _PhotoFace({
    required this.story,
    required this.asset,
    required this.meta,
    required this.more,
  });

  final WashingtonStory story;
  final String asset;
  final String meta;
  final int more;

  // Fixed in both themes: light text on a near-black band.
  static final _band = PfColors.dark.canvas;
  static final _onBand = PfColors.dark.ink;

  /// Height of the photo, and of the fade at the bottom of it.
  static const double _photoHeight = 208;
  static const double _fade = 40;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
      children: [
        // The same portrait, blurred and darkened, fills the card so the
        // sharp copy can sit at a size that keeps the whole face in view.
        Positioned.fill(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: Image.asset(
              asset,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              errorBuilder: (_, __, ___) => ColoredBox(color: _band),
            ),
          ),
        ),
        Positioned.fill(child: ColoredBox(color: _band.withOpacity(0.35))),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: _photoHeight,
          child: FractionallySizedBox(
            widthFactor: 0.62,
            // Soft left and right edges, so the portrait melts into the
            // blurred copy behind it.
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => const LinearGradient(
                colors: [
                  Color(0x00000000),
                  Color(0xFF000000),
                  Color(0xFF000000),
                  Color(0x00000000),
                ],
                stops: [0, 0.1, 0.9, 1],
              ).createShader(rect),
              child: Image.asset(
                asset,
                fit: BoxFit.fitWidth,
                alignment: Alignment.topCenter,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: _photoHeight - _fade,
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const _Chip('Today in Washington'),
                      const Spacer(),
                      _Chip(story.tag),
                    ],
                  ),
                ),
              ),
            ),
            // The band fades in, then is solid behind every line of text.
            Container(
              height: _fade,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [_band.withOpacity(0), _band],
                ),
              ),
            ),
            Container(
              color: _band,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    story.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style:
                        theme.textTheme.titleLarge?.copyWith(color: _onBand),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    more > 0 ? '$meta, and $more more' : meta,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: _onBand,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// No large portrait: a soft card with a small portrait or an icon.
class _PlainFace extends StatelessWidget {
  const _PlainFace({
    required this.story,
    required this.asset,
    required this.meta,
    required this.more,
  });

  final WashingtonStory story;
  final String? asset;
  final String meta;
  final int more;

  IconData get _icon => switch (story.kind) {
        WashingtonKind.law => Icons.gavel_rounded,
        WashingtonKind.executive => Icons.account_balance_rounded,
        WashingtonKind.bill => Icons.description_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final icon = Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(color: c.panel, shape: BoxShape.circle),
      child: Icon(_icon, size: 26, color: c.ink),
    );
    return ColoredBox(
      color: c.accentSoft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      const _Chip('Today in Washington'),
                      _Chip(story.tag),
                    ],
                  ),
                ),
                const SizedBox(width: PfSpace.md),
                if (asset == null)
                  icon
                else
                  ClipRRect(
                    borderRadius: BorderRadius.circular(PfRadius.md),
                    child: Image.asset(
                      asset!,
                      width: 76,
                      height: 92,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => icon,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: PfSpace.md),
            Text(
              story.title,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              more > 0 ? '$meta, and $more more' : meta,
              style: theme.textTheme.labelMedium?.copyWith(color: c.ink),
            ),
          ],
        ),
      ),
    );
  }
}
