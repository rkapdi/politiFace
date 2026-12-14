// lib/features/endless/presentation/endless_screen.dart
//
// Endless: one face, name or role after another until the player ends the
// run. The score row (streak, best, correct) sits above the prompt and the
// four answers below it. Every state on this screen is a word and an icon
// as well as a fill, so none of it depends on colour.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/database/drift/app_database.dart';
import '../../../core/feedback/pf_feedback.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../shared/widgets/card_avatar.dart';
import '../../shared/widgets/feedback_motion.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/photo_zoom_modal.dart';
import '../../shared/widgets/share_card_renderer.dart';
import '../../shared/widgets/state_views.dart';
import '../application/endless_controller.dart';
import '../domain/endless_question.dart';
import 'endless_share_card.dart';

class EndlessScreen extends ConsumerStatefulWidget {
  const EndlessScreen({super.key});

  @override
  ConsumerState<EndlessScreen> createState() => _EndlessScreenState();
}

class _EndlessScreenState extends ConsumerState<EndlessScreen> {
  final _portalController = OverlayPortalController();
  final _boundaryKey = GlobalKey();
  final _shareIconKey = GlobalKey();
  bool _isSharing = false;
  bool _routingToResult = false;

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
    final ctx = _shareIconKey.currentContext;
    final box = ctx?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _share() async {
    if (_isSharing) return;
    PfHaptics.tap();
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
      final s = ref.read(endlessControllerProvider).valueOrNull;
      final text =
          'Politiface Endless: streak ${s?.bestStreak ?? 0} (${s?.totalCorrect ?? 0}/${s?.totalAnswered ?? 0} correct)\npolitiface.app';
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted) return;
      PfHaptics.notice();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Image share unavailable; copied as text instead'),
          duration: Duration(seconds: 3),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Future<void> _endRun() async {
    ref.read(feedbackProvider).play(PfMoment.runEnded);
    await ref.read(endlessControllerProvider.notifier).endRun();
    if (!mounted) return;
    setState(() => _routingToResult = true);
    context.push('/endless/result');
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(endlessControllerProvider);
    final state = async.valueOrNull;
    final canEnd = state != null && state.totalAnswered > 0 && !state.runEnded;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Endless'),
        leading: IconButton(
          tooltip: 'Close',
          icon: const CloseButtonIcon(),
          onPressed: () => context.go('/'),
        ),
        actions: [
          if (canEnd)
            IconButton(
              key: _shareIconKey,
              tooltip: 'Share streak',
              icon: _isSharing
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: context.pf.ink3,
                      ),
                    )
                  : const Icon(Icons.ios_share_rounded),
              onPressed: _isSharing ? null : _share,
            ),
          if (canEnd)
            TextButton(
              onPressed: _routingToResult ? null : _endRun,
              child: const Text('End run'),
            ),
        ],
      ),
      body: OverlayPortal(
        controller: _portalController,
        overlayChildBuilder: (overlayContext) {
          // Off-screen share-card RepaintBoundary. The OverlayPortal mounts
          // it outside the visible viewport but with real layout
          // dimensions, so ShareCardRenderer can call toImage successfully.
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
        child: async.when(
          loading: () => const AppLoadingView(),
          error: (e, _) => AppErrorView(
            title: 'Endless failed to start',
            message: '$e',
            onRetry: () => ref.invalidate(endlessControllerProvider),
          ),
          data: (s) {
            if (s.question == null) {
              if (s.runEnded) {
                return const AppLoadingView(label: 'Wrapping up run…');
              }
              return AppEmptyView(
                icon: Icons.layers_outlined,
                title: 'Not enough cards yet',
                body: 'Endless needs at least 4 cards in the pool. Add more '
                    'content or sit tight: V1.1 will have a lot more.',
                action: PfButton(
                  label: 'Home',
                  expand: false,
                  onPressed: () => context.go('/'),
                ),
              );
            }
            return _EndlessView(state: s);
          },
        ),
      ),
    );
  }
}

