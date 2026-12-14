// lib/app/editorial_theme.dart
//
// Compatibility layer over the token theme in theme/pf_tokens.dart and
// theme/pf_theme.dart. New code reads colour roles from `context.pf` and
// builds from the kit in features/shared/widgets/pf/pf_kit.dart.
//
// The names below predate the tokens. They stay so older screens keep
// compiling while they are moved over one by one; every VALUE is a token
// value, so nothing here can reintroduce a retired colour. Rules that
// still bind every screen:
//   - No red and no blue as a UI colour, in either theme.
//   - State is never carried by colour alone.
//   - Two typefaces (DM Sans, Bricolage Grotesque), bundled with the app.

import 'package:flutter/material.dart';

import 'theme/pf_tokens.dart';

export 'theme/pf_theme.dart' show buildDarkTheme, buildLightTheme;
export 'theme/pf_tokens.dart';

/// Legacy constant names. Prefer `context.pf` in new code: these are fixed
/// values and cannot follow the theme.
class EditorialPalette {
  // Dark surface.
  static const inkInverted = Color(0xFF1B1310); // canvas, and ink on fills
  static const slate = Color(0xFF2A1E19); // panel
  static const slate2 = Color(0xFF33251F); // raised
  static const line = Color(0xFF3A2B24);
  static const lineDim = Color(0xFF4A382F);
  static const mutedBorder = Color(0xFF8C7566);
  static const textDim = Color(0xFFAC9583);
  static const text3 = Color(0xFFAC9583);
  static const text2 = Color(0xFFC9B2A3);
  static const paperInverted = Color(0xFFFFF1E4);
  static const ruleInverted = line;
  static const inkInvertedSubdued = text2;

  // Light surface.
  static const paper = Color(0xFFFFF8F0);
  static const canvasLt = Color(0xFFFFF4E8);
  static const cardLt = Color(0xFFFFFFFF);
  static const ink = Color(0xFF2A1A12);
  static const inkSubdued = Color(0xFF6B5448);
  static const rule = Color(0xFFE4CDB6);

  // Brand.
  static const signal = Color(0xFFFF7A1A);
  static const signalDk = Color(0xFFE0650A);

  // Semantic.
  static const correct = Color(0xFF7BD3A0);
  // A fixed amber that reads on both grounds; the token role (`risk`) is
  // ink with a hollow shape instead.
  static const notyet = Color(0xFFA8741A);
  static const tier = Color(0xFFE3CF9B);
  static const correctOnLight = ink;
  static const notyetOnLight = ink;
  static const signalTextOnLight = ink;

  // Older aliases.
  static const actionRed = notyet;
  static const actionRedDark = notyet;
  static const civicNavy = ink;
  static const civicNavyDark = text2;
  static const ochre = signal;
  static const ochreDeep = ink;
  static const ochreDark = signal;
  static const civicGreen = ink;
  static const civicGreenDark = correct;
}

/// Brightness-aware accessors under their legacy names. Each one resolves
/// to a token role.
extension BrandColors on ColorScheme {
  PfColors get _pf =>
      brightness == Brightness.dark ? PfColors.dark : PfColors.light;

  /// Below pass, missed, needs attention.
  Color get brandRed => _pf.risk;

  /// A neutral secondary accent.
  Color get brandNavy => brightness == Brightness.dark ? _pf.ink2 : _pf.ink;

  /// The brand highlight as a FILL.
  Color get brandOchre => _pf.accent;

  /// The brand highlight as TEXT (ink on light, where orange text fails).
  Color get brandOchreText =>
      brightness == Brightness.dark ? _pf.accent : _pf.ink;

  /// At or above pass, correct.
  Color get brandGreen => _pf.pass;

  Color get signal => _pf.accent;
  Color get correctState => _pf.pass;
  Color get notyetState => _pf.risk;
  Color get tierState => _pf.borderline;
}
