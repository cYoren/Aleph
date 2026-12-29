import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)
    excludePreferencesFromBackup()
    NotificationCenter.default.addObserver(
      forName: UserDefaults.didChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.excludePreferencesFromBackup()
    }
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  /// Keeps the preferences plist (consent switches, analytics id, settings and
  /// streak) out of backup while user_data.db (learning progress) stays in the
  /// standard backup, matching the Android backup rules.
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
}
