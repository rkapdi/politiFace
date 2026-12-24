// Signing in and out, through the real Supabase client. Only the network is
// replaced: a small server that answers like Supabase Auth and PostgREST.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:politiface/core/sync/auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _userId = '11111111-1111-4111-8111-111111111111';

class _Server {
  final asked = <String>[];
  final sentBodies = <String, Map<String, dynamic>>{};

  /// What each attempt to create a profile answers, in order: null is
  /// success, otherwise a Postgres error code. Success once it runs out.
  final profileAnswers = <String?>[];
  final handles = <String>[];
  bool hasProfile = false;

  late final client = SupabaseClient(
    'https://example.supabase.co',
    'test-anon-key',
    httpClient: MockClient(_answer),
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
            .encode(utf8.encode(jsonEncode({'sub': _userId, 'exp': 4102444800})))
            .replaceAll('=', '');
        return json({
          'access_token': 'e30.$claims.sig',
          'token_type': 'bearer',
          'expires_in': 3600,
          'refresh_token': 'refresh',
          'user': {
            'id': _userId,
            'aud': 'authenticated',
            'app_metadata': <String, dynamic>{},
            'user_metadata': <String, dynamic>{},
            'created_at': '2026-12-23T00:00:00Z',
          },
        });
      case 'GET /rest/v1/profiles':
        return json([
          if (hasProfile) {'id': _userId, 'handle': 'keen_quill_0001'},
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
        return json(<String, dynamic>{});
    }
  }
}

void main() {
  late _Server server;
  late AuthService auth;

  setUp(() {
    server = _Server();
    auth = AuthService(server.client);
  });
  tearDown(() async {
    AuthService.beforeSignOut = null;
    await server.client.dispose();
  });

  Future<void> signIn() =>
      auth.verifyOtp(email: ' ana@example.test ', code: ' 123456 ');

  test('signed out, then signed in with a code, then signed out', () async {
    expect(auth.isSignedIn, isFalse);
    expect(await auth.profileHandle(), isNull);

    await signIn();
    expect(auth.isSignedIn, isTrue);
    expect(auth.currentUser?.id, _userId);
    expect(server.sentBodies['POST /auth/v1/verify'], containsPair('token', '123456'));
    expect(
      server.sentBodies['POST /auth/v1/verify'],
      containsPair('email', 'ana@example.test'),
    );

    await auth.signOut();
    expect(auth.isSignedIn, isFalse);
    expect(server.asked, contains('POST /auth/v1/logout'));
  });

  test('asking for a code sends it to the typed address, without spaces',
      () async {
    await auth.requestOtp(' ana@example.test ');
    expect(
      server.sentBodies['POST /auth/v1/otp'],
      containsPair('email', 'ana@example.test'),
    );
  });

  test('sign-out cleans up first, while the server still knows the user',
      () async {
    await signIn();
    bool? signedInDuringCleanup;
    AuthService.beforeSignOut = () async {
      expect(server.asked, isNot(contains('POST /auth/v1/logout')));
      signedInDuringCleanup = auth.isSignedIn;
    };
    await auth.signOut();
    expect(signedInDuringCleanup, isTrue);
  });

  group('the profile', () {
    test('is made at the first sign-in', () async {
      await signIn();
      expect(server.handles, hasLength(1));
      expect(await auth.profileHandle(), 'keen_quill_0001');
    });

    test('is left alone when there is one', () async {
      server.hasProfile = true;
      await signIn();
      expect(server.handles, isEmpty);
    });

    test('is tried again with another name when the name is taken', () async {
      server.profileAnswers.addAll(['23505', '23505']);
      await signIn();
      expect(server.handles, hasLength(3));
      expect(server.handles.toSet().length, greaterThan(1));
      expect(server.hasProfile, isTrue);
    });

    test('gives up after four taken names', () async {
      server.hasProfile = true;
      await signIn();
      server
        ..hasProfile = false
        ..profileAnswers.addAll(List.filled(10, '23505'));
      await expectLater(
        auth.ensureProfile(),
        throwsA(isA<PostgrestException>()),
      );
      expect(server.handles, hasLength(4));
    });

    test('is not tried again for any other refusal', () async {
      server.hasProfile = true;
      await signIn();
      server
        ..hasProfile = false
        ..profileAnswers.addAll(List.filled(10, '42501'));
      await expectLater(
        auth.ensureProfile(),
        throwsA(isA<PostgrestException>()),
      );
      expect(server.handles, hasLength(1));
    });

    test('failing does not undo the sign-in', () async {
      server.profileAnswers.addAll(List.filled(10, '42501'));
      await signIn();
      expect(auth.isSignedIn, isTrue);
    });

    test('is not made for someone signed out', () async {
      await auth.ensureProfile();
      expect(server.asked, isEmpty);
    });
  });
}
