// lib/features/shared/widgets/pf/pf_kit.dart
//
// The shared component kit. Every screen composes from these so the look
// cannot drift: borderless panels, pill buttons, quiet chips, one progress
// bar, one answer tile.
//
// Rules enforced here so screens cannot get them wrong:
//   - Colour comes from the theme's roles (context.pf), never a hex value.
//   - State is never colour alone: answer tiles and below-pass bars change
//     shape (filled or hollow) and carry an icon and a text label.
//   - Interactive targets are at least 48 points tall and grow with
//     Dynamic Type; nothing has a fixed text height.
//   - All motion respects MediaQuery.disableAnimations.

import 'package:flutter/material.dart';

import '../../../../app/theme/pf_tokens.dart';
import '../../../../core/haptics/pf_haptics.dart';

export '../../../../app/theme/pf_tokens.dart';

/// A borderless card surface. The default building block of every screen.
class PfPanel extends StatelessWidget {
  const PfPanel({
    required this.child,
    this.padding = const EdgeInsets.all(PfSpace.xl),
    this.color,
    this.radius = PfRadius.xl,
    this.onTap,
    this.border,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final double radius;
  final VoidCallback? onTap;
  final BorderSide? border;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: border ?? BorderSide.none,
    );
    final content = Padding(padding: padding, child: child);
    return Material(
      color: color ?? context.pf.panel,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? content
          : InkWell(
              onTap: () {
                PfHaptics.select();
                onTap!();
              },
              child: content,
            ),
    );
  }
}

enum PfButtonKind {
  /// The one primary action on a screen.
  primary,

  /// High-emphasis neutral (ink fill).
  strong,

  /// Quiet filled secondary.
  quiet,

  /// Outlined secondary.
  outline,
}

/// The app's button: a full-width pill by default. One [PfButtonKind.primary]
/// per screen; everything else is quiet or outlined.
class PfButton extends StatefulWidget {
  const PfButton({
    required this.label,
    required this.onPressed,
    this.kind = PfButtonKind.primary,
    this.icon,
    this.trailingIcon,
    this.caption,
    this.loading = false,
    this.expand = true,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final PfButtonKind kind;
  final IconData? icon;
  final IconData? trailingIcon;

  /// One quiet line under the button (for example "5 questions").
  final String? caption;
  final bool loading;
  final bool expand;

  @override
  State<PfButton> createState() => _PfButtonState();
}

class _PfButtonState extends State<PfButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final enabled = widget.onPressed != null && !widget.loading;
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    final (bg, fg, side) = switch (widget.kind) {
      PfButtonKind.primary => (c.cta, c.onCta, BorderSide.none),
      PfButtonKind.strong => (c.strong, c.onStrong, BorderSide.none),
      PfButtonKind.quiet => (c.control, c.ink, BorderSide.none),
      PfButtonKind.outline => (
          Colors.transparent,
          c.ink,
          BorderSide(color: c.ink, width: 2),
        ),
    };
    final disabledFill =
        widget.kind == PfButtonKind.outline ? Colors.transparent : c.control;

    final labelStyle = theme.textTheme.labelLarge?.copyWith(
      fontSize: 16,
      color: enabled ? fg : c.ink3,
    );

    final face = AnimatedContainer(
      duration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      constraints: const BoxConstraints(minHeight: 54),
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
      decoration: ShapeDecoration(
        color: enabled ? bg : disabledFill,
        shape: StadiumBorder(side: side),
      ),
      child: Row(
        mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (widget.loading)
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.4, color: c.ink3),
            )
          else if (widget.icon != null)
            Icon(widget.icon, size: 20, color: labelStyle?.color),
          if (widget.loading || widget.icon != null) const SizedBox(width: 8),
          Flexible(
            child: Text(
              widget.label,
              textAlign: TextAlign.center,
              style: labelStyle,
            ),
          ),
          if (widget.trailingIcon != null) ...[
            const SizedBox(width: 8),
            Icon(widget.trailingIcon, size: 20, color: labelStyle?.color),
          ],
        ],
      ),
    );

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: enabled
            ? () {
                PfHaptics.tap();
                widget.onPressed!();
              }
            : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: widget.expand
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.center,
          children: [
            AnimatedScale(
              scale: _pressed ? 0.98 : 1,
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 120),
              child: AnimatedOpacity(
                opacity: _pressed ? 0.86 : 1,
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 120),
                child: ExcludeSemantics(child: face),
              ),
            ),
            if (widget.caption != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  widget.caption!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A round icon button on a quiet fill. 44 points, with a tooltip that
/// doubles as the screen-reader label.
class PfIconButton extends StatelessWidget {
  const PfIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        onPressed: onPressed == null
            ? null
            : () {
                PfHaptics.tap();
                onPressed!();
              },
        icon: Icon(icon, size: 20),
        style: IconButton.styleFrom(
          backgroundColor: context.pf.panel,
          foregroundColor: context.pf.ink,
          fixedSize: const Size(44, 44),
        ),
      );
}

