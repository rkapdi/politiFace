import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/feedback/pf_feedback.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../shared/widgets/card_avatar.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../domain/round_state.dart';

/// Cards phase of the daily round. Renders the current ungraded card as a
/// flash card on a panel with a flip-to-answer interaction, then the grade
/// buttons. Advances via [DailyRoundController.gradeCard].
///
/// Mirrors the free-explore SessionScreen card view so the gesture
/// vocabulary (tap to reveal, grade button row) is the same across the two
/// flows. The two sides of the card are told apart by a label ("Know
/// this?" and "Answer"), and each grade by a word, an icon and its shape,
/// never by colour.
class RoundCardsPhase extends ConsumerStatefulWidget {
  const RoundCardsPhase({required this.state, super.key});
  final DailyRoundState state;

  @override
  ConsumerState<RoundCardsPhase> createState() => _RoundCardsPhaseState();
}

class _RoundCardsPhaseState extends ConsumerState<RoundCardsPhase> {
  /// Which card the user has tapped to reveal. Stored by cardId (not a
  /// bool) so that when the parent rebuilds with the next card the
  /// computed `_revealed` flips back to false automatically — no manual
  /// reset, no race with the controller's setState.
  String? _revealedCardId;

  int get _index =>
      widget.state.nextUngradedCard ?? widget.state.cards.length - 1;
  RoundCard get _card => widget.state.cards[_index];
  bool get _revealed => _revealedCardId == _card.cardId;

  void _reveal() {
    if (_revealed) return;
    ref.read(feedbackProvider).play(PfMoment.cardFlip);
    setState(() => _revealedCardId = _card.cardId);
  }

  Future<void> _grade(int grade) async {
    // "Again" (grade 0) is the one grade that changes what happens next,
    // so it gets a firmer pulse, the same as in a flashcard session.
    if (grade == 0) {
      PfHaptics.medium();
    } else {
      PfHaptics.tap();
    }
    final idx = _index;
    await ref.read(dailyRoundControllerProvider.notifier).gradeCard(idx, grade);
  }

