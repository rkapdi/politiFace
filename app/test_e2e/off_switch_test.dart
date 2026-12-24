// An off switch set by an admin reaches the app, through a real server and
// its real row rules, before anyone signs in. See student_journey_test.dart
// for how this runs.
//
// ignore_for_file: depend_on_referenced_packages, invalid_use_of_visible_for_testing_member

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/switches/app_switches.dart';
import 'package:politiface/core/sync/supabase_config.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _RealNetwork extends LiveTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _RealNetwork();

  test('an admin turns Duel off and on, and the app sees it', () async {
    expect(
      SupabaseConfig.isConfigured,
      isTrue,
      reason: 'the app was built without its server settings',
    );
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.anonKey,
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
    );
    addTearDown(Supabase.instance.dispose);
    final admin = SupabaseClient(
      SupabaseConfig.url,
      SupabaseConfig.anonKey,
      authOptions: const AuthClientOptions(
        autoRefreshToken: false,
        authFlowType: AuthFlowType.implicit,
      ),
    );
    addTearDown(admin.dispose);
    await admin.auth.signInWithPassword(
      email: const String.fromEnvironment('E2E_TEACHER_EMAIL'),
      password: const String.fromEnvironment('E2E_TEACHER_PASSWORD'),
    );
    Future<void> duel({required bool on}) => admin.rpc<dynamic>(
          'admin_set_switch',
          params: {'p_key': 'duel', 'p_on': on},
        );
    addTearDown(() => duel(on: true));

    final container = ProviderContainer();
    addTearDown(container.dispose);
    Future<Set<String>> asked() async {
      try {
        return await container.read(switchesOffLoaderProvider)!();
      } on PostgrestException catch (e) {
        fail('the app did not see Duel switched off: ${e.message}');
      }
    }

    await duel(on: false);
    expect(
      await asked(),
      contains('duel'),
      reason: 'the app did not see Duel switched off',
    );
    await duel(on: true);
    expect(await asked(), isNot(contains('duel')));
  });
}
