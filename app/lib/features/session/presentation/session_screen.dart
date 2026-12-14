import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../profile/data/profile_service.dart';
import '../../shared/widgets/card_avatar.dart';
import '../../shared/widgets/mastery_stars.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/state_views.dart';
import '../application/session_controller.dart';
import '../domain/fsrs_algorithm.dart';
import '../domain/mastery.dart';
import '../domain/session_queue.dart';
import 'floating_xp.dart';

class SessionScreen extends ConsumerWidget {
  const SessionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<AsyncValue<SessionState>>(sessionControllerProvider,
        (prev, next) {
      final wasComplete = prev?.value?.isComplete ?? false;
      final isComplete = next.value?.isComplete ?? false;
      if (!wasComplete && isComplete) {
        // The summary screen marks the moment when it appears
        // (PfMoment.complete), so nothing fires here.
        context.go('/summary');
      }
    });

    final async = ref.watch(sessionControllerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Session'),
        leading: IconButton(
          tooltip: 'Close session',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => context.go('/'),
        ),
      ),
      body: async.when(
        loading: () => const AppLoadingView(label: 'Loading session…'),
        error: (e, _) => AppErrorView(
          title: 'Failed to load session',
          message: '$e',
          onRetry: () => ref.invalidate(sessionControllerProvider),
        ),
        data: (s) {
          if (s.currentCard == null && s.completed == 0) {
            return AppEmptyView(
              icon: Icons.check_circle_outline,
              title: 'No cards due',
              body: 'Come back tomorrow, your streak resets at midnight.',
              action: PfButton(
                label: 'Home',
                expand: false,
                onPressed: () => context.go('/'),
              ),
            );
          }
          if (s.currentCard == null) {
            return const AppLoadingView();
          }
          return _CardView(
            state: s,
            onGrade: (g) => ref
                .read(sessionControllerProvider.notifier)
                .handleGrade(g),
          );
        },
      ),
    );
  }
}

class _CardView extends ConsumerStatefulWidget {
  const _CardView({required this.state, required this.onGrade});
  final SessionState state;
  final void Function(FSRSGrade) onGrade;

  @override
  ConsumerState<_CardView> createState() => _CardViewState();
}

class _CardViewState extends ConsumerState<_CardView> {
  int _floaterSeq = 0;
  int _floaterAmount = 0;

