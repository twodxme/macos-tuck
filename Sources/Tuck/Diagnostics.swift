import AppKit
import OSLog

/// "Copy Diagnostics" (Settings → About): what a bug report needs, as text
/// the person pastes into an issue themselves. Nothing is sent anywhere.
/// It holds no icon names, app names or anything personal: versions, the
/// display setup, where menu bar items sit (Tuck's, macOS's, or just "app"),
/// settings that differ from the defaults, Tuck's state, and the last
/// minutes of Tuck's own log.
@MainActor
enum Diagnostics {
  struct State {
    var mode: String
    var misplaced: Bool
    var tuckedCount: Int
    var hiddenByNotch: Int
    /// The menu bar fill's state (StatusController.fillSummary).
    var fill: String
    /// Hiding with macOS's restriction (StatusController.restrictionSummary).
    var restriction = ""
  }

  /// `log` is Tuck's recent log (`recentLog()`), read off the main thread.
  static func report(state: State, bar: [String] = [], log: String = "(not read)") -> String {
    var lines: [String] = []
    func add(_ k: String, _ v: Any) { lines.append("\(k): \(v)") }
    let info = Bundle.main.infoDictionary ?? [:]

    lines.append("## Tuck diagnostics")
    add("Tuck", "\(info["CFBundleShortVersionString"] ?? "?") (\(info["CFBundleVersion"] ?? "?")), \(AppVariant.bundleID)")
    add("macOS", ProcessInfo.processInfo.operatingSystemVersionString)
    add("Mac", "\(sysctl("hw.model")), \(sysctl("hw.machine"))")
    add("Installed at", installLocation())
    add("Signed", Updater.selfRequirement == nil ? "ad-hoc" : "certificate")
    add("Accessibility", TuckedScanner.isTrusted ? "allowed" : "not allowed")

    lines.append("")
    lines.append("### Displays")
    let menuBarScreen = NSScreen.main
    for (i, s) in NSScreen.screens.enumerated() {
      let notch = s.safeAreaInsets.top > 0 ? ", notch" : ""
      let main = s == menuBarScreen ? ", active menu bar" : ""
      let f = s.frame
      add("Display \(i + 1)", "\(Int(f.width))×\(Int(f.height)) at (\(Int(f.minX)), \(Int(f.minY))), scale \(s.backingScaleFactor)\(notch)\(main)")
    }

    lines.append("")
    lines.append("### State")
    add("Mode", state.mode + (state.misplaced ? " (divider right of arrow)" : ""))
    add("Tucked icons", state.tuckedCount)
    add("Behind the notch", state.hiddenByNotch)
    add("Fill", state.fill)
    add("macOS restriction", state.restriction.isEmpty ? "n/a" : state.restriction)

    lines.append("")
    lines.append("### Menu bar, left to right")
    lines.append(bar.isEmpty ? "(needs Accessibility)" : bar.joined(separator: "\n"))

    lines.append("")
    lines.append("### Settings changed from the defaults")
    let d = UserDefaults.standard
    let changed = TuckSettings.Key.all.compactMap { key -> String? in
      guard let v = d.object(forKey: key) else { return nil }
      // Per-icon shortcuts name icons; say how many, not which.
      if key == TuckSettings.Key.iconShortcuts { return "\(key): \((v as? [String: Any])?.count ?? 0) icon(s)" }
      // Layout names are the person's own words: likewise.
      if key == TuckSettings.Key.layoutShortcuts { return "\(key): \((v as? [String: Any])?.count ?? 0) layout(s)" }
      return "\(key): \(v)"
    }
    lines.append(changed.isEmpty ? "(none)" : changed.joined(separator: "\n"))

    lines.append("")
    lines.append("### Log, last 10 minutes")
    lines.append(log)
    return lines.joined(separator: "\n")
  }

