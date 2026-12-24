// The bundled official decks: ids, photos and curriculum links must hold
// together every time someone takes or leaves an office.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

void main() {
  final cards = <Map<dynamic, dynamic>>[
    for (final f in Directory('assets/content/decks').listSync())
      if (f is File && f.path.endsWith('.yaml'))
        for (final c in (loadYaml(f.readAsStringSync()) as Map)['cards'] as List)
          c as Map,
  ];
  final faces = cards.where((c) => (c['type'] ?? 'face') == 'face').toList();

  test('card ids are unique across every deck', () {
    final ids = cards.map((c) => c['id']).toList();
    expect(ids.toSet().length, ids.length);
  });

  test('every official has a bundled photo that belongs to them', () {
    final hits = (jsonDecode(
      File('assets/portraits/manifest.json').readAsStringSync(),
    ) as Map)['hits'] as List;
    final fileByName = {for (final h in hits) h['name']: h['file']};
    for (final c in faces) {
      final name = c['name'];
      expect(c['photo_url'], 'assets/portraits/${fileByName[name]}',
          reason: '$name',);
      expect(File(c['photo_url'] as String).existsSync(), true,
          reason: '$name',);
    }
  });

  // These ids belonged to people who have left office. Reusing one would give
  // the new person the old one's biography and review history.
  test('retired card ids are never reused', () {
    const retired = {
      'us-exec-attorney-general',
      'us-cabinet-labor',
      'us-cabinet-dhs',
      'us-eop-chief-of-staff',
      'us-eop-nsa',
      'us-eop-press-secretary',
    };
    expect(cards.map((c) => c['id']).toSet().intersection(retired), isEmpty);
  });

  test('every card the curriculum names exists', () {
    final ids = cards.map((c) => c['id']).toSet();
    final text = File('assets/content/curriculum/us_civics.yaml')
        .readAsStringSync();
    final named = [
      for (final m in RegExp(r'card_ids: \[([^\]]*)\]').allMatches(text))
        ...m.group(1)!.split(',').map((s) => s.trim()),
    ];
    expect(named, isNotEmpty);
    expect(named.where((id) => !ids.contains(id)), isEmpty);
  });
}
