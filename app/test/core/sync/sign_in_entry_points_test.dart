// Every place that signs a student in must run the account-switch guard
// (completeAccountSignIn), or a second student on the same phone inherits
// the first one's progress and unsent events. The guard runs inside
// showAccountSignInSheet; the bare sheet is only for that helper.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only the account helper opens the bare sign-in sheet', () {
    const allowed = {
      'lib/core/sync/sign_in_sheet.dart',
      'lib/features/settings/presentation/account_section.dart',
    };
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll(r'\', '/');
      if (allowed.contains(path)) continue;
      if (f.readAsStringSync().contains('showSignInSheet(')) {
        offenders.add(path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'use showAccountSignInSheet so the account-switch guard runs',
    );
  });
}
