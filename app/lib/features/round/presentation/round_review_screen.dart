import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/state_views.dart';
import '../domain/round_state.dart';

/// Review of a daily round. Two read paths:
///   - No [runId]: live controller state (just-finished round from the
///     reveal phase).
///   - With [runId]: hydrate from the persisted [CompletedRuns] payload so
///     the History tab can deep-link into past rounds.
class RoundReviewScreen extends ConsumerWidget {
  const RoundReviewScreen({super.key, this.runId});

  final String? runId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appBar = AppBar(
      title: const Text('Review'),
      leading: IconButton(
        tooltip: 'Back',
        icon: const BackButtonIcon(),
        onPressed: () => Navigator.of(context).pop(),
      ),
    );

    if (runId != null) {
      return Scaffold(
        appBar: appBar,
        body: FutureBuilder<_RoundReviewData?>(
          future: _loadFromRunId(ref, runId!),
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const AppLoadingView();
            }
            if (snap.hasError || snap.data == null) {
              return AppErrorView(
                title: 'Run unavailable',
                message: 'That round could not be loaded.',
                onRetry: () => Navigator.of(context).pop(),
              );
            }
            return _Body(data: snap.data!);
          },
        ),
      );
    }

    final async = ref.watch(dailyRoundControllerProvider);
    return Scaffold(
      appBar: appBar,
      body: async.when(
        loading: () => const AppLoadingView(),
        error: (e, _) => AppErrorView(
          title: 'Failed to load review',
          message: '$e',
          onRetry: () => ref.invalidate(dailyRoundControllerProvider),
        ),
        data: (state) {
          if (state.cards.isEmpty) {
            return const AppEmptyView(
              icon: Icons.fact_check_outlined,
              title: 'Nothing to review yet',
              body: 'Play today\'s round to see your answers here.',
            );
          }
          return _Body(data: _RoundReviewData.fromState(state));
        },
      ),
    );
  }

  Future<_RoundReviewData?> _loadFromRunId(WidgetRef ref, String id) async {
    final db = ref.read(databaseProvider);
    final row = await db.completedRunsDao.byId(id);
    if (row == null) return null;
    try {
      final raw = jsonDecode(row.payload) as Map<dynamic, dynamic>;
      return _RoundReviewData.fromPayload(raw);
    } catch (_) {
      return null;
    }
  }
}

class _RoundReviewData {
  const _RoundReviewData({
    required this.chapterTitle,
    required this.chapterSubtitle,
    required this.cards,
  });

  final String chapterTitle;
  final String chapterSubtitle;
  final List<RoundCard> cards;

  factory _RoundReviewData.fromState(DailyRoundState s) => _RoundReviewData(
        chapterTitle: s.chapterTitle,
        chapterSubtitle: s.chapterSubtitle,
        cards: s.cards,
      );

  factory _RoundReviewData.fromPayload(Map<dynamic, dynamic> m) {
    final cardMaps =
        (m['cards'] as List<dynamic>?)?.cast<Map<dynamic, dynamic>>() ??
            const [];
    final grades = (m['grades'] as List<dynamic>?) ?? const [];
    final cards = <RoundCard>[];
    for (var i = 0; i < cardMaps.length; i++) {
      final cm = cardMaps[i];
      cards.add(
        RoundCard(
          cardId: cm['cardId'] as String? ?? '',
          prompt: cm['prompt'] as String? ?? '',
          answer: cm['answer'] as String? ?? '',
          politicianName: cm['politicianName'] as String?,
          photoUrl: cm['photoUrl'] as String?,
          grade: i < grades.length ? grades[i] as int? : null,
        ),
      );
    }

    return _RoundReviewData(
      chapterTitle: m['chapterTitle'] as String? ?? 'Round',
      chapterSubtitle: '',
      cards: cards,
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.data});
  final _RoundReviewData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final gradedCards = data.cards.where((c) => c.grade != null).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        PfSpace.page,
        PfSpace.sm,
        PfSpace.page,
        PfSpace.xxl,
      ),
      children: [
        Semantics(
          header: true,
          child: Text(
            data.chapterTitle,
            style: theme.textTheme.headlineSmall,
          ),
        ),
        if (data.chapterSubtitle.isNotEmpty) ...[
          const SizedBox(height: PfSpace.xs),
          Text(
            data.chapterSubtitle,
            style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
          ),
        ],
        const SizedBox(height: PfSpace.xl),
        if (gradedCards.isNotEmpty) ...[
          const PfSectionTitle('Cards'),
          const SizedBox(height: PfSpace.md),
          PfGroup(
            children: [
              for (final card in gradedCards) _CardRow(card: card),
            ],
          ),
          const SizedBox(height: PfSpace.xl),
        ],
      ],
    );
  }
}

/// One reviewed card: the prompt, the answer, and the grade it was given.
/// The grade is a pill with a word and an icon; "Again" is the hollow one.
class _CardRow extends StatelessWidget {
  const _CardRow({required this.card});
  final RoundCard card;

  static const _gradeLabels = ['Again', 'Hard', 'Good', 'Easy'];
  static const _gradeIcons = [
    Icons.replay_rounded,
    Icons.hourglass_bottom_rounded,
    Icons.check_rounded,
    Icons.done_all_rounded,
  ];
  static const _gradeTones = [
    PfTone.risk,
    PfTone.neutral,
    PfTone.pass,
    PfTone.pass,
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final grade = (card.grade ?? 0).clamp(0, 3);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    card.prompt,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    card.answer,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: c.ink2),
                  ),
                ],
              ),
            ),
            const SizedBox(width: PfSpace.md),
            PfPill(
              label: _gradeLabels[grade],
              icon: _gradeIcons[grade],
              tone: _gradeTones[grade],
            ),
          ],
        ),
      ),
    );
  }
}