class _EndlessView extends ConsumerWidget {
  const _EndlessView({required this.state});
  final EndlessState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = context.pf;
    final q = state.question!;
    final answered = state.lastWasCorrect != null;
    return SafeArea(
      // The three blocks spread over the screen when they fit, and the
      // screen scrolls when they do not (small phones, large text).
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            PfSpace.page,
            PfSpace.sm,
            PfSpace.page,
            PfSpace.lg,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (box.maxHeight - PfSpace.sm - PfSpace.lg)
                  .clamp(0.0, double.infinity),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _ScoreBar(state: state),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: PfSpace.lg),
                  child: _Prompt(question: q),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Options(
                      question: q,
                      answered: answered,
                      onTap: (idx) async {
                        if (answered) return;
                        await ref
                            .read(endlessControllerProvider.notifier)
                            .answer(idx);
                        final correct = idx == q.correctIndex;
                        // The verdict waits out the tile's own tap, so
                        // both are felt.
                        ref.read(feedbackProvider).answer(
                              correct: correct,
                              inARowAfter: ref
                                      .read(endlessControllerProvider)
                                      .valueOrNull
                                      ?.currentStreak ??
                                  0,
                            );
                        await Future<void>.delayed(
                          const Duration(milliseconds: 700),
                        );
                        await ref
                            .read(endlessControllerProvider.notifier)
                            .advance();
                      },
                    ),
                    if (state.lastWasCorrect == false) ...[
                      const SizedBox(height: PfSpace.sm),
                      Text(
                        'Correct: ${q.correct.politicianName}, '
                        '${q.correct.title}',
                        style:
                            theme.textTheme.bodySmall?.copyWith(color: c.ink2),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Streak, best and correct. Each is an icon, a word and a number in ink,
/// so none of them is read from colour. A live streak has a filled bolt; no
/// streak has an outlined one.
class _ScoreBar extends StatelessWidget {
  const _ScoreBar({required this.state});
  final EndlessState state;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Chip(
              icon: state.currentStreak > 0
                  ? Icons.bolt_rounded
                  : Icons.bolt_outlined,
              label: 'Streak',
              value: '${state.currentStreak}',
            ),
            const SizedBox(width: PfSpace.sm),
            _Chip(
              icon: Icons.workspace_premium_outlined,
              label: 'Best',
              value: '${state.bestStreak}',
            ),
            const SizedBox(width: PfSpace.sm),
            _Chip(
              icon: Icons.check_circle_outline_rounded,
              label: 'Correct',
              value: '${state.totalCorrect}/${state.totalAnswered}',
            ),
          ],
        ),
      );
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return Expanded(
      // One semantic node per figure: "Streak 4".
      child: MergeSemantics(
        child: PfPanel(
          radius: PfRadius.lg,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ExcludeSemantics(child: Icon(icon, size: 16, color: c.ink2)),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(label, style: theme.textTheme.labelSmall),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Prompt extends StatelessWidget {
  const _Prompt({required this.question});
  final EndlessQuestion question;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget body;
    String label;
    switch (question.mode) {
      case QuestionMode.photoToName:
        label = 'Who is this?';
        body = _ZoomablePromptAvatar(
          heroTag: 'endless-prompt-${question.correct.id}',
          name: '', // empty caption: zooming must not reveal the answer
          photoUrl: question.correct.photoUrl,
        );
      case QuestionMode.nameToPhoto:
        label = 'Pick the face';
        body = _PromptText(question.correct.politicianName);
      case QuestionMode.titleToWho:
        label = 'Who holds this role?';
        body = _PromptText(question.correct.title);
      case QuestionMode.photoToTitle:
        label = 'What is their role?';
        body = _ZoomablePromptAvatar(
          heroTag: 'endless-prompt-${question.correct.id}',
          name: '', // empty caption: zooming must not reveal the answer
          photoUrl: question.correct.photoUrl,
        );
    }
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          label,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: PfSpace.lg),
        body,
      ],
    ).animate(key: ValueKey(question.correct.id)).fade(duration: 180.ms).scale(
          begin: const Offset(0.96, 0.96),
          end: const Offset(1, 1),
          duration: 180.ms,
        );
  }
}

class _PromptText extends StatelessWidget {
  const _PromptText(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: PfSpace.md),
        child: Text(
          text,
          style: Theme.of(context).textTheme.headlineMedium,
          textAlign: TextAlign.center,
        ),
      );
}

class _Options extends StatelessWidget {
  const _Options({
    required this.question,
    required this.answered,
    required this.onTap,
  });

  final EndlessQuestion question;
  final bool answered;
  final void Function(int index) onTap;

  static const _letters = ['a', 'b', 'c', 'd', 'e', 'f'];

  @override
  Widget build(BuildContext context) {
    final mode = question.mode;
    // For photo-output formats, render a 2×2 grid of avatars; otherwise a
    // vertical stack of answer tiles.
    final isPhotoGrid =
        mode == QuestionMode.nameToPhoto || mode == QuestionMode.titleToWho;
    if (isPhotoGrid) {
      return GridView.count(
        crossAxisCount: 2,
        mainAxisSpacing: PfSpace.sm,
        crossAxisSpacing: PfSpace.sm,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (var i = 0; i < question.options.length; i++)
            _PhotoOption(
              // Keyed per question + index so the tapped-tile tracking
              // below resets cleanly on the next question instead of
              // carrying a stale reaction into it.
              key: ValueKey(
                'endless-photo-${question.correct.id}-${question.mode.name}-$i',
              ),
              card: question.options[i],
              isCorrect: i == question.correctIndex,
              answered: answered,
              onTap: () => onTap(i),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < question.options.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : PfSpace.sm),
            child: _TextOption(
              key: ValueKey(
                'endless-text-${question.correct.id}-${question.mode.name}-$i',
              ),
              letter: _letters[i % _letters.length],
              text: mode == QuestionMode.photoToTitle
                  ? question.options[i].title
                  : question.options[i].politicianName,
              isCorrect: i == question.correctIndex,
              answered: answered,
              onTap: () => onTap(i),
            ),
          ),
      ],
    );
  }
}

