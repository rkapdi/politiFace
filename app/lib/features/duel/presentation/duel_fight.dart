// lib/features/duel/presentation/duel_fight.dart
//
// The fight screen: Standing bars and clock on top, the stage, then the
// question and its answers. It draws what the controller says and sends
// taps back; it holds no rules.
//
// Reduce Motion removes every lunge, shake and burst and leaves the words
// and numbers. VoiceOver skips the stage: the controller says out loud what
// happens there. No state is shown by colour alone.

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../app/theme/pf_tokens.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../application/duel_controller.dart';
import '../domain/duel_match.dart';
import '../domain/duel_question.dart';
import '../domain/duel_rules.dart';
import 'duel_art.dart';

/// The size a phone-shaped fight stretches to on a wide screen.
const _maxWidth = 560.0;

class DuelFight extends StatefulWidget {
  const DuelFight({
    required this.duel,
    required this.onLeave,
    required this.onSecondsLeft,
    super.key,
  });

  final DuelController duel;
  final VoidCallback onLeave;

  /// Reports the clock every frame while it runs, for the last-seconds
  /// ticks. Null when no clock is running.
  final ValueChanged<double?> onSecondsLeft;

  @override
  State<DuelFight> createState() => _DuelFightState();
}

class _DuelFightState extends State<DuelFight> {
  final _room = _StageRoom();

