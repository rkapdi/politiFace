import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:politiface/core/lifecycle/first_foreground.dart';
import 'package:politiface/core/sync/foreground_refresh_client.dart';

void main() {
  void go(WidgetTester tester, List<AppLifecycleState> states) =>
      states.forEach(tester.binding.handleAppLifecycleStateChanged);

  // Each test starts as iOS starts an app nobody has opened.
  void background(WidgetTester tester) => go(tester, const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]);
  void open(WidgetTester tester) => go(tester, const [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);

  testWidgets('is reached only when the app is opened', (tester) async {
    background(tester);
    final foreground = FirstForeground();
    var ran = false;
    foreground.reached.then((_) => ran = true);
    await tester.pump(const Duration(hours: 3));
    expect(foreground.isReached, isFalse);
    expect(ran, isFalse);

    open(tester);
    await tester.pump();
    expect(foreground.isReached, isTrue);
    expect(ran, isTrue);

    // Going away again does not undo it.
    background(tester);
    expect(foreground.isReached, isTrue);
    open(tester);
  });

  testWidgets('is reached at once when the app is already open',
      (tester) async {
    open(tester);
    expect(FirstForeground().isReached, isTrue);
  });

  testWidgets(
      'a token refresh started in the background is sent once the app opens, '
      'other requests go straight out', (tester) async {
    background(tester);
    final sent = <String>[];
    final client = ForegroundRefreshClient(
      FirstForeground(),
      inner: MockClient((request) async {
        sent.add(request.url.path);
        return http.Response('{}', 200);
      }),
    );
    final host = Uri.parse('https://example.supabase.co');
    final refresh = client.post(
      host.replace(
        path: '/auth/v1/token',
        queryParameters: {'grant_type': 'refresh_token'},
      ),
    );
    await client.post(host.replace(path: '/rest/v1/rpc/log_ops_event'));
    await tester.pump(const Duration(hours: 3));
    expect(sent, ['/rest/v1/rpc/log_ops_event']);

    open(tester);
    await refresh;
    expect(sent.last, '/auth/v1/token');
  });
}
