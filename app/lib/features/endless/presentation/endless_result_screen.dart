import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/haptics/pf_haptics.dart';
import '../../shared/widgets/feedback_motion.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/share_card_renderer.dart';
import '../application/endless_controller.dart';
import 'endless_share_card.dart';

/// Post-run summary for an ended Endless session: the best streak on the
/// screen's one accent panel, then share, review and done.
class EndlessResultScreen extends ConsumerStatefulWidget {
  const EndlessResultScreen({super.key});

  @override
  ConsumerState<EndlessResultScreen> createState() =>
      _EndlessResultScreenState();
}

class _EndlessResultScreenState extends ConsumerState<EndlessResultScreen> {
  final _portalController = OverlayPortalController();
  final _boundaryKey = GlobalKey();
  final _shareButtonKey = GlobalKey();
  bool _isSharing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _portalController.show();
    });
  }

  String get _todayLabel {
    final now = DateTime.now();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[now.month - 1]} ${now.day}';
  }

  Rect? _shareOriginRect() {
    final ctx = _shareButtonKey.currentContext;
    final box = ctx?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _onShare() async {
    if (_isSharing) return;
    final originRect = _shareOriginRect();
    setState(() => _isSharing = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final renderer = ShareCardRenderer(
        boundaryKey: _boundaryKey,
        dateLabel: 'endless-${DateTime.now().millisecondsSinceEpoch}',
      );
      final xfile = await renderer.render();
      await Share.shareXFiles(
        [xfile],
        subject: 'Politiface Endless',
        sharePositionOrigin: originRect,
      );
    } on Object catch (e, st) {
      debugPrint('[endless-share] render failed: $e\n$st');
      unawaited(Sentry.captureException(e, stackTrace: st));
      if (!mounted) return;
      PfHaptics.error();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Image share unavailable.'),
          duration: Duration(seconds: 3),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final state = ref.watch(endlessControllerProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Run complete'),
        automaticallyImplyLeading: false,
      ),
      body: OverlayPortal(
        controller: _portalController,
        overlayChildBuilder: (overlayContext) {
          final s = state;
          return Positioned(
            left: -10000,
            top: -10000,
            child: RepaintBoundary(
              key: _boundaryKey,
              child: SizedBox(
                width: EndlessShareCard.canvasWidth,
                height: EndlessShareCard.canvasHeight,
                child: MediaQuery(
                  data: const MediaQueryData(),
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: EndlessShareCard(
                      currentStreak: s?.currentStreak ?? 0,
                      bestStreak: s?.bestStreak ?? 0,
                      totalCorrect: s?.totalCorrect ?? 0,
                      totalAnswered: s?.totalAnswered ?? 0,
                      dateLabel: _todayLabel,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        child: SafeArea(
          // The panel sits in the middle when everything fits, and the
          // screen scrolls when it does not (large text).
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                PfSpace.page,
                PfSpace.lg,
                PfSpace.page,
                PfSpace.md,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (box.maxHeight - PfSpace.lg - PfSpace.md)
                      .clamp(0.0, double.infinity),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox.shrink(),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: PfSpace.xl),
                      child: PfPanel(
                        color: c.accent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: PfSpace.xl,
                          vertical: PfSpace.xxl,
                        ),
                        child: Column(
                          children: [
                            Text(
                              'Best streak',
                              style: theme.textTheme.labelLarge
                                  ?.copyWith(color: c.onAccent),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: PfSpace.sm),
                            Center(
                              child: CountUpText(
                                value: state?.bestStreak ?? 0,
                                format: (n) => '$n',
                                // The run's best streak is felt as it
                                // counts up, with a firmer last beat when
                                // it lands.
                                hapticTicks: true,
                                style: theme.textTheme.displayLarge
                                    ?.copyWith(color: c.onAccent),
                              ).animate().scale(
                                    begin: const Offset(0.6, 0.6),
                                    end: const Offset(1, 1),
                                    duration: 460.ms,
                                    curve: Curves.elasticOut,
                                  ),
                            ),
                            const SizedBox(height: PfSpace.sm),
                            Text(
                              state == null
                                  ? ''
                                  : '${state.totalCorrect}/${state.totalAnswered} correct',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleMedium
                                  ?.copyWith(color: c.onAccent),
                            ).animate().fade(delay: 360.ms, duration: 320.ms),
                          ],
                        ),
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PfButton(
                          key: _shareButtonKey,
                          label: _isSharing ? 'Preparing…' : 'Share',
                          icon: Icons.ios_share_rounded,
                          loading: _isSharing,
                          onPressed: _isSharing ? null : _onShare,
                        ),
                        const SizedBox(height: PfSpace.sm),
                        PfButton(
                          kind: PfButtonKind.outline,
                          label: 'View run',
                          icon: Icons.fact_check_outlined,
                          onPressed: () => context.push('/endless/review'),
                        ),
                        const SizedBox(height: PfSpace.sm),
                        PfButton(
                          kind: PfButtonKind.quiet,
                          label: 'Done',
                          icon: Icons.check_rounded,
                          onPressed: () {
                            // Reset the controller so the next Endless
                            // launch starts fresh; otherwise the user
                            // would re-enter an ended run.
                            ref
                                .read(endlessControllerProvider.notifier)
                                .reset();
                            context.go('/');
                          },
                        ),
                      ],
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
