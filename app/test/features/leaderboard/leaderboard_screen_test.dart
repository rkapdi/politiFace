// The class-join form, rendered against a fake API (no network, no
// database): the roster name field is required client-side before the
// join ever reaches join_cohort, since professor reports are the point of
// joining a class.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/app/providers.dart';
import 'package:politiface/core/sync/auth_service.dart';
import 'package:politiface/features/leaderboard/application/leaderboard_providers.dart';
import 'package:politiface/features/leaderboard/data/leaderboard_api.dart';
import 'package:politiface/features/leaderboard/presentation/leaderboard_screen.dart';

import '../../core/sync/fake_supabase.dart';

class FakeLeaderboardApi implements LeaderboardApi {
  final joinCalls = <({String code, String rosterName})>[];
  final rosterNameCalls = <({String cohortId, String name})>[];

  @override
  Future<List<CohortInfo>> myCohorts() async => const [];

  @override
  Future<List<LeaderboardEntry>> entries(String cohortId) async => const [];

  @override
  Future<String> joinCohort(String code, String rosterName) async {
    joinCalls.add((code: code, rosterName: rosterName));
    return 'cohort-1';
  }

  @override
  Future<void> setRosterName(String cohortId, String name) async {
    rosterNameCalls.add((cohortId: cohortId, name: name));
  }
}

Widget _app(
  FakeLeaderboardApi api, {
  required void Function(String) onJoined,
}) =>
    ProviderScope(
      overrides: [leaderboardApiProvider.overrideWithValue(api)],
      child: MaterialApp(
        home: Scaffold(
          body: JoinCohortView(onJoined: onJoined),
        ),
      ),
    );

void main() {
  testWidgets('join is blocked client-side until a roster name is entered',
      (tester) async {
    final api = FakeLeaderboardApi();
    String? joinedId;

    await tester.pumpWidget(_app(api, onJoined: (id) => joinedId = id));

    // Class code filled in, roster name left blank.
    await tester.enterText(
      find.widgetWithText(TextField, 'Class code'),
      'ABC123',
    );
    await tester.tap(find.text('Join class'));
    await tester.pump();

    // Client-side validation stops it before the network call, and no
    // cohort is ever reported joined.
    expect(api.joinCalls, isEmpty);
    expect(joinedId, isNull);
    expect(find.textContaining('Enter your name'), findsOneWidget);

    // A name that is too short (server floor is 2 characters) is rejected
    // the same way.
    await tester.enterText(
      find.widgetWithText(TextField, 'Your name (as your professor knows you)'),
      'A',
    );
    await tester.tap(find.text('Join class'));
    await tester.pump();
    expect(api.joinCalls, isEmpty);

    // A valid name lets the join go through, roster name included.
    await tester.enterText(
      find.widgetWithText(TextField, 'Your name (as your professor knows you)'),
      'Jordan Rivera',
    );
    await tester.tap(find.text('Join class'));
    await tester.pump();

    expect(api.joinCalls, [(code: 'ABC123', rosterName: 'Jordan Rivera')]);
    expect(joinedId, 'cohort-1');

    // The "joined" haptic waits a beat behind the button's own tap tick;
    // let it play before the test ends.
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('signing in turns the Class tab into the class code form',
      (tester) async {
    final server = FakeSupabase();
    final auth = AuthService(server.client);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authServiceProvider.overrideWithValue(auth),
          leaderboardApiProvider.overrideWithValue(FakeLeaderboardApi()),
        ],
        child: const MaterialApp(home: LeaderboardScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('not available in this build'), findsNothing);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Class code'), findsNothing);

    await tester.runAsync(
      () => auth.verifyOtp(email: 'ana@example.test', code: '123456'),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Class code'), findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
  });

  testWidgets('the class board marks your own row, and only yours',
      (tester) async {
    final server = FakeSupabase();
    final auth = AuthService(server.client);
    await tester.runAsync(
      () => auth.verifyOtp(email: 'ana@example.test', code: '123456'),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authServiceProvider.overrideWithValue(auth),
          leaderboardApiProvider.overrideWithValue(_OneClassApi()),
          selectedCohortIdProvider.overrideWith(_NoPick.new),
        ],
        child: const MaterialApp(home: LeaderboardScreen()),
      ),
    );
    await tester.pumpAndSettle();

    double rowOf(String text) => tester.getCenter(find.text(text)).dy;
    expect(find.text('You'), findsOneWidget);
    expect(rowOf('You'), closeTo(rowOf('calm_heron'), 4));
    expect(rowOf('brisk_otter'), lessThan(rowOf('calm_heron') - 20));

    // Leaves the screen, which stops its check for live sessions.
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _NoPick extends SelectedCohortId {
  @override
  Future<String?> build() async => null;
}

class _OneClassApi extends FakeLeaderboardApi {
  @override
  Future<List<CohortInfo>> myCohorts() async => const [
        CohortInfo(id: 'c1', name: 'Civics', role: 'student', rosterName: 'Ana'),
      ];

  @override
  Future<List<LeaderboardEntry>> entries(String cohortId) async => const [
        LeaderboardEntry(
          userId: 'someone-else',
          handle: 'brisk_otter',
          score: 140,
          rank: 1,
        ),
        LeaderboardEntry(
          userId: fakeUserId,
          handle: 'calm_heron',
          score: 120,
          rank: 2,
        ),
      ];
}
