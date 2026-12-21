// lib/features/duel/presentation/duel_screen.dart
//
// The /duel route: lobby, versus, fight, result and review, one after the
// other on one screen. It owns the running duel, so leaving the screen by
// any door ends every timer, and putting the app away pauses the fight.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/leave_guard.dart';
import '../../../core/audio/sound_service.dart';
import '../../../core/feedback/pf_feedback.dart';
import '../../shared/widgets/state_views.dart';
import '../application/duel_controller.dart';
import '../application/duel_providers.dart';
import '../data/duel_store.dart';
import '../domain/duel_dealer.dart';
import '../domain/duel_question.dart';
import '../domain/duel_rules.dart';
import 'duel_art.dart';
import 'duel_fight.dart';
import 'duel_lobby.dart';
import 'duel_results.dart';
import 'duel_versus.dart';

enum _Stage { lobby, versus, fight, results, review }

class DuelScreen extends ConsumerStatefulWidget {
  const DuelScreen({super.key});

  @override
  ConsumerState<DuelScreen> createState() => _DuelScreenState();
}

class _DuelScreenState extends ConsumerState<DuelScreen>
    with WidgetsBindingObserver {
  _Stage _stage = _Stage.lobby;
  DuelSave? _save;
  DuelController? _duel;
  int? _lastSecond;
  DateTime? _versusSince;
  late final void Function() _unguard;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _unguard = LeaveGuard.register(_confirmLeave);
    // Pull the saved sound preference in too: the tab shell normally does
    // this, and Duel may have opened without it.
    ref.read(soundEnabledProvider);
    unawaited(ref.read(soundServiceProvider).prepareDuel());
    unawaited(_loadSave());
  }

  Future<void> _loadSave() async {
    DuelSave save;
    try {
      save = await ref.read(duelStoreProvider).load();
    } on Object catch (e) {
      debugPrint('[duel] could not read the save: $e');
      save = const DuelSave();
    }
    if (mounted) setState(() => _save = save);
  }

  /// iOS reports Reduce Motion separately from "disable animations", and
  /// MediaQuery carries only the second.
  bool get _reduceMotion =>
      View.of(context).platformDispatcher.accessibilityFeatures.reduceMotion;

  @override
  void didChangeAccessibilityFeatures() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Also covers Control Center and an incoming call.
    if (state != AppLifecycleState.resumed) _duel?.pause();
  }

  @override
  void dispose() {
    _unguard();
    WidgetsBinding.instance.removeObserver(this);
    _duel?.dispose();
    super.dispose();
  }

  // ---- Moving between stages ----

  DuelPace get _pace =>
      _save?.pace ??
      // A clock is no fair fight for someone listening to the question, or
      // scrolling through it in very large text.
      (MediaQuery.accessibleNavigationOf(context) ||
              MediaQuery.textScalerOf(context).scale(16) >= 16 * 1.6
          ? DuelPace.untimed
          : DuelPace.standard);

  void _setPace(DuelPace pace) {
    final save = (_save ?? const DuelSave()).withPace(pace);
    setState(() => _save = save);
    _store(save);
  }

  void _store(DuelSave save) => unawaited(
        ref.read(duelStoreProvider).save(save).catchError((Object e) {
          debugPrint('[duel] could not save: $e');
        }),
      );

  void _newDuel(DuelPool pool) {
    final save = _save ?? const DuelSave();
    final feedback = ref.read(feedbackProvider);
    final random = ref.read(duelRandomProvider);
    final direction = Directionality.of(context);
    _duel?.dispose();
    final duel = DuelController(
      dealer: DuelDealer(
        pool: pool,
        random: random,
        recent: save.recent.toSet(),
        facesAllowed: !MediaQuery.accessibleNavigationOf(context),
      ),
      pace: _pace,
      profile: save.profile,
      random: random,
      play: feedback.play,
      announce: (message) =>
          unawaited(SemanticsService.announce(message, direction)),
      onFinished: _onFinished,
      prepare: _prepare,
      clock: ref.read(duelClockProvider),
    );
    duel.addListener(_onDuel);
    _versusSince = ref.read(duelClockProvider)();
    setState(() {
      _duel = duel;
      _stage = _Stage.versus;
    });
  }

  /// Decodes a card's portraits before its clock starts. A slow one is not
  /// waited for; one that fails to load makes the card unusable (false), so
  /// the controller swaps it for a card in words.
  Future<bool> _prepare(DuelQuestion card) async {
    final photos = [
      if (card.photo != null) card.photo!,
      ...?card.optionPhotos,
    ];
    if (photos.isEmpty || !mounted) return true;
    var failed = false;
    await Future.any([
      Future.wait([
        for (final p in photos)
          precacheImage(
            AssetImage(p),
            context,
            onError: (_, __) => failed = true,
          ),
      ]),
      Future<void>.delayed(const Duration(milliseconds: 600)),
    ]);
    return !failed;
  }

  void _onFinished(DuelController duel) {
    final save = (_save ?? const DuelSave()).afterMatch(
      won: duel.match.winner == DuelSide.you,
      bestChain: duel.match.stats(DuelSide.you).bestChain,
      profile: duel.profile,
      dealt: duel.dealt,
    );
    _save = save;
    _store(save);
  }

  void _onDuel() {
    if (_duel?.phase == DuelPhase.finished && _stage == _Stage.fight) {
      setState(() => _stage = _Stage.results);
    }
  }

  void _leaveDuel() {
    _duel?.dispose();
    setState(() {
      _duel = null;
      _stage = _Stage.lobby;
    });
  }

  /// A notification tap mid-fight: pause, and ask before the duel is lost.
  /// Staying leaves the fight paused, so the student resumes when ready.
  Future<bool> _confirmLeave() async {
    if (!mounted || _stage != _Stage.fight || _duel == null) return true;
    // A second tap while the question is up waits on the first answer.
    if (_asking) return false;
    _asking = true;
    _duel!.pause();
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave this duel?'),
        content: const Text(
          'Opening the alert ends the fight. It will not count.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Stay'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    _asking = false;
    if (leave != true || !mounted) return false;
    _leaveDuel();
    return true;
  }

  void _close() => context.canPop() ? context.pop() : context.go('/');

  /// The back gesture and the close buttons: one step back, and never out
  /// of a fight without asking.
  void _back() {
    switch (_stage) {
      case _Stage.lobby:
        _close();
      case _Stage.versus:
      case _Stage.results:
        _leaveDuel();
      case _Stage.review:
        setState(() => _stage = _Stage.results);
      case _Stage.fight:
        _duel?.pause();
    }
  }

  /// The last three seconds: a tick each, and the live countdown's haptics.
  void _onSecondsLeft(double? left) {
    final feedback = ref.read(feedbackProvider);
    if (left == null || left <= 0 || left > 3) {
      if (_lastSecond != null) feedback.resetCountdown();
      _lastSecond = null;
      return;
    }
    feedback.countdown(remainingSeconds: left);
    final second = left.ceil();
    if (second == _lastSecond) return;
    _lastSecond = second;
    feedback.play(PfMoment.duelTick);
  }

  // ---- Build ----

  @override
  Widget build(BuildContext context) {
    final pool = ref.watch(duelPoolProvider);
    final save = _save;
    final duel = _duel;
    final inFight = _stage == _Stage.versus || _stage == _Stage.fight;

    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        disableAnimations: media.disableAnimations || _reduceMotion,
      ),
      child: PopScope(
        canPop: _stage == _Stage.lobby,
        onPopInvoked: (didPop) {
          if (!didPop) _back();
        },
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: _stage == _Stage.fight
              ? SystemUiOverlayStyle.light
              : _stage == _Stage.versus || _stage == _Stage.results
                  ? SystemUiOverlayStyle.dark
                  : Theme.of(context).brightness == Brightness.dark
                      ? SystemUiOverlayStyle.light
                      : SystemUiOverlayStyle.dark,
          child: Scaffold(
            backgroundColor: inFight ? DuelColors.ground : null,
            appBar: switch (_stage) {
              _Stage.lobby => AppBar(
                  title: const Text('Duel'),
                  leading: IconButton(
                    tooltip: 'Close',
                    icon: const CloseButtonIcon(),
                    onPressed: _back,
                  ),
                ),
              _Stage.review => AppBar(
                  title: const Text('Review'),
                  leading: BackButton(onPressed: _back),
                ),
              _ => null,
            },
            body: switch (_stage) {
              _Stage.lobby => pool.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, __) => AppErrorView(
                    title: 'Duel is not ready',
                    message: 'The questions did not load. Try again.',
                    onRetry: () => ref.invalidate(duelPoolProvider),
                  ),
                  data: (pool) => save == null
                      ? const Center(child: CircularProgressIndicator())
                      : !pool.isPlayable
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(28),
                                child: Text(
                                  'Too few questions are free for a duel right '
                                  'now. Your class may be holding some back. '
                                  'Try again later.',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            )
                          : DuelLobby(
                              save: save,
                              pace: _pace,
                              onPace: _setPace,
                              onStart: () => _newDuel(pool),
                            ),
                ),
              _Stage.versus => DuelVersus(
                  pace: duel!.pace,
                  onClose: _leaveDuel,
                  onReady: () {
                    // Not the second half of a double tap on Start.
                    final shown = ref
                        .read(duelClockProvider)()
                        .difference(_versusSince!)
                        .abs();
                    if (shown < DuelRules.tapGuard) return;
                    setState(() => _stage = _Stage.fight);
                    unawaited(duel.start());
                  },
                ),
              _Stage.fight => DuelFight(
                  duel: duel!,
                  onLeave: _leaveDuel,
                  onSecondsLeft: _onSecondsLeft,
                ),
              _Stage.results => DuelResults(
                  match: duel!.match,
                  onRematch: () {
                    final ready = pool.valueOrNull;
                    ready == null || !ready.isPlayable
                        ? _leaveDuel()
                        : _newDuel(ready);
                  },
                  onReview: () => setState(() => _stage = _Stage.review),
                  onDone: _close,
                ),
              _Stage.review => DuelReview(match: duel!.match),
            },
          ),
        ),
      ),
    );
  }
}
