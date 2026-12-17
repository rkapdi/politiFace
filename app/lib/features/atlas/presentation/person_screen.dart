// lib/features/atlas/presentation/person_screen.dart
//
// The person page: everything renders instantly from the local people
// table. Header, facts, leadership posts, committees, the full career
// timeline, and primary-source links. No runtime fetches. Names, roles
// and party come from the data; party is shown as a word, never a colour.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/content/us_states.dart';
import '../../../core/database/drift/app_database.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../../core/reports/content_report.dart';
import '../../decks/application/deck_providers.dart';
import '../../decks/presentation/deck_browser_screen.dart';
import '../../shared/widgets/card_avatar.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/report_problem_button.dart';
import '../application/people_providers.dart';

class PersonScreen extends ConsumerWidget {
  const PersonScreen({required this.personId, super.key});

  final String personId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final person = ref.watch(personProvider(personId));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        actions: [
          ReportProblemButton(
            target: ContentReportTarget(
              type: ReportContentType.member,
              id: personId,
              surface: 'person',
            ),
          ),
          const SizedBox(width: PfSpace.sm),
        ],
      ),
      body: person.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const Center(child: Text('Could not load profile.')),
        data: (p) => p == null
            ? const Center(child: Text('Profile not found.'))
            : _PersonView(person: p),
      ),
    );
  }
}

class _PersonView extends StatelessWidget {
  const _PersonView({required this.person});

  final Person person;