  Future<void> _gotIt() async {
    // Teach-first concept: a single acknowledge grades 'good' through the
    // normal pipeline (it's the card's first review, so FSRS schedules it).
    PfHaptics.tap();
    await ref.read(dailyRoundControllerProvider.notifier).gradeCard(_index, 2);
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.state.cards.length;
    final completed = widget.state.cards.where((c) => c.grade != null).length;
    final progress = total == 0 ? 0.0 : completed / total;
    final progressLabel = 'Card ${completed + 1} of $total';

    if (_card.teachFirst && _card.grade == null) {
      return _TeachCard(
        key: ValueKey('teach-${_card.cardId}'),
        card: _card,
        progressLabel: progressLabel,
        progress: progress,
        onGotIt: _gotIt,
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
            _RoundProgress(label: progressLabel, progress: progress),
            const SizedBox(height: PfSpace.lg),
            Expanded(
              child: GestureDetector(
                onTap: _reveal,
                behavior: HitTestBehavior.opaque,
                child: _FlipCard(
                  key: ValueKey(_card.cardId),
                  revealed: _revealed,
                  front: _CardFace(child: _CardFront(card: _card)),
                  back: _CardFace(child: _CardBack(card: _card)),
                ),
              ),
            ),
            const SizedBox(height: PfSpace.lg),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: _revealed
                  ? _GradeBar(onGrade: _grade)
                  : Align(
                      alignment: Alignment.bottomCenter,
                      child: PfButton(label: 'Reveal', onPressed: _reveal),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The thin progress bar and "Card 2 of 5" count above the card.
class _RoundProgress extends StatelessWidget {
  const _RoundProgress({required this.label, required this.progress});
  final String label;
  final double progress;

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
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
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

class _CardFront extends StatelessWidget {
  const _CardFront({required this.card});
  final RoundCard card;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const PfPill(label: 'Know this?', icon: Icons.help_outline_rounded),
        const SizedBox(height: PfSpace.xl),
        Text(
          card.prompt,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium,
        ),
        const SizedBox(height: PfSpace.xl),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.touch_app_outlined, size: 16, color: c.ink3),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Tap to reveal',
                style: theme.textTheme.bodySmall?.copyWith(color: c.ink3),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CardBack extends StatelessWidget {
  const _CardBack({required this.card});
  final RoundCard card;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final showAvatar = card.politicianName != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const PfPill(label: 'Answer', tone: PfTone.strong),
        const SizedBox(height: PfSpace.lg),
        if (showAvatar) ...[
          ResponsiveCardAvatar(
            name: card.politicianName!,
            photoUrl: card.photoUrl,
            factor: 0.26,
            minRadius: 64,
            maxRadius: 96,
          ),
          const SizedBox(height: PfSpace.lg),
        ],
        Text(
          card.prompt,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(color: c.ink2),
        ),
        const SizedBox(height: PfSpace.md),
        Container(
          height: 2,
          width: 40,
          decoration: BoxDecoration(
            color: c.lineStrong,
            borderRadius: BorderRadius.circular(1),
          ),
        ),
        const SizedBox(height: PfSpace.lg),
        Text(
          card.answer,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall,
        ),
      ],
    );
  }
}

/// 3D Y-axis flip between [front] and [back]. Same shape as the session
/// screen's flip card, copied (not extracted) so the session module's
/// public API does not widen for one consumer. Under Reduce Motion the
/// card swaps sides without turning.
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
        // begin = end on remount — prevents the flash-of-back-side bug the
        // session screen also fixed by keying the flip card.
        tween: Tween<double>(
          begin: revealed ? 1.0 : 0.0,
          end: revealed ? 1.0 : 0.0,
        ),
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
              ..setEntry(3, 2, 0.0015)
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

/// How a grade button is drawn. The shape carries the meaning alongside
/// the word and the icon: "Again" is hollow, "Hard" is a quiet fill, and
/// the two recalled grades are filled.
enum _GradeLook { hollow, quiet, filled }

/// The four grade buttons, shown once the answer is revealed. Grades run
/// 0 (Again) to 3 (Easy).
class _GradeBar extends StatelessWidget {
  const _GradeBar({required this.onGrade});
  final void Function(int grade) onGrade;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: _GradeButton(
              label: 'Again',
              icon: Icons.replay_rounded,
              look: _GradeLook.hollow,
              onPressed: () => onGrade(0),
            ),
          ),
          const SizedBox(width: PfSpace.sm),
          Expanded(
            child: _GradeButton(
              label: 'Hard',
              icon: Icons.hourglass_bottom_rounded,
              look: _GradeLook.quiet,
              onPressed: () => onGrade(1),
            ),
          ),
          const SizedBox(width: PfSpace.sm),
          Expanded(
            child: _GradeButton(
              label: 'Good',
              icon: Icons.check_rounded,
              look: _GradeLook.filled,
              onPressed: () => onGrade(2),
            ),
          ),
          const SizedBox(width: PfSpace.sm),
          Expanded(
            child: _GradeButton(
              label: 'Easy',
              icon: Icons.done_all_rounded,
              look: _GradeLook.filled,
              onPressed: () => onGrade(3),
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

/// First encounter with a concept card: a lesson presentation, not a quiz.
/// One button, "Got it", which grades 'good' and schedules the first FSRS
/// review. Recall encounters use the normal flip card instead.
class _TeachCard extends StatelessWidget {
  const _TeachCard({
    required this.card,
    required this.progressLabel,
    required this.progress,
    required this.onGotIt,
    super.key,
  });

  final RoundCard card;
  final String progressLabel;
  final double progress;
  final VoidCallback onGotIt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: PfSpace.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: PfSpace.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _RoundProgress(label: progressLabel, progress: progress),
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
                            card.prompt,
                            style: theme.textTheme.headlineMedium,
                          ),
                          const SizedBox(height: PfSpace.md),
                          Text(
                            card.body ?? card.answer,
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
              onPressed: onGotIt,
            ),
          ],
        ),
      ),
    );
  }
}
