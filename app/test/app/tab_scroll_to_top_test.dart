import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:politiface/app/providers.dart';
import 'package:politiface/app/shell_scaffold.dart';
import 'package:politiface/app/tab_scroll_to_top.dart';
import 'package:politiface/core/audio/sound_service.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/core/haptics/pf_haptics.dart';

import '../helpers/fake_sound_service.dart';

Widget _page(String name) => Scaffold(
      body: ListView(
        children: [
          for (var i = 0; i < 60; i++)
            SizedBox(height: 60, child: Text('$name row $i')),
        ],
      ),
    );

GoRouter _router() => GoRouter(
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, __, shell) => ShellScaffold(navigationShell: shell),
          branches: [
            for (final (i, path) in ['/', '/fcle', '/map', '/leaderboard']
                .indexed)
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: path,
                    builder: (_, __) =>
                        TabScrollToTop(tab: i, child: _page('tab$i')),
                  ),
                ],
              ),
          ],
        ),
      ],
    );

double _offset(WidgetTester tester, String row) =>
    Scrollable.of(tester.element(find.text(row))).position.pixels;

void main() {
  late AppDatabase db;
  setUp(() {
    PfHaptics.resetForTest();
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() async => db.close());

  // The tab bar reads the sound setting when it first appears.
  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          soundServiceProvider.overrideWithValue(FakeSoundService()),
        ],
        child: MaterialApp.router(routerConfig: _router()),
      ),
    );
    await tester.pumpAndSettle();
  }

  // Lets the database finish its work before the test ends.
  Future<void> flush(WidgetTester tester) =>
      tester.runAsync(() => db.metaDao.get('flush'));

  testWidgets('tapping the tab you are on scrolls its page to the top',
      (tester) async {
    await pump(tester);
    await tester.drag(find.text('tab0 row 3'), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text('tab0 row 0'), findsNothing);

    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(_offset(tester, 'tab0 row 0'), 0);
    await flush(tester);
  });

  testWidgets('switching tabs leaves each page where it was', (tester) async {
    await pump(tester);
    await tester.drag(find.text('tab0 row 3'), const Offset(0, -900));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Prep'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(find.text('tab0 row 0'), findsNothing, reason: 'still scrolled');

    // The second tap, now that Today is showing, is the one that scrolls.
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(_offset(tester, 'tab0 row 0'), 0);
    await flush(tester);
  });

  testWidgets('with Reduce Motion on it jumps instead of animating',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pump(tester);
    await tester.drag(find.text('tab0 row 3'), const Offset(0, -900));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Today'));
    await tester.pump();
    expect(_offset(tester, 'tab0 row 0'), 0, reason: 'no animation frames');
    await tester.pumpAndSettle();
    await flush(tester);
  });
}