  void _triggerGrade(FSRSGrade grade) {
    setState(() {
      _floaterSeq++;
      _floaterAmount = ProfileService.xpForGrade(grade);
    });
    if (grade == FSRSGrade.again) {
      PfHaptics.medium();
    } else {
      PfHaptics.tap();
    }
    widget.onGrade(grade);
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.state.currentCard!;
    final theme = Theme.of(context);
    final progress = widget.state.totalPlanned == 0
        ? 0.0
        : widget.state.completed / widget.state.totalPlanned;
    final revealed = ref.watch(cardRevealedProvider);
    final count = '${widget.state.completed} of ${widget.state.totalPlanned}';

    if (card.teachFirst) {
      return SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: PfSpace.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: PfSpace.page),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SessionProgress(count: count, progress: progress),
              const SizedBox(height: PfSpace.lg),
              Expanded(
                // Top-aligned so a short concept is a short panel; a long
                // one fills the space and scrolls inside it.
                child: Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: double.infinity,
                    child: PfPanel(
                      padding: EdgeInsets.zero,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(PfSpace.xl),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const PfPill(
                              label: 'New concept',
                              icon: Icons.lightbulb_outline_rounded,
                            ),
                            const SizedBox(height: PfSpace.lg),
                            Text(
                              card.politicianName,
                              style: theme.textTheme.headlineMedium,
                            ),
                            const SizedBox(height: PfSpace.md),
                            Text(
                              card.body ?? card.title,
                              style: theme.textTheme.bodyLarge
                                  ?.copyWith(height: 1.55),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: PfSpace.lg),
              PfButton(
                label: 'Got it',
                icon: Icons.check_rounded,
                onPressed: () => _triggerGrade(FSRSGrade.good),
              ),
            ],
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: PfSpace.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: PfSpace.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SessionProgress(
              count: count,
              progress: progress,
              isNew: card.phase == CardPhase.newCard,
            ),
            const SizedBox(height: PfSpace.lg),
            Expanded(
              child: GestureDetector(
                onTap: () {
                  if (!revealed) {
                    PfHaptics.tap();
                    ref.read(cardRevealedProvider.notifier).state = true;
                  }
                },
                behavior: HitTestBehavior.opaque,
                // Key by card id so the TweenAnimationBuilder inside resets
                // when the card changes — otherwise it animates back from
                // 1.0 → 0.0 and briefly flashes the next card's answer.
                child: _FlipCard(
                  key: ValueKey(card.cardId),
                  revealed: revealed,
                  front: _CardFace(child: _Question(card: card)),
                  back: _CardFace(child: _Answer(card: card)),
                ),
              ),
            ),
            const SizedBox(height: PfSpace.lg),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Stack(
                alignment: Alignment.bottomCenter,
                clipBehavior: Clip.none,
                children: [
                  if (revealed)
                    _GradeBar(onGrade: _triggerGrade)
                  else
                    PfButton(
                      label: 'Reveal',
                      onPressed: () {
                        PfHaptics.tap();
                        ref.read(cardRevealedProvider.notifier).state = true;
                      },
                    ),
                  if (_floaterSeq > 0)
                    Positioned(
                      top: -8,
                      child: FloatingXp(
                        key: ValueKey('xp-floater-$_floaterSeq'),
                        amount: _floaterAmount,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The thin progress bar, the "3 of 10" count, and a "New" pill for a card
/// that has not been reviewed before.
class _SessionProgress extends StatelessWidget {
  const _SessionProgress({
    required this.count,
    required this.progress,
    this.isNew = false,
  });
  final String count;
  final double progress;
  final bool isNew;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: ExcludeSemantics(
              child: PfProgressBar(
                value: progress.clamp(0.0, 1.0),
                height: 8,
                onPanel: false,
              ),
            ),
          ),
          const SizedBox(width: PfSpace.md),
          Text(
            count,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (isNew) ...[
            const SizedBox(width: PfSpace.sm),
            const PfPill(label: 'New', onPanel: false),
          ],
        ],
      );
}

/// One side of the flash card: a panel that fills the space it is given,
/// with its content centred, and scrolls when the text is larger than the
/// card.
class _CardFace extends StatelessWidget {
  const _CardFace({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => PfPanel(
        padding: EdgeInsets.zero,
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.all(PfSpace.xl),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: math.max(0, box.maxWidth - PfSpace.xl * 2),
                minHeight: math.max(0, box.maxHeight - PfSpace.xl * 2),
              ),
              child: Center(child: child),
            ),
          ),
        ),
      );
}

/// 3D Y-axis flip between [front] and [back]. Driven by [revealed]; uses
/// TweenAnimationBuilder so we don't need an AnimationController. Under
/// Reduce Motion the card swaps sides without turning.
class _FlipCard extends StatelessWidget {
  const _FlipCard({
    required this.revealed,
    required this.front,
    required this.back,
    super.key,
  });

  final bool revealed;
  final Widget front;
  final Widget back;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: revealed ? 1.0 : 0.0),
        duration: MediaQuery.of(context).disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 480),
        curve: Curves.easeInOutCubic,
        builder: (context, value, _) {
          final showingFront = value < 0.5;
          final angle = value * math.pi;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0015) // perspective
              ..rotateY(angle),
            child: showingFront
                ? front
                : Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()..rotateY(math.pi),
                    child: back,
                  ),
          );
        },
      );
}

/// The "Tap to reveal" hint at the foot of a card's question side.
class _RevealHint extends StatelessWidget {
  const _RevealHint();

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.touch_app_outlined, size: 16, color: c.ink3),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            'Tap to reveal',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: c.ink3),
          ),
        ),
      ],
    );
  }
}

class _Question extends StatelessWidget {
  const _Question({required this.card});
  final SessionCard card;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (card.isConcept) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const PfPill(label: 'Know this?', icon: Icons.help_outline_rounded),
          const SizedBox(height: PfSpace.xl),
          Text(
            card.recallPrompt ?? card.politicianName,
            style: theme.textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: PfSpace.xl),
          const _RevealHint(),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Avatar(card: card, radius: 72),
        const SizedBox(height: PfSpace.xl),
        Text(
          'Who is this?',
          style: theme.textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: PfSpace.md),
        const _RevealHint(),
      ],
    );
  }
}

