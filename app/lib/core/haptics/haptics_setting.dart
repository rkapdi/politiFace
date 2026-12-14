// lib/core/haptics/haptics_setting.dart
//
// The persisted "Haptics" switch. Loads the stored value once, mirrors it
// into [PfHaptics.enabled], and writes changes back to settings.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../features/settings/data/settings_service.dart';
import 'pf_haptics.dart';

final hapticsEnabledProvider =
    StateNotifierProvider<HapticsEnabledNotifier, bool>(
  (ref) => HapticsEnabledNotifier(
    SettingsService(ref.read(databaseProvider)),
  ),
);

class HapticsEnabledNotifier extends StateNotifier<bool> {
  HapticsEnabledNotifier(this._settings) : super(true) {
    _load();
  }

  final SettingsService _settings;

  Future<void> _load() async {
    final on = await _settings.hapticsEnabled();
    if (!mounted) return;
    PfHaptics.enabled = on;
    state = on;
  }

  Future<void> set(bool value) async {
    PfHaptics.enabled = value;
    state = value;
    await _settings.setHapticsEnabled(value);
  }
}
