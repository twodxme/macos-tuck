import AppKit
import OSLog

/// "Copy Diagnostics" (Settings → About): what a bug report needs, as text
/// the person pastes into an issue themselves. Nothing is sent anywhere.
/// It holds no icon names, app names or anything personal: versions, the
/// display setup, settings that differ from the defaults, Tuck's state,
/// and the last minutes of Tuck's own log.
@MainActor
enum Diagnostics {
  struct State {
    var mode: String
    var misplaced: Bool
    var tuckedCount: Int
    var hiddenByNotch: Int
  }

  static func report(state: State) -> String {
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

    lines.append("")
    lines.append("### Settings changed from the defaults")
    let d = UserDefaults.standard
    let changed = TuckSettings.Key.all.compactMap { key -> String? in
      guard let v = d.object(forKey: key) else { return nil }
      // Per-icon shortcuts name icons; say how many, not which.
      if key == TuckSettings.Key.iconShortcuts { return "\(key): \((v as? [String: Any])?.count ?? 0) icon(s)" }
      return "\(key): \(v)"
    }
    lines.append(changed.isEmpty ? "(none)" : changed.joined(separator: "\n"))

    lines.append("")
    lines.append("### Log, last 10 minutes")
    lines.append(recentLog())
    return lines.joined(separator: "\n")
  }

  static func copy(state: State) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString("```\n\(report(state: state))\n```", forType: .string)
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
  private static func recentLog() -> String {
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
