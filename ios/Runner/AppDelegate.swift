import Flutter
import UIKit

/// Starts Flutter and answers the channel `com.robzimpulse.mangastash/preview`:
/// the method `setHidden` (bool) of core_environment's `AppLockManager` turns
/// the cover of the app switcher on and off (issue #301).
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let previewCover = PreviewCover()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    FlutterMethodChannel(
      name: "com.robzimpulse.mangastash/preview",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { [previewCover] call, result in
      guard call.method == "setHidden" else {
        result(FlutterMethodNotImplemented)
        return
      }
      previewCover.isEnabled = call.arguments as? Bool ?? false
      result(nil)
    }
  }
}

/// Covers the app with the launch screen while it is not active, so that the
/// app switcher shows no library. A native window, because a share sheet or a
/// file window is above every Flutter page.
///
/// Set `isEnabled` to true while the app lock is on. The last picture of Flutter
/// below the cover must be the same icon (`AppLock.isCovered`): it is what the
/// user sees for some frames when the cover goes away.
final class PreviewCover: NSObject {
  var isEnabled = false
  private var window: UIWindow?

  override init() {
    super.init()
    let center = NotificationCenter.default
    center.addObserver(
      self, selector: #selector(show), name: UIScene.willDeactivateNotification, object: nil)
    center.addObserver(
      self, selector: #selector(hide), name: UIScene.didActivateNotification, object: nil)
  }

  @objc private func show(_ notification: Notification) {
    guard isEnabled, window == nil, let scene = notification.object as? UIWindowScene else { return }
    let cover = UIWindow(windowScene: scene)
    cover.rootViewController =
      UIStoryboard(name: "LaunchScreen", bundle: nil).instantiateInitialViewController()
    cover.windowLevel = .alert + 1
    cover.isHidden = false
    window = cover
  }

  @objc private func hide(_ notification: Notification) {
    window?.isHidden = true
    window = nil
  }
}
