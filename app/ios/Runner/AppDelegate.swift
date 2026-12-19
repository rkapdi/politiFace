import CoreHaptics
import Flutter
import UIKit
import UserNotifications
import workmanager

@UIApplicationMain
@objc class AppDelegate: FlutterAppDelegate {
  // Push bridge (see lib/features/notifications/data/push_service.dart):
  // forwards the APNs device token and any silent (content-available)
  // remote notification to Dart over one MethodChannel. No Firebase, no
  // third-party push SDK: APNs registration and delivery are plain
  // UIApplication / UIApplicationDelegate APIs, so a thin native bridge is
  // all a Flutter app needs here. flutter_apns_only (the APNs-only,
  // no-Firebase package that would otherwise fit) is discontinued and
  // three years stale, so this is hand-rolled instead of pulling in an
  // unmaintained dependency.
  private static let pushChannelName = "app.politiface/push"
  private var pushChannel: FlutterMethodChannel?
  private var lastApnsToken: String?
  // Routes from tapped notifications. Local notifications are handled by
  // flutter_local_notifications. It ignores the alerts our server sends
  // (they lack the fields it marks its own with), so those come through
  // openRoute(from:): kept here until Dart collects the launch route during
  // startup ("takeLaunchRoute"), and sent straight to it after that.
  private var pendingLaunchRoute: String?
  private var launchRouteTaken = false

  // The app's one Flutter engine. It is started at launch and belongs to the
  // app, not to a window, because iOS also launches the app in the
  // background with no window at all (a silent push), and Dart has to run
  // then too. SceneDelegate attaches it to a window when there is one.
  private let flutterEngine = FlutterEngine(name: "politiface")

  // Haptics bridge (see lib/core/haptics/pf_haptic_stream.dart): the soft
  // "thinking" pulse and the light ticks that follow a number counting up.
  // Flutter's own HapticFeedback has a handful of fixed taps and no
  // intensity control, so these go to Core Haptics directly. Hand-rolled
  // like the push bridge: the packages that wrap Core Haptics either need
  // a newer Flutter than the pinned one or are Swift Package Manager only.
  private static let hapticsChannelName = "app.politiface/haptics"
  private var hapticsChannel: FlutterMethodChannel?
  private let hapticEngine = PfHapticEngine()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    flutterEngine.run()
    GeneratedPluginRegistrant.register(with: flutterEngine)
    setUpPushChannel()
    setUpHapticsChannel()

    // Notification taps (and showing a notification while the app is
    // open) reach flutter_local_notifications only through the
    // notification centre's delegate. FlutterAppDelegate forwards those
    // callbacks to plugins, but nothing makes it the delegate unless the
    // app does; the plugin's setup guide requires this line. Without it a
    // tap only brought the app forward: the route carried by the
    // notification ('/pulse?alert=...', '/round', ...) never reached
    // Dart, on a warm tap or a cold start. It must be set before launch
    // finishes, or a tap that launches the app is lost.
    UNUserNotificationCenter.current().delegate =
      self as? UNUserNotificationCenterDelegate

