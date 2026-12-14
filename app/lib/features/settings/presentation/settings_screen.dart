import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:workmanager/workmanager.dart';

import '../../../app/providers.dart';
import '../../../core/audio/sound_service.dart';
import '../../../core/haptics/haptics_setting.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../../core/sync/supabase_config.dart';
import '../../home/presentation/guided_tour.dart';
import '../../notifications/data/chapter_ready_service.dart';
import '../../notifications/data/notification_service.dart';
import '../../notifications/data/washington_watch_service.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../data/settings_service.dart';
import 'account_section.dart';

const _permissionDeniedCopy =
    'Permission denied. Enable in iOS Settings → Notifications.';

const _githubUrl = 'https://github.com/rkapdi/politiFace';
const _licenseUrl = 'https://github.com/rkapdi/politiFace/blob/main/LICENSE';
const _privacyUrl = 'https://rkapdi.github.io/politiFace/privacy-policy/';

/// Runtime app version string, read once at first access. Format: "1.1.0 (2)".
final appVersionProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version} (${info.buildNumber})';
});

final settingsServiceProvider = Provider<SettingsService>(
  (ref) => SettingsService(ref.watch(databaseProvider)),
);

final remindersEnabledProvider = FutureProvider<bool>((ref) async {
  final settings = ref.watch(settingsServiceProvider);
  final stored = await settings.remindersEnabled();
  if (!stored) return false;
  // Toggle says on, but the user may have revoked notifications in iOS
  // Settings → Notifications since. Sync the truth so the UI never lies.
  final authorized = await NotificationService.instance.isAuthorized();
  if (!authorized) {
    await settings.setRemindersEnabled(false);
    await NotificationService.instance.cancel();
    return false;
  }
  return true;
});

final crashReportsEnabledProvider = FutureProvider<bool>(
  (ref) async => ref.watch(settingsServiceProvider).crashReportsEnabled(),
);

final chapterNotifEnabledProvider = FutureProvider<bool>((ref) async {
  final settings = ref.watch(settingsServiceProvider);
  final stored = await settings.chapterNotifEnabled();
  if (!stored) return false;
  final authorized = await NotificationService.instance.isAuthorized();
  if (!authorized) {
    await settings.setChapterNotifEnabled(false);
    await NotificationService.instance.cancelId(chapterReadyNotificationId);
    return false;
  }
  return true;
});

final washingtonNotifEnabledProvider = FutureProvider<bool>((ref) async {
  final settings = ref.watch(settingsServiceProvider);
  final stored = await settings.washingtonNotifEnabled();
  if (!stored) return false;
  final authorized = await NotificationService.instance.isAuthorized();
  if (!authorized) {
    await settings.setWashingtonNotifEnabled(false);
    await Workmanager().cancelByUniqueName(washingtonRefreshTaskId);
    return false;
  }
  return true;
});

final washLawsEnabledProvider = FutureProvider<bool>(
  (ref) => ref.watch(settingsServiceProvider).washLawsEnabled(),
);

final washBillsEnabledProvider = FutureProvider<bool>(
  (ref) => ref.watch(settingsServiceProvider).washBillsEnabled(),
);

