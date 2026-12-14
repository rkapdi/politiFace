// lib/app/theme/pf_theme.dart
//
// Builds the two app themes from the tokens in pf_tokens.dart.
//
//   Sunrise, light: warm cream canvas, white panels with a 26px radius,
//   an orange accent, an ink primary action.
//   Sunrise, dark: the same warmth on a dark brown canvas, with the orange
//   as the primary action.
//
// Two typefaces, bundled in assets/fonts: Bricolage Grotesque for headings
// and big numbers, DM Sans for everything else. Sentence case throughout;
// weight and size carry hierarchy, not capitals or letter-spacing.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'pf_tokens.dart';

ThemeData buildDarkTheme() => _build(Brightness.dark, PfColors.dark);

ThemeData buildLightTheme() => _build(Brightness.light, PfColors.light);

ThemeData _build(Brightness brightness, PfColors c) {
  final dark = brightness == Brightness.dark;

  final scheme = ColorScheme(
    brightness: brightness,
    // The primary action. Orange on dark; ink on light, where the orange
    // accent is a highlight fill and never text.
    primary: c.cta,
    onPrimary: c.onCta,
    primaryContainer: c.passSoft,
    onPrimaryContainer: c.onPassSoft,
    secondary: c.ink2,
    onSecondary: c.canvas,
    secondaryContainer: c.control,
    onSecondaryContainer: c.ink,
    tertiary: c.borderline,
    onTertiary: dark ? c.canvas : c.panel,
    // No red in this product: the error role is ink, and is always paired
    // with an icon or an outline.
    error: c.risk,
    onError: c.canvas,
    errorContainer: c.control,
    onErrorContainer: c.ink,
    surface: c.canvas,
    onSurface: c.ink,
    onSurfaceVariant: c.ink2,
    surfaceContainerLowest: c.field,
    surfaceContainerLow: c.panel,
    surfaceContainer: c.raised,
    surfaceContainerHigh: c.control,
    surfaceContainerHighest: c.lineStrong,
    outline: c.lineStrong,
    outlineVariant: c.line,
    inverseSurface: c.strong,
    onInverseSurface: c.onStrong,
    inversePrimary: c.accentTrack,
    shadow: Colors.black,
    scrim: c.scrim,
    surfaceTint: Colors.transparent,
  );

  final text = _textTheme(c);

  const pill = StadiumBorder();
  RoundedRectangleBorder rounded(double r) =>
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    extensions: [c],
    fontFamily: kPfFontFamily,
    textTheme: text,
    scaffoldBackgroundColor: c.canvas,
    canvasColor: c.canvas,
    // A quiet press highlight instead of the Material ripple: this is an
    // iOS app.
    splashFactory: NoSplash.splashFactory,
    highlightColor: c.ink.withOpacity(0.06),
    hoverColor: Colors.transparent,
    focusColor: c.focus.withOpacity(0.12),
    iconTheme: IconThemeData(color: c.ink, size: 22),
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) =>
          const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
      closeButtonIconBuilder: (_) => const Icon(Icons.close_rounded, size: 24),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.canvas,
      foregroundColor: c.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: true,
      titleSpacing: PfSpace.page,
      toolbarHeight: 52,
      titleTextStyle: text.titleMedium?.copyWith(fontSize: 17),
      systemOverlayStyle:
          dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.cta,
        foregroundColor: c.onCta,
        disabledBackgroundColor: c.control,
        disabledForegroundColor: c.ink3,
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        shape: pill,
        elevation: 0,
        textStyle: text.labelLarge?.copyWith(fontSize: 16),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: c.control,
        foregroundColor: c.ink,
        disabledBackgroundColor: c.control,
        disabledForegroundColor: c.ink3,
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        shape: pill,
        elevation: 0,
        shadowColor: Colors.transparent,
        textStyle: text.labelLarge?.copyWith(fontSize: 16),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.ink,
        disabledForegroundColor: c.ink3,
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        side: BorderSide(color: c.fieldLine, width: 1.5),
        shape: pill,
        textStyle: text.labelLarge?.copyWith(fontSize: 16),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.ink,
        minimumSize: const Size(48, 44),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: pill,
        textStyle: text.labelLarge,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: c.ink,
        minimumSize: const Size(44, 44),
      ),
    ),
    cardTheme: CardTheme(
      color: c.panel,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: rounded(PfRadius.xl),
    ),
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    listTileTheme: ListTileThemeData(
      iconColor: c.ink2,
      textColor: c.ink,
      titleTextStyle: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
      subtitleTextStyle: text.bodySmall?.copyWith(color: c.ink3),
      contentPadding: const EdgeInsets.symmetric(horizontal: PfSpace.page),
      minVerticalPadding: 12,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) {
        if (s.contains(WidgetState.disabled)) return c.ink3;
        return s.contains(WidgetState.selected) ? c.onCta : c.ink2;
      }),
      trackColor: WidgetStateProperty.resolveWith((s) {
        if (s.contains(WidgetState.disabled)) return c.control;
        return s.contains(WidgetState.selected) ? c.cta : c.control;
      }),
      // The off state keeps a 3:1 boundary so the control is findable
      // without colour; a disabled switch drops to a hairline.
      trackOutlineColor: WidgetStateProperty.resolveWith((s) {
        if (s.contains(WidgetState.disabled)) return c.lineStrong;
        return s.contains(WidgetState.selected) ? c.cta : c.fieldLine;
      }),
      trackOutlineWidth: const WidgetStatePropertyAll(1.5),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.cta : Colors.transparent,
      ),
      checkColor: WidgetStatePropertyAll(c.onCta),
      side: BorderSide(color: c.fieldLine, width: 1.5),
      shape: rounded(6),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.cta : c.fieldLine,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.control,
      selectedColor: c.strong,
      disabledColor: c.control,
      side: BorderSide.none,
      shape: pill,
      // A selected chip carries a check as well as its fill, so the
      // selection never depends on colour.
      showCheckmark: true,
      checkmarkColor: c.onStrong,
      labelStyle: text.labelMedium?.copyWith(color: c.ink2),
      secondaryLabelStyle: text.labelMedium?.copyWith(color: c.onStrong),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.progress,
      linearTrackColor: c.control,
      circularTrackColor: Colors.transparent,
      linearMinHeight: 8,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.field,
      hintStyle: text.bodyLarge?.copyWith(color: c.ink3),
      labelStyle: text.bodyMedium?.copyWith(color: c.ink2),
      helperStyle: text.bodySmall?.copyWith(color: c.ink3),
      errorStyle: text.bodySmall?.copyWith(
        color: c.risk,
        fontWeight: FontWeight.w600,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(PfRadius.md),
        borderSide: BorderSide(color: c.fieldLine),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(PfRadius.md),
        borderSide: BorderSide(color: c.fieldLine),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(PfRadius.md),
        borderSide: BorderSide(color: c.focus, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(PfRadius.md),
        borderSide: BorderSide(color: c.risk, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(PfRadius.md),
        borderSide: BorderSide(color: c.risk, width: 2),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.strong,
      contentTextStyle: text.bodyMedium?.copyWith(
        color: c.onStrong,
        fontWeight: FontWeight.w600,
      ),
      actionTextColor: c.onStrong,
      shape: rounded(PfRadius.lg),
      behavior: SnackBarBehavior.floating,
      elevation: 0,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.panel,
      modalBackgroundColor: c.panel,
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: c.scrim,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(PfRadius.sheet),
        ),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    dialogTheme: DialogTheme(
      backgroundColor: c.panel,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: rounded(PfRadius.xl),
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyMedium?.copyWith(color: c.ink2),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.raised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: rounded(PfRadius.lg),
      textStyle: text.bodyMedium,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: c.strong,
        borderRadius: BorderRadius.circular(PfRadius.sm),
      ),
      textStyle: text.bodySmall?.copyWith(color: c.onStrong),
    ),
    tabBarTheme: TabBarTheme(
      labelColor: c.ink,
      unselectedLabelColor: c.ink3,
      indicatorColor: c.ink,
      dividerColor: c.line,
      labelStyle: text.labelLarge,
      unselectedLabelStyle: text.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.panel,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 64,
      // No pill behind the icon: the selected tab is a filled icon and a
      // heavier label, so it never depends on colour.
      indicatorColor: Colors.transparent,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? c.ink : c.ink2,
          size: 24,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => text.labelSmall?.copyWith(
          color: s.contains(WidgetState.selected) ? c.ink : c.ink2,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w600,
        ),
      ),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: c.panel,
      surfaceTintColor: Colors.transparent,
      shape: rounded(PfRadius.xl),
      headerBackgroundColor: c.panel,
      headerForegroundColor: c.ink,
    ),
  );
}

