// The student's whole path through a class, in the real app, against a real
// server: Supabase Auth, Postgres, the row rules and every migration.
//
// Nothing on this path is faked. The app starts from the same
// SUPABASE_URL / SUPABASE_ANON_KEY build settings a release uses, the code
// is read from a real (local) mailbox, and a professor runs the live
// session from a second account at the same time.
//
// scripts/e2e.sh starts the server and runs this. It also runs this again
// with the server or the settings broken on purpose, and fails unless this
// test notices. Kept outside test/ because it needs that server.
//
// ignore_for_file: depend_on_referenced_packages, invalid_use_of_visible_for_testing_member

import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:politiface/app/politiface_app.dart';
import 'package:politiface/app/providers.dart';
import 'package:politiface/core/audio/sound_service.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/core/sync/supabase_config.dart';
import 'package:politiface/features/onboarding/presentation/onboarding_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../test/helpers/fake_sound_service.dart';

const _mailbox = String.fromEnvironment('E2E_MAILBOX');
const _teacherEmail = String.fromEnvironment('E2E_TEACHER_EMAIL');
const _teacherPassword = String.fromEnvironment('E2E_TEACHER_PASSWORD');

/// Real time and real network, which flutter test normally replaces.
class _RealBinding extends LiveTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _RealBinding();

  testWidgets(
    'a student signs in, joins a class and plays a live session',
    (tester) async {
      expect(
        SupabaseConfig.isConfigured,
        isTrue,
        reason: 'the app was built without its server settings',
      );

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      _ignoreTestFontOverflow();

      final teacher = await _Teacher.signIn();
      addTearDown(teacher.close);
      final classCode = await teacher.createClass('E2E Civics');

      SharedPreferences.setMockInitialValues({});
      PackageInfo.setMockInitialValues(
        appName: 'Politiface',
        packageName: 'io.politiface.politiface',
        version: '0.0.0',
        buildNumber: '0',
        buildSignature: '',
      );
      await Supabase.initialize(
        url: SupabaseConfig.url,
        publishableKey: SupabaseConfig.anonKey,
        authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
      );
      addTearDown(Supabase.instance.dispose);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await db.metaDao.set(OnboardingScreen.doneFlagKey, '1');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            initialRouteProvider.overrideWithValue('/leaderboard'),
            soundServiceProvider.overrideWithValue(FakeSoundService()),
          ],
          child: const PolitifaceApp(),
        ),
      );
      final student = _Student(tester);

      // Signed out: the Class tab offers sign-in.
      await student.see('Sign in');
      expect(find.textContaining('not available in this build'), findsNothing);

      // Sign in with an emailed code. A wrong code is refused first.
      final email = 'student.${DateTime.now().microsecondsSinceEpoch}@example.test';
      await student.tap('Sign in');
      await student.type('Email', email);
      await student.tap('Send code');
      await student.see('Enter the 6-digit code we emailed you.');
      final code = await _emailedCode(email);
      await student.type('Code', code == '000000' ? '000001' : '000000');
      await student.tap('Verify');
      await student.see('That did not work. Check and try again.');
      await student.type('Code', code);
      await student.tap('Verify');

      // Join by class code. A wrong code is refused first.
      await student.see('Join your class');
      await student.type('Your name (as your professor knows you)', 'Test Student');
      await student.type('Class code', 'ZZZZZZ');
      await student.tap('Join class');
      await student.seeContaining('That code did not work.');
      expect(await teacher.classSize(), 0, reason: 'a wrong code enrolled someone');
      await student.type('Class code', classCode);
      await student.tap('Join class');
      await student.seeContaining('E2E Civics');
      await student.seeContaining('No scores yet.');
      expect(await teacher.classSize(), 1);

      // The professor starts a live session; the student gets the banner.
      await teacher.startLiveSession();
      await student.see('Live now', within: const Duration(seconds: 40));
      await student.tap('Join');
      await student.see('Waiting for your professor to start');

      // Question 1: answer it right. Nothing says so before the reveal.
      await teacher.advance();
      await student.seeContaining(teacher.stem(0));
      await student.tap(teacher.rightAnswer(0));
      await student.see('Locked in');
      expect(find.text('Correct'), findsNothing);
      await teacher.advance();
      await student.see('Correct');
      await student.see('You');

      // Question 2: answer it wrong.
      await teacher.advance();
      await student.seeContaining(teacher.stem(1));
      await student.tap(teacher.wrongAnswer(1));
      await student.see('Locked in');
      await teacher.advance();
      await student.see('Incorrect');

      await teacher.advance();
      await student.see('Session complete');

      // The professor's copy agrees with what the student did.
      expect(
        await teacher.scores(),
        [1],
        reason: "the professor's scores are not what the student answered",
      );
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}

