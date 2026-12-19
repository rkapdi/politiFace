// The HTTP client the Supabase SDK uses.
//
// The SDK refreshes an expired session as soon as it starts, wherever the
// app is. In a process iOS started in the background that request is usually
// suspended part way and fails hours later with "Bad file descriptor". This
// holds token refreshes, and nothing else, until the app is first opened;
// anything that needs a fresh token already waits for the refresh.

import 'package:http/http.dart' as http;

import '../lifecycle/first_foreground.dart';

class ForegroundRefreshClient extends http.BaseClient {
  ForegroundRefreshClient(this._foreground, {http.Client? inner})
      : _inner = inner ?? http.Client();

  final FirstForeground _foreground;
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!_foreground.isReached && _isTokenRefresh(request.url)) {
      await _foreground.reached;
    }
    return _inner.send(request);
  }

  static bool _isTokenRefresh(Uri url) =>
      url.path.endsWith('/auth/v1/token') &&
      url.queryParameters['grant_type'] == 'refresh_token';

  @override
  void close() => _inner.close();
}
