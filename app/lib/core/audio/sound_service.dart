// lib/core/audio/sound_service.dart
//
// Seven short UI sounds, plus the Duel set (loaded only when Duel opens). Screens do not call this directly: they name a
// moment through PfFeedback (core/feedback/pf_feedback.dart), which plays
// the matching sound and haptic together. The sounds
// were made by the founders for Politiface (Oct 2026), trimmed and
// level-matched, and committed under app/assets/audio/ (they replace the
// earlier synthesized set from scripts/generate_sounds.py). Playback is fire-and-forget and every
// failure path degrades to silence: sound is never load-bearing feedback
// (color + icon + haptic + semantics announcements carry the information).

import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../features/settings/data/settings_service.dart';

/// The app's sound effects, one asset per effect.
enum SoundEffect {
  /// Card flip to reveal the answer (paper turn).
  flip('flip.wav', 400),

  /// Correct answer reveal (single woodblock tick).
  correct('correct.wav', 360),

  /// Incorrect answer reveal (muted felt thud, neutral not punitive).
  /// Kept under half a second so it never runs into the next question.
  incorrect('incorrect.wav', 480),

  /// Day complete / session summary (two-note woody resolve).
  complete('complete.wav', 720),

  /// Mock FCLE pass (fanfare).
  milestone('milestone.wav', 840),

  /// Joined a class, or a live session is starting (welcome chime).
  joined('joined.wav', 690),

  /// Streak milestone: a day-streak milestone, or several right answers in
  /// a row (rimshot).
  streak('streak.wav', 820),

  // ---- Duel (built by scripts/build_duel_sounds.py) ----

  /// A round is called (bell).
  duelRound('duel_round.wav', 1087, onDemand: true),

  /// "Take the floor!"
  duelFloor('duel_floor.wav', 382, onDemand: true),

  /// An answer locked in.
  duelLock('duel_lock.wav', 141, onDemand: true),

  /// One of the last seconds on the clock.
  duelTick('duel_tick.wav', 155, onDemand: true),

  /// A point lands. The impact is [duelImpactMs] into the file.
  duelHit('duel_hit.wav', 630, onDemand: true),

  /// A fast point lands.
  duelHitSnap('duel_hit_snap.wav', 450, onDemand: true),

  /// A wrong answer.
  duelStumble('duel_stumble.wav', 896, onDemand: true),

  /// Three or more right in a row.
  duelChain('duel_chain.wav', 431, onDemand: true),

  /// The Gavel is full.
  duelGavelReady('duel_gavel_ready.wav', 401, onDemand: true),

  /// The Gavel is raised.
  duelGavelDrop('duel_gavel_drop.wav', 501, onDemand: true),

  /// The Gavel lands.
  duelGavelLand('duel_gavel_land.wav', 1461, onDemand: true),

  /// The last hit of a round.
  duelKo('duel_ko.wav', 1146, onDemand: true),

  /// The clock ran out.
  duelTime('duel_time.wav', 399, onDemand: true),

  /// Quickfire or a tiebreak begins.
  duelQuickfire('duel_quickfire.wav', 211, onDemand: true),

  /// The duel is won.
  duelWin('duel_win.wav', 2600, onDemand: true),

  /// The duel is lost.
  duelLose('duel_lose.wav', 811, onDemand: true);

  const SoundEffect(this.file, this.lengthMs, {this.onDemand = false});
  final String file;

  /// Length of the recording in milliseconds, rounded up. PfFeedback uses
  /// it to keep two celebration sounds from playing on top of each other.
  final int lengthMs;

  /// Loaded when Duel opens instead of at launch.
  final bool onDemand;

  /// How far into a Duel hit the impact sits; the swing comes first.
  static const duelImpactMs = 180;

  /// Asset path relative to the audioplayers asset prefix (`assets/`).
  String get assetPath => 'audio/$file';
}

/// Preloads every effect into [AudioPool]s and plays them with a
/// synchronous, no-throw, fire-and-forget [play].
///
/// The iOS audio session is `ambient`: sounds respect the ringer switch and
/// mix under (never interrupt) whatever the student is already listening to.
/// If [init] fails for any reason (missing plugin in widget tests, asset
/// load failure, session error), every [play] is a silent no-op.
class SoundService {
  /// Cached preference so [play] never awaits the database. Pushed by
  /// [SoundEnabledNotifier]; default ON matches the unset preference.
  bool enabled = true;

