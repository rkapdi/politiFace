// lib/features/duel/application/duel_providers.dart

import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/database/drift/app_database.dart';
import '../../fcle/application/fcle_providers.dart';
import '../data/duel_officials.dart';
import '../data/duel_store.dart';
import '../domain/duel_dealer.dart';

final duelStoreProvider =
    Provider<DuelStore>((ref) => DuelStore(ref.watch(databaseProvider)));

/// Replaceable in tests, to make a duel repeat exactly.
final duelRandomProvider = Provider<Random>((ref) => Random());

/// The clock a fight runs on. Replaceable in tests.
final duelClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Today, for how long the officials list is trusted. Replaceable in tests.
final duelTodayProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// What a duel is dealt from. Exam questions come from
/// [practiceBankProvider], never the raw bank: a question a class has held
/// back must not turn up in a fight.
final duelPoolProvider = FutureProvider.autoDispose<DuelPool>((ref) async {
  final bank = await ref.watch(practiceBankProvider.future);
  final trusted = duelOfficialsTrustedOn(ref.watch(duelTodayProvider)());
  final cards = trusted
      ? await ref
          .watch(databaseProvider)
          .cardsDao
          .cardsByExternalIds(duelOfficialCardIds)
      : const <LocalCard>[];
  return DuelPool(
    questions: bank.all,
    people: [
      for (final c in cards)
        if (c.isActive && (c.photoUrl ?? '').startsWith('assets/'))
          DuelPerson(
            cardId: c.externalId,
            name: c.politicianName,
            title: c.title,
            photo: c.photoUrl!,
            gender: c.gender,
            fact: c.oneLiner,
            source: c.sourceUrl,
          ),
    ],
  );
});
