import AppKit
import os

private let log = Logger(subsystem: AppVariant.bundleID, category: "import")

/// Switching from another menu bar hider that works with a divider, as
/// Tuck does (Hidden Bar, Ice, Dozer). None of them keeps a list of the
/// icons it hides, only where its divider is, so Tuck reads the bar while
/// the other app shows its icons: everything left of its divider is what
/// it hides. Then the other app quits, and Tuck tucks the same icons away.
enum HiderImport {
  struct Hider: Equatable, Sendable {
    var name: String
    var bundleID: String
  }

  static let known = [
    Hider(name: "Hidden Bar", bundleID: "com.dwarvesv.minimalbar"),
    Hider(name: "Ice", bundleID: "com.jordanbaird.Ice"),
    Hider(name: "Dozer", bundleID: "com.mortennn.Dozer"),
  ]

  /// The first known hider running now.
  @MainActor static func running() -> (Hider, NSRunningApplication)? {
    for h in known {
      if let app = NSRunningApplication.runningApplications(withBundleIdentifier: h.bundleID).first { return (h, app) }
    }
    return nil
  }

  /// The icons left of the hider's divider: its items, right to left, are
  /// its own icon (the toggle) then its divider(s), so the divider is its
  /// second item from the right. Icons it pushed off screen aren't in
  /// `items` at all, which is why its icons must be showing.
  static func hidden(in items: [BarItem], hiderPID: pid_t) -> [BarItem] {
    let own = items.filter { $0.pid == hiderPID }.sorted { $0.frame.minX < $1.frame.minX }
    guard own.count >= 2 else { return [] }
    let divider = own[own.count - 2]
    return items.filter { $0.pid != hiderPID && $0.frame.width > 0 && $0.frame.maxX <= divider.frame.minX + 1 }
  }

  /// Hidden Bar's own settings that Tuck has too: seconds before tucking
  /// away, and the always-hidden section. Read from its preferences; the
  /// others keep theirs in forms Tuck doesn't read.
  static func copySettings(from hider: Hider, into s: inout TuckSettings) {
    guard hider.bundleID == "com.dwarvesv.minimalbar",
          let d = UserDefaults(suiteName: hider.bundleID) else { return }
    if let seconds = d.object(forKey: "numberOfSecondForAutoHide") as? Int, seconds > 0 {
      s.autoHide = true
      s.autoHideSeconds = TuckSettings.clampSeconds(seconds)
    }
    if let always = d.object(forKey: "alwaysHiddenSectionEnabled") as? Bool { s.alwaysHidden = always }
  }

  /// Quits the hider, then calls back once it's gone (at most 5 s), so its
  /// divider has left the bar before Tuck moves anything.
  @MainActor static func quit(_ app: NSRunningApplication, then: @escaping @MainActor (Bool) -> Void) {
    log.info("asking \(app.bundleIdentifier ?? "?", privacy: .public) to quit")
    app.terminate()
    let start = Date()
    func check() {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
        MainActor.assumeIsolated {
          if app.isTerminated { then(true) } else if Date().timeIntervalSince(start) > 5 { then(false) } else { check() }
        }
      }
    }
    check()
  }
}
