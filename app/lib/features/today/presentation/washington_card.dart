// lib/features/today/presentation/washington_card.dart
//
// "Today in Washington" on Home: the lead story as one large, tappable
// card.
//
// Its picture is a building at sunrise drawn in code (washington_art.dart),
// never a photo of a person: it is on screen the moment the card is, and
// the lead card stays about what happened, not who did it.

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
import 'washington_art.dart';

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

/// Holds the card's place while the bundled story is read (a moment), with
/// the same picture and height as the card, so nothing jumps when it
/// arrives.
class _Placeholder extends StatelessWidget {
  const _Placeholder();

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(PfRadius.xl),
        child: ColoredBox(
          color: context.pf.accentSoft,
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Stack(
                children: [
                  WashingtonArt(kind: WashingtonKind.law),
                  Positioned(
                    top: 12,
                    left: 12,
                    child: _Chip('Today in Washington'),
                  ),
                ],
              ),
              SizedBox(height: 96),
            ],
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
    final more = lead.storiesToday - 1;
    final meta = '${s.step}, ${shortDay(s.day)}';
    final label = [
      'Today in Washington.',
      '${s.tag}.',
      '${s.title}.',
      '$meta.',
      if (more > 0) '$more more ${more == 1 ? 'story' : 'stories'} that day.',
      'Opens the story.',
    ].join(' ');

    final face = _Face(story: s, meta: meta, more: more);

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

/// The building at sunrise with the two chips over it, then the headline.
class _Face extends StatelessWidget {
  const _Face({required this.story, required this.meta, required this.more});

  final WashingtonStory story;
  final String meta;
  final int more;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return ColoredBox(
      color: c.accentSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            children: [
              WashingtonArt(kind: story.kind),
              Positioned(
                top: 12,
                left: 12,
                right: 12,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    const _Chip('Today in Washington'),
                    _Chip(story.tag),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
        ],
      ),
    );
  }
}