  DuelController get duel => widget.duel;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: duel,
        builder: (context, _) {
          final paused = duel.isPaused;
          return ColoredBox(
            color: DuelColors.ground,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ExcludeSemantics(
                  excluding: paused,
                  child: SafeArea(
                    child: LayoutBuilder(
                      builder: _layout,
                    ),
                  ),
                ),
                _Banner(duel: duel),
                if (paused) _Paused(duel: duel, onLeave: widget.onLeave),
              ],
            ),
          );
        },
      );

  Widget _layout(BuildContext context, BoxConstraints box) {
    final hud = _Hud(duel: duel, onSecondsLeft: widget.onSecondsLeft);
    final stage = _Stage(duel: duel);
    // Sideways: the stage beside the question, answers in two columns, so
    // nothing has to be scrolled to against the clock.
    if (box.maxWidth > box.maxHeight && box.maxHeight < 560) {
      return Column(
        children: [
          hud,
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 2, child: stage),
                Expanded(flex: 5, child: _QuestionArea(duel: duel, wide: true)),
              ],
            ),
          ),
        ],
      );
    }
    _room.forCard(duel.match.round, duel.card?.id);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: Column(
          children: [
            hud,
            Expanded(
              child: CustomMultiChildLayout(
                delegate: _FightLayout(_room),
                children: [
                  LayoutId(id: _Slot.stage, child: stage),
                  LayoutId(
                    id: _Slot.question,
                    child: _QuestionArea(duel: duel),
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

enum _Slot { stage, question }

/// The stage height for the card on screen. Chosen once per card, so the
/// fighters do not shift when the answer is marked.
class _StageRoom {
  String? _card;
  double? height;

  void forCard(int round, String? id) {
    // Between cards the stage keeps the size it had.
    if (id == null) return;
    final card = '$round $id';
    if (card == _card) return;
    _card = card;
    height = null;
  }
}

/// The question takes the height it needs; the stage gets the rest, within
/// limits. Only a question that still does not fit scrolls.
class _FightLayout extends MultiChildLayoutDelegate {
  _FightLayout(this.room);

  final _StageRoom room;

  static const _min = 104.0;
  static const _max = 230.0;

  @override
  void performLayout(Size size) {
    final fixed = room.height;
    // Capped by the phone's height too, so a short card after a long one
    // does not make the stage jump.
    final most = (size.height * 0.27).clamp(_min, _max).toDouble();
    final question = layoutChild(
      _Slot.question,
      BoxConstraints(
        minWidth: size.width,
        maxWidth: size.width,
        maxHeight: max(0, size.height - (fixed ?? _min)),
      ),
    );
    final stage =
        fixed ?? (size.height - question.height).clamp(_min, most).toDouble();
    if (question.height > 0) room.height = stage;
    layoutChild(
      _Slot.stage,
      BoxConstraints.tight(Size(size.width, min(stage, size.height))),
    );
    positionChild(_Slot.stage, Offset.zero);
    positionChild(_Slot.question, Offset(0, stage));
  }

  @override
  bool shouldRelayout(_FightLayout oldDelegate) => true;
}

// ---- Top bar ----

class _Hud extends StatelessWidget {
  const _Hud({required this.duel, required this.onSecondsLeft});

  final DuelController duel;
  final ValueChanged<double?> onSecondsLeft;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 12, 6),
          child: Row(
            children: [
              IconButton(
                onPressed: duel.pause,
                tooltip: 'Pause',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 48),
                icon: const Icon(Icons.pause_rounded, color: DuelColors.cream),
              ),
              Expanded(child: _Side(duel: duel, side: DuelSide.you)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: _Clock(duel: duel, onSecondsLeft: onSecondsLeft),
              ),
              Expanded(child: _Side(duel: duel, side: DuelSide.quill)),
            ],
          ),
        ),
      );
}

class _Side extends StatelessWidget {
  const _Side({required this.duel, required this.side});

  final DuelController duel;
  final DuelSide side;

  @override
  Widget build(BuildContext context) {
    final yours = side == DuelSide.you;
    final standing = (yours ? duel.you : duel.quill).standing;
    final wins = duel.match.wins(side);
    final name = Text(
      yours ? 'You' : 'Quill',
      style: duelLabel(14, weight: FontWeight.w800),
    );
    final number = Text('$standing', style: duelDisplay(20));
    final rounds = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < DuelRules.roundsToWin; i++)
          Icon(
            i < wins ? Icons.star_rounded : Icons.star_border_rounded,
            size: 16,
            color: i < wins ? DuelColors.gold : DuelColors.muted,
          ),
      ],
    );
    final tag = yours ? null : const _Tag('BOT');
    return Semantics(
      container: true,
      label: '${yours ? 'You' : 'Quill, practice bot'}: Standing $standing, '
          '$wins ${wins == 1 ? 'round' : 'rounds'} won',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment:
            yours ? CrossAxisAlignment.start : CrossAxisAlignment.end,
        children: [
          _spread(
            [
              Row(
                mainAxisSize: MainAxisSize.min,
                children:
                    yours ? [name] : [tag!, const SizedBox(width: 5), name],
              ),
              rounds,
            ],
            flip: !yours,
          ),
          const SizedBox(height: 4),
          DuelStandingBar(side: side, standing: standing),
          const SizedBox(height: 2),
          _spread(
            [
              Text('Standing', style: duelLabel(11, color: DuelColors.muted)),
              number,
            ],
            flip: !yours,
          ),
        ],
      ),
    );
  }

  static Widget _spread(List<Widget> children, {required bool flip}) =>
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: flip ? Alignment.centerRight : Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, w)
                in (flip ? children.reversed : children).indexed) ...[
              if (i > 0) const SizedBox(width: 10),
              w,
            ],
          ],
        ),
      );
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: DuelColors.quill,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(text, style: duelLabel(10, color: DuelColors.ink)),
      );
}

class _Clock extends StatefulWidget {
  const _Clock({required this.duel, required this.onSecondsLeft});

