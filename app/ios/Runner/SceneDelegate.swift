import Flutter
import UIKit

/// The app's window, in the UIScene life cycle.
///
/// An app built with the iOS 27 SDK must use scenes: without the
/// UIApplicationSceneManifest in Info.plist (which names this class) iOS
/// stops it at launch. Flutter supports scenes itself from 3.38; the pinned
/// 3.22 does not, so this is the add-to-app arrangement instead: AppDelegate
/// owns the engine, and this puts it in the window.
class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?

  private var app: AppDelegate? {
    UIApplication.shared.delegate as? AppDelegate
  }

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let windowScene = scene as? UIWindowScene, let app = app else { return }
    app.openRoute(from: connectionOptions.notificationResponse)

    let window = UIWindow(windowScene: windowScene)
    window.rootViewController = app.makeFlutterViewController()
    self.window = window
    window.makeKeyAndVisible()
  }

  /// iOS can drop the window of an app in the background while the process
  /// lives on; the next time the app is opened it connects a new one.
  func sceneDidDisconnect(_ scene: UIScene) {
    app?.detachFlutterViewController()
    window = nil
  }
}
