import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/features/duel/data/duel_store.dart';
import 'package:politiface/features/duel/domain/duel_rules.dart';
import 'package:politiface/features/duel/presentation/duel_lobby.dart';
import 'package:politiface/features/shared/widgets/pf/pf_kit.dart';

void main() {
  Future<void> open(WidgetTester tester, DuelSave save, {DuelPace? pace}) {
    tester.view
      ..physicalSize = const Size(390, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DuelLobby(
            save: save,
            pace: pace ?? DuelPace.standard,
            onPace: (_) {},
            onStart: () {},
          ),
        ),
      ),
    );
  }

  testWidgets('the clock shown as chosen is the chosen one', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final pace in DuelPace.values) {
      await open(tester, const DuelSave(), pace: pace);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      expect(
        find.descendant(
          of: find.widgetWithText(PfListRow, pace.label),
          matching: find.byIcon(Icons.check_circle_rounded),
        ),
        findsOneWidget,
      );
      // And what VoiceOver says is chosen.
      for (final p in DuelPace.values) {
        expect(
          tester
              .getSemantics(find.text(p.label))
              .hasFlag(SemanticsFlag.isChecked),
          p == pace,
          reason: '${p.label} while ${pace.label} is chosen',
        );
      }
    }
    semantics.dispose();
  });

  testWidgets('the record counts one duel and several', (tester) async {
    await open(tester, const DuelSave());
    expect(find.textContaining('won of'), findsNothing);
    await open(tester, const DuelSave(fights: 1, wins: 1));
    expect(find.text('1 won of 1 duel'), findsOneWidget);
    await open(tester, const DuelSave(fights: 5, wins: 2));
    expect(find.text('2 won of 5 duels'), findsOneWidget);
  });
}
