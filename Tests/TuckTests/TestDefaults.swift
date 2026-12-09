import Foundation

/// A throwaway defaults suite for a test, and its file, removed by `done()`.
/// Removing the domain alone leaves an empty file in ~/Library/Preferences.
struct TestDefaults {
  let name = "tuck-tests-\(UUID().uuidString)"
  let defaults: UserDefaults

  init() {
    defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
  }

  func done() {
    defaults.removePersistentDomain(forName: name)
    try? FileManager.default.removeItem(at: FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Preferences/\(name).plist"))
  }
}