enum PfTone { neutral, accent, pass, risk, strong }

/// A small pill: a count, a status, a tag. Never the only carrier of a
/// state; pair it with an icon when it reports one. With [onTap] it is a
/// button: it gives a selection tick and keeps a 44 point touch target.
class PfPill extends StatelessWidget {
  const PfPill({
    required this.label,
    this.icon,
    this.tone = PfTone.neutral,
    this.onPanel = true,
    this.onTap,
    super.key,
  });

  final VoidCallback? onTap;

  final String label;
  final IconData? icon;
  final PfTone tone;

  /// True when the pill sits on a panel; false on the bare canvas.
  final bool onPanel;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    final (bg, fg, side) = switch (tone) {
      PfTone.neutral => (
          onPanel ? c.accentSoft : c.panel,
          c.ink,
          BorderSide.none,
        ),
      PfTone.accent => (c.accent, c.onAccent, BorderSide.none),
      PfTone.pass => (c.passSoft, c.onPassSoft, BorderSide.none),
      PfTone.risk => (
          c.riskSoft,
          c.ink,
          BorderSide(color: c.riskLine, width: 1.5),
        ),
      PfTone.strong => (c.strong, c.onStrong, BorderSide.none),
    };
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: ShapeDecoration(
        color: bg,
        shape: StadiumBorder(side: side),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: fg,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return pill;
    return Semantics(
      button: true,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () {
          PfHaptics.select();
          onTap!();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Center(widthFactor: 1, child: pill),
        ),
      ),
    );
  }
}

/// The one progress bar. At or above its target it is a solid fill; below
/// the target it is HOLLOW with an outline, so the state survives without
/// colour. [target] draws the pass-line tick.
class PfProgressBar extends StatelessWidget {
  const PfProgressBar({
    required this.value,
    this.target,
    this.below = false,
    this.height = 10,
    this.onPanel = true,
    super.key,
  });

  /// 0 to 1.
  final double value;

  /// 0 to 1; where the pass-line tick sits. Null hides the tick.
  final double? target;

  /// True renders the fill hollow (below the target).
  final bool below;
  final double height;
  final bool onPanel;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    final v = value.clamp(0.0, 1.0);
    final r = BorderRadius.circular(height / 2);
    return SizedBox(
      height: height + 6,
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          // A visible stub even at 0, so "started, nothing right yet"
          // reads differently from "no bar".
          final fillW = v == 0 ? 0.0 : (w * v).clamp(height, w);
          return Stack(
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: height,
                decoration: BoxDecoration(
                  color: onPanel ? c.control : c.panel,
                  borderRadius: r,
                ),
              ),
              if (fillW > 0)
                Container(
                  width: fillW,
                  height: height,
                  decoration: BoxDecoration(
                    color: below ? Colors.transparent : c.progress,
                    border: below ? Border.all(color: c.risk, width: 2) : null,
                    borderRadius: r,
                  ),
                ),
              if (target != null)
                Positioned(
                  left: (w * target!.clamp(0.0, 1.0)) - 1,
                  top: 0,
                  bottom: 0,
                  child: Container(width: 2, color: c.ink3),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// A section title on the canvas, with an optional trailing action.
class PfSectionTitle extends StatelessWidget {
  const PfSectionTitle(this.title, {this.trailing, super.key});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 4, right: 4),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

/// A quiet caption above content inside a panel.
class PfEyebrow extends StatelessWidget {
  const PfEyebrow(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: Theme.of(context)
            .textTheme
            .labelMedium
            ?.copyWith(color: context.pf.ink3),
      );
}

/// One row in a grouped list (settings, menus). The whole row is the tap
/// target.
class PfListRow extends StatelessWidget {
  const PfListRow({
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.onTap,
    this.chevron = false,
    this.titleColor,
    super.key,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool chevron;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 22, color: titleColor ?? c.ink2),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: titleColor,
                    ),
                  ),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        subtitle!,
                        style:
                            theme.textTheme.bodySmall?.copyWith(color: c.ink3),
                      ),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 12),
              trailing!,
            ],
            if (chevron) ...[
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, size: 22, color: c.ink3),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return InkWell(
      onTap: () {
        PfHaptics.select();
        onTap!();
      },
      child: row,
    );
  }
}

