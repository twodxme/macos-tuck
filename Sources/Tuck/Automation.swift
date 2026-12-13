import Foundation

/// "Change by itself": a saved layout applied when something about the Mac
/// changes. Rules are checked in order; the first that holds picks the
/// layout, and when none does, `otherwise` (if set) applies.
struct LayoutRule: Equatable, Sendable {
  enum When: Equatable, Sendable {
    /// A display other than the Mac's built-in one is connected.
    case externalDisplay
    /// An app (bundle ID) is running.
    case appRunning(String)
    /// Between two times of day, in minutes after midnight. `start` later
    /// than `end` runs past midnight (22:00 to 7:00).
    case time(start: Int, end: Int)
    /// The Mac runs on its battery (unplugged).
    case onBattery
  }

  var when: When
  var layout: String

  /// What a rule is checked against.
  struct Context: Equatable, Sendable {
    var externalDisplay = false
    var running: Set<String> = []
    /// Minutes after midnight, local time.
    var minute = 0
    var onBattery = false
  }

  func holds(in c: Context) -> Bool {
    switch when {
    case .externalDisplay: return c.externalDisplay
    case .appRunning(let id): return c.running.contains(id)
    case .time(let start, let end):
      if start == end { return false }
      return start < end ? (start..<end).contains(c.minute) : c.minute >= start || c.minute < end
    case .onBattery: return c.onBattery
    }
  }

  /// The layout the rules pick in `c`, or nil to leave things as they are.
  static func chosen(_ rules: [LayoutRule], otherwise: String, in c: Context) -> String? {
    if let rule = rules.first(where: { $0.holds(in: c) }) { return rule.layout }
    return otherwise.isEmpty ? nil : otherwise
  }

  /// Seconds from `minute` (with `second` into it) to the next time a time
  /// rule starts or ends, for one timer instead of polling; nil without any.
  static func secondsToNextBoundary(_ rules: [LayoutRule], minute: Int, second: Int = 0) -> TimeInterval? {
    let marks = rules.flatMap { rule -> [Int] in
      if case .time(let s, let e) = rule.when { return [s, e] }
      return []
    }
    guard !marks.isEmpty else { return nil }
    let ahead = marks.map { m -> Int in
      let d = (m - minute + 1440) % 1440
      return d == 0 ? 1440 : d
    }
    return TimeInterval(ahead.min()! * 60 - second)
  }

  // MARK: stored as plain property-list values

  var plist: [String: Any] {
    switch when {
    case .externalDisplay: return ["when": "display", "layout": layout]
    case .appRunning(let id): return ["when": "app", "app": id, "layout": layout]
    case .time(let s, let e): return ["when": "time", "start": s, "end": e, "layout": layout]
    case .onBattery: return ["when": "battery", "layout": layout]
    }
  }

  init(when: When, layout: String) {
    self.when = when
    self.layout = layout
  }

  /// A rule read back from defaults, or nil if it doesn't make sense
  /// (written by hand, say), so a bad one is dropped, not obeyed.
  init?(plist: Any) {
    guard let d = plist as? [String: Any], let layout = d["layout"] as? String, !layout.isEmpty else { return nil }
    switch d["when"] as? String {
    case "display": when = .externalDisplay
    case "app":
      guard let id = d["app"] as? String, !id.isEmpty else { return nil }
      when = .appRunning(id)
    case "time":
      guard let s = d["start"] as? Int, let e = d["end"] as? Int,
            (0..<1440).contains(s), (0..<1440).contains(e) else { return nil }
      when = .time(start: s, end: e)
    case "battery": when = .onBattery
    default: return nil
    }
    self.layout = layout
  }
}

/// Tidy-up tips: when each shown menu bar icon was last clicked, and when
/// Tuck first saw it, kept on this Mac only, so Tuck can offer to tuck away
/// icons nobody clicks. Icons named by `BarItem.key`.
struct ClickLog: Equatable {
  var lastClick: [String: Date] = [:]
  var firstSeen: [String: Date] = [:]
  /// Icons the person said to leave alone.
  var dismissed: Set<String> = []