  final DuelController duel;
  final ValueChanged<double?> onSecondsLeft;

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((_) => _tick());

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_Clock old) {
    super.didUpdateWidget(old);
    _sync();
  }

  /// Ticks only while a clock is running, so a paused or finished fight
  /// costs no frames.
  void _sync() {
    final run = widget.duel.clockRunning && !widget.duel.isPaused;
    if (run && !_ticker.isActive) {
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
      widget.onSecondsLeft(null);
    }
  }

  void _tick() {
    final left = widget.duel.clockLeft;
    widget.onSecondsLeft(left == null ? null : left.inMilliseconds / 1000);
    setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duel = widget.duel;
    final left = duel.clockLeft;
    final total = duel.clock;
    final share = left == null || total == null
        ? 1.0
        : left.inMicroseconds / total.inMicroseconds;
    final seconds = left == null ? null : (left.inMilliseconds / 1000).ceil();
    final low = duel.clockRunning && (seconds ?? 99) <= 3;
    return Semantics(
      label: duel.pace == DuelPace.untimed ? 'No clock' : 'Clock',
      value: seconds == null ? null : '$seconds seconds left',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: 58,
        child: CustomPaint(
          painter: _RingPainter(share: share, low: low),
          child: Center(
            child: seconds == null
                // The endless sign means "no clock", so a timed duel shows
                // a clock at rest between questions instead.
                ? Icon(
                    duel.pace == DuelPace.untimed
                        ? Icons.all_inclusive_rounded
                        : Icons.timer_outlined,
                    color: DuelColors.cream,
                  )
                : Text(
                    '$seconds',
                    style: duelDisplay(
                      22,
                      color: low ? DuelColors.gold : DuelColors.cream,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.share, required this.low});

  final double share;
  final bool low;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(low ? 4 : 3);
    Paint arc(Color c) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = low ? 7 : 5
      ..strokeCap = StrokeCap.round
      ..color = c;
    canvas
      ..drawArc(rect, 0, 2 * pi, false, arc(DuelColors.line))
      ..drawArc(
        rect,
        -pi / 2,
        2 * pi * share,
        false,
        arc(low ? DuelColors.gold : DuelColors.cream),
      );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.share != share || oldDelegate.low != low;
}

// ---- Stage ----

class _Stage extends StatefulWidget {
  const _Stage({required this.duel});

  final DuelController duel;

  @override
  State<_Stage> createState() => _StageState();
}

class _StageState extends State<_Stage> with SingleTickerProviderStateMixin {
  /// One beat: the swing lands at [_impact], the same moment as in the
  /// sound.
  static const _length = Duration(milliseconds: 700);
  static const _impact = 180 / 700;

  late final _anim = AnimationController(vsync: this, duration: _length);
  late int _seen = widget.duel.beatNumber;

  @override
  void didUpdateWidget(_Stage old) {
    super.didUpdateWidget(old);
    if (widget.duel.beatNumber == _seen) return;
    _seen = widget.duel.beatNumber;
    _anim.forward(from: 0);
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duel = widget.duel;
    final still = MediaQuery.disableAnimationsOf(context);
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: AnimatedBuilder(
              animation: _anim,
              builder: (context, _) => CustomPaint(
                painter: const DuelStagePainter(),
                child: LayoutBuilder(
                  builder: (context, box) => _fighters(box.biggest, still),
                ),
              ),
            ),
          ),
          Positioned(
            left: 8,
            bottom: 6,
            child: _GavelOrb(duel: duel, side: DuelSide.you),
          ),
          Positioned(
            right: 8,
            bottom: 6,
            child: _GavelOrb(duel: duel, side: DuelSide.quill),
          ),
        ],
      ),
    );
  }

  Widget _fighters(Size size, bool still) {
    final duel = widget.duel;
    final beat = duel.beat;
    final t = _anim.value;
    final h = [
      size.height * (size.height < 150 ? 0.6 : 0.66),
      size.width * 0.44,
      130.0,
    ].reduce(min);
    final w = h * 124 / 136;
    final gap = min(size.width * 0.36, 150);
    final floor = size.height * (1 - DuelStagePainter.floorAt) - h * 0.06;

    // 0 at rest, 1 at the moment of impact, back to 0.
    final swing = t <= 0 || t >= 1
        ? 0.0
        : t < _impact
            ? Curves.easeIn.transform(t / _impact)
            : 1 - Curves.easeOut.transform((t - _impact) / (1 - _impact));
    final landed = t >= _impact;

    Widget fighter(DuelSide side) {
      final toward = side == DuelSide.you ? 1.0 : -1.0;
      var dx = 0.0;
      var tilt = 0.0;
      var pose = DuelPose.guard;
      if (beat is DuelHit) {
        if (beat.side == side) {
          dx = toward * swing * (gap - w * 0.55);
          if (beat.floors && landed) pose = DuelPose.cheer;
        } else {
          if (landed) dx = -toward * swing * 16;
          if (beat.floors && landed) pose = DuelPose.down;
        }
      } else if (beat is DuelMiss && beat.side == side) {
        tilt = -toward * swing * 0.22;
      }
      if (still) {
        dx = 0;
        tilt = 0;
      }
      return Positioned(
        bottom: floor,
        left: size.width / 2 +
            (side == DuelSide.you ? -1 : 1) * gap / 2 -
            w / 2 +
            dx,
        child: Transform.rotate(
          angle: tilt,
          alignment: Alignment.bottomCenter,
          child: DuelFighter(side: side, pose: pose, size: w),
        ),
      );
    }

    // Whoever is swinging is drawn in front.
    final front = beat is DuelHit ? beat.side : DuelSide.you;
    return Stack(
      children: [
        fighter(front.other),
        fighter(front),
        if (beat is DuelHit && landed && !still && t < 0.62)
          Positioned(
            bottom: floor + h * 0.3,
            left: size.width / 2 +
                (beat.side == DuelSide.you ? 1 : -1) * gap * 0.3 -
                h * 0.17,
            child: CustomPaint(
              size: Size.square(h * 0.34),
              painter: const DuelBurst(color: DuelColors.cream, points: 9),
            ),
          ),
        if (beat != null && (still || landed)) _callout(beat, size.height),
        if (duel.phase == DuelPhase.question && duel.solo != DuelSide.you)
          Align(
            alignment: const Alignment(0.72, -0.92),
            child: _Chip(
              duel.quillLocked ? 'Quill is locked in' : 'Quill is thinking',
              fill: duel.quillLocked ? DuelColors.quill : DuelColors.cream,
            ),
          ),
        if (duel.you.chain >= 2)
          Align(
            alignment: const Alignment(-0.94, -0.92),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.2,
              child: Text(
                'x${duel.you.chain} chain',
                style: duelDisplay(
                  17,
                  color:
                      duel.you.chain >= 3 ? DuelColors.gold : DuelColors.cream,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _callout(DuelBeat beat, double height) {
    final (big, small) = switch (beat) {
      DuelHit(byGavel: true) => ('-${beat.damage}', 'Gavel lands'),
      DuelHit() => ('-${beat.damage}', beat.grade.label),
      DuelMiss(kind: DuelMissKind.outOfTime) => (null, 'Out of time'),
      DuelMiss(kind: DuelMissKind.chainBroken) => (null, 'Chain broken'),
      DuelMiss(kind: DuelMissKind.gavelMissed) => (null, 'Gavel missed'),
      DuelMiss() => (null, 'Stumble'),
    };
    // Over whoever it happened to.
    final target = beat is DuelHit ? beat.side.other : beat.side;
    final low = height < 150;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: Align(
        alignment: Alignment(
          target == DuelSide.you ? -0.4 : 0.4,
          low ? -0.98 : -0.6,
        ),
        child: low
            // One chip above the fighters: there is no room for more.
            ? _Chip(
                big == null ? small : '$big  $small',
                fill: DuelColors.of(beat.side),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (big != null)
                    Text(big, style: duelDisplay(34, color: DuelColors.gold)),
                  _Chip(small, fill: DuelColors.of(beat.side)),
                ],
              ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, {required this.fill});

  final String text;
  final Color fill;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(PfRadius.pill),
            border: Border.all(color: DuelColors.ink, width: 2),
          ),
          child: Text(text, style: duelLabel(12, color: DuelColors.ink)),
        ),
      );
}

/// A Gavel meter. Yours is a button once it is full.
class _GavelOrb extends StatelessWidget {
  const _GavelOrb({required this.duel, required this.side});

  final DuelController duel;
  final DuelSide side;

  @override
  Widget build(BuildContext context) {
    final yours = side == DuelSide.you;
    final value = (yours ? duel.you : duel.quill).gavel;
    final armed = duel.match.gavelArmed(side);
    final ready = yours && duel.canDropGavel;
    final size = yours ? 56.0 : 44.0;
    final lit = ready || armed;
    final orb = SizedBox.square(
      dimension: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: lit ? DuelColors.gold : DuelColors.ground,
            ),
          ),
          CircularProgressIndicator(
            value: value / DuelRules.gavelFull,
            strokeWidth: 5,
            color: yours ? DuelColors.gold : DuelColors.quill,
            backgroundColor: DuelColors.line,
          ),
          Icon(
            Icons.gavel_rounded,
            size: size * 0.44,
            color: lit ? DuelColors.ink : DuelColors.cream,
          ),
        ],
      ),
    );
    if (!yours) return ExcludeSemantics(child: orb);
    return Semantics(
      button: true,
      enabled: ready,
      label: ready
          ? 'Drop the Gavel'
          : armed
              ? 'Gavel set'
              : 'Gavel $value percent full',
      excludeSemantics: true,
      onTap: ready ? duel.dropGavel : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: ready ? duel.dropGavel : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (lit)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _Chip(armed ? 'Set' : 'Tap!', fill: DuelColors.gold),
              ),
            orb,
          ],
        ),
      ),
    );
  }
}

