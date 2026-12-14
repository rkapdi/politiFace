// lib/features/shared/widgets/state_views.dart
//
// The shared loading, empty and error views. Calm by design: an ink icon
// on a soft circle, a heading, one or two lines of body text, and at most
// one action. Colour and type come from the theme's roles.

import 'package:flutter/material.dart';

import 'pf/pf_kit.dart';

/// The icon at the top of an empty or error view: ink on a soft circle.
class _StateIcon extends StatelessWidget {
  const _StateIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    return ExcludeSemantics(
      child: Container(
        width: 72,
        height: 72,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: c.accentSoft, shape: BoxShape.circle),
        child: Icon(icon, size: 32, color: c.ink),
      ),
    );
  }
}

/// Standardized empty-state widget. Icon + headline + body + optional action.
class AppEmptyView extends StatelessWidget {
  const AppEmptyView({
    required this.icon,
    required this.title,
    super.key,
    this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(PfSpace.xxl),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            _StateIcon(icon),
            const SizedBox(height: PfSpace.lg),
            Text(
              title,
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            if (body != null) ...[
              const SizedBox(height: PfSpace.sm),
              Text(
                body!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: context.pf.ink2,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: PfSpace.xl),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Standardized error view. Icon + message + retry.
class AppErrorView extends StatelessWidget {
  const AppErrorView({
    required this.message,
    required this.onRetry,
    super.key,
    this.title = 'Something went wrong',
  });

  final String title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(PfSpace.xxl),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            const _StateIcon(Icons.error_outline_rounded),
            const SizedBox(height: PfSpace.lg),
            Text(
              title,
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: PfSpace.sm),
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: context.pf.ink2,
              ),
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: PfSpace.xl),
            PfButton(
              label: 'Retry',
              icon: Icons.refresh_rounded,
              expand: false,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

/// Centered loading spinner with optional label.
class AppLoadingView extends StatelessWidget {
  const AppLoadingView({super.key, this.label});
  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          if (label != null) ...[
            const SizedBox(height: PfSpace.lg),
            Text(
              label!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: context.pf.ink2,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