TextTheme _textTheme(PfColors c) {
  const tabular = [FontFeature.tabularFigures()];
  TextStyle s(
    double size,
    FontWeight weight, {
    double height = 1.3,
    double tracking = 0,
    Color? color,
    bool numeric = false,
  }) =>
      TextStyle(
        fontFamily: kPfFontFamily,
        fontSize: size,
        fontWeight: weight,
        height: height,
        letterSpacing: tracking,
        color: color ?? c.ink,
        fontFeatures: numeric ? tabular : null,
      );

  // Headings and big numbers: Bricolage Grotesque, heavy, slightly tight.
  TextStyle d(
    double size, {
    FontWeight weight = FontWeight.w800,
    double height = 1.15,
    bool numeric = false,
  }) =>
      TextStyle(
        fontFamily: kPfDisplayFamily,
        fontSize: size,
        fontWeight: weight,
        height: height,
        letterSpacing: -0.01 * size,
        color: c.ink,
        fontFeatures: numeric ? tabular : null,
      );

  return TextTheme(
    // Display: the big numbers (scores, streaks).
    displayLarge: d(56, height: 1.02, numeric: true),
    displayMedium: d(44, height: 1.05, numeric: true),
    displaySmall: d(34, height: 1.08, numeric: true),
    // Headline: screen titles and question stems.
    headlineLarge: d(30, height: 1.12),
    headlineMedium: d(26),
    headlineSmall: d(22, height: 1.18),
    // Title: card and row titles.
    titleLarge: d(20, height: 1.2),
    titleMedium: s(16, FontWeight.w700, tracking: -0.1),
    titleSmall: s(14, FontWeight.w700),
    // Body.
    bodyLarge: s(16, FontWeight.w500, height: 1.45),
    bodyMedium: s(14, FontWeight.w500, height: 1.45),
    bodySmall: s(13, FontWeight.w500, height: 1.4, color: c.ink2),
    // Label: buttons, chips, captions. Sentence case, no tracking.
    labelLarge: s(15, FontWeight.w700, height: 1.2),
    labelMedium: s(13, FontWeight.w600, height: 1.2, color: c.ink2),
    labelSmall: s(12, FontWeight.w600, height: 1.2, color: c.ink3),
  );
}
