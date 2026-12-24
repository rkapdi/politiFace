// Off switches: the founders can pause live sessions or Duel for everyone
// from the admin console, without an app update.
//
// On is the default. A switch only turns something off when the server
// clearly says so; a phone with no signal keeps the last answer it got.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../../app/providers.dart';
import '../../features/shared/widgets/pf/pf_kit.dart';
import '../sync/supabase_config.dart';

enum AppSwitch {
  live('live', 'Live session', 'Live sessions are paused'),
  duel('duel', 'Duel', 'Duel is paused');

  const AppSwitch(this.key, this.title, this.pausedMessage);

  /// The key in the server's app_switches table.
  final String key;
  final String title;
  final String pausedMessage;
}

/// Asks the server which switches are off. Null in a build with no server.
final switchesOffLoaderProvider = Provider<Future<Set<String>> Function()?>(
  (ref) => SupabaseConfig.isConfigured
      ? () async {
          final rows = await Supabase.instance.client
              .from('app_switches')
              .select('key')
              .eq('enabled', false);
          return {for (final r in rows) r['key'] as String};
        }
      : null,
);

/// The switches that are off. Asked at launch and each time the app comes
/// back to the front.
final switchesOffProvider =
    NotifierProvider<SwitchesOff, Set<AppSwitch>>(SwitchesOff.new);

class SwitchesOff extends Notifier<Set<AppSwitch>> {
  static const metaKey = 'switches.off';

  @override
  Set<AppSwitch> build() {
    final load = ref.watch(switchesOffLoaderProvider);
    if (load == null) return const {};
    final lifecycle = AppLifecycleListener(
      onResume: () => unawaited(refresh()),
    );
    ref.onDispose(lifecycle.dispose);
    unawaited(_start());
    return const {};
  }

  Future<void> _start() async {
    try {
      final saved = await ref.read(databaseProvider).metaDao.get(metaKey);
      if (saved != null) _set(saved.split(',').toSet());
    } catch (_) {
      // Nothing saved is the same as everything on.
    }
    await refresh();
  }

  Future<void> refresh() async {
    final load = ref.read(switchesOffLoaderProvider);
    if (load == null) return;
    try {
      final off = await load().timeout(const Duration(seconds: 10));
      _set(off);
      await ref.read(databaseProvider).metaDao.set(metaKey, off.join(','));
    } catch (_) {
      // Offline or a server fault: keep the last answer.
    }
  }

  void _set(Set<String> keys) => state = {
        for (final s in AppSwitch.values)
          if (keys.contains(s.key)) s,
      };
}

/// Opens [child] unless [feature] is off. Decided once, on the way in, so a
/// switch never closes a match or a session someone is in the middle of.
class SwitchGate extends ConsumerStatefulWidget {
  const SwitchGate({required this.feature, required this.child, super.key});

  final AppSwitch feature;
  final Widget child;

  @override
  ConsumerState<SwitchGate> createState() => _SwitchGateState();
}

class _SwitchGateState extends ConsumerState<SwitchGate> {
  late final bool _off = ref.read(switchesOffProvider).contains(widget.feature);

  @override
  Widget build(BuildContext context) {
    if (!_off) return widget.child;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.feature.title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(PfSpace.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.feature.pausedMessage,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: PfSpace.md),
              Text(
                'We are fixing a problem. Practice still works, and your '
                'progress is safe.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge
                    ?.copyWith(color: context.pf.ink2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
