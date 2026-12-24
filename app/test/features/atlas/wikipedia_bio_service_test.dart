// The biography cache must never show one person's text on another's card.

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/features/atlas/data/wikipedia_bio_service.dart';

import '../../helpers/fake_asset_bundle.dart';

void main() {
  // The test binding answers every HTTP request with a 400, so these run as
  // if the phone were offline.
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.cardsDao.upsertCard(LocalCardsCompanion.insert(
      id: 'card',
      deckId: 'deck',
      externalId: 'card',
      politicianName: 'Jane Doe',
      title: 'Chief Tester',
      sourceUrl: 'https://example.gov',
      updatedAt: 0,
    ),);
    await db.politicianBiosDao.upsert(const PoliticianBiosCompanion(
      cardId: Value('card'),
      wikidataQid: Value('Q1'),
      wikipediaTitle: Value('Jane Doe (actor)'),
      wikipediaUrl: Value('https://example.org/actor'),
      bioExtract: Value('Jane Doe is an actor.'),
    ),);
  });
  tearDown(() => db.close());

  WikipediaBioService service(String qid) => WikipediaBioService(
        db,
        bundle: FakeAssetBundle({
          'assets/portraits/manifest.json': jsonEncode({
            'hits': [
              {'name': 'Jane Doe', 'qid': qid},
            ],
          }),
        }),
      );

  test('a cached biography of the right person is kept', () async {
    final bio = await service('Q1').ensureBio('card');
    expect(bio!.bioExtract, 'Jane Doe is an actor.');
  });

  test('a cached biography of a namesake is dropped, even offline', () async {
    final bio = await service('Q2').ensureBio('card');
    expect(bio!.wikidataQid, 'Q2');
    expect(bio.bioExtract, isNull);
    expect(bio.wikipediaTitle, isNull);
    expect(bio.wikipediaUrl, isNull);
  });

  test('the Chief Justice is linked to the Chief Justice', () {
    final hits = (jsonDecode(
      File('assets/portraits/manifest.json').readAsStringSync(),
    ) as Map)['hits'] as List;
    final roberts = hits.singleWhere((h) => (h as Map)['name'] == 'John Roberts');
    expect((roberts as Map)['qid'], 'Q11153');
  });
}