    // Washington Watch: register the BGAppRefresh handler for the task id
    // declared in Info.plist's BGTaskSchedulerPermittedIdentifiers. Apple
    // requires this registration to happen before the app finishes
    // launching, unconditionally — it only wires up the handler and the
    // recurring frequency it falls back to. Whether a refresh is actually
    // *scheduled* right now is a Dart-side decision gated by the "What
    // Washington did" master switch in Settings (see main.dart /
    // WashingtonWatchService, which calls Workmanager().registerPeriodicTask
    // / cancelByUniqueName). Push registration below is a faster path to
    // the same check; this BGAppRefresh task stays wired as the fallback
    // for when push is off or unavailable.
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "app.politiface.washingtonRefresh",
      frequency: NSNumber(value: 4 * 60 * 60)
    )

    // Registering for remote notifications is independent of alert/badge/
    // sound permission (that's requested Dart-side by NotificationService):
    // every push this app sends is silent (content-available only, no
    // alert text), and the OS allows registering for + receiving those
    // without ever prompting the user.
    application.registerForRemoteNotifications()

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func setUpPushChannel() {
    let channel = FlutterMethodChannel(
      name: AppDelegate.pushChannelName,
      binaryMessenger: flutterEngine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "getApnsToken":
        // Answers with whatever token has been seen so far (nil if
        // registration hasn't completed yet); PushService re-checks on
        // its next activation rather than blocking on this.
        result(self?.lastApnsToken)
      case "takeLaunchRoute":
        // One-shot: the route from a cold-start notification tap.
        result(self?.pendingLaunchRoute)
        self?.pendingLaunchRoute = nil
        self?.launchRouteTaken = true
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    // Messages sent before Dart is listening are queued, one per channel by
    // default. On a launch caused by a silent push, the device token arrives
    // in the same moment and would push the silent push out of that queue.
    channel.resizeBuffer(8)
    pushChannel = channel
  }

  private func setUpHapticsChannel() {
    let haptics = FlutterMethodChannel(
      name: AppDelegate.hapticsChannelName,
      binaryMessenger: flutterEngine.binaryMessenger
    )
    haptics.setMethodCallHandler { [weak self] call, result in
      guard let engine = self?.hapticEngine else {
        result(false)
        return
      }
      let args = call.arguments as? [String: Any] ?? [:]
      func number(_ key: String, _ fallback: Double) -> Double {
        (args[key] as? NSNumber)?.doubleValue ?? fallback
      }
      // Every call answers true when the haptic was handed to the
      // engine and false when it could not be (no haptic hardware, or
      // the engine would not start), so Dart can fall back to a plain
      // tap. Nothing here ever throws to Dart.
      switch call.method {
      case "isSupported":
        result(engine.isSupported)
      case "startThinking":
        result(engine.startThinking(
          intensity: Float(number("intensity", 0.45)),
          period: number("period", 0.9),
          hold: number("hold", 2.5),
          fade: number("fade", 1.5)
        ))
      case "stopThinking":
        engine.stopThinking()
        result(true)
      case "tick":
        result(engine.tick(
          intensity: Float(number("intensity", 0.4)),
          sharpness: Float(number("sharpness", 0.5))
        ))
      case "playPattern":
        let events = args["events"] as? [[String: Any]] ?? []
        result(engine.playPattern(events.map { event in
          (
            time: (event["t"] as? NSNumber)?.doubleValue ?? 0,
            intensity: (event["i"] as? NSNumber)?.floatValue ?? 0.4,
            sharpness: (event["s"] as? NSNumber)?.floatValue ?? 0.5
          )
        }))
      case "stopPattern":
        engine.stopPattern()
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    hapticsChannel = haptics
  }

  /// A view controller showing the app's engine, for a newly connected
  /// window scene. The engine drives one controller at a time, so whichever
  /// had it before (a scene iOS has since disconnected) lets go first.
  func makeFlutterViewController() -> FlutterViewController {
    flutterEngine.viewController = nil
    let controller = FlutterViewController(
      engine: flutterEngine, nibName: nil, bundle: nil)
    // Keep the launch screen up until Flutter draws its first frame. A
    // controller with its own engine does this by itself; one given an
    // engine shows black instead.
    controller.loadDefaultSplashScreenView()
    return controller
  }

  /// Lets go of the window's controller but keeps the engine running.
  func detachFlutterViewController() {
    flutterEngine.viewController = nil
  }

  /// Takes the app to the route a tapped notification carries, if any. iOS
  /// can report one tap both here from the notification center and from a
  /// connecting scene; going to the same route twice is harmless.
  func openRoute(from response: UNNotificationResponse?) {
    let info = response?.notification.request.content.userInfo
    guard let route = (info?["payload"] as? String) ?? (info?["route"] as? String)
    else { return }
    if launchRouteTaken {
      pushChannel?.invokeMethod("openRoute", arguments: route)
    } else {
      pendingLaunchRoute = route
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    guard response.notification.request.trigger is UNPushNotificationTrigger else {
      super.userNotificationCenter(
        center, didReceive: response, withCompletionHandler: completionHandler)
      return
    }
    if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
      openRoute(from: response)
    }
    completionHandler()
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    let token = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
    lastApnsToken = token
    pushChannel?.invokeMethod("apnsToken", arguments: token)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    // Best-effort: PushService just finds no token on its next activation
    // (sign-in, foreground) and tries again later. Nothing to surface to
    // the user for a silent, background-only wake mechanism.
  }

  // Silent (content-available) remote notification: wake and run the same
  // Washington Watch check the BGAppRefresh path runs (see
  // WashingtonWatchService, main.dart). Forwarded to Dart; the completion
  // handler waits on that check so iOS can measure whether the wake found
  // new data, within its background-fetch time budget.
  override func application(
    _ application: UIApplication,
    didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) {
    guard let channel = pushChannel else {
      completionHandler(.noData)
      return
    }
    channel.invokeMethod("silentPush", arguments: userInfo) { result in
      if let handled = result as? Bool, handled {
        completionHandler(.newData)
      } else {
        completionHandler(.noData)
      }
    }
  }
}

/// Core Haptics behind the "app.politiface/haptics" channel.
///
/// Three things the fixed system taps cannot do: a soft pulse that rises
/// and falls while the app is working something out, single ticks with a
/// chosen intensity and sharpness, and a short run of ticks scheduled in
/// one go so they stay in step with an animation.
///
/// The engine is created on first use. It stops whenever the app goes to
/// the background, audio is interrupted, or it has been idle for a while,
/// and after a server reset; each of those marks it as needing a start,
/// and the next haptic starts it again. All calls arrive on the main
/// thread (the platform channel) and the handlers hop back to it, so the
/// state below needs no lock.
final class PfHapticEngine {
  private var engine: CHHapticEngine?
  private var needsStart = true
  private var thinkingPlayer: CHHapticAdvancedPatternPlayer?
  private var patternPlayer: CHHapticPatternPlayer?

  /// False on hardware with no Taptic Engine (iPad, the Simulator).
  var isSupported: Bool {
    CHHapticEngine.capabilitiesForHardware().supportsHaptics
  }

  private func ready() -> CHHapticEngine? {
    guard isSupported else { return nil }
    if engine == nil {
      guard let made = try? CHHapticEngine() else { return nil }
      // Haptics only: never touch the audio session the sound effects
      // (and the student's own music) are using.
      made.playsHapticsOnly = true
      made.isAutoShutdownEnabled = true
      made.stoppedHandler = { [weak self] _ in
        DispatchQueue.main.async { self?.markStopped() }
      }
      made.resetHandler = { [weak self] in
        DispatchQueue.main.async { self?.markStopped() }
      }
      engine = made
      needsStart = true
    }
    if needsStart {
      do {
        try engine?.start()
        needsStart = false
      } catch {
        return nil
      }
    }
    return engine
  }

  private func markStopped() {
    needsStart = true
    // Players made before a stop or reset are no longer valid.
    thinkingPlayer = nil
    patternPlayer = nil
  }

  /// A soft pulse that rises and falls every [period] seconds, holds for
  /// [hold] seconds and then fades to nothing over [fade] seconds, so a
  /// slow network never buzzes for long. Scheduled as one event, so it
  /// ends on its own even if nobody calls [stopThinking].
  func startThinking(
    intensity: Float, period: Double, hold: Double, fade: Double
  ) -> Bool {
    stopThinking()
    guard let engine = ready() else { return false }
    let total = max(0.2, hold + fade)
    let event = CHHapticEvent(
      eventType: .hapticContinuous,
      parameters: [
        CHHapticEventParameter(
          parameterID: .hapticIntensity, value: min(max(intensity, 0), 1)),
        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.1),
      ],
      relativeTime: 0,
      duration: total
    )
    // The pulse: intensity control swings between a peak and a trough
    // every half period, under an envelope that is flat for [hold] and
    // then falls to zero. A curve holds at most 16 points, so the step is
    // widened if the pulse would need more.
    var step = max(0.1, period / 2)
    while total / step > 14 { step *= 2 }
    var points: [CHHapticParameterCurve.ControlPoint] = []
    var time = 0.0
    var peak = false
    while time < total {
      let envelope = time <= hold ? 1.0 : max(0, 1 - (time - hold) / max(fade, 0.01))
      points.append(.init(
        relativeTime: time, value: Float((peak ? 1.0 : 0.3) * envelope)))
      peak.toggle()
      time += step
    }
    points.append(.init(relativeTime: total, value: 0))
    let curve = CHHapticParameterCurve(
      parameterID: .hapticIntensityControl,
      controlPoints: points,
      relativeTime: 0
    )
    do {
      let pattern = try CHHapticPattern(events: [event], parameterCurves: [curve])
      let player = try engine.makeAdvancedPlayer(with: pattern)
      try player.start(atTime: CHHapticTimeImmediate)
      thinkingPlayer = player
      return true
    } catch {
      needsStart = true
      return false
    }
  }

  func stopThinking() {
    try? thinkingPlayer?.stop(atTime: CHHapticTimeImmediate)
    thinkingPlayer = nil
  }

  /// One tick, now.
  func tick(intensity: Float, sharpness: Float) -> Bool {
    play([(time: 0, intensity: intensity, sharpness: sharpness)], keep: false)
  }

  /// A run of ticks at fixed offsets (seconds from now), handed to the
  /// engine in one go so they keep exact time with an animation.
  func playPattern(
    _ ticks: [(time: Double, intensity: Float, sharpness: Float)]
  ) -> Bool {
    stopPattern()
    return play(ticks, keep: true)
  }

  func stopPattern() {
    try? patternPlayer?.stop(atTime: CHHapticTimeImmediate)
    patternPlayer = nil
  }

  private func play(
    _ ticks: [(time: Double, intensity: Float, sharpness: Float)], keep: Bool
  ) -> Bool {
    guard !ticks.isEmpty, let engine = ready() else { return false }
    let events = ticks.map { tick in
      CHHapticEvent(
        eventType: .hapticTransient,
        parameters: [
          CHHapticEventParameter(
            parameterID: .hapticIntensity, value: min(max(tick.intensity, 0), 1)),
          CHHapticEventParameter(
            parameterID: .hapticSharpness, value: min(max(tick.sharpness, 0), 1)),
        ],
        relativeTime: max(0, tick.time)
      )
    }
    do {
      let player = try engine.makePlayer(
        with: CHHapticPattern(events: events, parameters: []))
      try player.start(atTime: CHHapticTimeImmediate)
      if keep { patternPlayer = player }
      return true
    } catch {
      needsStart = true
      return false
    }
  }
}
