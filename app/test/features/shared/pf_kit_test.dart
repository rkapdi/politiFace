import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/app/editorial_theme.dart';
import 'package:politiface/core/haptics/pf_haptics.dart';
import 'package:politiface/features/shared/widgets/pf/pf_kit.dart';

Widget host(Widget child, {Brightness brightness = Brightness.dark}) =>
    MaterialApp(
      theme: brightness == Brightness.dark
          ? buildDarkTheme()
          : buildLightTheme(),
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  for (final brightness in Brightness.values) {
    group('$brightness theme', () {
      testWidgets('PfButton fires onPressed and exposes button semantics',
          (tester) async {
        final handle = tester.ensureSemantics();
        var fired = 0;
        await tester.pumpWidget(
          host(
            PfButton(label: 'Start', onPressed: () => fired++),
            brightness: brightness,
          ),
        );
        expect(find.text('Start'), findsOneWidget);
        expect(
          tester.getSemantics(find.byType(PfButton)),
          matchesSemantics(
            label: 'Start',
            isButton: true,
            isEnabled: true,
            hasEnabledState: true,
            hasTapAction: true,
          ),
        );
        await tester.tap(find.byType(PfButton));
        await tester.pumpAndSettle();
        expect(fired, 1);
        handle.dispose();
      });

      testWidgets('PfButton is at least 48 points tall', (tester) async {
        await tester.pumpWidget(
          host(
            PfButton(label: 'Go', onPressed: () {}),
            brightness: brightness,
          ),
        );
        expect(
          tester.getSize(find.byType(PfButton)).height,
          greaterThanOrEqualTo(48),
        );
      });

      testWidgets('a disabled or loading PfButton does not fire',
          (tester) async {
        var fired = 0;
        await tester.pumpWidget(
          host(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const PfButton(label: 'Off', onPressed: null),
                PfButton(
                  label: 'Busy',
                  loading: true,
                  onPressed: () => fired++,
                ),
              ],
            ),
            brightness: brightness,
          ),
        );
        await tester.tap(find.text('Off'));
        await tester.tap(find.text('Busy'));
        await tester.pump();
        expect(fired, 0);
      });

      testWidgets('PfProgressBar below target is hollow, not colour alone',
          (tester) async {
        await tester.pumpWidget(
          host(
            const SizedBox(
              width: 200,
              child: PfProgressBar(value: 0.4, target: 0.6, below: true),
            ),
            brightness: brightness,
          ),
        );
        final fills = tester
            .widgetList<Container>(
              find.descendant(
                of: find.byType(PfProgressBar),
                matching: find.byType(Container),
              ),
            )
            .map((c) => c.decoration)
            .whereType<BoxDecoration>()
            .where((d) => d.border != null)
            .toList();
        expect(fills, hasLength(1));
        expect(fills.single.color, Colors.transparent);
      });

      testWidgets('PfStageTrack shows all four stages and bolds the active',
          (tester) async {
        await tester.pumpWidget(
          host(
            const SizedBox(
              width: 320,
              child: PfStageTrack(active: ReadinessStage.onTrack),
            ),
            brightness: brightness,
          ),
        );
        for (final s in ReadinessStage.values) {
          expect(find.text(s.label), findsOneWidget);
        }
        final active = tester.widget<Text>(find.text('On track')).style!;
        final idle = tester.widget<Text>(find.text('Not yet')).style!;
        expect(active.fontWeight, FontWeight.w800);
        expect(idle.fontWeight, FontWeight.w600);
        expect(active.color, isNot(idle.color));
      });

      testWidgets('PfStageTrack survives narrow widths and large text',
          (tester) async {
        await tester.pumpWidget(
          host(
            const MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(1.6)),
              child: SizedBox(
                width: 260,
                child: PfStageTrack(active: ReadinessStage.lockedIn),
              ),
            ),
            brightness: brightness,
          ),
        );
        expect(tester.takeException(), isNull); // no RenderFlex overflow
        expect(find.text('Locked in'), findsOneWidget);
      });

      testWidgets('PfOptionTile carries state by icon and label',
          (tester) async {
        await tester.pumpWidget(
          host(
            const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PfOptionTile(letter: 'a', text: 'Idle'),
                PfOptionTile(
                  letter: 'b',
                  text: 'Right',
                  state: PfOptionState.correct,
                ),
                PfOptionTile(
                  letter: 'c',
                  text: 'Wrong',
                  state: PfOptionState.wrong,
                ),
              ],
            ),
            brightness: brightness,
          ),
        );
        expect(find.text('A'), findsOneWidget);
        expect(find.text('Correct answer'), findsOneWidget);
        expect(find.text('Your answer'), findsOneWidget);
        expect(find.byIcon(Icons.check_rounded), findsOneWidget);
        expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      });

      testWidgets('PfOptionTile taps only when it has a handler',
          (tester) async {
        var taps = 0;
        await tester.pumpWidget(
          host(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PfOptionTile(letter: 'a', text: 'Live', onTap: () => taps++),
                const PfOptionTile(
                  letter: 'b',
                  text: 'Done',
                  state: PfOptionState.dimmed,
                ),
              ],
            ),
            brightness: brightness,
          ),
        );
        await tester.tap(find.text('Live'));
        await tester.tap(find.text('Done'));
        await tester.pump();
        expect(taps, 1);
      });

      testWidgets('PfAnswerExplanation names the source by host',
          (tester) async {
        await tester.pumpWidget(
          host(
            PfAnswerExplanation(
              correct: false,
              explanation: 'Because.',
              sourceHost: pfSourceHost(
                'https://www.archives.gov/milestone-documents/x',
              ),
            ),
            brightness: brightness,
          ),
        );
        expect(find.text('Not yet'), findsOneWidget);
        expect(find.text('Source: archives.gov'), findsOneWidget);
      });
    });
  }

  test('pfSourceHost falls back to the raw citation when it is not a URL',
      () {
    expect(pfSourceHost('U.S. Const. art. I'), 'U.S. Const. art. I');
    expect(pfSourceHost('https://constitution.congress.gov/a'),
        'constitution.congress.gov',);
  });

  test('both themes keep text contrast at or above 4.5:1', () {
    double lum(Color c) {
      double ch(int v) {
        final s = v / 255;
        return s <= 0.03928
            ? s / 12.92
            : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
      }

      return 0.2126 * ch(c.red) + 0.7152 * ch(c.green) + 0.0722 * ch(c.blue);
    }

    double ratio(Color a, Color b) {
      final la = lum(a), lb = lum(b);
      final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
      return (hi + 0.05) / (lo + 0.05);
    }

    for (final c in [PfColors.dark, PfColors.light]) {
      for (final bg in [c.canvas, c.panel, c.raised]) {
        for (final fg in [c.ink, c.ink2, c.ink3]) {
          expect(ratio(fg, bg), greaterThanOrEqualTo(4.5),
              reason: '$fg on $bg',);
        }
      }
      expect(ratio(c.onCta, c.cta), greaterThanOrEqualTo(4.5));
      expect(ratio(c.onAccent, c.accent), greaterThanOrEqualTo(4.5));
      expect(ratio(c.onStrong, c.strong), greaterThanOrEqualTo(4.5));
      expect(ratio(c.onPassSoft, c.passSoft), greaterThanOrEqualTo(4.5));
      // Control boundaries: 3:1 against the surfaces they sit on.
      expect(ratio(c.fieldLine, c.panel), greaterThanOrEqualTo(3));
      expect(ratio(c.fieldLine, c.field), greaterThanOrEqualTo(3));
    }
  });

  group('haptics', () {
    late List<String> fired;

    setUp(() {
      fired = [];
      PfHaptics.resetForTest();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          fired.add(call.arguments as String);
        }
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
      PfHaptics.resetForTest();
    });

    testWidgets('PfIconButton gives a tap', (tester) async {
      var pressed = 0;
      await tester.pumpWidget(
        host(
          PfIconButton(
            icon: Icons.close,
            tooltip: 'Close',
            onPressed: () => pressed++,
          ),
        ),
      );
      await tester.tap(find.byType(PfIconButton));
      await tester.pump();
      expect(pressed, 1);
      expect(fired, ['HapticFeedbackType.lightImpact']);
    });

    testWidgets('a disabled PfIconButton gives nothing', (tester) async {
      await tester.pumpWidget(
        host(
          const PfIconButton(
            icon: Icons.close,
            tooltip: 'Close',
            onPressed: null,
          ),
        ),
      );
      await tester.tap(find.byType(PfIconButton), warnIfMissed: false);
      await tester.pump();
      expect(fired, isEmpty);
    });

    testWidgets('a tappable PfPill is a 44 point button with a tick',
        (tester) async {
      final handle = tester.ensureSemantics();
      var tapped = 0;
      await tester.pumpWidget(
        host(PfPill(label: 'Filter', onTap: () => tapped++)),
      );
      expect(
        tester.getSize(find.byType(InkWell)).height,
        greaterThanOrEqualTo(44),
      );
      await tester.tap(find.byType(PfPill));
      await tester.pump();
      expect(tapped, 1);
      expect(fired, ['HapticFeedbackType.selectionClick']);
      handle.dispose();
    });

    testWidgets('a plain PfPill is not a button', (tester) async {
      await tester.pumpWidget(host(const PfPill(label: '12 days')));
      expect(find.byType(InkWell), findsNothing);
    });
  });
}
