// lib/features/leaderboard/presentation/leaderboard_screen.dart
//
// The Class tab. Three states: signed out (inline sign-in, then straight
// into the join view), signed in with no class (join by code), in a class
// (ranked pseudonymous handles; the student's own row carries a "You"
// label and a heavier weight). Multiple classes get a pill switcher. A
// running live session takes the one accent card at the top. Scores are
// server-authoritative; this screen only reads.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../../app/providers.dart';
import '../../../core/feedback/pf_feedback.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../../core/switches/app_switches.dart';
import '../../../features/settings/presentation/account_section.dart';
import '../../account/domain/avatars.dart';
import '../../live/application/live_session_controller.dart';
import '../../live/data/live_session_api.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../application/leaderboard_providers.dart';
import '../data/leaderboard_api.dart';

class LeaderboardScreen extends ConsumerStatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  ConsumerState<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends ConsumerState<LeaderboardScreen> {
  /// A class joined this visit whose myCohorts refetch may still be in
  /// flight; the persisted selection itself lives in
  /// [selectedCohortIdProvider].
  String? _justJoined;
  bool _joiningAnother = false;

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authServiceProvider);
    ref.watch(authStateProvider);

    Widget body;
    if (auth == null) {
      // Unconfigured build: the feature is dark, nothing to sign in to.
      body = const _CenteredNote(
        icon: Icons.wifi_off_rounded,
        text: 'Class leaderboards are not available in this build.',
      );
    } else if (!auth.isSignedIn) {
      body = _CenteredNote(
        icon: Icons.person_outline_rounded,
        text: 'Your professor shares a class code. Sign in with your '
            'email, then enter the code right here.',
        actionLabel: 'Sign in',
        // The shared routine flushes the outbox and restores this
        // account's progress; auth listeners rebuild into the join view.
        onAction: () => showAccountSignInSheet(context, ref),
      );
    } else {
      final cohorts = ref.watch(myCohortsProvider);
      body = cohorts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const _CenteredNote(
          icon: Icons.wifi_off_rounded,
          text: 'Could not load your classes. Pull to retry.',
        ),
        data: (list) => list.isEmpty || _joiningAnother
            ? JoinCohortView(
                onCancel: list.isEmpty
                    ? null
                    : () => setState(() => _joiningAnother = false),
                onJoined: (cohortId) {
                  ref.invalidate(myCohortsProvider);
                  unawaited(
                    ref
                        .read(selectedCohortIdProvider.notifier)
                        .select(cohortId),
                  );
                  setState(() {
                    _justJoined = cohortId;
                    _joiningAnother = false;
                  });
                },
              )
            : () {
                // A just-joined class whose refetch is mid-flight shows
                // loading rather than a header/roster from the old class
                // stacked over the new class's board. A stale persisted
                // pick (e.g. a class left on another device) falls back
                // to the newest-joined class silently instead.
                final justJoined = _justJoined;
                if (justJoined != null &&
                    !list.any((c) => c.id == justJoined)) {
                  return const Center(child: CircularProgressIndicator());
                }
                final selected =
                    ref.watch(selectedCohortIdProvider).valueOrNull;
                final resolved =
                    selected != null && list.any((c) => c.id == selected)
                        ? selected
                        : list.first.id;
                return _BoardView(
                  cohorts: list,
                  selectedId: resolved,
                  onSelect: (id) => unawaited(
                    ref.read(selectedCohortIdProvider.notifier).select(id),
                  ),
                  onJoinAnother: () => setState(() => _joiningAnother = true),
                );
              }(),
      );
    }

    return Scaffold(
      appBar: AppBar(
        // A tab root: no back button.
        title: const Text('Class'),
        automaticallyImplyLeading: false,
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(myCohortsProvider);
          final list = ref.read(myCohortsProvider).valueOrNull;
          final id = ref.read(selectedCohortIdProvider).valueOrNull ??
              (list == null || list.isEmpty ? null : list.first.id);
          if (id != null) ref.invalidate(leaderboardEntriesProvider(id));
        },
        child: body,
      ),
    );
  }
}

