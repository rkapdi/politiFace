// lib/features/duel/domain/duel_dealer.dart
//
// Picks and builds the cards for one duel: which exam questions fit a
// fight, how a "who is who" card gets its wrong answers, and no repeats.

import 'dart:math';

import '../../fcle/domain/fcle_question.dart';
import 'duel_question.dart';
import 'duel_rules.dart';

/// An official, as the dealer needs them.
class DuelPerson {
  const DuelPerson({
    required this.cardId,
    required this.name,
    required this.title,
    required this.photo,
    required this.gender,
    required this.fact,
    required this.source,
  });

  final String cardId;
  final String name;
  final String title;
  final String photo;
  final String? gender;

  /// One line about the job, for the review afterwards.
  final String? fact;
  final String source;
}

/// Topics that deserve better than a cartoon fight. A question that touches
/// one is never dealt in a duel (it still appears in practice and mocks).
final _sensitive = RegExp(
  'slave|segregat|internment|korematsu|dred scott|plessy|jim crow|lynch|'
  'abortion|roe v|trail of tears|indian removal|holocaust|genocide|racial|'
  'racis|japanese american|three-fifths compromise|fugitive|emancipation|'
  'massacre|9/11|terror|separate but equal|native american',
  caseSensitive: false,
);

/// Options that only make sense in their printed order or place.
final _fixedOrder = RegExp(
  r'\b(all|none|both|neither) of (them|these|those|the)\b|'
  r'\bthe above\b|\b[A-D] and [A-D]\b',
  caseSensitive: false,
);

/// An explanation that says "Option a is wrong" needs the printed order too.
final _namesALetter = RegExp(
  r'\b(options?|choices?) \(?[a-d]\b',
  caseSensitive: false,
);

/// Questions that answer each other: at most one of a group in a duel.
const duelGiveaways = <Set<String>>[
  {'amdem-due-process-06', 'usconst-5th-due-process-09'},
  {'amdem-consent-governed-001', 'founddocs-consent-governed-ideal-12'},
  {'founddocs-articles-notax-01', 'founddocs-articles-weakness-tax-08'},
  {
    'amdem-declaration-natural-rights-09',
    'founddocs-decl-unalienable-01',
    'amdem-natural-law-locke-05',
    'amdem-locke-social-contract-04',
  },
  {'amdem-checks-balances-07', 'founddocs-fed51-ambition-01'},
];

final _namesAParty = RegExp('republican|democrat', caseSensitive: false);

/// Whether an exam question can be read and answered against a short clock.
bool fitsADuel(FcleQuestion q) =>
    q.stem.trim().length <= 200 &&
    q.options.length >= 2 &&
    q.options.every((o) => o.text.length <= 75) &&
    q.options.where((o) => o.key == q.answerKey).length == 1 &&
    !_sensitive.hasMatch(
      [q.stem, q.explanation, for (final o in q.options) o.text].join(' '),
    );

/// Everything a duel may be dealt from.
class DuelPool {
  DuelPool({
    required Iterable<FcleQuestion> questions,
    required Iterable<DuelPerson> people,
  })  : exam = questions.where(fitsADuel).toList(growable: false),
        people = people.toList(growable: false);

  final List<FcleQuestion> exam;
  final List<DuelPerson> people;

  /// Enough distinct exam questions for a full three rounds.
  static const minExam = 12;

  bool get isPlayable => exam.length >= minExam;

  /// "Who is who" needs enough people to build fair wrong answers.
  bool get hasPeople => people.length >= 8;
}

class DuelDealer {
  DuelDealer({
    required this.pool,
    required Random random,
    Set<String> recent = const {},
    this.facesAllowed = true,
  })  : _random = random,
        _recent = recent;

  final DuelPool pool;
  final Random _random;

  /// Cards dealt in the last few duels: used only when nothing else is left.
  final Set<String> _recent;

  /// False under a screen reader: a portrait cannot be described without
  /// giving the answer away, so those cards become name cards.
  final bool facesAllowed;

  final _dealt = <String>{};

  /// Names of everyone asked about in this duel, in any format: "Who is
  /// this?" must not answer the true or false that follows it.
  final _asked = <String>{};

  List<String> get dealt => _dealt.toList(growable: false);