/// Every glyph is a full-em square under flutter test, so rows that fit on a
/// phone report overflow. Everything else still fails the test.
void _ignoreTestFontOverflow() {
  final report = FlutterError.onError;
  FlutterError.onError = (details) {
    if ('${details.exception}'.contains('overflowed by')) return;
    report?.call(details);
  };
}

/// What a person holding the phone can do: look, tap, type.
class _Student {
  _Student(this.tester);

  final WidgetTester tester;

  Future<void> _wait(Finder finder, String what, Duration within) async {
    final end = DateTime.now().add(within);
    while (finder.evaluate().isEmpty) {
      if (DateTime.now().isAfter(end)) {
        final shown = find
            .byType(Text)
            .evaluate()
            .map((e) => (e.widget as Text).data)
            .whereType<String>()
            .toList();
        fail('never saw "$what". On screen instead: $shown');
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Let the sheet or page finish moving before anything is tapped.
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> see(String text, {Duration within = const Duration(seconds: 15)}) =>
      _wait(find.text(text), text, within);

  Future<void> seeContaining(String text) =>
      _wait(find.textContaining(text), text, const Duration(seconds: 15));

  Future<void> tap(String text) async {
    await see(text);
    final target = find.text(text).last;
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(target);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> type(String label, String text) async {
    final field = find.widgetWithText(TextField, label);
    await _wait(field, label, const Duration(seconds: 15));
    await tester.enterText(field.first, text);
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// The newest code in the local mailbox for [email].
Future<String> _emailedCode(String email) async {
  final search = Uri.parse('$_mailbox/api/v1/search')
      .replace(queryParameters: {'query': 'to:"$email"'});
  for (var i = 0; i < 40; i++) {
    final found = jsonDecode((await http.get(search)).body) as Map;
    final messages = found['messages'] as List? ?? const [];
    if (messages.isNotEmpty) {
      final id = (messages.first as Map)['ID'];
      final mail = jsonDecode(
        (await http.get(Uri.parse('$_mailbox/api/v1/message/$id'))).body,
      ) as Map;
      final code = RegExp(r'\b\d{6}\b').firstMatch('${mail['Text']}')?.group(0);
      if (code != null) return code;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  fail('no sign-in email arrived for $email');
}

/// The professor, on a separate account and connection, using the same
/// server functions the web console calls.
class _Teacher {
  _Teacher._(this._client);

  final SupabaseClient _client;
  late String _classId;
  late String _sessionId;

  static const _texts = [
    ('E2E one: which branch makes the laws?', 'Legislative', 'Executive'),
    ('E2E two: how many senators per state?', 'Two', 'Four'),
  ];

  static Future<_Teacher> signIn() async {
    final client = SupabaseClient(
      SupabaseConfig.url,
      SupabaseConfig.anonKey,
      authOptions: const AuthClientOptions(
        autoRefreshToken: false,
        authFlowType: AuthFlowType.implicit,
      ),
    );
    await client.auth.signInWithPassword(
      email: _teacherEmail,
      password: _teacherPassword,
    );
    return _Teacher._(client);
  }

  Future<void> close() => _client.dispose();

  Future<String> createClass(String name) async {
    final made = await _client
        .rpc<dynamic>('create_cohort', params: {'p_name': name}) as Map;
    _classId = made['id'] as String;
    return made['join_code'] as String;
  }

  Future<int> classSize() async {
    final rows = await _client
        .from('cohort_members')
        .select('user_id')
        .eq('cohort_id', _classId)
        .eq('role', 'student');
    return rows.length;
  }

  Future<void> startLiveSession() async {
    final ids = <String>[];
    for (final (stem, right, wrong) in _texts) {
      ids.add(
        await _client.rpc<dynamic>(
          'create_cohort_question',
          params: {
            'p_cohort': _classId,
            'p_domain': 1,
            'p_stem': stem,
            'p_options': [
              {'key': 'a', 'text': wrong},
              {'key': 'b', 'text': right},
            ],
            'p_answer_key': 'b',
            'p_explanation': 'Because the Constitution says so.',
            'p_citation': null,
          },
        ) as String,
      );
    }
    final made = await _client.rpc<dynamic>(
      'create_live_session',
      params: {
        'p_cohort': _classId,
        'p_title': 'E2E live',
        'p_question_ids': ids,
        'p_question_seconds': 60,
      },
    ) as Map;
    _sessionId = made['id'] as String;
  }

  String stem(int i) => _texts[i].$1;
  String rightAnswer(int i) => _texts[i].$2;
  String wrongAnswer(int i) => _texts[i].$3;

  Future<void> advance() => _client
      .rpc<dynamic>('advance_live_session', params: {'p_session': _sessionId});

  /// Correct answers per student, as the scoreboard shows the professor.
  Future<List<int>> scores() async {
    final rows = await _client.rpc<dynamic>(
      'live_scoreboard',
      params: {'p_session': _sessionId},
    ) as List;
    return [for (final r in rows) ((r as Map)['correct_count'] as num).toInt()];
  }
}