  List<Map<String, dynamic>> _decodeList(String raw) {
    final decoded = json.decode(raw);
    if (decoded is! List) return const [];
    return [
      for (final item in decoded)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final terms = _decodeList(person.terms);
    final committees = _decodeList(person.committees);
    final citations = (json.decode(person.citations) as List?)
            ?.whereType<String>()
            .toList() ??
        const <String>[];
    final decodedExtras = json.decode(person.extras);
    final extras = decodedExtras is Map
        ? Map<String, dynamic>.from(decodedExtras)
        : <String, dynamic>{};
    final sponsored = extras['sponsored_count'] as int?;
    final cosponsored = extras['cosponsored_count'] as int?;
    final leadership = [
      for (final l in extras['leadership'] as List? ?? const [])
        if (l is Map) Map<String, dynamic>.from(l),
    ];
    final firstTermStart =
        terms.isEmpty ? null : terms.first['start']?.toString();

    final facts = <(String, String)>[
      for (final (label, value) in [
        ('Born', person.birthday),
        ('In Congress since', firstTermStart),
        ('Current term ends', person.termEnd),
        if (sponsored != null) ('Bills sponsored', '$sponsored'),
        if (cosponsored != null) ('Bills cosponsored', '$cosponsored'),
      ])
        if (value != null && value.isNotEmpty) (label, value),
    ];
    final sources = [
      ...citations,
      if (person.officialUrl != null) person.officialUrl!,
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        PfSpace.page,
        PfSpace.sm,
        PfSpace.page,
        PfSpace.xxl,
      ),
      children: [
        PfPanel(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CardAvatar(
                name: person.name,
                radius: 40,
                photoUrl: person.portraitAsset,
              ),
              const SizedBox(width: PfSpace.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        person.name,
                        style: theme.textTheme.headlineSmall,
                      ),
                    ),
                    const SizedBox(height: PfSpace.xs),
                    Text(
                      person.currentRole,
                      style:
                          theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
                    ),
                    // Party is a word on a neutral pill, never a colour.
                    if (person.party != null) ...[
                      const SizedBox(height: PfSpace.sm),
                      PfPill(label: person.party!),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        if (facts.isNotEmpty) ...[
          const SizedBox(height: PfSpace.md),
          PfPanel(
            child: Column(
              children: [
                for (final (i, fact) in facts.indexed) ...[
                  if (i > 0) const SizedBox(height: PfSpace.sm),
                  _FactRow(label: fact.$1, value: fact.$2),
                ],
              ],
            ),
          ),
        ],
        if (person.state != null) ...[
          const SizedBox(height: PfSpace.md),
          _DelegationCta(stateCode: person.state!),
        ],
        if (leadership.isNotEmpty) ...[
          const SizedBox(height: PfSpace.xxl),
          const PfSectionTitle('Leadership'),
          const SizedBox(height: PfSpace.md),
          PfPanel(
            child: Column(
              children: [
                for (final (i, l) in leadership.indexed) ...[
                  if (i > 0) const SizedBox(height: PfSpace.md),
                  _IconLine(
                    icon: Icons.star_outline_rounded,
                    text: l['congress'] == null
                        ? (l['type']?.toString() ?? '')
                        : '${l['type']} (${l['congress']}th Congress)',
                    bold: true,
                  ),
                ],
              ],
            ),
          ),
        ],
        if (committees.isNotEmpty) ...[
          const SizedBox(height: PfSpace.xxl),
          const PfSectionTitle('Committees'),
          const SizedBox(height: PfSpace.md),
          PfPanel(
            child: Column(
              children: [
                for (final (i, cm) in committees.indexed) ...[
                  if (i > 0) const SizedBox(height: PfSpace.md),
                  _IconLine(
                    icon: Icons.groups_outlined,
                    text: cm['title'] == null
                        ? (cm['name']?.toString() ?? '')
                        : '${cm['name']} (${cm['title']})',
                    bold: cm['title'] != null,
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: PfSpace.xxl),
        const PfSectionTitle('Career'),
        const SizedBox(height: PfSpace.md),
        if (terms.isNotEmpty)
          PfPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, t) in terms.reversed.indexed) ...[
                  if (i > 0) const SizedBox(height: PfSpace.md),
                  PfEyebrow('${_year(t['start'])} to ${_year(t['end'])}'),
                  const SizedBox(height: 2),
                  Text(_termLine(t), style: theme.textTheme.bodyMedium),
                ],
              ],
            ),
          ),
        const SizedBox(height: PfSpace.xxl),
        const PfSectionTitle('Sources'),
        const SizedBox(height: PfSpace.md),
        if (sources.isNotEmpty)
          PfPanel(
            padding: const EdgeInsets.symmetric(
              horizontal: PfSpace.xl,
              vertical: PfSpace.sm,
            ),
            child: Column(
              children: [
                for (final url in sources)
                  Semantics(
                    link: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(PfRadius.sm),
                      onTap: () => launchUrl(
                        Uri.parse(url),
                        mode: LaunchMode.externalApplication,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Row(
                          children: [
                            Icon(Icons.link_rounded, size: 16, color: c.ink2),
                            const SizedBox(width: PfSpace.sm),
                            Expanded(
                              child: Text(
                                Uri.parse(url).host,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: c.ink,
                                  decoration: TextDecoration.underline,
                                  decorationColor: c.fieldLine,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: PfSpace.md),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'Data: unitedstates/congress-legislators (public domain) and '
            'official congressional photos.',
            style: theme.textTheme.bodySmall?.copyWith(color: c.ink3),
          ),
        ),
      ],
    );
  }

  static String _year(Object? iso) {
    final s = iso?.toString() ?? '';
    return s.length >= 4 ? s.substring(0, 4) : '?';
  }

  static String _termLine(Map<String, dynamic> t) {
    final type = t['type'] == 'sen' ? 'U.S. Senator' : 'U.S. Representative';
    final state = t['state'] ?? '';
    final district = t['district'];
    final seat = t['type'] == 'sen' || district == null || district == 0
        ? '$type from $state'
        : '$type, $state district $district';
    final party = t['party'];
    return party == null ? seat : '$seat ($party)';
  }
}

/// Delegation deck call to action: subscribe from the person page, or a
/// quiet confirmation with a link to the deck browser once subscribed.
class _DelegationCta extends ConsumerWidget {
  const _DelegationCta({required this.stateCode});

  final String stateCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = context.pf;
    final deck =
        ref.watch(delegationDeckForStateProvider(stateCode)).valueOrNull;
    if (deck == null) return const SizedBox.shrink();

    if (!deck.isSubscribed) {
      return PfButton(
        kind: PfButtonKind.outline,
        icon: Icons.style_outlined,
        label: 'Practice the ${usStateName(stateCode)} delegation',
        onPressed: () async {
          await setDeckSubscribed(ref, deckId: deck.id, subscribed: true);
          if (!context.mounted) return;
          PfHaptics.notice();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(kDeckAddedSnackBar),
              duration: Duration(seconds: 3),
            ),
          );
        },
      );
    }

    // Done: a filled check and the words, then the way to change it.
    return PfPanel(
      padding: const EdgeInsets.fromLTRB(
        PfSpace.xl,
        PfSpace.sm,
        PfSpace.sm,
        PfSpace.sm,
      ),
      child: Row(
        children: [
          Icon(Icons.check_circle_rounded, size: 20, color: c.pass),
          const SizedBox(width: PfSpace.sm),
          Expanded(
            child: Text(
              'In your daily rotation',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          TextButton(
            onPressed: () => context.push('/decks'),
            child: const Text('Manage decks'),
          ),
        ],
      ),
    );
  }
}

/// One fact: a quiet label and its value, side by side. Both wrap, so
/// neither is cut off at large text sizes.
class _FactRow extends StatelessWidget {
  const _FactRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(color: context.pf.ink3),
          ),
        ),
        const SizedBox(width: PfSpace.md),
        Expanded(
          flex: 6,
          child: Text(
            value,
            style: theme.textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

/// A line of text led by a small quiet icon (a leadership post, a
/// committee seat).
class _IconLine extends StatelessWidget {
  const _IconLine({required this.icon, required this.text, this.bold = false});

  final IconData icon;
  final String text;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: ExcludeSemantics(
            child: Icon(icon, size: 18, color: context.pf.ink3),
          ),
        ),
        const SizedBox(width: PfSpace.sm),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: bold ? FontWeight.w700 : null,
            ),
          ),
        ),
      ],
    );
  }
}