/// A panel of [PfListRow]s separated by inset hairlines.
class PfGroup extends StatelessWidget {
  const PfGroup({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PfPanel(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              children[i],
              if (i != children.length - 1)
                Divider(
                  height: 1,
                  indent: 18,
                  endIndent: 18,
                  color: context.pf.line,
                ),
            ],
          ],
        ),
      );
}

enum PfOptionState { idle, selected, correct, wrong, dimmed }

/// The one answer tile, used by every quiz surface. State is carried three
/// ways at once: the fill (solid, soft or none), the badge icon (letter,
/// check or cross) and a text label under the answer.
class PfOptionTile extends StatelessWidget {
  const PfOptionTile({
    required this.letter,
    required this.text,
    this.state = PfOptionState.idle,
    this.onTap,
    this.statusLabel,
    super.key,
  });

  final String letter;
  final String text;
  final PfOptionState state;
  final VoidCallback? onTap;

  /// Overrides the default "Correct answer" / "Your answer" line.
  final String? statusLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final dark = theme.brightness == Brightness.dark;

    final (bg, side, fg) = switch (state) {
      PfOptionState.idle => (c.panel, BorderSide.none, c.ink),
      PfOptionState.selected => (
          c.raised,
          BorderSide(color: c.ink, width: 2),
          c.ink,
        ),
      PfOptionState.correct => (
          c.passSoft,
          BorderSide(color: c.pass, width: 1.5),
          c.onPassSoft,
        ),
      PfOptionState.wrong => (
          c.riskSoft,
          BorderSide(color: c.risk, width: 1.5),
          c.ink,
        ),
      PfOptionState.dimmed => (
          Colors.transparent,
          BorderSide(color: c.line),
          c.ink3,
        ),
    };

    final Widget badge = switch (state) {
      PfOptionState.correct => _Badge(
          fill: c.pass,
          child: Icon(
            Icons.check_rounded,
            size: 18,
            color: dark ? c.onAccent : c.panel,
          ),
        ),
      PfOptionState.wrong => _Badge(
          ring: c.risk,
          child: Icon(Icons.close_rounded, size: 18, color: c.risk),
        ),
      PfOptionState.selected => _Badge(
          fill: c.strong,
          child: _letter(theme, c.onStrong),
        ),
      PfOptionState.dimmed => _Badge(
          ring: c.lineStrong,
          child: _letter(theme, c.ink3),
        ),
      PfOptionState.idle => _Badge(
          ring: c.fieldLine,
          child: _letter(theme, c.ink),
        ),
    };

    final status = statusLabel ??
        switch (state) {
          PfOptionState.correct => 'Correct answer',
          PfOptionState.wrong => 'Your answer',
          _ => null,
        };

