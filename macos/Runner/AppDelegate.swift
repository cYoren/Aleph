import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)
    excludePreferencesFromBackup()
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  /// Excludes the preferences directory itself, so cfprefsd rewriting the
  /// plist cannot drop the exclusion. Consent switches, analytics id, settings
  /// and streak stay out of backup while user_data.db (learning progress)
  /// stays in the standard backup, matching the Android backup rules.
  private func excludePreferencesFromBackup() {
    guard let library = FileManager.default.urls(
      for: .libraryDirectory,
      in: .userDomainMask
    ).first else { return }
    let preferences = library.appendingPathComponent("Preferences", isDirectory: true)
    try? FileManager.default.createDirectory(
      at: preferences,
      withIntermediateDirectories: true
    )
    var url = preferences
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? url.setResourceValues(values)
  }
}
