// lib/features/class_inbox/presentation/class_inbox_screen.dart
//
// Read-only class inbox: every message a professor has sent, grouped by
// class, newest class first, newest message first within a class. Reached
// from the class leaderboard's "Class messages" tile and from tapping the
// visible alert push the class-announce Edge Function sends (see
// NotificationService.onSelectRoute in main.dart, and the "route": "/class"
// field that push carries).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../application/class_inbox_providers.dart';
import '../data/class_inbox_api.dart';

class ClassInboxScreen extends ConsumerWidget {
  const ClassInboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authServiceProvider);
    ref.watch(authStateProvider);

    Widget body;
    if (auth == null) {
      body = const _CenteredNote(
        icon: Icons.wifi_off_rounded,
        text: 'Class messages are not available in this build.',
      );
    } else if (!auth.isSignedIn) {
      body = const _CenteredNote(
        icon: Icons.person_outline_rounded,
        text: 'Sign in and join a class to see messages from your '
            'professor here.',
      );
    } else {
      body = const ClassInboxBody();
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Class messages'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const BackButtonIcon(),
          onPressed: () => context.canPop() ? context.pop() : context.go('/'),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(classInboxProvider),
        child: body,
      ),
    );
  }
}

/// The signed-in inbox view: loading, error, empty, and data states over
/// [classInboxProvider]. Public (not the usual leading-underscore private
/// widget) so it can be pumped directly in widget tests without threading
/// a signed-in auth state through [ClassInboxScreen], mirroring
/// JoinCohortView in leaderboard_screen.dart.
class ClassInboxBody extends ConsumerWidget {
  const ClassInboxBody({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inbox = ref.watch(classInboxProvider);
    return inbox.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => const _CenteredNote(
        icon: Icons.wifi_off_rounded,
        text: 'Could not load your messages. Pull to retry.',
      ),
      data: (groups) => groups.isEmpty
          ? const _CenteredNote(
              icon: Icons.mail_outline_rounded,
              text: 'No messages yet. Your professor can send reminders '
                  'here.',
            )
          : _InboxList(groups: groups),
    );
  }
}

class _InboxList extends StatelessWidget {
  const _InboxList({required this.groups});

  final List<ClassInboxGroup> groups;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(
          PfSpace.page,
          PfSpace.sm,
          PfSpace.page,
          PfSpace.xxl,
        ),
        children: [
          for (final group in groups) ...[
            PfSectionTitle(
              group.term == null
                  ? group.className
                  : '${group.className} · ${group.term}',
            ),
            const SizedBox(height: PfSpace.md),
            for (final message in group.messages)
              _MessageTile(message: message),
            const SizedBox(height: PfSpace.lg),
          ],
        ],
      );
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({required this.message});

  final ClassAnnouncement message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: PfSpace.sm),
      child: PfPanel(
        padding: const EdgeInsets.all(PfSpace.lg),
        radius: PfRadius.lg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(message.body, style: theme.textTheme.bodyLarge),
            const SizedBox(height: PfSpace.sm),
            Text(
              formatRelativeTime(message.createdAt),
              style: theme.textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// A calm, centred note for the states with nothing to list. A ListView,
/// so pull-to-refresh still works on it.
class _CenteredNote extends StatelessWidget {
  const _CenteredNote({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return ListView(
      padding: const EdgeInsets.all(PfSpace.xxl),
      children: [
        const SizedBox(height: 48),
        Center(
          child: ExcludeSemantics(
            child: Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.accentSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 32, color: c.ink),
            ),
          ),
        ),
        const SizedBox(height: PfSpace.lg),
        Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(color: c.ink2),
        ),
      ],
    );
  }
}