final washEosEnabledProvider = FutureProvider<bool>(
  (ref) => ref.watch(settingsServiceProvider).washEosEnabled(),
);

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final reminders = ref.watch(remindersEnabledProvider).valueOrNull ?? false;
    final crashReports =
        ref.watch(crashReportsEnabledProvider).valueOrNull ?? false;
    final chapterReady =
        ref.watch(chapterNotifEnabledProvider).valueOrNull ?? false;
    final washingtonOn =
        ref.watch(washingtonNotifEnabledProvider).valueOrNull ?? false;
    final washLaws = ref.watch(washLawsEnabledProvider).valueOrNull ?? false;
    final washBills = ref.watch(washBillsEnabledProvider).valueOrNull ?? false;
    final washEos = ref.watch(washEosEnabledProvider).valueOrNull ?? false;
    final settings = ref.read(settingsServiceProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        leading: IconButton(
          tooltip: 'Back to home',
          icon: const BackButtonIcon(),
          onPressed: () => context.go('/'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          PfSpace.page,
          0,
          PfSpace.page,
          PfSpace.xxl,
        ),
        children: [
          if (SupabaseConfig.isConfigured) ...[
            _SectionHeader(text: 'Account', theme: theme),
            const PfGroup(children: [AccountSection()]),
          ],
          _SectionHeader(text: 'Appearance', theme: theme),
          _ThemeModePicker(
            value: ref.watch(themeModeProvider),
            onChanged: (m) => ref.read(themeModeProvider.notifier).set(m),
          ),
          _SectionHeader(text: 'Study', theme: theme),
          PfGroup(
            children: [
              ListTile(
                leading: const Icon(Icons.style_outlined),
                title: const Text('Decks'),
                subtitle:
                    const Text('Choose what shows up in your daily practice'),
                onTap: () => context.push('/decks'),
              ),
              ListTile(
                leading: const Icon(Icons.tour_outlined),
                title: const Text('Show me around'),
                subtitle: const Text('Replay the guided tour of the app'),
                onTap: () {
                  ref.read(tourRequestProvider.notifier).state = true;
                  context.go('/');
                },
              ),
            ],
          ),
          _SectionHeader(text: 'Sound and haptics', theme: theme),
          PfGroup(
            children: [
              SwitchListTile(
                title: const Text('Sound effects'),
                subtitle: const Text(
                  'Soft feedback sounds during rounds and practice. '
                  'They follow your ringer switch.',
                ),
                value: ref.watch(soundEnabledProvider),
                onChanged: (v) async {
                  await ref.read(soundEnabledProvider.notifier).set(v);
                  // Toggle-ON preview: gesture-synchronous and self-describing.
                  if (v) {
                    ref.read(soundServiceProvider).play(SoundEffect.correct);
                  }
                },
              ),
              SwitchListTile(
                title: const Text('Haptics'),
                subtitle: const Text(
                  'Light taps you can feel on buttons, answers and new '
                  'screens. They follow your phone\'s vibration settings.',
                ),
                value: ref.watch(hapticsEnabledProvider),
                onChanged: (v) async {
                  await ref.read(hapticsEnabledProvider.notifier).set(v);
                  // Turning it on gives one tap, so the switch explains
                  // itself.
                  if (v) PfHaptics.correct();
                },
              ),
            ],
          ),
          _SectionHeader(text: 'Notifications', theme: theme),
          PfGroup(
            children: [
              SwitchListTile(
                title: const Text('Daily review reminder'),
                subtitle: const Text(
                  "We'll nudge you at 7 PM so your streak doesn't break.",
                ),
                value: reminders,
                onChanged: (v) async {
                  if (v) {
                    final granted =
                        await NotificationService.instance.requestPermission();
                    if (!granted) {
                      if (!context.mounted) return;
                      PfHaptics.error();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(_permissionDeniedCopy),
                          duration: Duration(seconds: 3),
                        ),
                      );
                      return;
                    }
                    await NotificationService.instance.scheduleDailyReminder();
                  } else {
                    await NotificationService.instance.cancel();
                  }
                  await settings.setRemindersEnabled(v);
                  ref.invalidate(remindersEnabledProvider);
                },
              ),
              SwitchListTile(
                title: const Text('New chapter ready'),
                subtitle: const Text(
                  'A morning heads-up when the next chapter unlocks.',
                ),
                value: chapterReady,
                onChanged: (v) async {
                  if (v) {
                    final granted =
                        await NotificationService.instance.requestPermission();
                    if (!granted) {
                      if (!context.mounted) return;
                      PfHaptics.error();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(_permissionDeniedCopy),
                          duration: Duration(seconds: 3),
                        ),
                      );
                      return;
                    }
                  } else {
                    await NotificationService.instance
                        .cancelId(chapterReadyNotificationId);
                  }
                  await settings.setChapterNotifEnabled(v);
                  ref.invalidate(chapterNotifEnabledProvider);
                },
              ),
              SwitchListTile(
                title: const Text('What Washington did'),
                subtitle: const Text(
                  'When a law passes, a bill moves, or an executive order lands.',
                ),
                value: washingtonOn,
                onChanged: (v) async {
                  if (v) {
                    final granted =
                        await NotificationService.instance.requestPermission();
                    if (!granted) {
                      if (!context.mounted) return;
                      PfHaptics.error();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(_permissionDeniedCopy),
                          duration: Duration(seconds: 3),
                        ),
                      );
                      return;
                    }
                    await Workmanager().registerPeriodicTask(
                      washingtonRefreshTaskId,
                      washingtonRefreshTaskId,
                      initialDelay: const Duration(minutes: 15),
                    );
                  } else {
                    await Workmanager()
                        .cancelByUniqueName(washingtonRefreshTaskId);
                  }
                  await settings.setWashingtonNotifEnabled(v);
                  ref.invalidate(washingtonNotifEnabledProvider);
                },
              ),
              SwitchListTile(
                contentPadding: const EdgeInsets.only(left: 40, right: 18),
                title: const Text('New laws'),
                value: washLaws,
                onChanged: washingtonOn
                    ? (v) async {
                        await settings.setWashLawsEnabled(v);
                        ref.invalidate(washLawsEnabledProvider);
                      }
                    : null,
              ),
              SwitchListTile(
                contentPadding: const EdgeInsets.only(left: 40, right: 18),
                title: const Text('Bills advancing'),
                value: washBills,
                onChanged: washingtonOn
                    ? (v) async {
                        await settings.setWashBillsEnabled(v);
                        ref.invalidate(washBillsEnabledProvider);
                      }
                    : null,
              ),
              SwitchListTile(
                contentPadding: const EdgeInsets.only(left: 40, right: 18),
                title: const Text('Executive orders'),
                value: washEos,
                onChanged: washingtonOn
                    ? (v) async {
                        await settings.setWashEosEnabled(v);
                        ref.invalidate(washEosEnabledProvider);
                      }
                    : null,
              ),
            ],
          ),
          _SectionHeader(text: 'Privacy', theme: theme),
          PfGroup(
            children: [
              SwitchListTile(
                title: const Text('Crash reports'),
                subtitle: const Text(
                    'Anonymous crash reports help us fix bugs; they never '
                    'include what you review or who you are. Turn off any time; '
                    'takes effect on next launch.'),
                value: crashReports,
                onChanged: (v) async {
                  await settings.setCrashReportsEnabled(v);
                  ref.invalidate(crashReportsEnabledProvider);
                },
              ),
              ListTile(
                title: const Text('Privacy policy'),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => _open(_privacyUrl),
              ),
            ],
          ),
          _SectionHeader(text: 'About', theme: theme),
          PfGroup(
            children: [
              ListTile(
                title: const Text('Version'),
                trailing: Text(
                  ref.watch(appVersionProvider).valueOrNull ?? '…',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              ListTile(
                title: const Text('Source code on GitHub'),
                subtitle: const Text('Open source under MIT'),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => _open(_githubUrl),
              ),
              ListTile(
                title: const Text('License'),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => _open(_licenseUrl),
              ),
            ],
          ),
          _SectionHeader(text: 'Reset', theme: theme),
          PfGroup(
            children: [
              ListTile(
                leading:
                    Icon(Icons.delete_outline, color: context.pf.risk),
                title: Text(
                  'Reset progress',
                  style: TextStyle(color: context.pf.risk),
                ),
                subtitle: const Text(
                  'Wipes streak, XP, reviews, and onboarding. Content stays.',
                ),
                onTap: () => _confirmReset(context, ref),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _open(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _confirmReset(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset all progress?'),
        content: const Text(
            'This clears your streak, XP, every review, and onboarding state, '
            'and reverts sound, theme, and reminder settings to their '
            "defaults. You'll see onboarding again on the next launch."),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: ctx.pf.risk,
            ),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    PfHaptics.heavy();
    await ref.read(settingsServiceProvider).resetProgress();
    // Reset also wipes every notification flag, so cancel what's actually
    // scheduled too, otherwise a stale alarm keeps firing with the toggle
    // (now defaulted back to on) out of sync with reality.
    await NotificationService.instance.cancel();
    await NotificationService.instance.cancelId(chapterReadyNotificationId);
    await Workmanager().cancelByUniqueName(washingtonRefreshTaskId);
    ref.invalidate(profileProvider);
    ref.invalidate(remindersEnabledProvider);
    ref.invalidate(crashReportsEnabledProvider);
    ref.invalidate(chapterNotifEnabledProvider);
    ref.invalidate(washingtonNotifEnabledProvider);
    ref.invalidate(washLawsEnabledProvider);
    ref.invalidate(washBillsEnabledProvider);
    ref.invalidate(washEosEnabledProvider);
    if (!context.mounted) return;
    PfHaptics.notice();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Progress wiped. Restart the app to re-seed.'),
        duration: Duration(seconds: 3),
      ),
    );
    context.go('/');
  }
}

class _ThemeModePicker extends StatelessWidget {
  const _ThemeModePicker({required this.value, required this.onChanged});
  final ThemeMode value;
  final ValueChanged<ThemeMode> onChanged;

  static const _options = [
    (ThemeMode.system, 'System', Icons.brightness_auto_outlined),
    (ThemeMode.light, 'Light', Icons.light_mode_outlined),
    (ThemeMode.dark, 'Dark', Icons.dark_mode_outlined),
  ];

  @override
  Widget build(BuildContext context) => PfPanel(
        padding: const EdgeInsets.all(6),
        child: Row(
          children: [
            for (final opt in _options)
              Expanded(
                child: _ThemeOptionTile(
                  selected: value == opt.$1,
                  label: opt.$2,
                  icon: opt.$3,
                  onTap: () {
                    PfHaptics.select();
                    onChanged(opt.$1);
                  },
                ),
              ),
          ],
        ),
      );
}

class _ThemeOptionTile extends StatelessWidget {
  const _ThemeOptionTile({
    required this.selected,
    required this.label,
    required this.icon,
    required this.onTap,
  });
  final bool selected;
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    final fg = selected ? c.onStrong : c.ink2;
    return Semantics(
      button: true,
      selected: selected,
      label: '$label theme',
      child: Material(
        color: selected ? c.strong : Colors.transparent,
        borderRadius: BorderRadius.circular(PfRadius.lg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                children: [
                  // The check carries "selected" without relying on the fill.
                  Icon(
                    selected ? Icons.check_circle_rounded : icon,
                    size: 22,
                    color: fg,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: fg,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w600,
                        ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.text, required this.theme});
  final String text;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 24, 4, 10),
        child: Semantics(
          header: true,
          child: Text(
            text,
            style: theme.textTheme.labelMedium?.copyWith(
              color: context.pf.ink3,
            ),
          ),
        ),
      );
}