/// Class-join form: class code plus the roster name the professor knows the
/// student by. Public (not the usual leading-underscore private widget) so
/// it can be pumped directly in widget tests without threading a signed-in
/// auth state through [LeaderboardScreen].
class JoinCohortView extends ConsumerStatefulWidget {
  const JoinCohortView({required this.onJoined, this.onCancel, super.key});

  /// Called with the newly joined cohort's id.
  final void Function(String cohortId) onJoined;

  /// When non-null, the student already belongs to at least one class, so
  /// this view was opened from the board and can be dismissed without
  /// joining.
  final VoidCallback? onCancel;

  @override
  ConsumerState<JoinCohortView> createState() => _JoinCohortViewState();
}

class _JoinCohortViewState extends ConsumerState<JoinCohortView> {
  final _code = TextEditingController();
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final api = ref.read(leaderboardApiProvider);
    final code = _code.text.trim();
    final name = _name.text.trim();
    if (api == null || code.isEmpty) return;
    // Client-side gate matching the server's roster_name check: professor
    // reports are the point of joining a class, so a name is required
    // before this ever reaches the network.
    if (name.length < 2 || name.length > 60) {
      setState(
        () => _error = 'Enter your name as your professor knows you, '
            '2 to 60 characters.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final cohortId = await api.joinCohort(code, name);
      ref.read(feedbackProvider).play(PfMoment.joined);
      widget.onJoined(cohortId);
    } on PostgrestException {
      // A server verdict on the code itself (e.g. no matching cohort):
      // the code is genuinely wrong.
      ref.read(feedbackProvider).play(PfMoment.error);
      setState(
        () => _error = 'That code did not work. Check with your '
            'professor and try again.',
      );
    } catch (_) {
      // Network/socket/timeout failures never reached the server, so the
      // code itself has not been judged; do not blame it.
      ref.read(feedbackProvider).play(PfMoment.error);
      setState(
        () => _error = 'Could not reach the server. Check your '
            'connection and try again.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
            'Join your class',
            style: theme.textTheme.headlineMedium,
          ),
        ),
        const SizedBox(height: PfSpace.sm),
        Text(
          'Enter the class code your professor shared. Leaderboards show '
          'generated handles only, never names or emails.',
          style: theme.textTheme.bodyMedium?.copyWith(color: context.pf.ink2),
        ),
        const SizedBox(height: PfSpace.xl),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          maxLength: 60,
          decoration: const InputDecoration(
            labelText: 'Your name (as your professor knows you)',
            helperText: 'Only your professor sees this. Leaderboards '
                'always show your generated handle.',
            helperMaxLines: 4,
          ),
        ),
        const SizedBox(height: PfSpace.lg),
        TextField(
          controller: _code,
          autocorrect: false,
          textCapitalization: TextCapitalization.characters,
          maxLength: 6,
          decoration: const InputDecoration(
            labelText: 'Class code',
            counterText: '',
          ),
        ),
        if (_error != null) _FormMessage(_error!),
        const SizedBox(height: PfSpace.xl),
        PfButton(
          label: 'Join class',
          loading: _busy,
          onPressed: _busy ? null : _join,
        ),
        if (widget.onCancel != null) ...[
          const SizedBox(height: PfSpace.sm),
          PfButton(
            label: 'Cancel',
            kind: PfButtonKind.quiet,
            onPressed: _busy ? null : widget.onCancel,
          ),
        ],
      ],
    );
  }
}

class _BoardView extends ConsumerStatefulWidget {
  const _BoardView({
    required this.cohorts,
    required this.selectedId,
    required this.onSelect,
    required this.onJoinAnother,
  });

  final List<CohortInfo> cohorts;
  final String selectedId;
  final void Function(String) onSelect;
  final VoidCallback onJoinAnother;

  @override
  ConsumerState<_BoardView> createState() => _BoardViewState();
}

class _BoardViewState extends ConsumerState<_BoardView> {
  ActiveLiveSession? _live;
  Timer? _livePoll;