// ---- Question and answers ----

class _QuestionArea extends StatefulWidget {
  const _QuestionArea({required this.duel, this.wide = false});

  final DuelController duel;
  final bool wide;

  @override
  State<_QuestionArea> createState() => _QuestionAreaState();
}

class _QuestionAreaState extends State<_QuestionArea> {
  final _right = GlobalKey();
  bool _revealed = false;
  bool _waiting = false;

  DuelController get duel => widget.duel;

  @override
  void didUpdateWidget(_QuestionArea old) {
    super.didUpdateWidget(old);
    final revealed = duel.phase == DuelPhase.reveal;
    // Again when Next appears, which takes room from the answers.
    if ((revealed && !_revealed) || (duel.waitingForNext && !_waiting)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showRight());
    }
    _revealed = revealed;
    _waiting = duel.waitingForNext;
  }

  /// If the right answer is out of view (a long card, large text), brings
  /// it in.
  void _showRight() {
    final tile = _right.currentContext;
    if (!mounted || tile == null) return;
    final still = MediaQuery.disableAnimationsOf(context);
    for (final policy in [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      Scrollable.ensureVisible(
        tile,
        duration: Duration(milliseconds: still ? 0 : 200),
        alignmentPolicy: policy,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = duel.card;
    final live =
        duel.phase == DuelPhase.question || duel.phase == DuelPhase.reveal;
    if (card == null || !live) return const SizedBox.shrink();
    final question = SingleChildScrollView(
      key: ValueKey('${duel.match.round}-${card.id}-${duel.label}'),
      padding: widget.wide
          ? const EdgeInsets.fromLTRB(12, 6, 12, 4)
          : const EdgeInsets.fromLTRB(12, 10, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Card(duel: duel, card: card, compact: widget.wide),
          SizedBox(height: widget.wide ? 6 : 10),
          _answers(
            card,
            columns: card.optionPhotos != null
                ? (widget.wide ? 4 : 2)
                : (widget.wide ? 2 : 1),
          ),
        ],
      ),
    );
    // Next stays outside what scrolls: below the fold it looks as if the
    // duel froze.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(child: question),
        if (duel.waitingForNext)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: DuelButton(
              label: 'Next',
              onPressed: () {
                PfHaptics.tap();
                duel.next();
              },
            ),
          ),
      ],
    );
  }

  Widget _answers(DuelQuestion card, {required int columns}) => Column(
        children: [
          for (var row = 0; row < card.options.length; row += columns)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = row; i < row + columns; i++) ...[
                    if (i > row) const SizedBox(width: 8),
                    Expanded(
                      child: i < card.options.length
                          ? KeyedSubtree(
                              key: i == card.answerIndex ? _right : null,
                              child: _Answer(
                                duel: duel,
                                card: card,
                                index: i,
                                compact: widget.wide,
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
        ],
      );
}

class _Card extends StatelessWidget {
  const _Card({
    required this.duel,
    required this.card,
    required this.compact,
  });

  final DuelController duel;
  final DuelQuestion card;

  /// Sideways, where height is scarce.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final photo = card.photo;
    final stem = Text(
      card.stem,
      style: duelLabel(
        compact ? 14.5 : (card.stem.length > 130 ? 16 : 18),
        color: DuelColors.ink,
      ).copyWith(height: compact ? 1.2 : 1.3),
    );
    return Container(
      padding: compact
          ? const EdgeInsets.fromLTRB(14, 8, 14, 10)
          : const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: BoxDecoration(
        color: DuelColors.cream,
        borderRadius: BorderRadius.circular(PfRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.6,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              runSpacing: 4,
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: DuelColors.ink,
                    borderRadius: BorderRadius.circular(PfRadius.pill),
                  ),
                  child: Text(card.topic, style: duelLabel(12)),
                ),
                Text(
                  duel.solo == DuelSide.quill
                      ? 'Quill’s Gavel'
                      : duel.solo == DuelSide.you
                          ? 'Your Gavel: '
                              '${DuelRules.gavelDamage} damage'
                          : duel.label,
                  style: duelLabel(12, color: const Color(0xFF6B5448)),
                ),
              ],
            ),
          ),
          SizedBox(height: compact ? 6 : 10),
          if (photo == null)
            stem
          else
            Row(
              children: [
                _Portrait(
                  photo,
                  width: compact ? 58 : 96,
                  height: compact ? 62 : 108,
                ),
                const SizedBox(width: 16),
                Expanded(child: stem),
              ],
            ),
        ],
      ),
    );
  }
}

