// lib/app/tab_scroll_to_top.dart
//
// Tapping the tab you are already on takes its page back to the top, the
// way iOS tab bars do.
//
// The tab bar (ShellScaffold) calls [TabReselect.fire]; each tab's root
// screen is wrapped in [TabScrollToTop] in the router. The wrapper scrolls
// the route's primary scroll view, which is the one a screen gets when it
// builds a vertical ListView or SingleChildScrollView without a controller
// of its own. A tab root that needs its own ScrollController has to listen
// to [TabReselect.listenable] itself.

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The signal that the showing tab was tapped again.
abstract final class TabReselect {
  static final _signal = ValueNotifier<(int tab, int count)>((-1, 0));

  /// Changes every time a tab is tapped while it is already showing. The
  /// first field is the tab's index.
  static ValueListenable<(int tab, int count)> get listenable => _signal;

  static void fire(int tab) => _signal.value = (tab, _signal.value.$2 + 1);
}

/// Scrolls [child]'s primary scroll view to the top when tab [tab] is
/// tapped while it is showing.
class TabScrollToTop extends StatefulWidget {
  const TabScrollToTop({required this.tab, required this.child, super.key});

  final int tab;
  final Widget child;

  @override
  State<TabScrollToTop> createState() => _TabScrollToTopState();
}

class _TabScrollToTopState extends State<TabScrollToTop> {
  @override
  void initState() {
    super.initState();
    TabReselect.listenable.addListener(_onReselect);
  }

  @override
  void dispose() {
    TabReselect.listenable.removeListener(_onReselect);
    super.dispose();
  }

  void _onReselect() {
    if (!mounted || TabReselect.listenable.value.$1 != widget.tab) return;
    final controller = PrimaryScrollController.maybeOf(context);
    if (controller == null || !controller.hasClients) return;
    final still = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (still) {
      controller.jumpTo(0);
    } else {
      controller.animateTo(
        0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
