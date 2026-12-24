// Signing in and out, through the real Supabase client. Only the network is
// replaced: a small server that answers like Supabase Auth and PostgREST.

import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/sync/auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_supabase.dart';

void main() {
  late FakeSupabase server;
  late AuthService auth;

  setUp(() {
    server = FakeSupabase();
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
    expect(auth.currentUser?.id, fakeUserId);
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