/// A portrait on a question. It never says who it is: that is the question.
class _Portrait extends StatelessWidget {
  const _Portrait(this.asset, {required this.height, this.width});

  final String asset;
  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(PfRadius.md),
        child: Image.asset(
          asset,
          width: width ?? double.infinity,
          height: height,
          fit: BoxFit.cover,
          alignment: const Alignment(0, -0.6),
          semanticLabel: 'Portrait',
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => Container(
            width: width ?? double.infinity,
            height: height,
            color: const Color(0xFFF3E3D2),
            child: const Icon(Icons.person_rounded, color: DuelColors.ink),
          ),
        ),
      );
}

class _Answer extends StatelessWidget {
  const _Answer({
    required this.duel,
    required this.card,
    required this.index,
    required this.compact,
  });

  final DuelController duel;
  final DuelQuestion card;
  final int index;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final revealed = duel.phase == DuelPhase.reveal;
    final yours = duel.yourPick == index;
    final quills = revealed && duel.quillPick == index;
    final right = revealed && index == card.answerIndex;
    final missed = revealed && yours && !right;
    final photo = card.optionPhotos?[index];
    final letter = String.fromCharCode(65 + index);

    final note = right
        ? (yours ? 'You, correct' : 'Correct answer')
        : missed
            ? 'Your answer'
            : yours
                ? 'Locked in'
                : null;
    final text = card.options[index];
    final faded = revealed && !right && !yours && !quills;
    final fill = right
        ? DuelColors.rightFill
        : yours
            ? const Color(0xFF4A2E1C)
            : DuelColors.panel;
    final edge = right
        ? DuelColors.right
        : yours
            ? (missed ? DuelColors.cream : DuelColors.you)
            : DuelColors.line;