  Future<void>? _init;
  bool _duelLoading = false;
  final Map<SoundEffect, AudioPool> _pools = {};

  /// Warm up the audio session and preload every effect so the first real
  /// play has no load hit. Safe to call more than once; only the first call
  /// does work. Never throws.
  Future<void> init() => _init ??= _initOnce();

  Future<void> _initOnce() async {
    try {
      // `ambient` respects the ringer switch and mixes with other audio by
      // AVFoundation semantics. audioplayers 6.4 asserts if mixWithOthers is
      // also passed explicitly with ambient, so options stay empty here.
      // (Android config is future-proofing; the app is iOS-only today.)
      await AudioPlayer.global.setAudioContext(
        AudioContext(
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.ambient,
          ),
          android: const AudioContextAndroid(
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.assistanceSonification,
            audioFocus: AndroidAudioFocus.none,
          ),
        ),
      );
      for (final effect in SoundEffect.values) {
        if (!effect.onDemand) await _load(effect);
      }
    } on Object catch (e) {
      // No plugin (widget tests), asset missing, or session failure:
      // degrade to a silent no-op. Sound is never load-bearing.
      debugPrint('[sound] init failed, sounds disabled: $e');
      _pools.clear();
    }
  }

  Future<void> _load(SoundEffect effect) async {
    _pools[effect] = await AudioPool.createFromAsset(
      path: effect.assetPath,
      maxPlayers:
          (effect == SoundEffect.correct || effect == SoundEffect.incorrect)
              ? 2
              : 1,
    );
  }

  /// What Duel calls when it opens. Duel can be the first screen (a link,
  /// or a restored route) with no tab shell behind it to set up audio, so
  /// it sets up the iOS audio session itself before loading its sounds.
  Future<void> prepareDuel() async {
    await init();
    await loadDuel();
  }

  /// Loads the Duel set. Safe to call each time Duel opens: it loads only
  /// what is missing. Never throws; a sound that will not load is silent.
  Future<void> loadDuel() async {
    if (_duelLoading) return;
    _duelLoading = true;
    for (final effect in SoundEffect.values) {
      if (!effect.onDemand || _pools.containsKey(effect)) continue;
      try {
        await _load(effect);
      } on Object catch (e) {
        debugPrint('[sound] ${effect.name} unavailable: $e');
      }
    }
    _duelLoading = false;
  }

  /// Fire-and-forget playback. Synchronous, never throws, never awaited in
  /// a UI path. No-op when the toggle is off or [init] did not complete.
  void play(SoundEffect effect) {
    if (!enabled) return;
    final pool = _pools[effect];
    if (pool == null) return;
    unawaited(
      pool.start().then<void>((_) {}).catchError((Object e) {
        debugPrint('[sound] play(${effect.name}) failed: $e');
      }),
    );
  }
}

final soundServiceProvider = Provider<SoundService>((ref) => SoundService());

/// Whether sound effects are enabled. Default ON; persisted via
/// [SettingsService] in app_meta. Modeled on [ThemeModeNotifier]: async
/// load in the constructor, [set] persists and pushes the cached bool into
/// [SoundService] so playback never touches the database.
final soundEnabledProvider = StateNotifierProvider<SoundEnabledNotifier, bool>(
  (ref) => SoundEnabledNotifier(
    SettingsService(ref.read(databaseProvider)),
    ref.read(soundServiceProvider),
  ),
);

class SoundEnabledNotifier extends StateNotifier<bool> {
  SoundEnabledNotifier(this._settings, this._sound) : super(true) {
    _load();
  }

  final SettingsService _settings;
  final SoundService _sound;

  /// True once the user has toggled explicitly; the async initial load must
  /// never clobber a choice made while it was still in flight.
  bool _userSet = false;

  Future<void> _load() async {
    final enabled = await _settings.soundEffectsEnabled();
    if (_userSet || !mounted) return;
    _sound.enabled = enabled;
    state = enabled;
  }

  Future<void> set(bool value) async {
    _userSet = true;
    state = value;
    _sound.enabled = value;
    await _settings.setSoundEffectsEnabled(value);
  }
}