class _Answer extends StatelessWidget {
  const _Answer({required this.card});
  final SessionCard card;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    // Continuous fill — moves on any review, not just bucket-tier crossings.
    // Stays in sync with the node bar's curve.
    final fill = cardStarFill(
      isNewCard: card.phase == CardPhase.newCard,
      stability: card.stability,
      reviewCount: card.reviewCount,
    );
    if (card.isConcept) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const PfPill(label: 'Answer', tone: PfTone.strong),
          const SizedBox(height: PfSpace.lg),
          Text(
            card.politicianName,
            style: theme.textTheme.titleMedium?.copyWith(color: c.ink2),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: PfSpace.lg),
          Text(
            card.body ?? card.title,
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: PfSpace.xl),
          MasteryStars(fillFraction: fill, size: 22, showLabel: true),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const PfPill(label: 'Answer', tone: PfTone.strong),
        const SizedBox(height: PfSpace.lg),
        _Avatar(card: card, radius: 56),
        const SizedBox(height: PfSpace.lg),
        Text(
          card.politicianName,
          style: theme.textTheme.headlineMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: PfSpace.sm),
        Text(
          card.title,
          style: theme.textTheme.titleMedium?.copyWith(color: c.ink2),
          textAlign: TextAlign.center,
        ),
        if (card.oneLiner != null) ...[
          const SizedBox(height: PfSpace.lg),
          Text(
            card.oneLiner!,
            style: theme.textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: PfSpace.xl),
        MasteryStars(fillFraction: fill, size: 22, showLabel: true),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.card, required this.radius});
  final SessionCard card;
  final double radius;

  @override
  Widget build(BuildContext context) => CardAvatar(
        name: card.politicianName,
        radius: radius,
        photoUrl: card.photoUrl,
        lqipBase64: card.lqipBase64,
      );
}

/// How a grade button is drawn. The shape carries the meaning alongside
/// the word and the icon: "Again" is hollow, "Hard" is a quiet fill, and
/// the two recalled grades are filled.
enum _GradeLook { hollow, quiet, filled }

/// The four grade buttons, shown once the answer is revealed.
class _GradeBar extends StatelessWidget {
  const _GradeBar({required this.onGrade});
  final void Function(FSRSGrade grade) onGrade;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: _GradeButton(
              label: 'Again',
              icon: Icons.replay_rounded,
              look: _GradeLook.hollow,
              onPressed: () => onGrade(FSRSGrade.again),
            ),
          ),
          const SizedBox(width: PfSpace.sm),
          Expanded(
            child: _GradeButton(
              label: 'Hard',
              icon: Icons.hourglass_bottom_rounded,
              look: _GradeLook.quiet,
              onPressed: () => onGrade(FSRSGrade.hard),
            ),
          ),
          const SizedBox(width: PfSpace.sm),
          Expanded(
            child: _GradeButton(
              label: 'Good',
              icon: Icons.check_rounded,
              look: _GradeLook.filled,
              onPressed: () => onGrade(FSRSGrade.good),
            ),
          ),
          const SizedBox(width: PfSpace.sm),
          Expanded(
            child: _GradeButton(
              label: 'Easy',
              icon: Icons.done_all_rounded,
              look: _GradeLook.filled,
              onPressed: () => onGrade(FSRSGrade.easy),
            ),
          ),
        ],
      );
}

/// One grade: an icon over a word on a rounded tile. It fires no haptic of
/// its own, because the grade handler chooses the pulse (a firmer one for
/// "Again").
class _GradeButton extends StatelessWidget {
  const _GradeButton({
    required this.label,
    required this.icon,
    required this.look,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final _GradeLook look;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final (bg, fg, side) = switch (look) {
      _GradeLook.hollow => (
          Colors.transparent,
          c.ink,
          BorderSide(color: c.ink, width: 2),
        ),
      _GradeLook.quiet => (c.control, c.ink, BorderSide.none),
      _GradeLook.filled => (
          c.passSoft,
          c.onPassSoft,
          BorderSide(color: c.pass, width: 1.5),
        ),
    };
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PfRadius.lg),
          side: side,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              child: ExcludeSemantics(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 20, color: fg),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontSize: 14,
                          color: fg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
