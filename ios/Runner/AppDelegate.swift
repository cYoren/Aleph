import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Lets flutter_local_notifications route review-reminder taps.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    let result = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    excludePreferencesFromBackup()
    NotificationCenter.default.addObserver(
      forName: UserDefaults.didChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.excludePreferencesFromBackup()
    }
    return result
  }

  /// Consent switches, the analytics id, settings and streak live in the
  /// preferences plist. Keep that file out of iCloud backup and device
  /// transfer while user_data.db (learning progress) stays in the standard
  /// backup, matching the Android backup rules.
  private func excludePreferencesFromBackup() {
    guard let library = FileManager.default.urls(
      for: .libraryDirectory,
      in: .userDomainMask
    ).first else { return }
    let bundleId = Bundle.main.bundleIdentifier ?? ""
    let preferences = library.appendingPathComponent("Preferences/\(bundleId).plist")
    guard FileManager.default.fileExists(atPath: preferences.path) else { return }
    var url = preferences
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? url.setResourceValues(values)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
