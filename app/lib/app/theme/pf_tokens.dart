// lib/app/theme/pf_tokens.dart
//
// Design tokens: the single source of truth for colour, radius and spacing.
//
// Every colour is a ROLE (panel, ink, pass, risk), never a hue, so a screen
// works in both themes without naming a hex value.
//
// The direction is "Sunrise": a warm cream ground with an orange accent
// in light, and the same warmth on a dark brown ground in dark.
// Neither theme uses red or blue as a UI colour. State is never carried by
// colour alone: below-pass marks are hollow or outlined in ink, and every
// answer state carries an icon and a label as well.
//
// Contrast: ink, ink2 and ink3 meet WCAG AA (4.5:1) as text on canvas,
// panel and raised. fieldLine meets 3:1 against panel and field, for input
// and control boundaries.

import 'package:flutter/material.dart';

@immutable
class PfColors extends ThemeExtension<PfColors> {
  const PfColors({
    required this.canvas,
    required this.panel,
    required this.raised,
    required this.control,
    required this.line,
    required this.lineStrong,
    required this.field,
    required this.fieldLine,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.accentTrack,
    required this.cta,
    required this.onCta,
    required this.strong,
    required this.onStrong,
    required this.progress,
    required this.pass,
    required this.passSoft,
    required this.onPassSoft,
    required this.borderline,
    required this.borderlineSoft,
    required this.risk,
    required this.riskSoft,
    required this.riskLine,
    required this.focus,
    required this.scrim,
  });

  /// Page background.
  final Color canvas;

  /// Borderless card surface that sits on the canvas.
  final Color panel;

  /// A surface raised inside a panel (nested tile, sheet row).
  final Color raised;

  /// Quiet control fill: chips, icon buttons, progress tracks.
  final Color control;

  /// Hairline separator inside a panel.
  final Color line;

  /// Stronger separator, and the outline of a quiet button.
  final Color lineStrong;

  /// Text input fill.
  final Color field;

  /// Input and control boundary; 3:1 against panel and field.
  final Color fieldLine;

  /// Primary, secondary and tertiary text.
  final Color ink;
  final Color ink2;
  final Color ink3;

  /// The brand highlight: orange. A fill, never text on a light surface.
  final Color accent;
  final Color onAccent;

  /// A soft wash of the accent for highlighted cards and chips. Text on it
  /// is ink.
  final Color accentSoft;
  final Color accentTrack;

  /// The primary action: orange on dark, ink on light.
  final Color cta;
  final Color onCta;

  /// High-emphasis neutral fill (selected tab, snack bar).
  final Color strong;
  final Color onStrong;

  /// Fill of a progress bar that is at or above its target.
  final Color progress;

  /// At or above the pass line.
  final Color pass;
  final Color passSoft;
  final Color onPassSoft;

  /// Near the pass line.
  final Color borderline;
  final Color borderlineSoft;

  /// Below the pass line, or a missed answer. Always paired with a hollow
  /// or outlined shape and an icon.
  final Color risk;
  final Color riskSoft;
  final Color riskLine;

  final Color focus;
  final Color scrim;

  static const dark = PfColors(
    canvas: Color(0xFF1B1310),
    panel: Color(0xFF2A1E19),
    raised: Color(0xFF33251F),
    control: Color(0xFF3A2B24),
    line: Color(0xFF3A2B24),
    lineStrong: Color(0xFF4A382F),
    field: Color(0xFF1B1310),
    fieldLine: Color(0xFF8C7566),
    ink: Color(0xFFFFF1E4),
    ink2: Color(0xFFC9B2A3),
    ink3: Color(0xFFAC9583),
    accent: Color(0xFFFF8A33),
    onAccent: Color(0xFF1B1310),
    accentSoft: Color(0xFF4A2E1C),
    accentTrack: Color(0xFFD96F1F),
    cta: Color(0xFFFF8A33),
    onCta: Color(0xFF1B1310),
    strong: Color(0xFFFFF1E4),
    onStrong: Color(0xFF1B1310),
    progress: Color(0xFF7BD3A0),
    pass: Color(0xFF7BD3A0),
    passSoft: Color(0xFF1F3A2B),
    onPassSoft: Color(0xFFFFF1E4),
    borderline: Color(0xFFE3CF9B),
    borderlineSoft: Color(0xFF3A2E1C),
    risk: Color(0xFFFFF1E4),
    riskSoft: Color(0x00FFFFFF),
    riskLine: Color(0xFFFFF1E4),
    focus: Color(0xFFFF8A33),
    scrim: Color(0x9E000000),
  );

