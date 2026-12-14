import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/haptics/haptics_setting.dart';
import 'editorial_theme.dart';
import 'providers.dart';

class PolitifaceApp extends ConsumerWidget {
  const PolitifaceApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    // Keeps PfHaptics.enabled in step with the Haptics setting.
    ref.watch(hapticsEnabledProvider);
    return MaterialApp.router(
      title: 'Politiface',
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      themeMode: themeMode,
      routerConfig: router,
      // Status bar icons follow the app theme on every screen, including
      // the ones with no app bar (onboarding, Home). Without this they
      // follow the SYSTEM appearance and vanish when the two differ.
      builder: (context, child) {
        final dark = Theme.of(context).brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(statusBarColor: Colors.transparent),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
