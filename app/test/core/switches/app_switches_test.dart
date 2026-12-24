// The off switches: on unless the server clearly says off, remembered when
// offline, asked again when the app comes back, and never pulled out from
// under someone who is already inside.

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:politiface/app/providers.dart';
import 'package:politiface/app/router.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/core/switches/app_switches.dart';
import 'package:politiface/core/sync/auth_service.dart';
import 'package:politiface/features/leaderboard/application/leaderboard_providers.dart';
import 'package:politiface/features/leaderboard/data/leaderboard_api.dart';
import 'package:politiface/features/leaderboard/presentation/leaderboard_screen.dart';
import 'package:politiface/features/live/application/live_session_controller.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

/// Switches that are already known, for screens.
class _Known extends SwitchesOff {
  _Known(this.off);
  final Set<AppSwitch> off;

  @override
  Set<AppSwitch> build() => off;
}

class _SignedIn implements AuthService {
  @override
  bool get isSignedIn => true;

  @override
  User? get currentUser => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OneClass implements LeaderboardApi {
  @override
  Future<List<CohortInfo>> myCohorts() async =>
      const [CohortInfo(id: 'c1', name: 'Civics', role: 'student')];

  @override
  Future<List<LeaderboardEntry>> entries(String cohortId) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('what the app believes', () {
    late AppDatabase db;
    late Future<Set<String>> Function()? server;

    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<ProviderContainer> launch() async {
      final c = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          switchesOffLoaderProvider
              .overrideWithValue(server == null ? null : () => server!()),
        ],
      );
      addTearDown(c.dispose);
      c.read(switchesOffProvider);
      await pumpEventQueue();
      return c;
    }

    test('everything is on in a build with no server', () async {
      server = null;
      expect((await launch()).read(switchesOffProvider), isEmpty);
    });

    test('off is only what the server names, and unknown names are ignored',
        () async {
      server = () async => {'duel', 'something_new'};
      expect((await launch()).read(switchesOffProvider), {AppSwitch.duel});
    });

    test('an unreachable server leaves everything on', () async {
      server = () async => throw Exception('offline');
      expect((await launch()).read(switchesOffProvider), isEmpty);
    });

    test('offline after an answer keeps that answer, across launches',
        () async {
      server = () async => {'live'};
      await launch();
      server = () async => throw Exception('offline');
      expect((await launch()).read(switchesOffProvider), {AppSwitch.live});
    });

    test('turned back on is believed, across launches', () async {
      server = () async => {'live'};
      await launch();
      server = () async => {};
      expect((await launch()).read(switchesOffProvider), isEmpty);
      server = () async => throw Exception('offline');
      expect((await launch()).read(switchesOffProvider), isEmpty);
    });

    test('asks again when the app comes back to the front', () async {
      server = () async => {};
      final c = await launch();
      server = () async => {'duel'};
      final binding = TestWidgetsFlutterBinding.instance;
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        binding.handleAppLifecycleStateChanged(s);
      }
      await pumpEventQueue();
      expect(c.read(switchesOffProvider), {AppSwitch.duel});
    });
  });

  group('what the student sees', () {
    Widget gate(ProviderContainer c, AppSwitch feature) =>
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            home: SwitchGate(feature: feature, child: const Text('inside')),
          ),
        );

    ProviderContainer known(Set<AppSwitch> off) {
      final c = ProviderContainer(
        overrides: [switchesOffProvider.overrideWith(() => _Known(off))],
      );
      addTearDown(c.dispose);
      return c;
    }

    testWidgets('a feature that is off says it is paused', (tester) async {
      await tester.pumpWidget(gate(known({AppSwitch.duel}), AppSwitch.duel));
      expect(find.text('Duel is paused'), findsOneWidget);
      expect(find.text('inside'), findsNothing);
    });

    testWidgets('one switch does not close the other feature', (tester) async {
      await tester.pumpWidget(gate(known({AppSwitch.duel}), AppSwitch.live));
      expect(find.text('inside'), findsOneWidget);
    });

    testWidgets('turning it off does not throw out someone already inside',
        (tester) async {
      final c = known({});
      await tester.pumpWidget(gate(c, AppSwitch.live));
      c.read(switchesOffProvider.notifier).state = {AppSwitch.live};
      await tester.pump();
      expect(find.text('inside'), findsOneWidget);
    });

    testWidgets('both routes are behind their own switch', (tester) async {
      final router = buildRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      Widget open(String path, {Object? extra}) {
        final route = _routes(router.configuration.routes)
            .firstWhere((r) => r.path == path);
        return route.builder!(
          context,
          GoRouterState(
            router.configuration,
            uri: Uri.parse(path),
            matchedLocation: path,
            fullPath: path,
            pathParameters: const {},
            pageKey: ValueKey(path),
            extra: extra,
          ),
        );
      }

      expect((open('/duel') as SwitchGate).feature, AppSwitch.duel);
      const args = LiveSessionArgs(sessionId: 's', title: 't');
      expect(
        (open('/live', extra: args) as SwitchGate).feature,
        AppSwitch.live,
      );
    });

    for (final off in [false, true]) {
      testWidgets(
          'the Class tab ${off ? 'hides' : 'offers'} live sessions when they '
          'are ${off ? 'off' : 'on'}', (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              switchesOffProvider
                  .overrideWith(() => _Known({if (off) AppSwitch.live})),
              authServiceProvider.overrideWithValue(_SignedIn()),
              authStateProvider.overrideWith((ref) => const Stream.empty()),
              leaderboardApiProvider.overrideWithValue(_OneClass()),
              myCohortsProvider.overrideWith((ref) => _OneClass().myCohorts()),
              selectedCohortIdProvider.overrideWith(_NoPick.new),
              liveSessionApiProvider.overrideWithValue(null),
            ],
            child: const MaterialApp(home: LeaderboardScreen()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Class messages'), findsOneWidget);
        expect(
          find.text('Join a live session'),
          off ? findsNothing : findsOneWidget,
        );
      });
    }
  });
}

class _NoPick extends SelectedCohortId {
  @override
  Future<String?> build() async => null;
}

Iterable<GoRoute> _routes(List<RouteBase> routes) sync* {
  for (final r in routes) {
    if (r is GoRoute) yield r;
    yield* _routes(r.routes);
  }
}