  static const light = PfColors(
    canvas: Color(0xFFFFF4E8),
    panel: Color(0xFFFFFFFF),
    raised: Color(0xFFFFF8F0),
    control: Color(0xFFF3E3D2),
    line: Color(0xFFF1DFCC),
    lineStrong: Color(0xFFE4CDB6),
    field: Color(0xFFFFFFFF),
    fieldLine: Color(0xFF9A8170),
    ink: Color(0xFF2A1A12),
    ink2: Color(0xFF6B5448),
    ink3: Color(0xFF77604F),
    accent: Color(0xFFFF7A1A),
    onAccent: Color(0xFF2A1A12),
    accentSoft: Color(0xFFFFE3C7),
    accentTrack: Color(0xFFE0650A),
    cta: Color(0xFF2A1A12),
    onCta: Color(0xFFFFF4E8),
    strong: Color(0xFF2A1A12),
    onStrong: Color(0xFFFFF4E8),
    progress: Color(0xFF1E7A4E),
    pass: Color(0xFF1E7A4E),
    passSoft: Color(0xFFD9F0E1),
    onPassSoft: Color(0xFF2A1A12),
    borderline: Color(0xFF8A5A00),
    borderlineSoft: Color(0xFFFFE3C7),
    risk: Color(0xFF2A1A12),
    riskSoft: Color(0x00FFFFFF),
    riskLine: Color(0xFF2A1A12),
    focus: Color(0xFF2A1A12),
    scrim: Color(0x612A1A12),
  );

  @override
  PfColors copyWith() => this;

  @override
  PfColors lerp(ThemeExtension<PfColors>? other, double t) {
    if (other is! PfColors) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return PfColors(
      canvas: c(canvas, other.canvas),
      panel: c(panel, other.panel),
      raised: c(raised, other.raised),
      control: c(control, other.control),
      line: c(line, other.line),
      lineStrong: c(lineStrong, other.lineStrong),
      field: c(field, other.field),
      fieldLine: c(fieldLine, other.fieldLine),
      ink: c(ink, other.ink),
      ink2: c(ink2, other.ink2),
      ink3: c(ink3, other.ink3),
      accent: c(accent, other.accent),
      onAccent: c(onAccent, other.onAccent),
      accentSoft: c(accentSoft, other.accentSoft),
      accentTrack: c(accentTrack, other.accentTrack),
      cta: c(cta, other.cta),
      onCta: c(onCta, other.onCta),
      strong: c(strong, other.strong),
      onStrong: c(onStrong, other.onStrong),
      progress: c(progress, other.progress),
      pass: c(pass, other.pass),
      passSoft: c(passSoft, other.passSoft),
      onPassSoft: c(onPassSoft, other.onPassSoft),
      borderline: c(borderline, other.borderline),
      borderlineSoft: c(borderlineSoft, other.borderlineSoft),
      risk: c(risk, other.risk),
      riskSoft: c(riskSoft, other.riskSoft),
      riskLine: c(riskLine, other.riskLine),
      focus: c(focus, other.focus),
      scrim: c(scrim, other.scrim),
    );
  }
}

/// Corner radii. Panels are 26; controls inside them step down. Buttons
/// are pills.
abstract final class PfRadius {
  static const double sm = 8;
  static const double md = 14;
  static const double lg = 20;
  static const double xl = 26;
  static const double sheet = 32;
  static const double pill = 999;
}

/// Spacing scale, in logical pixels.
abstract final class PfSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 28;

  /// Horizontal page gutter.
  static const double page = 20;
}

/// The bundled typefaces. Never fetched at runtime.
///
/// Body, labels and controls.
const String kPfFontFamily = 'DM Sans';

/// Headings and big numbers.
const String kPfDisplayFamily = 'Bricolage Grotesque';

extension PfThemeContext on BuildContext {
  /// The colour roles for the current theme.
  PfColors get pf =>
      Theme.of(this).extension<PfColors>() ??
      (Theme.of(this).brightness == Brightness.dark
          ? PfColors.dark
          : PfColors.light);
}
