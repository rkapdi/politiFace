// lib/features/account/presentation/account_screen.dart
//
// Account management: avatar picker, handle (the leaderboard display
// name), an optional school label, sign out, and account deletion. Only
// meaningful when signed in; the settings Account section (the only
// current entry point) already gates its "Manage account" row on
// SupabaseConfig.isConfigured + auth.isSignedIn, but this screen checks
// again so a stale deep link never shows a broken form. Talks to the
// server exclusively through ProfileApi (update_my_profile /
// delete_my_account, see supabase/migrations/20260724000500_
// account_management.sql) so tests fake the network.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../../app/providers.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../../core/sync/restore_service.dart';
import '../../../core/sync/supabase_config.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../application/account_providers.dart';
import '../data/profile_api.dart';
import '../domain/avatars.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authServiceProvider);
    ref.watch(authStateProvider);

    if (!SupabaseConfig.isConfigured || auth == null || !auth.isSignedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('Account')),
        body: const _CenteredLine('Sign in to manage your account.'),
      );
    }

    final account = ref.watch(myAccountProvider);
    // Read here, not inside the callback: the screen may be gone by the
    // time a slow delete finishes.
    final db = ref.read(databaseProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Account'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const BackButtonIcon(),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/settings'),
        ),
      ),
      body: account.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const _CenteredLine(
          'Could not load your account. Pull to retry.',
        ),
        data: (profile) => AccountBody(
          key: ValueKey(profile?.avatarId ?? -1),
          initial: profile ??
              const ProfileUpdate(handle: null, school: null, avatarId: 0),
          signOut: auth.signOut,
          onSignedOut: () {
            ref.invalidate(myAccountProvider);
            if (!context.mounted) return;
            context.canPop() ? context.pop() : context.go('/settings');
          },
          wipeLocalData: () => wipeAfterAccountDeletion(db),
          onDeleted: () {
            ref.invalidate(myAccountProvider);
            if (!context.mounted) return;
            context.go('/');
          },
        ),
      ),
    );
  }
}

/// The editable account form: avatar grid, handle, school, sign out, and
/// account deletion. Signing out and deleting are outlined buttons with a
/// plain verb, never a warning colour; deleting still asks first. Public (not the usual leading-underscore private
/// widget), like leaderboard's JoinCohortView, so it can be pumped directly
/// in widget tests against a fake [ProfileApi] without threading a
/// signed-in Supabase session through [AccountScreen]. [signOut],
/// [onSignedOut], and [onDeleted] are injected rather than reached via
/// authServiceProvider/go_router directly, for the same reason: AuthService
/// wraps a real SupabaseClient with no fake seam yet, so session
/// termination and post-action navigation are the caller's job.
class AccountBody extends ConsumerStatefulWidget {
  const AccountBody({
    required this.initial,
    required this.signOut,
    required this.onSignedOut,
    required this.onDeleted,
    this.wipeLocalData,
    super.key,
  });

  final ProfileUpdate initial;

  /// Terminates the Supabase session (AuthService.signOut in production).
  final Future<void> Function() signOut;

  /// Called after a successful sign-out, so the caller can navigate away.
  final VoidCallback onSignedOut;

  /// Called after a successful account deletion (and the sign-out that
  /// follows it), so the caller can navigate away.
  final VoidCallback onDeleted;

  /// Clears this phone's copy of the account after it is deleted
  /// (wipeAfterAccountDeletion in production).
  final Future<void> Function()? wipeLocalData;

  @override
  ConsumerState<AccountBody> createState() => _AccountBodyState();
}

class _AccountBodyState extends ConsumerState<AccountBody> {
  late int _avatarId = widget.initial.avatarId;
  late final _handle = TextEditingController(text: widget.initial.handle);
  late final _school = TextEditingController(text: widget.initial.school);

  bool _savingHandle = false;
  bool _savingSchool = false;
  String? _handleError;
  String? _schoolError;
  String? _handleSuccess;
  String? _schoolSuccess;

  @override
  void dispose() {
    _handle.dispose();
    _school.dispose();
    super.dispose();
  }

