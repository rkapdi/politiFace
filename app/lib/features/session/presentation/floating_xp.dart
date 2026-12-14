import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../shared/widgets/pf/pf_kit.dart';

/// A short-lived "+N XP" pill that floats up and fades out. Mount as a
/// Stack child positioned above the grade buttons. It sits on the strong
/// fill so it reads over whatever it drifts across.
class FloatingXp extends StatefulWidget {
  const FloatingXp({required this.amount, super.key});

  final int amount;

  @override
  State<FloatingXp> createState() => _FloatingXpState();
}

class _FloatingXpState extends State<FloatingXp> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: ShapeDecoration(
          color: c.strong,
          shape: const StadiumBorder(),
        ),
        child: Text(
          '+${widget.amount} XP',
          style: theme.textTheme.titleLarge?.copyWith(color: c.onStrong),
        ),
      )
          .animate()
          .fade(duration: 80.ms)
          .moveY(begin: 0, end: -80, duration: 700.ms, curve: Curves.easeOut)
          .then(delay: 0.ms)
          .fade(begin: 1, end: 0, duration: 300.ms),
    );
  }
}
