// lib/features/duel/data/duel_store.dart
//
// What Duel keeps, on this device only: a plain win record, what Quill has
// learned about the student's level, the clock they picked and which cards
// came up lately. None of it is ever sent anywhere. Duel answers go to
// neither the answer log nor the outbox, so they cannot reach readiness,
// the streak or any class view.

import 'dart:convert';

import '../../../core/database/drift/app_database.dart';
import '../domain/duel_rules.dart';
import '../domain/quill.dart';

class DuelSave {
  const DuelSave({
    this.fights = 0,
    this.wins = 0,
    this.bestChain = 0,
    this.pace,
    this.profile = const QuillProfile(),
    this.recent = const [],
  });

  factory DuelSave.fromJson(Map<String, Object?> json) {
    int count(String k) => switch (json[k]) {
          final num n when n >= 0 => n.toInt(),
          _ => 0,
        };
    double share(String k, double or, double min, double max) =>
        switch (json[k]) {
          final num n when n.isFinite => n.toDouble().clamp(min, max),
          _ => or,
        };
    const fresh = QuillProfile();
    final fights = count('fights');
    return DuelSave(
      fights: fights,
      wins: count('wins').clamp(0, fights),
      bestChain: count('bestChain'),
      pace: DuelPace.values.where((p) => p.name == json['pace']).firstOrNull,
      profile: QuillProfile(
        accuracy: share('accuracy', fresh.accuracy, 0, 1),
        pace: share('speed', fresh.pace, 0, 1),
        edge: share('edge', fresh.edge, -0.20, 0.30),
      ),
      recent: switch (json['recent']) {
        final List<Object?> l => l.whereType<String>().toList(),
        _ => const [],
      },
    );
  }

  final int fights;
  final int wins;
  final int bestChain;

  /// The clock the student chose; null until they choose one.
  final DuelPace? pace;
  final QuillProfile profile;

  /// Ids of cards dealt lately, newest last.
  final List<String> recent;

  static const _recentKept = 40;

  Map<String, Object?> toJson() => {
        'fights': fights,
        'wins': wins,
        'bestChain': bestChain,
        'pace': pace?.name,
        'accuracy': profile.accuracy,
        'speed': profile.pace,
        'edge': profile.edge,
        'recent': recent,
      };

  DuelSave withPace(DuelPace pace) => _copy(pace: pace);

  DuelSave afterMatch({
    required bool won,
    required int bestChain,
    required QuillProfile profile,
    required List<String> dealt,
  }) {
    final all = [
      ...recent.where((id) => !dealt.contains(id)),
      ...dealt,
    ];
    return _copy(
      fights: fights + 1,
      wins: wins + (won ? 1 : 0),
      bestChain: bestChain > this.bestChain ? bestChain : this.bestChain,
      profile: profile.afterMatch(studentWon: won),
      recent: all.length > _recentKept
          ? all.sublist(all.length - _recentKept)
          : all,
    );
  }

  DuelSave _copy({
    int? fights,
    int? wins,
    int? bestChain,
    DuelPace? pace,
    QuillProfile? profile,
    List<String>? recent,
  }) =>
      DuelSave(
        fights: fights ?? this.fights,
        wins: wins ?? this.wins,
        bestChain: bestChain ?? this.bestChain,
        pace: pace ?? this.pace,
        profile: profile ?? this.profile,
        recent: recent ?? this.recent,
      );
}

class DuelStore {
  DuelStore(this._db);

  final AppDatabase _db;

  /// Cleared on sign-out with the rest of the student's local state.
  static const metaKey = 'duel.save';

  /// Never throws: an unreadable save starts over.
  Future<DuelSave> load() async {
    final raw = await _db.metaDao.get(metaKey);
    if (raw == null) return const DuelSave();
    try {
      final json = jsonDecode(raw);
      return json is Map<String, Object?>
          ? DuelSave.fromJson(json)
          : const DuelSave();
    } on FormatException {
      return const DuelSave();
    }
  }

  Future<void> save(DuelSave s) =>
      _db.metaDao.set(metaKey, jsonEncode(s.toJson()));
}