    final badge = Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: right ? DuelColors.right : DuelColors.ground,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: edge, width: 1.5),
      ),
      child: right || missed
          ? Icon(
              right ? Icons.check_rounded : Icons.close_rounded,
              size: 20,
              color: right ? DuelColors.ink : DuelColors.cream,
            )
          : MediaQuery.withNoTextScaling(
              child: Text(letter, style: duelDisplay(15)),
            ),
    );
    final marks = [
      if (note != null)
        Text(
          note,
          style:
              duelLabel(12, color: right ? DuelColors.right : DuelColors.cream),
        ),
      if (quills)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: DuelColors.quill,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text('Quill', style: duelLabel(12, color: DuelColors.ink)),
        ),
    ];

    final Widget content;
    if (photo == null) {
      content = Row(
        children: [
          badge,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  style: duelLabel(
                    compact ? 14.5 : 16,
                    weight: FontWeight.w600,
                  ).copyWith(height: compact ? 1.15 : null),
                ),
                if (marks.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Wrap(spacing: 8, runSpacing: 4, children: marks),
                  ),
              ],
            ),
          ),
        ],
      );
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              _Portrait(photo, height: 104),
              Positioned(left: 6, top: 6, child: badge),
            ],
          ),
          // The name appears with the answer, so the card also teaches.
          SizedBox(
            height: 22,
            child: revealed
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.bottomLeft,
                    child: Text(text, style: duelLabel(14)),
                  )
                : null,
          ),
          if (marks.isNotEmpty)
            Wrap(spacing: 8, runSpacing: 4, children: marks),
        ],
      );
    }

    final can = duel.canAnswer;
    return Semantics(
      button: true,
      enabled: can,
      selected: yours,
      label: [
        letter,
        if (photo == null || revealed) text else 'Portrait',
        if (note != null) note,
        if (quills) 'Quill’s answer',
      ].join(', '),
      excludeSemantics: true,
      onTap: can ? () => duel.answer(index) : null,
      child: AnimatedOpacity(
        opacity: faded ? 0.5 : 1,
        duration: Duration(milliseconds: still ? 0 : 160),
        child: Material(
          color: fill,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(PfRadius.md),
            side: BorderSide(color: edge, width: yours || right ? 2.5 : 1.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: can ? () => duel.answer(index) : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: photo == null ? 12 : 8,
                  vertical: compact ? 4 : 8,
                ),
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---- Over the fight ----

/// The slanted cards that call a round, a Gavel and how a round ended.
class _Banner extends StatelessWidget {
  const _Banner({required this.duel});

  final DuelController duel;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final text = switch (duel.phase) {
      DuelPhase.roundIntro => (
          duel.match.isMatchPoint
              ? (duel.match.wins(DuelSide.you) ==
                      duel.match.wins(DuelSide.quill)
                  ? 'All square'
                  : 'Match point')
              : 'Best of three',
          'Round ${duel.match.round}',
          DuelColors.gold,
        ),
      DuelPhase.gavelIntro => duel.solo == DuelSide.you
          ? (
              'Your question, ${DuelRules.gavelDamage} damage',
              'Gavel Drop',
              DuelColors.gold,
            )
          : ('Quill’s question', 'Gavel Drop', DuelColors.quill),
      DuelPhase.roundOver || DuelPhase.finished => _roundOver(),
      _ => null,
    };
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedSwitcher(
          duration: Duration(milliseconds: still ? 120 : 220),
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: still
                ? child
                : SlideTransition(
                    position: Tween(
                      begin: const Offset(-0.25, 0),
                      end: Offset.zero,
                    ).animate(
                      CurvedAnimation(parent: a, curve: Curves.easeOutCubic),
                    ),
                    child: child,
                  ),
          ),
          child: text == null
              ? const SizedBox.shrink()
              : _slab(context, text.$1, text.$2, text.$3),
        ),
      ),
    );
  }

  (String, String, Color)? _roundOver() {
    final r = duel.roundResult;
    if (r == null) return null;
    final won = r.winner == DuelSide.you;
    return (
      won ? 'You take the round' : 'Quill takes the round',
      r.end == DuelRoundEnd.floored ? 'Floored!' : 'Time!',
      DuelColors.of(r.winner),
    );
  }

  Widget _slab(BuildContext context, String small, String big, Color fill) =>
      ColoredBox(
        key: ValueKey('$small$big'),
        color: const Color(0xB31B1310),
        child: Center(
          child: OverflowBox(
            maxWidth: double.infinity,
            child: Transform.rotate(
              angle: -0.1,
              child: Container(
                width: MediaQuery.sizeOf(context).width * 1.3,
                padding: const EdgeInsets.symmetric(vertical: 30),
                decoration: BoxDecoration(
                  color: fill,
                  border: const Border.symmetric(
                    horizontal: BorderSide(color: DuelColors.ink, width: 6),
                  ),
                ),
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.2,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(small, style: duelLabel(17, color: DuelColors.ink)),
                      const SizedBox(height: 2),
                      Text(big, style: duelDisplay(52, color: DuelColors.ink)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Covers the question, so a pause is never extra thinking time.
class _Paused extends StatelessWidget {
  const _Paused({required this.duel, required this.onLeave});

  final DuelController duel;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: DuelColors.ground,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(PfSpace.xxl),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  children: [
                    const DuelFighter(side: DuelSide.you, size: 110),
                    const SizedBox(height: PfSpace.lg),
                    Semantics(
                      header: true,
                      child: Text('Paused', style: duelDisplay(34)),
                    ),
                    const SizedBox(height: PfSpace.sm),
                    Text(
                      'The clock is stopped. If you leave now, this duel '
                      'does not count.',
                      textAlign: TextAlign.center,
                      style: duelLabel(
                        16,
                        color: DuelColors.muted,
                        weight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: PfSpace.xl),
                    DuelButton(
                      label: 'Resume',
                      onPressed: () {
                        PfHaptics.tap();
                        duel.resume();
                      },
                    ),
                    const SizedBox(height: PfSpace.md),
                    DuelButton(
                      label: 'Leave duel',
                      fill: DuelColors.ground,
                      ink: DuelColors.cream,
                      border: DuelColors.line,
                      onPressed: () {
                        PfHaptics.tap();
                        onLeave();
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