    final tile = Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: ShapeDecoration(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PfRadius.lg),
          side: side,
        ),
      ),
      child: Row(
        children: [
          badge,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  text,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: fg,
                    fontWeight: state == PfOptionState.correct ||
                            state == PfOptionState.selected
                        ? FontWeight.w700
                        : FontWeight.w600,
                    height: 1.3,
                  ),
                ),
                if (status != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      status,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: state == PfOptionState.correct ? fg : c.ink2,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    return Semantics(
      button: onTap != null,
      selected: state == PfOptionState.selected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(PfRadius.lg),
          onTap: onTap == null
              ? null
              : () {
                  PfHaptics.select();
                  onTap!();
                },
          child: tile,
        ),
      ),
    );
  }

  Widget _letter(ThemeData theme, Color color) => Text(
        letter.toUpperCase(),
        style: theme.textTheme.labelMedium?.copyWith(
          color: color,
          fontWeight: FontWeight.w800,
        ),
      );
}

class _Badge extends StatelessWidget {
  const _Badge({required this.child, this.fill, this.ring});

  final Widget child;
  final Color? fill;
  final Color? ring;

  @override
  Widget build(BuildContext context) => Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: fill,
          border: ring == null ? null : Border.all(color: ring!, width: 1.5),
        ),
        child: child,
      );
}

/// The verdict and explanation shown after an answer, with the source as a
/// readable link rather than a raw address.
class PfAnswerExplanation extends StatelessWidget {
  const PfAnswerExplanation({
    required this.correct,
    required this.explanation,
    required this.sourceHost,
    this.onOpenSource,
    super.key,
  });

  final bool correct;
  final String explanation;

  /// The citation's host name (for example "archives.gov").
  final String sourceHost;
  final VoidCallback? onOpenSource;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return PfPanel(
      padding: const EdgeInsets.all(PfSpace.lg),
      radius: PfRadius.lg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                correct
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: correct ? c.pass : c.risk,
              ),
              const SizedBox(width: 8),
              Text(
                correct ? 'Correct' : 'Not yet',
                style: theme.textTheme.titleMedium,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            explanation,
            style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2),
          ),
          if (sourceHost.isNotEmpty) ...[
            const SizedBox(height: 10),
            Semantics(
              link: onOpenSource != null,
              child: InkWell(
                onTap: onOpenSource,
                borderRadius: BorderRadius.circular(PfRadius.sm),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: onOpenSource == null ? 0 : 44,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.link_rounded, size: 16, color: c.ink2),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Source: $sourceHost',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: c.ink,
                            decoration: onOpenSource == null
                                ? null
                                : TextDecoration.underline,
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
        ],
      ),
    );
  }
}

/// Reduces a citation address to its readable host ("archives.gov").
String pfSourceHost(String citation) {
  final uri = Uri.tryParse(citation.trim());
  final host = uri?.host ?? '';
  if (host.isEmpty) return citation.trim();
  return host.startsWith('www.') ? host.substring(4) : host;
}

/// Readiness stages in canonical order.
enum ReadinessStage { notYet, onTrack, ready, lockedIn }

extension ReadinessStageX on ReadinessStage {
  String get label => switch (this) {
        ReadinessStage.notYet => 'Not yet',
        ReadinessStage.onTrack => 'On track',
        ReadinessStage.ready => 'Ready',
        ReadinessStage.lockedIn => 'Locked in',
      };
}

/// The four-step readiness track. Segments fill up to the active stage and
/// the active label is bold; "Not yet" is hollow rather than a colour
/// alone. All four labels stay visible so the scale explains itself.
class PfStageTrack extends StatelessWidget {
  const PfStageTrack({required this.active, super.key});

  final ReadinessStage active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    const stages = ReadinessStage.values;
    final activeIndex = stages.indexOf(active);
    final fill = switch (active) {
      ReadinessStage.notYet => Colors.transparent,
      ReadinessStage.onTrack => c.borderline,
      ReadinessStage.ready || ReadinessStage.lockedIn => c.progress,
    };

    return Semantics(
      label: 'Readiness: ${active.label}, stage ${activeIndex + 1} of '
          '${stages.length}',
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < stages.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      height: 8,
                      decoration: BoxDecoration(
                        color: i <= activeIndex ? fill : c.control,
                        border:
                            i <= activeIndex && active == ReadinessStage.notYet
                                ? Border.all(color: c.risk, width: 2)
                                : null,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 7),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        stages[i].label,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: i == activeIndex ? c.ink : c.ink3,
                          fontWeight: i == activeIndex
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
