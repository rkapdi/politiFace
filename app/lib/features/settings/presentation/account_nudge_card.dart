// lib/features/settings/presentation/account_nudge_card.dart
//
// One dismissible nudge toward the optional account, shown on the session
// summary screen. Never a wall: it renders only on backend-configured
// builds, only while signed out, and disappears forever once dismissed
// (AppMeta 'nudge.account_dismissed'). Signing in stays optional everywhere.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import 'account_section.dart';

/// Whether the nudge should render: configured build + signed out + never
/// dismissed. Auth changes flip it off live (it watches authStateProvider).
final accountNudgeVisibleProvider =
    FutureProvider.autoDispose<bool>((ref) async {
  final auth = ref.watch(authServiceProvider);
  if (auth == null) return false;
  ref.watch(authStateProvider);
  if (auth.isSignedIn) return false;
  final dismissed = await ref
      .watch(databaseProvider)
      .metaDao
      .get(AccountNudgeCard.dismissedMetaKey);
  return dismissed == null;
});

class AccountNudgeCard extends ConsumerWidget {
  const AccountNudgeCard({super.key});

  static const dismissedMetaKey = 'nudge.account_dismissed';

  Future<void> _dismiss(WidgetRef ref) async {
    await ref.read(databaseProvider).metaDao.set(dismissedMetaKey, '1');
    ref.invalidate(accountNudgeVisibleProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = ref.watch(accountNudgeVisibleProvider).valueOrNull ?? false;
    if (!visible) return const SizedBox.shrink();

    final theme = Theme.of(context);
    return PfPanel(
      padding: const EdgeInsets.all(PfSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Keep your progress', style: theme.textTheme.titleMedium),
          const SizedBox(height: PfSpace.xs),
          Text(
            'Sign in to save your streak and cards across devices.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: context.pf.ink2,
            ),
          ),
          const SizedBox(height: PfSpace.md),
          // Quiet on purpose: the summary screen keeps its own primary
          // action. A Wrap, so the pair stacks at large text sizes.
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: PfSpace.sm,
            runSpacing: PfSpace.sm,
            children: [
              TextButton(
                onPressed: () {
                  PfHaptics.tap();
                  _dismiss(ref);
                },
                child: const Text('Not now'),
              ),
              PfButton(
                label: 'Sign in',
                kind: PfButtonKind.quiet,
                expand: false,
                onPressed: () => showAccountSignInSheet(context, ref),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
