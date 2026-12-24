// A small stand-in for Supabase Auth and PostgREST, so tests can run the real
// Supabase client and only the network is replaced.

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const fakeUserId = '11111111-1111-4111-8111-111111111111';

class FakeSupabase {
  final asked = <String>[];
  final sentBodies = <String, Map<String, dynamic>>{};

  /// What each attempt to create a profile answers, in order: null is
  /// success, otherwise a Postgres error code. Success once it runs out.
  final profileAnswers = <String?>[];
  final handles = <String>[];
  bool hasProfile = false;

  /// Answers for anything else, by "METHOD /path": a status and a JSON body.
  /// Whatever is not listed answers 200 with an empty object.
  final answers = <String, (int, Object?)>{};

  late final http.Client network = MockClient(_answer);

  late final client = SupabaseClient(
    'https://example.supabase.co',
    'test-anon-key',
    httpClient: network,
    authOptions: const AuthClientOptions(
      autoRefreshToken: false,
      authFlowType: AuthFlowType.implicit,
    ),
  );

  Future<http.Response> _answer(http.Request request) async {
    final what = '${request.method} ${request.url.path}';
    asked.add(what);
    final body = request.body.isEmpty ? null : jsonDecode(request.body);
    if (body is Map<String, dynamic>) sentBodies[what] = body;
    http.Response json(Object? value, [int status = 200]) => http.Response(
          jsonEncode(value),
          status,
          headers: {'content-type': 'application/json'},
          request: request,
        );
    switch (what) {
      case 'POST /auth/v1/verify':
        final claims = base64Url
            .encode(utf8.encode(jsonEncode({'sub': fakeUserId, 'exp': 4102444800})))
            .replaceAll('=', '');
        return json({
          'access_token': 'e30.$claims.sig',
          'token_type': 'bearer',
          'expires_in': 3600,
          'refresh_token': 'refresh',
          'user': {
            'id': fakeUserId,
            'aud': 'authenticated',
            'app_metadata': <String, dynamic>{},
            'user_metadata': <String, dynamic>{},
            'created_at': '2026-12-23T00:00:00Z',
          },
        });
      case 'GET /rest/v1/profiles':
        return json([
          if (hasProfile) {'id': fakeUserId, 'handle': 'keen_quill_0001'},
        ]);
      case 'POST /rest/v1/profiles':
        handles.add((body as Map)['handle'] as String);
        final code = profileAnswers.isEmpty ? null : profileAnswers.removeAt(0);
        if (code == null) {
          hasProfile = true;
          return json(null, 201);
        }
        return json({'code': code, 'message': 'refused'}, 409);
      default:
        final (status, body) = answers[what] ?? (200, <String, dynamic>{});
        return json(body, status);
    }
  }
}