  /// The five slots of a round. The third is quickfire: several fast cards.
  static const slots = 5;
  static const quickfireSlot = 3;

  DuelQuestion exam({bool hard = false}) {
    String key(FcleQuestion q) => 'exam:${q.id}';
    bool unspoiled(FcleQuestion q) => !duelGiveaways.any(
          (g) =>
              g.contains(q.id) &&
              g.any((id) => id != q.id && _dealt.contains('exam:$id')),
        );
    // Best first: what this duel still needs most is a question it has not
    // dealt and has not given away.
    final open = pool.exam
        .where((q) => !_dealt.contains(key(q)) && unspoiled(q))
        .toList();
    final wanted = hard ? open.where((q) => q.difficulty >= 3).toList() : open;
    return _examCard(
      _pick(
        wanted.isNotEmpty
            ? wanted
            : open.isNotEmpty
                ? open
                : pool.exam,
        key,
      ),
    );
  }

  /// The "who is who" card for [round]; its format rotates by round.
  DuelQuestion who(int round) {
    if (!pool.hasPeople) return exam();
    final formats = facesAllowed
        ? const [
            DuelFormat.faceToName,
            DuelFormat.nameToRole,
            DuelFormat.roleToFace,
          ]
        : const [DuelFormat.nameToRole];
    return switch (formats[(round - 1) % formats.length]) {
      DuelFormat.faceToName => _faceToName(),
      DuelFormat.roleToFace => _roleToFace(),
      _ => _nameToRole(),
    };
  }

  /// A "who is who" card with no portrait: what a card whose portrait
  /// would not load is swapped for.
  DuelQuestion whoInWords() => pool.hasPeople ? _nameToRole() : exam();

  /// A true or false card.
  DuelQuestion quick() {
    if (!pool.hasPeople) return exam();
    final p = _person('tf');
    final isTrue = _random.nextBool();
    final claimed = isTrue ? p.title : _otherTitles(p).first;
    final claim = '${p.name} is ${_withArticle(claimed)}.';
    return DuelQuestion(
      id: 'tf:${p.cardId}',
      format: DuelFormat.trueFalse,
      topic: 'True or false',
      stem: claim,
      options: const ['True', 'False'],
      answerIndex: isTrue ? 0 : 1,
      explanation: _about(p),
      citation: p.source,
      seconds: DuelRules.quickSeconds,
      cardId: p.cardId,
    );
  }

  /// The cards for one slot of a round.
  List<DuelQuestion> slot(int slot, {required int round}) => switch (slot) {
        1 => [who(round)],
        quickfireSlot when pool.hasPeople => [
            for (var i = 0; i < DuelRules.quickfireCards; i++) quick(),
          ],
        _ => [exam()],
      };

  // ---- Picking ----

  /// A random item not dealt yet in this duel, preferring ones not seen in
  /// recent duels. When everything has been dealt it starts over rather
  /// than fail.
  T _pick<T>(List<T> from, String Function(T) key) {
    assert(from.isNotEmpty, 'nothing to deal from');
    final unseen = from.where((x) => !_dealt.contains(key(x))).toList();
    final fresh = unseen.where((x) => !_recent.contains(key(x))).toList();
    final choices = fresh.isNotEmpty
        ? fresh
        : unseen.isNotEmpty
            ? unseen
            : from;
    final picked = choices[_random.nextInt(choices.length)];
    _dealt.add(key(picked));
    return picked;
  }

  DuelPerson _person(String format, [bool Function(DuelPerson)? where]) {
    final able = where == null ? pool.people : pool.people.where(where);
    final unasked = able.where((p) => !_asked.contains(p.name)).toList();
    final p = _pick(
      unasked.isEmpty ? able.toList() : unasked,
      (p) => '$format:${p.cardId}',
    );
    _asked.add(p.name);
    return p;
  }

  // ---- Building ----

  DuelQuestion _examCard(FcleQuestion q) {
    final options = [...q.options];
    if (!options.any((o) => _fixedOrder.hasMatch(o.text)) &&
        !_namesALetter.hasMatch(q.explanation)) {
      options.shuffle(_random);
    }
    return DuelQuestion(
      id: 'exam:${q.id}',
      format: DuelFormat.exam,
      topic: _shortTopic(q.domain),
      stem: q.stem.trim(),
      options: [for (final o in options) o.text],
      answerIndex: options.indexWhere((o) => o.key == q.answerKey),
      explanation: q.explanation.trim(),
      citation: q.citation,
      seconds: DuelRules.examSeconds(
        q.stem.trim().length +
            q.options.fold(0, (sum, o) => sum + o.text.length),
      ),
      difficulty: q.difficulty,
      exam: q,
    );
  }