  @override
  void initState() {
    super.initState();
    // A running live session shows up within one check on entry and then
    // within 20 seconds while the board stays visible.
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkLive());
    _livePoll = Timer.periodic(
      const Duration(seconds: 20),
      (_) => _checkLive(),
    );
  }

  @override
  void didUpdateWidget(_BoardView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedId != widget.selectedId) {
      setState(() => _live = null);
      unawaited(_checkLive());
    }
  }

  @override
  void dispose() {
    _livePoll?.cancel();
    super.dispose();
  }

  Future<void> _checkLive() async {
    final api = ref.read(liveSessionApiProvider);
    if (api == null || !mounted) return;
    // Only while this board is front-most; a pushed route pauses checks.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    try {
      final live = await api.activeSession(widget.selectedId);
      if (!mounted) return;
      setState(() => _live = live);
    } catch (_) {
      // Offline blip: keep the last known state; the next tick retries.
    }
  }

  Future<void> _openLive(ActiveLiveSession live) async {
    await context.push(
      '/live',
      extra: LiveSessionArgs(sessionId: live.id, title: live.title),
    );
    if (mounted) unawaited(_checkLive());
  }

  Future<void> _joinLiveByCode() async {
    final api = ref.read(liveSessionApiProvider);
    if (api == null) return;
    final joined = await showDialog<JoinedLiveSession>(
      context: context,
      builder: (dialogContext) => _LiveCodeDialog(api: api),
    );
    if (joined == null || !mounted) return;
    await context.push(
      '/live',
      extra: LiveSessionArgs(sessionId: joined.id, title: joined.title),
    );
    if (mounted) unawaited(_checkLive());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final cohorts = widget.cohorts;
    final selectedId = widget.selectedId;
    final entries = ref.watch(leaderboardEntriesProvider(selectedId));
    final myId = ref.watch(authServiceProvider)?.currentUser?.id;
    final liveOn =
        !ref.watch(switchesOffProvider).contains(AppSwitch.live);
    final live = liveOn ? _live : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        PfSpace.page,
        PfSpace.sm,
        PfSpace.page,
        PfSpace.xxl,
      ),
      children: [
        if (live != null) ...[
          _LiveNowBanner(live: live, onJoin: () => _openLive(live)),
          const SizedBox(height: PfSpace.lg),
        ],
        if (cohorts.length > 1) ...[
          // The class picker. The selected class is a filled pill with a
          // check, so it never depends on the fill alone.
          Wrap(
            spacing: PfSpace.sm,
            children: [
              for (final cohort in cohorts)
                Semantics(
                  selected: cohort.id == selectedId,
                  child: PfPill(
                    label: cohort.name,
                    icon: cohort.id == selectedId ? Icons.check_rounded : null,
                    tone: cohort.id == selectedId
                        ? PfTone.strong
                        : PfTone.neutral,
                    onPanel: false,
                    onTap: () => widget.onSelect(cohort.id),
                  ),
                ),
            ],
          ),
          const SizedBox(height: PfSpace.md),
        ] else ...[
          Semantics(
            header: true,
            child: Text(
              cohorts.first.term == null
                  ? cohorts.first.name
                  : '${cohorts.first.name} · ${cohorts.first.term}',
              style: theme.textTheme.headlineMedium,
            ),
          ),
          const SizedBox(height: PfSpace.lg),
        ],
        // What a student reaches for during class sits above the board.
        PfGroup(
          children: [
            if (liveOn)
              PfListRow(
                icon: Icons.sensors_rounded,
                title: 'Join a live session',
                chevron: true,
                onTap: _joinLiveByCode,
              ),
            PfListRow(
              icon: Icons.mail_outline_rounded,
              title: 'Class messages',
              chevron: true,
              onTap: () => context.push('/class'),
            ),
          ],
        ),
        const SizedBox(height: PfSpace.xl),
        const PfSectionTitle('Leaderboard'),
        const SizedBox(height: PfSpace.md),
        entries.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: PfSpace.xxl),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => const _BoardNote(
            icon: Icons.wifi_off_rounded,
            text: 'Could not load the board.',
          ),
          data: (rows) => rows.isEmpty
              ? const _BoardNote(
                  icon: Icons.leaderboard_outlined,
                  text: 'No scores yet. Correct answers in practice and '
                      'mocks earn points for the board.',
                )
              : PfPanel(
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, entry) in rows.indexed) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            indent: 18,
                            endIndent: 18,
                            color: c.line,
                          ),
                        _EntryRow(entry: entry, isMe: entry.userId == myId),
                      ],
                    ],
                  ),
                ),
        ),
        const SizedBox(height: PfSpace.xl),
        // Class set-up, used rarely, sits below the board.
        PfGroup(
          children: [
            _RosterNameTile(
              cohortId: selectedId,
              rosterName: cohorts
                  .firstWhere(
                    (cohort) => cohort.id == selectedId,
                    orElse: () => cohorts.first,
                  )
                  .rosterName,
            ),
            PfListRow(
              icon: Icons.add_rounded,
              title: 'Join another class',
              chevron: true,
              onTap: widget.onJoinAnother,
            ),
          ],
        ),
        const SizedBox(height: PfSpace.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: PfSpace.xs),
          child: Text(
            'Points are one per correct answer, counted by the server. '
            'Handles are generated; no names or emails appear here.',
            style: theme.textTheme.bodySmall?.copyWith(color: c.ink3),
          ),
        ),
      ],
    );
  }
}

