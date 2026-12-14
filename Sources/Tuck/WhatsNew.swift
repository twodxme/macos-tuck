import Foundation

/// "What's new" after an update: the highlights of the running version's
/// CHANGELOG section (copied into the app when it's built), shown once in
/// Tuck's menu. A fresh install shows nothing; only an update does.
enum WhatsNew {
  /// The last version whose news was seen (or skipped). Not a setting.
  static let seenKey = "lastSeenVersion"

  /// The bold lead of each bullet in `version`'s section, at most `limit`:
  /// "- **Nicknames for icons.** Click…" gives "Nicknames for icons".
  /// Bullets without one ("Under the hood…") are left out.
  static func highlights(changelog: String, version: String, limit: Int = 4) -> [String] {
    var inSection = false
    var out: [String] = []
    for line in changelog.split(separator: "\n", omittingEmptySubsequences: false) {
      if line.hasPrefix("## ") {
        if inSection { break }
        inSection = line.dropFirst(3).trimmingCharacters(in: .whitespaces) == version
        continue
      }
      guard inSection, line.hasPrefix("- **") else { continue }
      let rest = line.dropFirst(4)
      guard let end = rest.range(of: "**") else { continue }
      var lead = String(rest[..<end.lowerBound]).trimmingCharacters(in: .whitespaces)
      if lead.hasSuffix(".") { lead.removeLast() }
      if !lead.isEmpty { out.append(lead) }
      if out.count == limit { break }
    }
    return out
  }

  /// `a` is a later version than `b` ("1.4.21" after "1.4.9").
  static func isNewer(_ a: String, than b: String) -> Bool {
    let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
    for i in 0..<max(x.count, y.count) {
      let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
      if p != q { return p > q }
    }
    return false
  }

  /// At launch: whether to tell about `current`. The first run only notes
  /// the version (nothing's new to someone who just installed).
  static func shouldShow(lastSeen: String?, current: String) -> Bool {
    guard let lastSeen else { return false }
    return isNewer(current, than: lastSeen)
  }

  /// What the menu's card lists, or nil for no card. The changelog is in
  /// English, so other languages get only the title and the link.
  static func card(changelog: String, version: String, english: Bool) -> [String]? {
    let items = highlights(changelog: changelog, version: version)
    if items.isEmpty { return nil }
    return english ? items : []
  }

  /// Tuck is showing its English text.
  static var english: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("en") ?? true }

  static func bundledChangelog() -> String? {
    Bundle.main.url(forResource: "CHANGELOG", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
  }

  static func releaseURL(_ version: String) -> URL {
    URL(string: "https://github.com/twodxme/macos-tuck/releases/tag/v\(version)")!
  }
}
