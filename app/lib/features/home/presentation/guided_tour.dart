// lib/features/home/presentation/guided_tour.dart
//
// The guided tour: spotlight coach marks over the REAL Home screen, not
// a slideshow. Runs once after the diagnostic lands a new user on Home
// (value first, orientation second), and any time from Settings > "Show
// me around". Each step dims the screen with a hard-edged cutout around
// the actual widget it explains. Skippable at every step; finishing or
// skipping writes the flag.

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../shared/widgets/pf/pf_kit.dart';

/// Settings flips this to true and navigates home; Home listens and
/// starts the tour on its next frame.
final tourRequestProvider = StateProvider<bool>((ref) => false);

class GuidedTour {
  /// Kept from the previous orientation so already-toured installs are
  /// not re-toured on upgrade.
  static const flagKey = 'onboarding.tour_done';
  static bool _checkedThisLaunch = false;
  static bool _running = false;

  // Spotlight anchors, attached by the toured screens via KeyedSubtree.
  static final readinessKey = GlobalKey(debugLabel: 'tour-readiness');
  static final buttonKey = GlobalKey(debugLabel: 'tour-button');
  static final washingtonKey = GlobalKey(debugLabel: 'tour-washington');
  static final atlasKey = GlobalKey(debugLabel: 'tour-atlas');
  static final prepKey = GlobalKey(debugLabel: 'tour-prep');
  static final memoryKey = GlobalKey(debugLabel: 'tour-memory');

  /// First-frame check: shows the tour for installs that have never seen
  /// it. Call from Home's post-frame callback.
  static Future<void> maybeShow(BuildContext context, WidgetRef ref) async {
    if (_checkedThisLaunch || _running) return;
    _checkedThisLaunch = true;
    final db = ref.read(databaseProvider);
    if (await db.metaDao.get(flagKey) == '1') return;
    if (!context.mounted) return;
    await start(context, ref);
  }

  /// Runs the tour now (Settings replay path resets nothing; the flag is
  /// simply rewritten on completion).
  static Future<void> start(BuildContext context, WidgetRef ref) async {
    if (_running) return;
    _running = true;
    try {
      await showGeneralDialog<void>(
        context: context,
        barrierColor: Colors.transparent,
        pageBuilder: (ctx, _, __) => const _TourOverlay(),
      );
      await ref.read(databaseProvider).metaDao.set(flagKey, '1');
    } finally {
      _running = false;
    }
  }
}

class _TourStep {
  const _TourStep({
    required this.kicker,
    required this.title,
    required this.body,
    this.targetKey,
    this.route,
  });

  final String kicker;
  final String title;
  final String body;

  /// Null = no spotlight; the card centers itself.
  final GlobalKey? targetKey;

  /// Tab to navigate to before this step renders: the tour WALKS the
  /// app, it does not describe it from a distance.
  final String? route;
}

class _TourOverlay extends StatefulWidget {
  const _TourOverlay();

  @override
  State<_TourOverlay> createState() => _TourOverlayState();
}