/// A quiet line in the board's place: nothing to rank yet, or the board
/// did not load.
class _BoardNote extends StatelessWidget {
  const _BoardNote({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    return PfPanel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Icon(icon, size: 20, color: c.ink3)),
          const SizedBox(width: PfSpace.md),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: c.ink2),
            ),
          ),
        ],
      ),
    );
  }
}

/// An inline form error: an icon and words in ink, announced when it
/// appears. Never a warning colour.
class _FormMessage extends StatelessWidget {
  const _FormMessage(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    return Padding(
      padding: const EdgeInsets.only(top: PfSpace.sm),
      child: Semantics(
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: ExcludeSemantics(
                child: Icon(
                  Icons.error_outline_rounded,
                  size: 16,
                  color: c.risk,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: c.risk,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A row letting a student set or change the name their professor sees
/// for this one class. Leaderboards never reflect this; it exists
/// purely so faculty reports (roster name + score) mean something.
class _RosterNameTile extends ConsumerWidget {
  const _RosterNameTile({required this.cohortId, required this.rosterName});

  final String cohortId;
  final String? rosterName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasName = rosterName != null && rosterName!.trim().isNotEmpty;
    return MergeSemantics(
      child: PfListRow(
        icon: Icons.badge_outlined,
        title: hasName
            ? 'Name for this class: $rosterName'
            : 'Add your name for this class',
        trailing: ExcludeSemantics(
          child: Icon(Icons.edit_outlined, size: 18, color: context.pf.ink3),
        ),
        onTap: () => _edit(context, ref),
      ),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final api = ref.read(leaderboardApiProvider);
    if (api == null) return;
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _RosterNameDialog(initial: rosterName),
    );
    if (name == null) return;
    try {
      await api.setRosterName(cohortId, name);
      ref.invalidate(myCohortsProvider);
    } catch (_) {
      if (!context.mounted) return;
      PfHaptics.error();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save your name. Try again.'),
        ),
      );
    }
  }
}

class _RosterNameDialog extends StatefulWidget {
  const _RosterNameDialog({this.initial});

  final String? initial;

  @override
  State<_RosterNameDialog> createState() => _RosterNameDialogState();
}

class _RosterNameDialogState extends State<_RosterNameDialog> {
  late final _name = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.length < 2 || name.length > 60) {
      setState(() => _error = 'Enter a name 2 to 60 characters long.');
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      scrollable: true,
      title: const Text('Name for this class'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Only your professor sees this. Leaderboards always show your '
            'generated handle.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: context.pf.ink2,
            ),
          ),
          const SizedBox(height: PfSpace.lg),
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            maxLength: 60,
            onSubmitted: (_) => _save(),
            decoration: const InputDecoration(labelText: 'Your name'),
          ),
          if (_error != null) _FormMessage(_error!),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        PfButton(label: 'Save', expand: false, onPressed: _save),
      ],
    );
  }
}

/// The board-top call to a running session. The one accent card on the
/// screen, on purpose: this is the moment the class is together in the
/// room.
class _LiveNowBanner extends StatelessWidget {
  const _LiveNowBanner({required this.live, required this.onJoin});

