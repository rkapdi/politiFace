// lib/features/today/presentation/breaking_card.dart
//
// "Breaking" on the Today screen: the newest thing that happened to a
// person in Washington (a confirmation, a withdrawn nomination, an
// impeachment vote), while it is still fresh. It sits above everything
// else on Today and takes no room when there is nothing to say.
//
// The event comes from the server: read off an official record (see
// supabase/functions/_shared/people.ts), or published by an editor at the
// breaking desk with a cited source. The headline is shown exactly as it
// arrived.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/haptics/pf_haptics.dart';
import '../../pulse/data/pulse_live_service.dart';
import '../../pulse/presentation/action_detail_screen.dart';
import '../../pulse/presentation/pulse_screen.dart' show pulseLiveProvider;
import '../../shared/widgets/pf/pf_kit.dart';

/// How long an event stays on Today.
const breakingWindow = Duration(hours: 48);

/// The event Today should lead with, or null: the newest one inside
/// [breakingWindow], preferring one the server marked major.
LivePersonEvent? pickBreaking(List<LivePersonEvent> events, DateTime now) {
  final fresh = <(DateTime, LivePersonEvent)>[];
  for (final e in events) {
    final at = DateTime.tryParse(e.publishedAt);
    if (at == null) continue;
    final age = now.difference(at);
    // A record dated slightly ahead of this phone's clock still counts.
    if (age > breakingWindow || age < const Duration(hours: -6)) continue;
    fresh.add((at, e));
  }
  if (fresh.isEmpty) return null;
  fresh.sort((a, b) {
    if (a.$2.major != b.$2.major) return a.$2.major ? -1 : 1;
    return b.$1.compareTo(a.$1);
  });
  return fresh.first.$2;
}

/// "12 minutes ago", "3 hours ago", "yesterday".
String agoLabel(DateTime then, DateTime now) {
  final age = now.difference(then);
  if (age.inMinutes < 2) return 'just now';
  if (age.inMinutes < 60) return '${age.inMinutes} minutes ago';
  if (age.inHours < 2) return '1 hour ago';
  if (age.inHours < 24) return '${age.inHours} hours ago';
  return age.inHours < 48 ? 'yesterday' : '${age.inDays} days ago';
}

final breakingEventProvider =
    FutureProvider.autoDispose<LivePersonEvent?>((ref) async {
  try {
    final live = await ref.watch(pulseLiveProvider.future);
    return pickBreaking(live.people, DateTime.now());
  } catch (_) {
    return null; // offline: nothing breaking to show
  }
});

class BreakingCard extends ConsumerWidget {
  const BreakingCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = ref.watch(breakingEventProvider).valueOrNull;
    if (event == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: PfSpace.md),
      child: BreakingEventCard(event: event, now: DateTime.now()),
    );
  }
}

class BreakingEventCard extends StatelessWidget {
  const BreakingEventCard({required this.event, required this.now, super.key});

  final LivePersonEvent event;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final at = DateTime.tryParse(event.publishedAt);
    final meta = [
      personEventLabel(event.kind),
      if (at != null) agoLabel(at, now),
    ].join(', ');

    return Semantics(
      button: true,
      label: 'Breaking. ${event.title} $meta. Opens the details.',
      child: PfPanel(
        // The one dark card on a light page (and the one light card on a
        // dark page): it is told apart by more than colour, since it also
        // says "Breaking" in words.
        color: c.strong,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        onTap: () {
          PfHaptics.select();
          context.push(
            '/pulse/action',
            extra: ActionDetailArgs(
              title: event.title,
              url: event.url,
              kind: event.kind,
              date: event.publishedAt,
              detail: event.detail,
            ),
          );
        },
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const PfPill(
                    label: 'Breaking',
                    icon: Icons.bolt_rounded,
                    tone: PfTone.accent,
                  ),
                  const SizedBox(width: PfSpace.sm),
                  Expanded(
                    child: Text(
                      meta,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: c.onStrong,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: PfSpace.md),
              Text(
                event.title,
                style: theme.textTheme.titleLarge?.copyWith(color: c.onStrong),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
