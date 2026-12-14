// lib/features/atlas/presentation/recent_laws_screen.dart
//
// Public laws of the current Congress: what actually became law, newest
// first, each linking to congress.gov and cross-linking to the sponsor's
// Atlas person page. The bundled YAML is the offline floor; when the
// backend is reachable, laws enacted since the last content update are
// merged in live so this screen is as fresh as the notification that
// pointed here.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/haptics/pf_haptics.dart';
import '../../pulse/data/pulse_live_service.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../data/atlas_reference_loader.dart';

/// Laws visible in the live congress.gov window right now. Fails soft to
/// empty (offline, no backend): the bundle carries the screen alone.
final _liveLawsProvider =
    FutureProvider.autoDispose<List<LiveBillAction>>((ref) async {
  try {
    final bills = await PulseLiveService().fetchRecentBills();
    return [
      for (final b in bills)
        if (isEnactedLaw(b)) b,
    ];
  } catch (_) {
    return const [];
  }
});

/// Bundle + live merge: live laws not yet in the bundled YAML are mapped
/// into [RecentLaw]s (no sponsor or CRS summary until the next content
/// update ships them) and sorted in with the rest, newest first.
List<RecentLaw> mergeLiveLaws(
  List<RecentLaw> bundled,
  List<LiveBillAction> live,
) {
  final bundledBills = <String>{for (final l in bundled) l.bill};
  final bundledNumbers = <String>{for (final l in bundled) l.lawNumber};
  final fresh = <RecentLaw>[
    for (final b in live)
      if (!bundledBills.contains(b.bill))
        if (publicLawNumberOf(b) case final lawNum?
            when !bundledNumbers.contains(lawNum))
          RecentLaw(
            lawNumber: lawNum,
            title: b.title.isEmpty ? b.bill : b.title,
            bill: b.bill,
            enactedDate: b.actionDate,
            url: b.url,
          ),
  ];
  return [...fresh, ...bundled]
    ..sort((a, b) => b.enactedDate.compareTo(a.enactedDate));
}

class RecentLawsScreen extends ConsumerStatefulWidget {
  const RecentLawsScreen({super.key});

  @override
  ConsumerState<RecentLawsScreen> createState() => _RecentLawsScreenState();
}

class _RecentLawsScreenState extends ConsumerState<RecentLawsScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final reference = ref.watch(atlasReferenceProvider);
    // Live merge is additive: while it loads (or fails), the bundle renders.
    final liveLaws = ref.watch(_liveLawsProvider).valueOrNull ?? const [];

    return Scaffold(
      appBar: AppBar(title: const Text('Recent laws')),
      body: reference.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) =>
            const Center(child: Text('Could not load recent laws.')),
        data: (data) {
          final allLaws = mergeLiveLaws(data.laws, liveLaws);
          if (allLaws.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'Law data ships with the next content update.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge?.copyWith(color: c.ink2),
                ),
              ),
            );
          }
          final q = _query.trim().toLowerCase();
          final laws = q.isEmpty
              ? allLaws
              : [
                  for (final l in allLaws)
                    if (l.title.toLowerCase().contains(q) ||
                        l.lawNumber.contains(q) ||
                        l.bill.toLowerCase().contains(q))
                      l,
                ];
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  PfSpace.page,
                  PfSpace.sm,
                  PfSpace.page,
                  PfSpace.sm,
                ),
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: 'Search by title or number',
                  ),
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: PfSpace.page + 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${laws.length} of ${allLaws.length} public laws of '
                    'the ${data.lawsCongress ?? 'current'}th Congress'
                    '${liveLaws.isNotEmpty ? ' · live' : ''}',
                    style: theme.textTheme.bodySmall?.copyWith(color: c.ink3),
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(
                    PfSpace.page,
                    PfSpace.md,
                    PfSpace.page,
                    PfSpace.xxl,
                  ),
                  itemCount: laws.length,
                  itemBuilder: (context, i) => _LawTile(law: laws[i]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LawTile extends StatelessWidget {
  const _LawTile({required this.law});

  final RecentLaw law;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: PfSpace.sm),
      child: Semantics(
        button: true,
        child: PfPanel(
          radius: PfRadius.lg,
          padding: const EdgeInsets.all(PfSpace.lg),
          onTap: () => _showDetail(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PfEyebrow('Public Law ${law.lawNumber} · ${law.enactedDate}'),
              const SizedBox(height: PfSpace.xs),
              Text(
                law.title,
                style: theme.textTheme.bodyLarge
                    ?.copyWith(fontWeight: FontWeight.w600, height: 1.3),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showDetail(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      // Sized to its content and scrollable, so large text is never cut
      // off.
      isScrollControlled: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final c = sheetContext.pf;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              PfSpace.page,
              0,
              PfSpace.page,
              PfSpace.xl,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PfEyebrow('Public Law ${law.lawNumber}'),
                const SizedBox(height: PfSpace.sm),
                Text(law.title, style: theme.textTheme.titleLarge),
                const SizedBox(height: PfSpace.md),
                Text(
                  'Enacted ${law.enactedDate}. Began as ${law.bill}.',
                  style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
                ),
                if (law.sponsorBioguide != null) ...[
                  const SizedBox(height: PfSpace.xs),
                  Semantics(
                    link: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(PfRadius.sm),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        PfHaptics.tap();
                        sheetContext.push('/person/${law.sponsorBioguide}');
                      },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Row(
                          children: [
                            Icon(
                              Icons.person_outline_rounded,
                              size: 18,
                              color: c.ink2,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Sponsor: ${law.sponsorName ?? law.sponsorBioguide}',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: c.ink,
                                  fontWeight: FontWeight.w700,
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
                const SizedBox(height: PfSpace.xl),
                PfButton(
                  label: 'Read at congress.gov',
                  icon: Icons.open_in_new_rounded,
                  onPressed: () => launchUrl(
                    Uri.parse(law.url),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