  final ActiveLiveSession live;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return MergeSemantics(
      child: PfPanel(
        color: c.accent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.sensors_rounded,
                    size: 18,
                    color: c.onAccent,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  'Live now',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: c.onAccent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: PfSpace.sm),
            Text(
              live.title,
              style: theme.textTheme.headlineSmall?.copyWith(
                color: c.onAccent,
              ),
            ),
            const SizedBox(height: PfSpace.lg),
            // The same on-accent button as the main card on Today.
            FilledButton(
              onPressed: () {
                PfHaptics.tap();
                onJoin();
              },
              style: FilledButton.styleFrom(
                backgroundColor: c.onAccent,
                foregroundColor: c.accent,
              ),
              child: const Text('Join'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Session-code prompt for the quiet entry point. The code is the one the
/// professor puts on screen; it works even when the banner has not caught
/// up yet or the session belongs to another of the student's classes.
class _LiveCodeDialog extends StatefulWidget {
  const _LiveCodeDialog({required this.api});

  final LiveSessionApi api;

  @override
  State<_LiveCodeDialog> createState() => _LiveCodeDialogState();
}

class _LiveCodeDialogState extends State<_LiveCodeDialog> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    if (_code.text.trim().isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final joined = await widget.api.joinByCode(_code.text);
      if (mounted) Navigator.of(context).pop(joined);
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e.message.toLowerCase().contains('join the class')
            ? 'Join that class on this board first, then enter the '
                'session code.'
            : 'That code did not match a running session. Check the '
                'screen at the front and try again.',
      );
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = 'Could not reach the server. Check your connection '
            'and try again.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      scrollable: true,
      title: const Text('Join a live session'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Enter the session code your professor is showing.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: context.pf.ink2,
            ),
          ),
          const SizedBox(height: PfSpace.lg),
          TextField(
            controller: _code,
            autofocus: true,
            autocorrect: false,
            textCapitalization: TextCapitalization.characters,
            maxLength: 8,
            onSubmitted: (_) => _join(),
            decoration: const InputDecoration(
              labelText: 'Session code',
              counterText: '',
            ),
          ),
          if (_error != null) _FormMessage(_error!),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        PfButton(
          label: 'Join',
          expand: false,
          loading: _busy,
          onPressed: _busy ? null : _join,
        ),
      ],
    );
  }
}

/// One row of the board. The student's own row is told apart three ways:
/// a "You" label, a heavier weight and a soft fill.
class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.isMe});

  final LeaderboardEntry entry;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    const tabular = [FontFeature.tabularFigures()];
    // One semantic node per row: "#3, handle, You, 42".
    return MergeSemantics(
      child: Container(
        color: isMe ? c.accentSoft : null,
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: Row(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 36),
              child: Text(
                '#${entry.rank}',
                style: theme.textTheme.titleMedium?.copyWith(
                  // The top three are heavier and darker, not tinted.
                  fontWeight:
                      entry.rank <= 3 ? FontWeight.w800 : FontWeight.w600,
                  color: entry.rank <= 3 || isMe ? c.ink : c.ink3,
                  fontFeatures: tabular,
                ),
              ),
            ),
            const SizedBox(width: PfSpace.sm),
            ExcludeSemantics(
              child: PolitifaceAvatar(avatarId: entry.avatarId, size: 32),
            ),
            const SizedBox(width: PfSpace.md),
            Expanded(
              child: Text(
                entry.handle,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: isMe ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
            if (isMe) ...[
              const SizedBox(width: PfSpace.sm),
              const PfPill(label: 'You', tone: PfTone.strong),
            ],
            const SizedBox(width: PfSpace.md),
            Text(
              '${entry.score}',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                fontFeatures: tabular,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A calm, centred note for the states with no board to show, with an
/// optional action. A ListView, so pull-to-refresh still works on it.
class _CenteredNote extends StatelessWidget {
  const _CenteredNote({
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return ListView(
      padding: const EdgeInsets.all(PfSpace.xxl),
      children: [
        const SizedBox(height: 48),
        Center(
          child: ExcludeSemantics(
            child: Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.accentSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 32, color: c.ink),
            ),
          ),
        ),
        const SizedBox(height: PfSpace.lg),
        Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(color: c.ink2),
        ),
        if (actionLabel != null) ...[
          const SizedBox(height: PfSpace.xl),
          PfButton(label: actionLabel!, onPressed: onAction),
        ],
      ],
    );
  }
}
