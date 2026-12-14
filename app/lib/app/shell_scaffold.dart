import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/audio/sound_service.dart';
import '../core/haptics/pf_haptics.dart';
import 'tab_scroll_to_top.dart';
import 'theme/pf_tokens.dart';

/// Shell widget that hosts the four tabs (Today, Prep, Learn, Class) with a persistent
/// bottom NavigationBar. Routes outside [StatefulShellRoute] (session,
/// summary, node detail, settings, onboarding) render without this chrome.
class ShellScaffold extends ConsumerStatefulWidget {
  const ShellScaffold({required this.navigationShell, super.key});
  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<ShellScaffold> createState() => _ShellScaffoldState();
}

class _ShellScaffoldState extends ConsumerState<ShellScaffold> {
  @override
  void initState() {
    super.initState();
    // Warm up the sound pools post-frame so the first real play has zero
    // load hit. Reading soundEnabledProvider pulls the persisted preference
    // into the service's cached flag. Both are fire-and-forget and no-op
    // safely when audio is unavailable (e.g. widget tests).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(soundEnabledProvider);
      unawaited(ref.read(soundServiceProvider).init());
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: widget.navigationShell,
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: context.pf.line)),
          ),
          child: NavigationBar(
            selectedIndex: widget.navigationShell.currentIndex,
            onDestinationSelected: (i) {
              PfHaptics.select();
              final same = i == widget.navigationShell.currentIndex;
              widget.navigationShell.goBranch(
                i,
                // Tapping the tab you are already on returns the branch to
                // its first screen and scrolls that screen to the top, as
                // iOS tab bars do.
                initialLocation: same,
              );
              if (same) TabReselect.fire(i);
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.wb_sunny_outlined),
                selectedIcon: Icon(Icons.wb_sunny_rounded),
                label: 'Today',
              ),
              NavigationDestination(
                icon: Icon(Icons.fact_check_outlined),
                selectedIcon: Icon(Icons.fact_check_rounded),
                label: 'Prep',
              ),
              NavigationDestination(
                icon: Icon(Icons.menu_book_outlined),
                selectedIcon: Icon(Icons.menu_book_rounded),
                label: 'Learn',
              ),
              NavigationDestination(
                icon: Icon(Icons.groups_outlined),
                selectedIcon: Icon(Icons.groups_rounded),
                label: 'Class',
              ),
            ],
          ),
        ),
      );
}
