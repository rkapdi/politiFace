// lib/features/today/application/today_providers.dart
//
// What the Today screen needs beyond Home's own providers: the lead
// Washington story, and the index of bundled portraits that the order
// reader uses. The lead card itself never shows a portrait.
//
// Portraits are only ever bundled assets. Two sets exist:
//   - assets/portraits/: large official portraits of the top officials
//     (the president, the cabinet, the justices, congressional leaders),
//     found by name through the manifest beside them.
//   - assets/content/portraits/congress/: small portraits of every member
//     of Congress, named by bioguide id.

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../atlas/data/atlas_reference_loader.dart';
import '../../pulse/presentation/pulse_screen.dart' show pulseLiveProvider;
import '../domain/washington_story.dart';

class WashingtonPortrait {
  const WashingtonPortrait({required this.asset, required this.large});

  final String asset;

  /// Large enough to fill the card. Small portraits are shown inset.
  final bool large;
}

class PortraitIndex {
  const PortraitIndex({required this.officials, required this.members});

  static const empty = PortraitIndex(officials: {}, members: {});

  static const _officialDir = 'assets/portraits';
  static const _memberDir = 'assets/content/portraits/congress';

  /// Normalised name to asset path.
  final Map<String, String> officials;

  /// Bioguide ids that have a bundled portrait.
  final Set<String> members;

  static String _normalise(String s) =>
      s.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();

  /// "donald j trump" and "donald trump" both become "donald trump".
  static String _firstLast(String normalised) {
    final parts = normalised.split(' ');
    return parts.length < 2 ? normalised : '${parts.first} ${parts.last}';
  }

  static Future<PortraitIndex> load(AssetBundle bundle) async {
    final officials = <String, String>{};
    try {
      final manifest = jsonDecode(
        await bundle.loadString('$_officialDir/manifest.json'),
      ) as Map<String, dynamic>;
      for (final hit in manifest['hits'] as List? ?? const []) {
        if (hit is! Map) continue;
        final name = hit['name'];
        final file = hit['file'];
        if (name is! String || file is! String) continue;
        final key = _normalise(name);
        officials[key] = '$_officialDir/$file';
        officials.putIfAbsent(_firstLast(key), () => '$_officialDir/$file');
      }
    } catch (_) {
      // No manifest: stories simply get no large portrait.
    }
    final members = <String>{};
    try {
      final assets = await AssetManifest.loadFromAssetBundle(bundle);
      for (final key in assets.listAssets()) {
        if (key.startsWith('$_memberDir/') && key.endsWith('.jpg')) {
          members.add(key.substring(_memberDir.length + 1, key.length - 4));
        }
      }
    } catch (_) {
      // No asset manifest (a bare test bundle): no member portraits.
    }
    return PortraitIndex(officials: officials, members: members);
  }

  /// The large official portrait of the person called [name], or null.
  String? officialFor(String name) {
    final key = _normalise(name);
    return officials[key] ?? officials[_firstLast(key)];
  }

  /// The portrait for the person a story is tied to, or null.
  WashingtonPortrait? forStory(WashingtonStory story) {
    final name = story.personName;
    if (name != null) {
      final asset = officialFor(name);
      if (asset != null) return WashingtonPortrait(asset: asset, large: true);
    }
    final id = story.personId;
    if (id != null && members.contains(id)) {
      return WashingtonPortrait(asset: '$_memberDir/$id.jpg', large: false);
    }
    return null;
  }
}

final portraitIndexProvider = FutureProvider<PortraitIndex>(
  (ref) => PortraitIndex.load(rootBundle),
);

class WashingtonLead {
  const WashingtonLead({required this.story, required this.storiesToday});

  final WashingtonStory story;

  /// How many stories share the lead's day, the lead included.
  final int storiesToday;
}

/// The story Today leads with, or null when there is nothing to show.
/// It comes from the bundled content straight away; when the live feed
/// answers, the provider rebuilds and the card freshens in place. Nothing
/// here waits on the network.
final washingtonLeadProvider =
    FutureProvider.autoDispose<WashingtonLead?>((ref) async {
  // Not awaited: whatever the feed has so far (nothing, on a cold start).
  final live = ref.watch(pulseLiveProvider).valueOrNull;
  AtlasReference? reference;
  try {
    reference = await ref.watch(atlasReferenceProvider.future);
  } catch (_) {
    // Bundled content unreadable: the live feed may still have a story.
  }

  final stories = washingtonStories(reference: reference, live: live);
  final lead = pickLeadStory(stories);
  if (lead == null) return null;
  return WashingtonLead(
    story: lead,
    storiesToday: stories.where((s) => s.day == lead.day).length,
  );
});
