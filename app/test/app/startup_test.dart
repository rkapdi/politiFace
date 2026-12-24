import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/app/startup.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/features/onboarding/presentation/onboarding_screen.dart';

void main() {
  final failures = <String>[];
  setUp(() {
    failures.clear();
    startupFailureOverride = (step, _) => failures.add(step);
  });
  tearDown(() => startupFailureOverride = null);

  group('startupStep', () {
    test('a failing step is reported and does not throw', () async {
      expect(await startupStep('async', () async => throw 'x'), isFalse);
      expect(await startupStep('sync', () => throw StateError('x')), isFalse);
      expect(failures, ['async', 'sync']);
    });

    test('a failure sent to the real reporters still counts as a failure',
        () async {
      startupFailureOverride = null;
      expect(await startupStep('x', () => throw StateError('x')), isFalse);
      expect(await startupStep('y', () {}), isTrue);
    });

    test('a step that never finishes is given up on', () async {
      final ok = await startupStep(
        'hung',
        () => Completer<void>().future,
        timeout: const Duration(milliseconds: 20),
      );
      expect(ok, isFalse);
      expect(failures, ['hung']);
    });

    test('a step that works is not reported', () async {
      expect(await startupStep('fine', () {}), isTrue);
      expect(failures, isEmpty);
    });
  });

  group('resolveInitialRoute', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<String> resolve({
      String env = '',
      List<Future<String?> Function()> launch = const [],
    }) =>
        resolveInitialRoute(db, envRoute: env, launchRoutes: launch);

    test('a new install onboards, even from a notification', () async {
      expect(await resolve(launch: [() async => '/pulse']), '/onboarding');
      expect(await resolve(env: '/atlas'), '/atlas');
    });

    test('a notification tap opens its route, the first source that has one',
        () async {
      await db.metaDao.set(OnboardingScreen.doneFlagKey, '1');
      expect(await resolve(), '/');
      expect(
        await resolve(
          launch: [() async => null, () async => '/pulse?alert=eo:1'],
        ),
        '/pulse?alert=eo:1',
      );
    });

    test('a broken launch-route source still opens the app', () async {
      await db.metaDao.set(OnboardingScreen.doneFlagKey, '1');
      expect(
        await resolve(launch: [() async => throw 'x', () async => '/round']),
        '/round',
      );
      expect(failures, ['launch_route']);
    });

    test('an unreadable database opens Home, not onboarding again', () async {
      await db.customStatement('DROP TABLE app_meta');
      expect(await resolve(), '/');
      expect(failures, ['onboarding_flag']);
    });
  });
}