  /// Reads the bar and the log off the main thread (Accessibility questions
  /// about Tuck's own items are answered on it, and reading the log takes
  /// a moment the menu bar shouldn't wait), then copies.
  static func copy(state: State) {
    let screen = NSScreen.main?.frame ?? .zero
    let apps = NSWorkspace.shared.runningApplications.map { ($0.processIdentifier, $0.bundleIdentifier ?? "") }
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    DispatchQueue.global(qos: .userInitiated).async {
      let bar = TuckedScanner.isTrusted ? barLayout(apps: apps, front: front, screen: screen) : []
      let log = recentLog()
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString("```\n\(report(state: state, bar: bar, log: log))\n```", forType: .string)
        }
      }
    }
  }

  /// Every menu bar item on the active menu bar's display, and the front
  /// app's menu, as position and width. Named only as Tuck's, macOS's
  /// (the « overflow button is one) or "app": which icons someone runs is
  /// their business. Positions are what "icons went to the left" reports
  /// turn on.
  nonisolated static func barLayout(apps: [(pid_t, String)], front: pid_t?, screen: CGRect) -> [String] {
    let own = ProcessInfo.processInfo.processIdentifier
    // One slot per app, filled in parallel (an app slow to answer costs
    // its timeout once, not once per app).
    final class Slots: @unchecked Sendable {
      var items: [[(x: CGFloat, w: CGFloat, kind: String)]]
      let lock = NSLock()
      init(_ n: Int) { items = Array(repeating: [], count: n) }
    }
    let slots = Slots(apps.count)
    DispatchQueue.concurrentPerform(iterations: apps.count) { i in
      let (pid, id) = apps[i]
      let kind = pid == own ? "Tuck" : id.hasPrefix("com.apple.") ? "macOS" : "app"
      var items = frames(pid: pid, attribute: "AXExtrasMenuBar", screen: screen).map { (x: $0.minX, w: $0.width, kind: kind) }
      if pid == front {
        let menu = frames(pid: pid, attribute: kAXMenuBarAttribute as String, screen: screen)
        if let first = menu.first, let last = menu.max(by: { $0.maxX < $1.maxX }) {
          items.append((x: first.minX, w: last.maxX - first.minX, kind: "front app's menu (\(menu.count) items)"))
        }
      }
      slots.lock.lock(); slots.items[i] = items; slots.lock.unlock()
    }
    let all = slots.items.flatMap { $0 }.sorted { $0.x < $1.x }
    // Tuck's arrow is its rightmost item; the others are dividers.
    let arrowX = all.last { $0.kind == "Tuck" }?.x
    return all.map { item in
      let kind = item.kind == "Tuck" ? (item.x == arrowX ? "Tuck arrow" : "Tuck divider") : item.kind
      return "\(Int(item.x - screen.minX))…\(Int(item.x + item.w - screen.minX)) (\(Int(item.w))) \(kind)"
    }
  }

  nonisolated private static func frames(pid: pid_t, attribute: String, screen: CGRect) -> [CGRect] {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.25)
    var bar: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, attribute as CFString, &bar) == .success, let bar,
          CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
    var kids: CFTypeRef?
    guard AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &kids) == .success,
          let items = kids as? [AXUIElement] else { return [] }
    return items.compactMap { item in
      var pos: CFTypeRef?, size: CFTypeRef?
      guard AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &pos) == .success,
            AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &size) == .success,
            let pos, let size else { return nil }
      var p = CGPoint.zero, s = CGSize.zero
      AXValueGetValue(pos as! AXValue, .cgPoint, &p)
      AXValueGetValue(size as! AXValue, .cgSize, &s)
      // Horizontal positions read the same in both coordinate systems.
      guard s.width > 0, p.x >= screen.minX - 1, p.x < screen.maxX else { return nil }
      return CGRect(x: p.x, y: 0, width: s.width, height: s.height)
    }.sorted { $0.minX < $1.minX }
  }

  private static func installLocation() -> String {
    let path = Bundle.main.bundlePath
    if Updater.installedWithHomebrew { return "\(path) (Homebrew)" }
    if path.contains("/AppTranslocation/") { return "translocated (run from the download, not /Applications)" }
    // The home folder's name is personal; leave it out.
    return path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
  }

  /// Tuck's own log lines (state changes, refusals, updates). These name
  /// no icons; the one app-specific line (new-icon peeks name bundle IDs)
  /// is left out.
  nonisolated static func recentLog() -> String {
    guard let store = try? OSLogStore(scope: .currentProcessIdentifier) else { return "(unavailable)" }
    let since = store.position(date: Date().addingTimeInterval(-600))
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm:ss"
    let entries = (try? store.getEntries(at: since))?
      .compactMap { $0 as? OSLogEntryLog }
      .filter { $0.subsystem == AppVariant.bundleID && !$0.composedMessage.hasPrefix("peeking for new icons") }
      .suffix(80)
      .map { "\(formatter.string(from: $0.date)) [\($0.category)] "
        + $0.composedMessage.replacingOccurrences(of: NSHomeDirectory(), with: "~") } ?? []
    return entries.isEmpty ? "(nothing logged)" : entries.joined(separator: "\n")
  }

  private static func sysctl(_ name: String) -> String {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "?" }
    var buf = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return "?" }
    return String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
  }
}
