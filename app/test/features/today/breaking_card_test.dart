import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:politiface/app/theme/pf_theme.dart';
import 'package:politiface/core/haptics/pf_haptics.dart';
import 'package:politiface/features/pulse/data/pulse_live_service.dart';
import 'package:politiface/features/pulse/presentation/action_detail_screen.dart';
import 'package:politiface/features/today/presentation/breaking_card.dart';

final _now = DateTime.utc(2031, 3, 3, 22);

LivePersonEvent _event({
  String guid = 'g',
  String at = '2031-03-03T21:14:00.000Z',
  bool major = true,
  String kind = 'confirmed',
}) =>
    LivePersonEvent(
      guid: guid,
      kind: kind,
      title: 'The Senate confirmed Pat Example as Secretary of Labor.',
      url: 'https://www.congress.gov/nomination/122th-congress/345',
      publishedAt: at,
      major: major,
    );

void main() {
  setUp(PfHaptics.resetForTest);

  group('pickBreaking', () {
    test('nothing recent means nothing breaking', () {
      expect(pickBreaking(const [], _now), isNull);
      expect(
        pickBreaking([_event(at: '2031-02-27T10:00:00.000Z')], _now),
        isNull,
        reason: 'older than two days',
      );
      expect(pickBreaking([_event(at: '')], _now), isNull, reason: 'no time');
    });

    test('a major event leads over a newer minor one', () {
      final major = _event(guid: 'major', at: '2031-03-03T10:00:00.000Z');
      final minor = _event(
        guid: 'minor',
        at: '2031-03-03T21:00:00.000Z',
        major: false,
      );
      expect(pickBreaking([minor, major], _now)!.guid, 'major');
    });

    test('among equals the newest leads', () {
      final older = _event(guid: 'older', at: '2031-03-02T21:00:00.000Z');
      final newer = _event(guid: 'newer', at: '2031-03-03T21:00:00.000Z');
      expect(pickBreaking([older, newer], _now)!.guid, 'newer');
    });
  });

  test('agoLabel reads like speech', () {
    DateTime ago(Duration d) => _now.subtract(d);
    expect(agoLabel(ago(const Duration(seconds: 30)), _now), 'just now');
    expect(agoLabel(ago(const Duration(minutes: 46)), _now), '46 minutes ago');
    expect(agoLabel(ago(const Duration(minutes: 70)), _now), '1 hour ago');
    expect(agoLabel(ago(const Duration(hours: 5)), _now), '5 hours ago');
    expect(agoLabel(ago(const Duration(hours: 30)), _now), 'yesterday');
  });

  group('the card', () {
    Object? pushed;

    Widget app({ThemeData? theme}) {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, __) => Scaffold(
              body: SingleChildScrollView(
                child: BreakingEventCard(event: _event(), now: _now),
              ),
            ),
          ),
          GoRoute(
            path: '/pulse/action',
            builder: (_, state) {
              pushed = state.extra;
              return const Text('DETAIL');
            },
          ),
        ],
      );
      return MaterialApp.router(
        theme: theme ?? buildLightTheme(),
        routerConfig: router,
      );
    }

    testWidgets('says Breaking in words, with the headline and how long ago',
        (tester) async {
      await tester.pumpWidget(app());
      expect(find.text('Breaking'), findsOneWidget);
      expect(
        find.text('The Senate confirmed Pat Example as Secretary of Labor.'),
        findsOneWidget,
      );
      expect(find.text('Confirmed, 46 minutes ago'), findsOneWidget);
    });

    testWidgets('is one button for a screen reader', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(app());
      final data = tester
          .getSemantics(find.byType(BreakingEventCard))
          .getSemanticsData();
      expect(data.hasFlag(SemanticsFlag.isButton), isTrue);
      expect(
        data.label,
        'Breaking. The Senate confirmed Pat Example as Secretary of Labor. '
        'Confirmed, 46 minutes ago. Opens the details.',
      );
      handle.dispose();
    });

    testWidgets('opens the event, in both themes, at twice the text size',
        (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final theme in [buildLightTheme(), buildDarkTheme()]) {
        pushed = null;
        await tester.pumpWidget(app(theme: theme));
        expect(tester.takeException(), isNull);
        await tester.tap(find.byType(BreakingEventCard));
        await tester.pumpAndSettle();
        expect((pushed! as ActionDetailArgs).kind, 'confirmed');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
  });
}
