// lib/features/history/presentation/history_screen.dart
//
// History: every finished run, newest first, grouped by day. Filter chips
// narrow the list by mode; a row opens that run's review screen.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/database/drift/app_database.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/state_views.dart';

/// Cross-mode History list reached from the Memory tab's AppBar clock
/// icon. Reads [CompletedRuns] in reverse-chronological order. Filter
/// chips narrow by mode; each row taps into the per-mode review screen.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

enum _HistoryFilter { all, daily, endless }

extension _HistoryFilterMode on _HistoryFilter {
  String? get mode {
    switch (this) {
      case _HistoryFilter.all:
        return null;
      case _HistoryFilter.daily:
        return 'round';
      case _HistoryFilter.endless:
        return 'endless';
    }
  }
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  _HistoryFilter _filter = _HistoryFilter.all;

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(databaseProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('History'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const BackButtonIcon(),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: FutureBuilder<List<CompletedRunEntry>>(
        future: db.completedRunsDao.recent(mode: _filter.mode, limit: 200),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const AppLoadingView();
          }
          if (snap.hasError) {
            return AppErrorView(
              title: 'Failed to load history',
              message: '${snap.error}',
              onRetry: () => setState(() {}),
            );
          }
          final entries = snap.data ?? const <CompletedRunEntry>[];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _FilterRow(
                value: _filter,
                onChanged: (v) => setState(() => _filter = v),
              ),
              if (entries.isEmpty)
                Expanded(
                  child: AppEmptyView(
                    icon: Icons.history,
                    title: 'No runs yet',
                    body: _filter == _HistoryFilter.all
                        ? 'Finish a daily round or endless run to see it here.'
                        : 'No ${_filter.name} runs yet.',
                  ),
                )
              else
                Expanded(child: _Grouped(entries: entries)),
            ],
          );
        },
      ),
    );
  }
}

class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.value, required this.onChanged});
  final _HistoryFilter value;
  final ValueChanged<_HistoryFilter> onChanged;

  static const _labels = {
    _HistoryFilter.all: 'All',
    _HistoryFilter.daily: 'Daily',
    _HistoryFilter.endless: 'Endless',
  };

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(
          PfSpace.page,
          PfSpace.xs,
          PfSpace.page,
          PfSpace.xs,
        ),
        child: Row(
          children: [
            for (final f in _HistoryFilter.values) ...[
              // The check mark carries "selected" as well as the fill.
              ChoiceChip(
                label: Text(_labels[f]!),
                selected: f == value,
                showCheckmark: true,
                checkmarkColor: context.pf.onStrong,
                onSelected: (_) {
                  PfHaptics.select();
                  onChanged(f);
                },
              ),
              if (f != _HistoryFilter.values.last)
                const SizedBox(width: PfSpace.sm),
            ],
          ],
        ),
      );
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

class _Grouped extends StatelessWidget {
  const _Grouped({required this.entries});
  final List<CompletedRunEntry> entries;

  String _bucketLabel(DateTime completed) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(completed.year, completed.month, completed.day);
    final diffDays = today.difference(day).inDays;
    if (diffDays == 0) return 'Today';
    if (diffDays == 1) return 'Yesterday';
    return '${_months[day.month - 1]} ${day.day}';
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<CompletedRunEntry>>{};
    final order = <String>[];
    for (final e in entries) {
      final completed = DateTime.fromMillisecondsSinceEpoch(
        e.completedAt * 1000,
      );
      final bucket = _bucketLabel(completed);
      if (!groups.containsKey(bucket)) {
        groups[bucket] = [];
        order.add(bucket);
      }
      groups[bucket]!.add(e);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        PfSpace.page,
        PfSpace.md,
        PfSpace.page,
        PfSpace.xxl,
      ),
      children: [
        for (final (i, bucket) in order.indexed) ...[
          if (i > 0) const SizedBox(height: PfSpace.xl),
          PfSectionTitle(bucket),
          const SizedBox(height: PfSpace.md),
          PfGroup(
            children: [
              for (final entry in groups[bucket]!) _Row(entry: entry),
            ],
          ),
        ],
      ],
    );
  }
}

/// One finished run: its mode (an icon and a word), what happened, when,
/// and the score as a number.
class _Row extends StatelessWidget {
  const _Row({required this.entry});
  final CompletedRunEntry entry;

  void _open(BuildContext context) {
    PfHaptics.select();
    // Deep-link by runId so the review screen hydrates from the row's
    // persisted payload: works for any past run, not just the most recent
    // in-memory one.
    final uri = Uri(queryParameters: {'runId': entry.id}).toString();
    switch (entry.mode) {
      case 'round':
        context.push('/round/review$uri');
      case 'endless':
        context.push('/endless/review$uri');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final time = DateTime.fromMillisecondsSinceEpoch(entry.completedAt * 1000);
    final timeStr =
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    final correct = entry.correctCount;
    final total = entry.totalCount;
    final headline = entry.summary ??
        (correct != null && total != null ? '$correct/$total' : '-');

    return PfListRow(
      icon: _modeIcon(entry.mode),
      title: headline,
      subtitle: '${_modeLabel(entry.mode)}, $timeStr',
      trailing: correct != null && total != null
          ? Text(
              '$correct/$total',
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 18,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            )
          : null,
      chevron: true,
      onTap: () => _open(context),
    );
  }

  static String _modeLabel(String mode) {
    switch (mode) {
      case 'round':
        return 'Daily';
      case 'endless':
        return 'Endless';
      default:
        return mode;
    }
  }

  static IconData _modeIcon(String mode) {
    switch (mode) {
      case 'round':
        return Icons.today_rounded;
      case 'endless':
        return Icons.all_inclusive_rounded;
      default:
        return Icons.history_rounded;
    }
  }
}
