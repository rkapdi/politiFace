// The "Report a problem" flag and sheet: the reasons, the note limit,
// sending, the offline queue, the signed-out path and what a screen reader
// hears.

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/app/providers.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/core/reports/content_report.dart';
import 'package:politiface/core/reports/content_report_service.dart';
import 'package:politiface/core/sync/auth_service.dart';
import 'package:politiface/core/sync/sign_in_sheet.dart';
import 'package:politiface/core/sync/sync_engine.dart';
import 'package:politiface/features/shared/widgets/report_problem_button.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, SupabaseClient;

class _Transport implements SyncTransport {
  _Transport({this.signedIn = true});

  bool signedIn;
  bool offline = false;
  Exception? reportError;
  final reports = <Map<String, Object?>>[];

  @override
  bool get isSignedIn => signedIn;

  @override
  Future<void> submitContentReport(Map<String, Object?> payload) async {
    if (offline) throw Exception('network down');
    if (reportError case final e?) throw e;
    reports.add(payload);
  }

  @override
  Future<void> sendAnswer(OutboxEvent e) async {}
  @override
  Future<void> sendReview(OutboxEvent e) async {}
  @override
  Future<void> sendSessionEvent(OutboxEvent e) async {}
  @override
  Future<void> sendMockFinalize(OutboxEvent e) async {}
  @override
  Future<void> upsertCardState(OutboxEvent e) async {}
  @override
  Future<void> upsertAppState(OutboxEvent e) async {}
}

const _target = ContentReportTarget(
  type: ReportContentType.bill,
  id: '119-HR 1',
  surface: 'bill',
  version: '2026-12-01',
);

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Widget host(_Transport transport, {AuthService? auth}) => ProviderScope(
        overrides: [
          if (auth != null) authServiceProvider.overrideWithValue(auth),
          databaseProvider.overrideWithValue(db),
          syncEngineProvider.overrideWith((ref) => SyncEngine(db, transport)),
          contentReportServiceProvider.overrideWith(
            (ref) => ContentReportService(
              ref.watch(syncEngineProvider),
              appVersion: () async => '1.3.5 (39)',
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Center(child: ReportProblemButton(target: _target)),
          ),
        ),
      );

  Future<void> open(
    WidgetTester tester,
    _Transport transport, {
    AuthService? auth,
  }) async {
    // A phone-shaped surface tall enough to show the whole sheet.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1100);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(transport, auth: auth));
    await tester.tap(find.byTooltip(kReportProblemLabel));
    await tester.pumpAndSettle();
  }

  Future<void> send(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.tap(find.text('Send'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('the flag is a labelled 44 point button', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_Transport()));
    expect(find.bySemanticsLabel(kReportProblemLabel), findsOneWidget);
    final size = tester.getSize(find.byType(ReportProblemButton));
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('the sheet lists the seven reasons in plain words',
      (tester) async {
    await open(tester, _Transport());
    expect(find.text("What's wrong?"), findsOneWidget);
    for (final label in [
      'Wrong fact',
      'Out of date',
      'Wrong answer marked correct',
      'Source does not back it up',
      'Typo or unclear',
      'Seems one-sided',
      'Something else',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(ReportReason.values, hasLength(7));
    for (final r in ReportReason.values) {
      expect(r.label.contains('—') || r.label.contains('–'), isFalse);
    }
  });

  testWidgets('Send stays off until a reason is picked', (tester) async {
    final t = _Transport();
    await open(tester, t);
    await send(tester);
    expect(t.reports, isEmpty);
    expect(find.text(kReportThanks), findsNothing);
  });

  testWidgets('the note is capped at 500 and warns about personal details',
      (tester) async {
    await open(tester, _Transport());
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.maxLength, kReportNoteMax);
    expect(kReportNoteMax, 500);
    expect(field.decoration?.helperText, contains('personal information'));
    expect(find.text('Please leave out personal information.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'x' * 600);
    await tester.pump();
    final controller =
        tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(controller.text.length, 500);
  });

  testWidgets('sending files the report and thanks the student',
      (tester) async {
    final t = _Transport();
    await open(tester, t);
    await tester.tap(find.text('Out of date'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '  The vote was in May.  ');
    await send(tester);

    expect(t.reports, [
      {
        'content_type': 'bill',
        'content_id': '119-HR 1',
        'reason': 'outdated',
        'note': 'The vote was in May.',
        'content_version': '2026-12-01',
        'surface': 'bill',
        'app_version': '1.3.5 (39)',
      },
    ]);
    expect(find.text(kReportThanks), findsOneWidget);
    expect(find.textContaining('offline'), findsNothing);
  });

  testWidgets('offline, the report is queued and still thanked',
      (tester) async {
    final t = _Transport()..offline = true;
    await open(tester, t);
    await tester.tap(find.text('Wrong fact'));
    await tester.pump();
    await send(tester);

    expect(find.text(kReportThanks), findsOneWidget);
    expect(find.textContaining('sends when you reconnect'), findsOneWidget);
    final pending =
        await tester.runAsync(() => db.outboxDao.pending()) ?? const [];
    expect(pending.single.type, 'content_report');
  });

  testWidgets('a refusal says so and keeps the sheet open', (tester) async {
    final t = _Transport()..reportError = PermanentSyncError('too many');
    await open(tester, t);
    await tester.tap(find.text('Wrong fact'));
    await tester.pump();
    await send(tester);
    expect(find.text(kReportThanks), findsNothing);
    expect(find.textContaining('try again later'), findsOneWidget);
  });

  testWidgets('signed out, the sheet explains and nothing is sent',
      (tester) async {
    final t = _Transport(signedIn: false);
    await open(tester, t);
    expect(find.textContaining('Reports need an account'), findsOneWidget);
    await tester.tap(find.text('Seems one-sided'));
    await tester.pump();
    // This build has no backend under test, so there is no sign-in to
    // offer; the button never sends.
    await send(tester);
    expect(t.reports, isEmpty);
    expect(find.text(kReportThanks), findsNothing);
    final pending =
        await tester.runAsync(() => db.outboxDao.pending()) ?? const [];
    expect(pending, isEmpty);
  });

  testWidgets('signed out with a backend, Send offers the sign-in sheet',
      (tester) async {
    final t = _Transport(signedIn: false);
    final auth = AuthService(
      SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    );
    await open(tester, t, auth: auth);
    expect(find.textContaining('Sign in and your report sends'), findsOneWidget);
    await tester.tap(find.text('Wrong fact'));
    await tester.pump();
    await tester.tap(find.text('Sign in to send'));
    await tester.pumpAndSettle();
    expect(find.byType(SignInSheet), findsOneWidget);
    expect(t.reports, isEmpty);
  });

  testWidgets('the sheet passes the accessibility guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, _Transport());
    expect(
      find.bySemanticsLabel(RegExp('Wrong answer marked correct')),
      findsOneWidget,
    );
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    handle.dispose();
  });
}
