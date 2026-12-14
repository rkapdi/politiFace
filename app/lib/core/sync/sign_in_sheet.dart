// lib/core/sync/sign_in_sheet.dart
//
// The shared email-OTP sign-in sheet. Lives here (not in settings) so any
// surface that needs an account, the Settings account row, the class
// leaderboard, the keep-your-progress nudge, can open the same flow in
// place instead of sending the user on a trip through Settings.
//
// As a bottom sheet it sits on the panel colour with the theme's sheet
// shape; onboarding also hosts the same form full screen.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import '../../features/shared/widgets/pf/pf_kit.dart';
import '../ops/ops_log.dart';
import 'auth_service.dart';

/// Shows the sign-in bottom sheet and completes when it closes. Callers
/// that care whether sign-in happened should check `auth.isSignedIn`
/// afterward (auth state listeners rebuild dependents automatically).
Future<void> showSignInSheet(BuildContext context, AuthService auth) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      // Scrolling the form must never drag the sheet away mid-flow; a
      // dismissal between sending the code and verifying it resets to the
      // email step and strands the emailed code. Barrier tap still
      // dismisses.
      enableDrag: false,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
        ),
        child: SignInSheet(auth: auth),
      ),
    );

class SignInSheet extends StatefulWidget {
  const SignInSheet({
    required this.auth,
    this.onSignedIn,
    this.title = 'Sign in',
    this.intro = 'We email you a one-time code. No password, no account '
        'profile beyond a generated handle.',
    super.key,
  });

  final AuthService auth;

  /// Called after the code verifies. When null (the bottom-sheet use) the
  /// sheet pops itself; a full-screen host passes this instead so success
  /// never pops the host's route.
  final VoidCallback? onSignedIn;

  /// Heading and email-step intro; the code step always explains the code.
  final String title;
  final String intro;

  @override
  State<SignInSheet> createState() => _SignInSheetState();
}

class _SignInSheetState extends State<SignInSheet> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final verifying = _codeSent;
    try {
      await action();
    } catch (e) {
      unawaited(
        OpsLog.report(
          verifying ? 'signin_verify_failed' : 'signin_send_failed',
          code: e is AuthException
              ? (e.statusCode ?? e.code ?? 'auth')
              : 'thrown',
          email: _email.text.trim(),
        ),
      );
      setState(() => _error = 'That did not work. Check and try again.');
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return SafeArea(
      child: SingleChildScrollView(
        // 24, not the page gutter: onboarding hosts this form under a
        // heading that sits on the same 24 point line.
        padding: const EdgeInsets.fromLTRB(24, 24, 24, PfSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(widget.title, style: theme.textTheme.titleLarge),
            ),
            const SizedBox(height: PfSpace.xs),
            Text(
              _codeSent
                  ? 'Enter the 6-digit code we emailed you.'
                  : widget.intro,
              style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
            ),
            const SizedBox(height: PfSpace.lg),
            if (!_codeSent)
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                autofocus: true,
                scrollPadding: const EdgeInsets.only(bottom: 140),
                decoration: const InputDecoration(labelText: 'Email'),
              )
            else
              TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                autofocus: true,
                maxLength: 6,
                scrollPadding: const EdgeInsets.only(bottom: 140),
                decoration: const InputDecoration(
                  labelText: 'Code',
                  counterText: '',
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: PfSpace.sm),
              // An icon and words, in ink: the failure never depends on a
              // warning colour.
              Semantics(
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
                        _error!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: c.risk,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: PfSpace.lg),
            PfButton(
              label: _codeSent ? 'Verify' : 'Send code',
              loading: _busy,
              onPressed: _busy
                  ? null
                  : () async {
                      if (!_codeSent) {
                        await _run(() async {
                          await widget.auth.requestOtp(_email.text);
                          setState(() => _codeSent = true);
                        });
                      } else {
                        final navigator = Navigator.of(context);
                        await _run(() async {
                          await widget.auth.verifyOtp(
                            email: _email.text,
                            code: _code.text,
                          );
                          if (!mounted) return;
                          final onSignedIn = widget.onSignedIn;
                          if (onSignedIn != null) {
                            onSignedIn();
                          } else {
                            navigator.pop();
                          }
                        });
                      }
                    },
            ),
            // A mistyped email must never strand the student on the code
            // step (onboarding's account step has no other way back).
            if (_codeSent) ...[
              const SizedBox(height: PfSpace.xs),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                          _codeSent = false;
                          _code.clear();
                          _error = null;
                        }),
                child: const Text('Use a different email'),
              ),
            ],
            const SizedBox(height: PfSpace.sm),
          ],
        ),
      ),
    );
  }
}