  ProfileApi? get _api => ref.read(profileApiProvider);

  Future<void> _pickAvatar(int id) async {
    final api = _api;
    if (api == null || id == _avatarId) return;
    final previous = _avatarId;
    PfHaptics.select();
    setState(() => _avatarId = id); // optimistic
    try {
      await api.updateProfile(avatarId: id);
    } catch (_) {
      if (!mounted) return;
      setState(() => _avatarId = previous); // revert on failure
      PfHaptics.error();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save your avatar. Try again.'),
        ),
      );
    }
  }

  Future<void> _saveHandle() async {
    final api = _api;
    if (api == null) return;
    final value = _handle.text.trim();
    setState(() {
      _savingHandle = true;
      _handleError = null;
      _handleSuccess = null;
    });
    try {
      final result = await api.updateProfile(handle: value);
      if (!mounted) return;
      setState(() {
        _handle.text = result.handle ?? value;
        _handleSuccess = 'Saved.';
      });
    } on PostgrestException catch (e) {
      // Server verdict on the handle itself; show it verbatim (e.g.
      // "That handle is taken.").
      if (!mounted) return;
      setState(() => _handleError = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _handleError = 'Could not reach the server. Try again.',
      );
    } finally {
      if (mounted) setState(() => _savingHandle = false);
    }
  }

  Future<void> _saveSchool() async {
    final api = _api;
    if (api == null) return;
    final value = _school.text.trim();
    setState(() {
      _savingSchool = true;
      _schoolError = null;
      _schoolSuccess = null;
    });
    try {
      await api.updateProfile(school: value);
      if (!mounted) return;
      setState(() => _schoolSuccess = 'Saved.');
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _schoolError = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _schoolError = 'Could not reach the server. Try again.',
      );
    } finally {
      if (mounted) setState(() => _savingSchool = false);
    }
  }

  Future<void> _signOut() async {
    await widget.signOut();
    if (!mounted) return;
    widget.onSignedOut();
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
          'This permanently deletes your account and all your progress. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final api = _api;
    if (api == null) return;
    // Captured now: the student can leave this screen while the delete is
    // in flight, and the wipe and sign-out must still happen.
    final wipeLocalData = widget.wipeLocalData;
    final signOut = widget.signOut;
    final onDeleted = widget.onDeleted;

    PfHaptics.heavy();
    try {
      await api.deleteAccount();
    } catch (_) {
      if (!mounted) return;
      PfHaptics.error();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not delete your account. Try again.'),
        ),
      );
      return;
    }
    // The account row is already gone server-side. The dialog promised all
    // progress goes, so clear this phone's copy (cards, Duel record, unsent
    // events) before signing out and leaving no stale session behind.
    try {
      await wipeLocalData?.call();
    } catch (_) {}
    await signOut();
    if (!mounted) return;
    onDeleted();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final hint = theme.textTheme.bodySmall?.copyWith(color: c.ink3);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        PfSpace.page,
        PfSpace.sm,
        PfSpace.page,
        PfSpace.xxl,
      ),
      children: [
        Center(child: PolitifaceAvatar(avatarId: _avatarId, size: 96)),
        const SizedBox(height: PfSpace.xl),
        const PfSectionTitle('Choose an avatar'),
        const SizedBox(height: PfSpace.md),
        PfPanel(
          padding: const EdgeInsets.all(PfSpace.md),
          child: _AvatarGrid(selected: _avatarId, onSelect: _pickAvatar),
        ),
        const SizedBox(height: PfSpace.xxl),
        const PfSectionTitle('Display name'),
        const SizedBox(height: PfSpace.md),
        PfPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'This is the name other students see on leaderboards.',
                style: hint,
              ),
              const SizedBox(height: PfSpace.md),
              TextField(
                controller: _handle,
                autocorrect: false,
                maxLength: 20,
                decoration: const InputDecoration(labelText: 'Handle'),
              ),
              if (_handleError != null)
                _FieldMessage(_handleError!, saved: false),
              if (_handleSuccess != null)
                _FieldMessage(_handleSuccess!, saved: true),
              const SizedBox(height: PfSpace.md),
              Align(
                alignment: Alignment.centerRight,
                child: PfButton(
                  label: 'Save',
                  kind: PfButtonKind.quiet,
                  expand: false,
                  loading: _savingHandle,
                  onPressed: _savingHandle ? null : _saveHandle,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: PfSpace.xxl),
        const PfSectionTitle('School'),
        const SizedBox(height: PfSpace.md),
        PfPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Optional. A label you choose, not verified.', style: hint),
              const SizedBox(height: PfSpace.md),
              TextField(
                controller: _school,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'School'),
              ),
              if (_schoolError != null)
                _FieldMessage(_schoolError!, saved: false),
              if (_schoolSuccess != null)
                _FieldMessage(_schoolSuccess!, saved: true),
              const SizedBox(height: PfSpace.md),
              Align(
                alignment: Alignment.centerRight,
                child: PfButton(
                  label: 'Save',
                  kind: PfButtonKind.quiet,
                  expand: false,
                  loading: _savingSchool,
                  onPressed: _savingSchool ? null : _saveSchool,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: PfSpace.xxl),
        // The class code screen, for students whose phone finished
        // onboarding before they had a code (Home also links here).
        PfGroup(
          children: [
            PfListRow(
              icon: Icons.groups_outlined,
              title: 'Join a class',
              chevron: true,
              onTap: () => context.go('/leaderboard'),
            ),
          ],
        ),
        const SizedBox(height: PfSpace.md),
        PfButton(
          label: 'Sign out',
          kind: PfButtonKind.outline,
          icon: Icons.logout_rounded,
          onPressed: _signOut,
        ),
        const SizedBox(height: PfSpace.xxl),
        const PfSectionTitle('Danger zone'),
        const SizedBox(height: PfSpace.sm),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: PfSpace.xs),
          child: Text(
            'This permanently deletes your account and all your progress. '
            'This cannot be undone.',
            style: hint,
          ),
        ),
        const SizedBox(height: PfSpace.md),
        PfButton(
          label: 'Delete account',
          kind: PfButtonKind.outline,
          icon: Icons.delete_outline_rounded,
          onPressed: _confirmDelete,
        ),
      ],
    );
  }
}