  /// How long without a click before an icon counts as unused.
  static let idle: TimeInterval = 30 * 24 * 3600

  mutating func clicked(_ key: String, at now: Date = Date()) {
    lastClick[key] = now
    if firstSeen[key] == nil { firstSeen[key] = now }
  }

  /// Notes icons seen in the menu bar for the first time. True if any were new.
  @discardableResult
  mutating func saw(_ keys: [String], at now: Date = Date()) -> Bool {
    let new = keys.filter { firstSeen[$0] == nil }
    for k in new { firstSeen[k] = now }
    return !new.isEmpty
  }

  /// Shown icons not clicked for `idle` (and seen at least that long ago,
  /// so a fresh install or a new app isn't judged on a day). macOS's own
  /// (`com.apple.`) are left out: most can't be tucked, and the clock is
  /// read, not clicked.
  func unused(among keys: [String], now: Date = Date()) -> [String] {
    keys.filter { key in
      guard !key.hasPrefix("com.apple."), !dismissed.contains(key),
            let seen = firstSeen[key], now.timeIntervalSince(seen) >= Self.idle else { return false }
      return lastClick[key].map { now.timeIntervalSince($0) >= Self.idle } ?? true
    }
  }

  static let key = "clickLog"

  static func load(from d: UserDefaults) -> ClickLog {
    var log = ClickLog()
    guard let raw = d.dictionary(forKey: key) else { return log }
    func dates(_ name: String) -> [String: Date] {
      BarItem.steadyKeys(((raw[name] as? [String: Double]) ?? [:]).mapValues(Date.init(timeIntervalSince1970:)))
    }
    log.lastClick = dates("lastClick")
    log.firstSeen = dates("firstSeen")
    log.dismissed = Set(((raw["dismissed"] as? [String]) ?? []).map(BarItem.steadyKey))
    return log
  }

  func save(to d: UserDefaults) {
    if self == ClickLog() { d.removeObject(forKey: Self.key); return }
    d.set([
      "lastClick": lastClick.mapValues(\.timeIntervalSince1970),
      "firstSeen": firstSeen.mapValues(\.timeIntervalSince1970),
      "dismissed": dismissed.sorted(),
    ], forKey: Self.key)
  }
}

/// Backup and move: Tuck's settings, layouts and shortcuts as one file to
/// load on another Mac. Open counts, click times and state Tuck keeps for
/// itself stay behind: they belong to this Mac.
enum SettingsBackup {
  static let format = "tuck-settings"
  static let version = 1

  /// Every key a backup carries: the settings, plus saved layouts.
  static var keys: [String] { TuckSettings.Key.all + [IconLayouts.key] }

  static func export(from d: UserDefaults) throws -> Data {
    var values: [String: Any] = [:]
    for k in keys { if let v = d.object(forKey: k) { values[k] = v } }
    let doc: [String: Any] = ["format": format, "version": version, "settings": values]
    return try PropertyListSerialization.data(fromPropertyList: doc, format: .xml, options: 0)
  }

  enum ImportError: LocalizedError {
    case notABackup
    var errorDescription: String? { L("That file isn't a Tuck settings backup.") }
  }

  /// Replaces Tuck's settings with the backup's: keys it doesn't hold go
  /// back to their defaults, and keys Tuck doesn't know are ignored.
  /// Values are checked as Tuck loads them, like a `defaults write`.
  static func restore(_ data: Data, into d: UserDefaults) throws {
    guard let doc = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
          doc["format"] as? String == format,
          let values = doc["settings"] as? [String: Any] else { throw ImportError.notABackup }
    for k in keys {
      if let v = values[k] { d.set(v, forKey: k) } else { d.removeObject(forKey: k) }
    }
  }
}
