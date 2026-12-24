// lib/features/duel/data/duel_officials.dart
//
// Who may appear in Duel's "who is who" cards.
//
// A duel marks an answer right or wrong in a second, so a card about
// someone who has left the job would punish a student for knowing the
// news. Only offices checked by hand are listed, and the list stops being
// used after [duelOfficialsGoodUntil]: from then on a duel plays exam
// questions only, until somebody checks the list again and moves the date.
//
// To refresh: confirm every office below against the official sources on
// its study card, fix the deck YAML first if a card is out of date, then
// edit this list and both dates.

/// The day every office below was last confirmed.
final duelOfficialsCheckedOn = DateTime(2026, 12, 19);

/// The last day the list is trusted.
final duelOfficialsGoodUntil = DateTime(2027, 3, 19);

/// Study-card ids (the `id` in assets/content/decks).
///
/// Left out on purpose, because their deck cards name someone who no longer
/// holds the office: Attorney General, Labor, Homeland Security, Chief of
/// Staff, National Security Advisor, Press Secretary. The congressional
/// leaders are out until the 120th Congress has chosen its own
/// (January 2027).
const duelOfficialCardIds = <String>[
  'us-exec-president',
  'us-exec-vice-president',
  'us-exec-sec-state',
  'us-exec-sec-defense',
  'us-cabinet-treasury',
  'us-cabinet-interior',
  'us-cabinet-agriculture',
  'us-cabinet-commerce',
  'us-cabinet-hhs',
  'us-cabinet-hud',
  'us-cabinet-transportation',
  'us-cabinet-energy',
  'us-cabinet-education',
  'us-cabinet-va',
  'us-eop-omb',
  'us-eop-ustr',
  'us-scotus-roberts',
  'us-scotus-thomas',
  'us-scotus-alito',
  'us-scotus-sotomayor',
  'us-scotus-kagan',
  'us-scotus-gorsuch',
  'us-scotus-kavanaugh',
  'us-scotus-barrett',
  'us-scotus-jackson',
];

bool duelOfficialsTrustedOn(DateTime day) =>
    day.isBefore(duelOfficialsGoodUntil.add(const Duration(days: 1)));
