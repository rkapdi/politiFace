// lib/features/duel/domain/duel_question.dart
//
// One card in a duel. Exam questions and "who is who" cards share this
// shape, so the match rules and the fight screen never care which it is.

import '../../fcle/domain/fcle_question.dart';

enum DuelFormat {
  /// A published FCLE question.
  exam,

  /// Show a face, pick the name.
  faceToName,

  /// Show a name, pick the role.
  nameToRole,

  /// Show a role, pick the face.
  roleToFace,

  /// "Name is the Role." True or false, in quickfire and tiebreaks.
  trueFalse,
}

class DuelQuestion {
  const DuelQuestion({
    required this.id,
    required this.format,
    required this.topic,
    required this.stem,
    required this.options,
    required this.answerIndex,
    required this.explanation,
    required this.citation,
    required this.seconds,
    this.difficulty = 2,
    this.photo,
    this.optionPhotos,
    this.exam,
    this.cardId,
  });

  /// Unique within the pool: the exam question's slug, or the card's id
  /// with the format in front.
  final String id;
  final DuelFormat format;

  /// The label on the card ("American Democracy", "Who is who").
  final String topic;
  final String stem;
  final List<String> options;
  final int answerIndex;
  final String explanation;
  final String citation;

  /// The standard clock for this card, scaled to how much there is to read.
  final int seconds;
  final int difficulty;

  /// Portrait asset shown with the question ([DuelFormat.faceToName]).
  final String? photo;

  /// Portrait assets, one per option ([DuelFormat.roleToFace]).
  final List<String>? optionPhotos;

  /// The exam question behind an [DuelFormat.exam] card.
  final FcleQuestion? exam;

  /// The study card behind a "who is who" card.
  final String? cardId;

  bool get isQuick => format == DuelFormat.trueFalse;

  String get answer => options[answerIndex];
}
