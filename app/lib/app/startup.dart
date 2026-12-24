// Pieces of main() that must hold even when something is broken.
//
// Everything main() awaits happens behind the launch screen, so one failing
// step used to leave the app there for good: an unreadable database row, a
// plugin that never answered. Nothing before runApp is worth that.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../core/database/drift/app_database.dart';
import '../core/ops/ops_log.dart';
import '../features/onboarding/presentation/onboarding_screen.dart';

/// Test seam: receives startup failures instead of the two reporters.
@visibleForTesting
void Function(String step, Object error)? startupFailureOverride;

/// Runs one step of startup. A failure is reported and swallowed, so the
/// steps after it still run. Returns whether the step succeeded.
///
/// Give a [timeout] to steps that wait on the system (plugins): those can
/// hang rather than fail. Steps that only do local work of unknown length
/// (seeding on an old phone) must not have one.
Future<bool> startupStep(
  String name,
  FutureOr<void> Function() body, {
  Duration? timeout,
}) async {
  try {
    final work = Future<void>.sync(body);
    await (timeout == null ? work : work.timeout(timeout));
    return true;
  } catch (error, stack) {
    final override = startupFailureOverride;
    if (override != null) {
      override(name, error);
      return false;
    }
    debugPrint('Startup step "$name" failed: $error');
    unawaited(
      Sentry.captureException(
        error,
        stackTrace: stack,
        withScope: (scope) => scope.setTag('startup_step', name),
      ),
    );
    final message = '$error';
    unawaited(
      OpsLog.report(
        'client_error',
        code: 'startup_$name',
        detail: {
          'message':
              message.length <= 300 ? message : message.substring(0, 300),
        },
      ),
    );
    return false;
  }
}

/// The first screen. A build's [envRoute] wins (QA and deep-link builds). A
/// new install gets onboarding, ahead of anything else. Otherwise it is the
/// route of the notification that launched the app, if one did, or Home.
///
/// If the database cannot say whether onboarding was done, this assumes it
/// was: sending an existing student through it again would be worse.
Future<String> resolveInitialRoute(
  AppDatabase db, {
  required String envRoute,
  required List<Future<String?> Function()> launchRoutes,
}) async {
  // Every source is asked even when its answer will not be used, so that a
  // route left behind does not surface later.
  String? launchRoute;
  for (final take in launchRoutes) {
    await startupStep(
      'launch_route',
      () async {
        final route = await take();
        launchRoute ??= route;
      },
      timeout: const Duration(seconds: 5),
    );
  }
  if (envRoute.isNotEmpty) return envRoute;

  var onboarded = true;
  await startupStep('onboarding_flag', () async {
    onboarded = (await db.metaDao.get(OnboardingScreen.doneFlagKey)) == '1';
  });
  return onboarded ? launchRoute ?? '/' : '/onboarding';
}