  static String _shortTopic(FcleDomain d) => switch (d) {
        FcleDomain.americanDemocracy => 'American Democracy',
        FcleDomain.usConstitution => 'U.S. Constitution',
        FcleDomain.foundingDocuments => 'Founding Documents',
        FcleDomain.landmarkImpact => 'Landmark Cases',
      };

  DuelQuestion _faceToName() {
    final p = _person('face');
    final (options, answer) =
        _mix(p.name, _similar(p).take(3).map((o) => o.name));
    return _whoCard(
      p,
      id: 'face:${p.cardId}',
      format: DuelFormat.faceToName,
      stem: 'Who is this?',
      options: options,
      answer: answer,
      seconds: DuelRules.faceSeconds,
      photo: p.photo,
    );
  }

  DuelQuestion _nameToRole() {
    final p = _person('role');
    final (options, answer) = _mix(p.title, _otherTitles(p).take(3));
    return _whoCard(
      p,
      id: 'role:${p.cardId}',
      format: DuelFormat.nameToRole,
      stem: 'What is ${p.name}’s job?',
      options: options,
      answer: answer,
      seconds: DuelRules.roleSeconds,
    );
  }

  DuelQuestion _roleToFace() {
    // "Who is the Associate Justice?" has nine right answers, so only
    // offices one person holds.
    final p = _person('pick', _holdsAlone);
    final people = [p, ..._similar(p).take(3)]..shuffle(_random);
    return _whoCard(
      p,
      id: 'pick:${p.cardId}',
      format: DuelFormat.roleToFace,
      stem: 'Who is ${_withArticle(p.title)}?',
      options: [for (final o in people) o.name],
      answer: people.indexOf(p),
      seconds: DuelRules.roleSeconds,
      optionPhotos: [for (final o in people) o.photo],
    );
  }

  DuelQuestion _whoCard(
    DuelPerson p, {
    required String id,
    required DuelFormat format,
    required String stem,
    required List<String> options,
    required int answer,
    required int seconds,
    String? photo,
    List<String>? optionPhotos,
  }) =>
      DuelQuestion(
        id: id,
        format: format,
        topic: 'Who is who',
        stem: stem,
        options: options,
        answerIndex: answer,
        explanation: _about(p),
        citation: p.source,
        seconds: seconds,
        photo: photo,
        optionPhotos: optionPhotos,
        cardId: p.cardId,
      );

  (List<String>, int) _mix(String answer, Iterable<String> wrong) {
    final options = [answer, ...wrong]..shuffle(_random);
    return (options, options.indexOf(answer));
  }

  bool _holdsAlone(DuelPerson p) =>
      pool.people.where((o) => o.title == p.title).length == 1;

  /// Everyone else, the same gender first, so a face never gives itself
  /// away by being the odd one out.
  List<DuelPerson> _similar(DuelPerson p) {
    final others = pool.people.where((o) => o.name != p.name).toList()
      ..shuffle(_random);
    return [
      ...others.where((o) => o.gender == p.gender),
      ...others.where((o) => o.gender != p.gender),
    ];
  }

  /// Titles [p] does not hold, each once.
  List<String> _otherTitles(DuelPerson p) {
    final held = {
      for (final o in pool.people)
        if (o.name == p.name) o.title,
    };
    return {for (final o in pool.people) o.title}.difference(held).toList()
      ..shuffle(_random);
  }

  String _withArticle(String title) {
    final holders = pool.people.where((o) => o.title == title).length;
    if (holders <= 1) return 'the $title';
    return RegExp('^[AEIOU]').hasMatch(title) ? 'an $title' : 'a $title';
  }

  String _about(DuelPerson p) {
    final fact = p.fact;
    final lead = '${p.name} is ${_withArticle(p.title)}.';
    return fact == null || fact.isEmpty || _namesAParty.hasMatch(fact)
        ? lead
        : '$lead $fact';
  }
}