/// One centred line for the states with no form to show.
class _CenteredLine extends StatelessWidget {
  const _CenteredLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(PfSpace.xxl),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodyLarge
                ?.copyWith(color: context.pf.ink2),
          ),
        ),
      );
}

/// The line under a field after a save: a filled check and the words for
/// a save that worked, an outlined mark and the words for one that did
/// not. Both in ink, both announced when they appear.
class _FieldMessage extends StatelessWidget {
  const _FieldMessage(this.text, {required this.saved});

  final String text;
  final bool saved;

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
                  saved
                      ? Icons.check_circle_rounded
                      : Icons.error_outline_rounded,
                  size: 16,
                  color: saved ? c.pass : c.risk,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: c.ink,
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

class _AvatarGrid extends StatelessWidget {
  const _AvatarGrid({required this.selected, required this.onSelect});

  final int selected;
  final ValueChanged<int> onSelect;

  static const double _gap = PfSpace.sm;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    return LayoutBuilder(
      builder: (context, box) {
        // Six across where the tiles stay at least 44 points wide; fewer
        // on a narrow screen, so every avatar keeps a full touch target.
        final fit = ((box.maxWidth + _gap) / (44 + _gap)).floor();
        final columns = fit < 3 ? 3 : (fit > 6 ? 6 : fit);
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          itemCount: kAvatarCount,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: _gap,
            crossAxisSpacing: _gap,
          ),
          itemBuilder: (context, index) {
            final isSelected = index == selected;
            return Semantics(
              button: true,
              selected: isSelected,
              label: 'Avatar ${index + 1}',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => onSelect(index),
                // The pick is a ring around the avatar: a shape, in ink.
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected ? c.ink : Colors.transparent,
                      width: 3,
                    ),
                  ),
                  child: FittedBox(child: PolitifaceAvatar(avatarId: index)),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