class _TextOption extends StatefulWidget {
  const _TextOption({
    required this.letter,
    required this.text,
    required this.isCorrect,
    required this.answered,
    required this.onTap,
    super.key,
  });

  final String letter;
  final String text;
  final bool isCorrect;
  final bool answered;
  final VoidCallback onTap;

  @override
  State<_TextOption> createState() => _TextOptionState();
}

class _TextOptionState extends State<_TextOption> {
  // Local tap tracking: the controller only exposes "was the overall
  // answer right or wrong," not which tile the student actually picked.
  // This widget is keyed per question + index (see _Options), so a fresh
  // instance (and a fresh false here) arrives with every new question.
  bool _tapped = false;

  void _handleTap() {
    _tapped = true;
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final answered = widget.answered;
    final isCorrect = widget.isCorrect;
    final reactionKind = !answered || !_tapped
        ? AnswerReactionKind.none
        : isCorrect
            ? AnswerReactionKind.correct
            : AnswerReactionKind.wrong;
    final tileState = !answered
        ? PfOptionState.idle
        : isCorrect
            ? PfOptionState.correct
            : _tapped
                ? PfOptionState.wrong
                : PfOptionState.dimmed;
    return AnswerReaction(
      kind: reactionKind,
      child: MergeSemantics(
        child: PfOptionTile(
          letter: widget.letter,
          text: widget.text,
          state: tileState,
          statusLabel:
              answered && isCorrect && _tapped ? 'Correct, your answer' : null,
          // The tile gives the selection tick itself.
          onTap: answered ? null : _handleTap,
        ),
      ),
    );
  }
}

class _PhotoOption extends StatefulWidget {
  const _PhotoOption({
    required this.card,
    required this.isCorrect,
    required this.answered,
    required this.onTap,
    super.key,
  });

  final LocalCard card;
  final bool isCorrect;
  final bool answered;
  final VoidCallback onTap;

  @override
  State<_PhotoOption> createState() => _PhotoOptionState();
}

class _PhotoOptionState extends State<_PhotoOption> {
  // See _TextOptionState: local tap tracking, reset per question via the
  // key _Options assigns to each tile.
  bool _tapped = false;

  void _handleTap() {
    _tapped = true;
    PfHaptics.select();
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final answered = widget.answered;
    final isCorrect = widget.isCorrect;
    final card = widget.card;
    final reactionKind = !answered || !_tapped
        ? AnswerReactionKind.none
        : isCorrect
            ? AnswerReactionKind.correct
            : AnswerReactionKind.wrong;

    // The same four looks as the text answer tile: plain, a filled soft
    // tile with a check, a hollow outlined tile with a cross, and a faint
    // outline for the answers that were neither.
    final isWrongPick = answered && _tapped && !isCorrect;
    final (bg, side, fg) = !answered
        ? (c.panel, BorderSide.none, c.ink)
        : isCorrect
            ? (
                c.passSoft,
                BorderSide(color: c.pass, width: 1.5),
                c.onPassSoft,
              )
            : isWrongPick
                ? (c.riskSoft, BorderSide(color: c.risk, width: 1.5), c.ink)
                : (Colors.transparent, BorderSide(color: c.line), c.ink3);
    final status = !answered
        ? null
        : isCorrect
            ? 'Correct'
            : isWrongPick
                ? 'Your pick'
                : null;

    return AnswerReaction(
      kind: reactionKind,
      child: MergeSemantics(
        child: Semantics(
          button: !answered,
          child: Material(
            color: bg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(PfRadius.lg),
              side: side,
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: answered ? null : _handleTap,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Center(
                        child: ResponsiveCardAvatar(
                          name: card.politicianName,
                          photoUrl: card.photoUrl,
                          factor: 0.42,
                          minRadius: 38,
                          maxRadius: 72,
                        ),
                      ),
                    ),
                    if (status != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              isCorrect
                                  ? Icons.check_circle_rounded
                                  : Icons.cancel_outlined,
                              color: isCorrect ? c.pass : c.risk,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              status,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall
                                  ?.copyWith(color: fg),
                            ),
                          ),
                        ],
                      ),
                    ],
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

/// Prompt-sized avatar in Endless mode. Scales to the device and opens a
/// full-screen Hero-animated zoom when tapped.
class _ZoomablePromptAvatar extends StatelessWidget {
  const _ZoomablePromptAvatar({
    required this.heroTag,
    required this.name,
    required this.photoUrl,
  });

  final String heroTag;
  final String name;
  final String? photoUrl;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () {
          PfHaptics.select();
          PhotoZoomModal.show(
            context,
            heroTag: heroTag,
            name: name,
            photoUrl: photoUrl,
          );
        },
        child: Hero(
          tag: heroTag,
          child: ResponsiveCardAvatar(
            name: name,
            photoUrl: photoUrl,
            minRadius: 80,
          ),
        ),
      );
}
