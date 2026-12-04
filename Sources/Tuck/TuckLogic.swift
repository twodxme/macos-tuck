import CoreGraphics
import Foundation

/// Tuck's state: tucked away, open, or open with the always-hidden
/// section showing too.
enum Mode: Equatable, Sendable {
  case collapsed, open, all
  var expanded: Bool { self != .collapsed }
}

/// The decisions behind Tuck's state machine, free of AppKit, so tests can
/// cover them. `StatusController` asks these and carries out the answers:
/// lengths, timers, listeners.
enum TuckLogic {
  /// Click or shortcut: open if tucked, tuck away if open.
  static func toggled(_ mode: Mode) -> Mode { mode.expanded ? .collapsed : .open }

  /// ⌥-click: show the always-hidden section too, or back to plain open.
  /// Without that section it's an ordinary toggle.
  static func toggledAll(_ mode: Mode, hasHiddenSection: Bool) -> Mode {
    guard hasHiddenSection else { return toggled(mode) }
    return mode == .all ? .open : .all
  }

  /// Where "expand" lands: open, unless the hidden section is already out.
  static func expanded(from mode: Mode) -> Mode { mode == .all ? .all : .open }

  enum Length: Equatable { case fit, stretch }

  /// How long each divider is in a mode. The hidden divider stretches only
  /// while plain open, and only when it sits left of the divider.
  static func lengths(_ mode: Mode, hiddenSectionOK: Bool) -> (divider: Length, hidden: Length) {
    switch mode {
    case .collapsed: return (.stretch, .fit)
    case .open: return (.fit, hiddenSectionOK ? .stretch : .fit)
    case .all: return (.fit, .fit)
    }
  }

  /// How long the shortcut must be held to count as a peek, not a tap.
  static let peekThreshold: TimeInterval = 0.35

  /// On release: was that a peek from tucked away, to be put back?
  static func peekEnds(wasCollapsed: Bool, heldFor: TimeInterval) -> Bool {
    wasCollapsed && heldFor > peekThreshold
  }

  /// When the auto-hide timer fires: never tuck away under the pointer or
  /// out from under an open menu; try again shortly instead.
  static func autoHideShouldWait(pointerInBar: Bool, menuOpen: Bool) -> Bool {
    pointerInBar || menuOpen
  }

  enum HoverStep: Equatable {
    case check(after: TimeInterval)
    case collapse
  }

  /// Hover mode, checked while open: quick while the pointer may be leaving,
  /// slow while a dropdown holds Tuck open, tuck away once the pointer has
  /// been off the menu bar for a moment.
  static func hoverStep(pointerInBar: Bool, menuOpen: Bool, sinceInBar: TimeInterval) -> HoverStep {
    if pointerInBar { return .check(after: 0.15) }
    if menuOpen { return .check(after: 0.6) }
    return sinceInBar > 0.45 ? .collapse : .check(after: 0.15)
  }

  /// May Tuck tuck away by itself (launch, timer, app switch, hover)? Not on
  /// a display without a notch when the person asked to keep it open there.
  /// A click or the shortcut always may.
  static func mayCollapseOnItsOwn(keepOpenWithoutNotch: Bool, screenHasNotch: Bool) -> Bool {
    !keepOpenWithoutNotch || screenHasNotch
  }

  /// Has the menu bar placed this status item yet? Fresh items report
  /// x = 0 until it has. A display left of the main one has negative x, so
  /// this checks for the placeholder and for landing on a screen, not for
  /// x > 0. Frames are in AppKit's bottom-left-origin screen coordinates.
  static func isPlaced(_ frame: CGRect, screens: [CGRect]) -> Bool {
    guard frame.width > 0, frame.minX != 0 else { return false }
    let mid = CGPoint(x: frame.midX, y: frame.midY)
    return screens.contains { $0.insetBy(dx: -1, dy: -1).contains(mid) }
  }

  /// Should a launch of this app make Tuck peek for a new icon? Only apps
  /// that run without a Dock icon (menu bar apps) that Tuck hasn't seen own
  /// an icon before: an app it knows already puts its icon back where it was.
  static func shouldRevealNewIcon(isAccessoryApp: Bool, bundleID: String?, known: Set<String>) -> Bool {
    guard isAccessoryApp, let bundleID else { return false }
    return !known.contains(bundleID)
  }
}

/// Which tucked icons get opened often, kept on this Mac only, so Tuck can
/// suggest moving one back into view. A week of open times per icon key.
struct UsageLog: Equatable {
  var opens: [String: [Date]] = [:]
  var dismissed: Set<String> = []

  static let window: TimeInterval = 7 * 24 * 3600
  static let threshold = 5

  mutating func record(_ key: String, at now: Date = Date()) {
    opens[key, default: []].append(now)
    trim(now: now)
  }

  mutating func trim(now: Date = Date()) {
    for (k, dates) in opens {
      let recent = dates.filter { now.timeIntervalSince($0) < Self.window }
      opens[k] = recent.isEmpty ? nil : recent
    }
  }

  /// The most-opened icon among `candidates` worth suggesting, if any.
  func suggestion(among candidates: [String], now: Date = Date()) -> String? {
    candidates
      .filter { !dismissed.contains($0) }
      .map { k in (k, (opens[k] ?? []).filter { now.timeIntervalSince($0) < Self.window }.count) }
      .filter { $0.1 >= Self.threshold }
      .max { $0.1 < $1.1 }?.0
  }

  // Stored in Tuck's defaults as plain property-list values.
  static let opensKey = "usageOpens", dismissedKey = "usageDismissed"

  static func load(from d: UserDefaults) -> UsageLog {
    var log = UsageLog()
    for (k, v) in d.dictionary(forKey: opensKey) ?? [:] {
      if let times = v as? [Double] { log.opens[k] = times.map(Date.init(timeIntervalSince1970:)) }
    }
    log.dismissed = Set(d.stringArray(forKey: dismissedKey) ?? [])
    log.trim()
    return log
  }

  func save(to d: UserDefaults) {
    if opens.isEmpty { d.removeObject(forKey: Self.opensKey) } else {
      d.set(opens.mapValues { $0.map(\.timeIntervalSince1970) }, forKey: Self.opensKey)
    }
    if dismissed.isEmpty { d.removeObject(forKey: Self.dismissedKey) } else {
      d.set(dismissed.sorted(), forKey: Self.dismissedKey)
    }
  }
}