class _TourOverlayState extends State<_TourOverlay>
    with SingleTickerProviderStateMixin {
  int _step = 0;
  Rect? _target;

  // The spotlight follows its target every frame once a step has settled:
  // Home is still sliding in from onboarding when step one measures, tab
  // steps measure mid-transition, and late content (readiness numbers,
  // the class row) shifts the page after the first measurement. A single
  // measurement left the frame off-target or off-screen.
  late final Ticker _ticker = createTicker((_) => _track());
  bool _tracking = false;

  // Instance getter, deliberately not static: statics survive hot
  // reload, which made copy edits invisible mid-session.
  List<_TourStep> get _steps => <_TourStep>[
        _TourStep(
          kicker: 'The main card',
          title: 'Start here each day',
          body: 'It always holds your highest-impact next step: cards about '
              'to fade, your weakest exam area, or today’s round. '
              'One tap, no decisions.',
          targetKey: GuidedTour.buttonKey,
          route: '/',
        ),
        _TourStep(
          kicker: 'Today in Washington',
          title: 'One story a day',
          body: 'The newest thing Congress or the President did. Tap it '
              'for the details and the official record.',
          targetKey: GuidedTour.washingtonKey,
        ),
        _TourStep(
          kicker: 'Exam readiness',
          title: 'Know where you stand',
          body: 'This projects your FCLE score from everything you answer, '
              'anywhere in the app. The goal: get past the pass line of 48 '
              'before your exam date.',
          targetKey: GuidedTour.readinessKey,
        ),
        _TourStep(
          kicker: 'Prep',
          title: 'Practice for the exam',
          body: 'Your projected score, mock exams and practice by area '
              'all live on this tab.',
          targetKey: GuidedTour.prepKey,
          route: '/fcle',
        ),
        _TourStep(
          kicker: 'Learn',
          title: 'Look anything up',
          body: 'This tab is the reference: every politician by branch, '
              'executive orders, new laws, and civic vocabulary, all cited '
              'to primary sources. Washington and your memory are here too.',
          targetKey: GuidedTour.atlasKey,
          route: '/map',
        ),
        const _TourStep(
          kicker: 'That is the app',
          title: 'Card, story, readiness, tabs',
          body: 'Press the main card when in doubt. Replay this tour any '
              'time from Settings.',
          route: '/',
        ),
      ];

  @override
  void initState() {
    super.initState();
    _ticker.start();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  /// Re-reads the current step's anchor; repaints only when it moved.
  void _track() {
    if (!_tracking || !mounted) return;
    final box = _steps[_step].targetKey?.currentContext?.findRenderObject()
        as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return;
    final next = (box.localToGlobal(Offset.zero) & box.size).inflate(6);
    final now = _target;
    if (now == null ||
        (next.topLeft - now.topLeft).distance > 0.5 ||
        (next.size - now.size as Offset).distance > 0.5) {
      setState(() => _target = next);
    }
  }

  Future<void> _measure() async {
    final step = _steps[_step];
    // Walk the app: switch tabs first, then wait for the destination to
    // actually build before measuring its anchor.
    if (step.route != null && mounted) {
      GoRouter.of(context).go(step.route!);
    }
    final key = step.targetKey;
    if (key != null) {
      for (var tries = 0;
          tries < 12 && key.currentContext == null && mounted;
          tries++) {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
    }
    if (!mounted) return;
    if (key?.currentContext == null) {
      setState(() => _target = null);
      return;
    }
    // Bring the anchor on screen first, then measure it.
    await Scrollable.ensureVisible(
      key!.currentContext!,
      alignment: 0.35,
      duration: const Duration(milliseconds: 200),
    );
    if (!mounted) return;
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) {
      setState(() => _target = null);
      return;
    }
    final origin = box.localToGlobal(Offset.zero);
    setState(
      () => _target = (origin & box.size).inflate(6),
    );
    _tracking = true;
  }

  void _advance() {
    PfHaptics.tap();
    if (_step + 1 >= _steps.length) {
      Navigator.of(context).pop();
      return;
    }
    _tracking = false;
    setState(() {
      _step++;
      _target = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final step = _steps[_step];
    final screen = MediaQuery.of(context).size;
    // The card never covers its own spotlight when there is room: below
    // the target if the card fits there, else above it. A target taller
    // than the room around it (Memory's empty state fills the page) gets
    // the card pinned to the bottom of the screen, over the target, so the
    // explanation is always fully readable.
    const cardRoom = 280.0;
    final target = _target;
    final fitsBelow =
        target != null && screen.height - target.bottom - 14 >= cardRoom;
    final fitsAbove = target != null && target.top - 14 >= cardRoom;

    // Transparent Material host: the coach card's InkWells need a
    // Material ancestor, and showGeneralDialog provides none.
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          // Scrim with a rounded cutout over the explained widget.
          Positioned.fill(
            child: CustomPaint(
              key: const Key('tour-spotlight'),
              painter: _SpotlightPainter(
                target: _target,
                // Lighter when there is no cutout: those steps show a
                // whole screen, and the user should see it.
                scrim: Colors.black.withOpacity(_target == null ? 0.5 : 0.78),
                borderColor: context.pf.accent,
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            top: target != null && fitsBelow ? target.bottom + 14 : null,
            bottom: target == null || fitsBelow
                ? null
                : fitsAbove
                    ? screen.height - target.top + 14
                    : 16,
            child: _target == null
                ? const SizedBox.shrink()
                : SafeArea(
                    child: _CoachCard(
                      step: step,
                      index: _step,
                      total: _steps.length,
                      onNext: _advance,
                      onSkip: () => Navigator.of(context).pop(),
                      theme: theme,
                    ),
                  ),
          ),
          if (_target == null)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _CoachCard(
                  step: step,
                  index: _step,
                  total: _steps.length,
                  onNext: _advance,
                  onSkip: () => Navigator.of(context).pop(),
                  theme: theme,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CoachCard extends StatelessWidget {
  const _CoachCard({
    required this.step,
    required this.index,
    required this.total,
    required this.onNext,
    required this.onSkip,
    required this.theme,
  });

  final _TourStep step;
  final int index;
  final int total;
  final VoidCallback onNext;
  final VoidCallback onSkip;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final last = index == total - 1;
    final c = context.pf;
    return PfPanel(
      color: c.raised,
      padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${step.kicker} · ${index + 1} of $total',
                  style: theme.textTheme.labelMedium?.copyWith(color: c.ink3),
                ),
              ),
              TextButton(onPressed: onSkip, child: const Text('Skip')),
            ],
          ),
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Text(step.title, style: theme.textTheme.titleLarge),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Text(
              step.body,
              style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              ExcludeSemantics(
                child: Row(
                  children: [
                    for (var i = 0; i < total; i++) ...[
                      Container(
                        width: i == index ? 18 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: i == index ? c.ink : c.lineStrong,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                  ],
                ),
              ),
              const Spacer(),
              PfButton(
                label: last ? 'Got it' : 'Next',
                trailingIcon: last ? null : Icons.arrow_forward_rounded,
                expand: false,
                onPressed: onNext,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  const _SpotlightPainter({
    required this.target,
    required this.scrim,
    required this.borderColor,
  });

  final Rect? target;
  final Color scrim;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    if (target == null) {
      canvas.drawRect(full, Paint()..color = scrim);
      return;
    }
    final hole = RRect.fromRectAndRadius(target!, const Radius.circular(24));
    final cutout = Path()
      ..addRect(full)
      ..addRRect(hole)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(cutout, Paint()..color = scrim);
    // Accent frame around the spotlighted widget.
    canvas.drawRRect(
      hole,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) =>
      old.target != target || old.scrim != scrim;
}
