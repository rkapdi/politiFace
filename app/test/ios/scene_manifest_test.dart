// iOS 27 stops an app built with its SDK at launch unless the app has
// adopted scenes. 1.3.4 (38) shipped to App Review without, and crashed.
// The Xcode build phase "Check Scene Manifest" refuses such a build; this
// catches it on a pull request, where nothing builds for iOS.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final plist = File('ios/Runner/Info.plist').readAsStringSync();

  test('Info.plist names a scene delegate that exists and is compiled', () {
    final name = RegExp(
      r'<key>UIApplicationSceneManifest</key>[\s\S]*?'
      r'<key>UISceneDelegateClassName</key>\s*'
      r'<string>\$\(PRODUCT_MODULE_NAME\)\.(\w+)</string>',
    ).firstMatch(plist)?.group(1);
    expect(name, isNotNull, reason: 'no scene manifest in Info.plist');

    final source = File('ios/Runner/$name.swift').readAsStringSync();
    expect(source, contains('class $name: UIResponder, UIWindowSceneDelegate'));
    final project =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    expect(project, contains('$name.swift in Sources'));
    expect(project, contains('Check Scene Manifest'));
  });

  test('no main storyboard: it would start a second Flutter engine', () {
    expect(plist, isNot(contains('UIMainStoryboardFile')));
    expect(plist, isNot(contains('UISceneStoryboardFile')));
  });
}
