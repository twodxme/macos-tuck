import AppKit
import os

/// The one rule that keeps Tuck from hiding itself: collapsing only makes
/// sense while the divider sits to the left of the arrow. If the user has
/// dragged them the other way round, stretching the divider would push the
/// arrow off screen with no way back.
func canCollapse(dividerMinX: CGFloat?, arrowMinX: CGFloat?) -> Bool {
  guard let d = dividerMinX, let a = arrowMinX else { return false }
  return d < a
}

/// What Tuck's own items say about collapsing.
enum LayoutCheck: Equatable {
  case ok
  /// The divider is right of the arrow: the person has to ⌘-drag it back.
  case wrongWayRound
  /// macOS hasn't put the arrow on screen. New items land at the far left
  /// of the bar, so this is usually another app's stretched divider (another
  /// copy of Tuck, say) hiding them: it passes once that app opens.
  case offScreen
}

/// The layout, from Tuck's items' window frames. Only the arrow has to be on
/// screen: a stretched divider reaches off the left edge.
func checkLayout(arrow: CGRect?, divider: CGRect?, screens: [CGRect]) -> LayoutCheck {
  guard let arrow, TuckLogic.isPlaced(arrow, screens: screens) else { return .offScreen }
  return canCollapse(dividerMinX: divider?.minX, arrowMinX: arrow.minX) ? .ok : .wrongWayRound
}

/// How wide the divider gets while collapsed. Since macOS 26/27 the menu bar
/// silently drops a status item wider than about half the screen (a 10,000
/// point divider simply vanished and hid nothing), and a divider that fits
/// entirely in the visible bar leaves macOS's own « overflow marker behind.
/// So aim just past the bar space right of the notch (or half the screen
/// without one), staying under the half-screen ceiling. Measured on a
/// 2048-point notched display: 880–1000 hide cleanly, 600 leaves «, 1024+
/// hides nothing.
func collapsedDividerLength(screenWidth: CGFloat, rightOfNotch: CGFloat?, override: Double = 0) -> CGFloat {
  if override > 0 { return CGFloat(override) }
  let ceiling = screenWidth / 2 - 40
  let target = (rightOfNotch ?? screenWidth / 2) + 50
  return max(200, min(target, ceiling))
}

/// The divider's length and the arrow's blank space while tucked away on a
/// display without a notch, so the two together reach from the arrow to
/// the front app's menu. `room` is the distance from the menu's right edge
/// to where the divider's right edge sits with no padding.
///
/// A fixed divider doesn't work there. Too short, and icons left of it sit
/// in view at the far left. Too long for the front app's menu (a browser's
/// is far wider than a terminal's), and macOS drops the divider altogether,
/// so every icon comes back. And macOS 27 drops any item half the screen
/// wide (measured on a 1920-point display: 940 kept, 960 dropped), so the
/// divider stops at `stretch` and the arrow, right against it, takes the
/// rest as padding under the same ceiling. 44 points are left by the menu:
/// the icons this hides go to macOS's « overflow menu, whose button (18
/// points and 6 of spacing) must still fit, or macOS overflows the divider
/// instead; the 20 over that is too little for any icon. 12 left dropped
/// the divider. `slack` is extra room left after macOS dropped it anyway.
func fillLayout(room: CGFloat, stretch: CGFloat, screenWidth: CGFloat, arrowWidth: CGFloat,
                padAllowed: Bool = true, slack: CGFloat = 0) -> (divider: CGFloat, pad: CGFloat) {
  let need = room - 44 - slack
  let divider = max(20, min(stretch, need))
  let rest = need - divider
  guard padAllowed, rest >= 8 else { return (divider, 0) }
  return (divider, max(0, min(rest, screenWidth / 2 - 40 - arrowWidth)))
}

/// A window as `CGWindowListCopyWindowInfo` reports it, reduced to what the
/// "is a menu open?" check needs. Bounds are in top-left-origin points.
struct WindowSnapshot: Equatable {
  var layer: Int
  var bounds: CGRect
}

/// True while some app's dropdown hangs from a menu bar: a pop-up menu
/// (layer 101) anywhere, or any floating panel touching the bottom edge of
/// one of `bars` (status item popovers), one per display, in top-left-origin
/// points. The bars' own windows (layers 24/25) and full-width strips are
/// not dropdowns.
func dropdownOpen(_ windows: [WindowSnapshot], bars: [CGRect]) -> Bool {
  windows.contains { w in
    if w.layer == 101 { return true }
    guard (3..<1000).contains(w.layer), w.layer != 24, w.layer != 25, w.bounds.height > 10 else { return false }
    return bars.contains { bar in
      w.bounds.width < bar.width - 1 && w.bounds.minX < bar.maxX && w.bounds.maxX > bar.minX
        && w.bounds.minY <= bar.maxY + 8 && w.bounds.maxY > bar.maxY
    }
  }
}

/// A menu bar icon found through Accessibility.
struct BarItem: Equatable, Sendable {
  var app: String
  var label: String
  var frame: CGRect
  var pid: pid_t
  var bundleID: String? = nil
  /// Its place, left to right, among icons of the same app with the same
  /// label (an app may have several unlabeled icons). Set by `numberSiblings`.
  var ordinal = 0
  /// macOS's own items: the identifier their menu bar item carries
  /// ("com.apple.menuextra.clock"), for hiding them with the restriction.
  var systemID: String? = nil

  /// Names this icon across scans and launches (pids and positions change).
  /// The label's numbers are left out ("CPU 13%" is "CPU #%"), so an icon
  /// showing a live reading keeps its key as the reading changes.
  var key: String { "\(bundleID ?? app)|\(Self.steadyLabel(label))|\(ordinal)" }

  /// A label with each number (12, 3.5, 9:41, 1,024) as "#": what stays the
  /// same while an icon's reading changes.
  static func steadyLabel(_ label: String) -> String {
    label.replacingOccurrences(of: #"\d+(?:[.,:]\d+)*"#, with: "#", options: .regularExpression)
  }

  /// A key saved before numbers were left out, as it reads now. Keys
  /// already steady come back unchanged.
  static func steadyKey(_ key: String) -> String {
    let parts = key.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 3 else { return key }
    return "\(parts[0])|\(steadyLabel(parts[1]))|\(parts[2])"
  }

  static func steadyKeys<T>(_ map: [String: T]) -> [String: T] {
    map.reduce(into: [:]) { out, pair in
      let k = steadyKey(pair.key)
      if out[k] == nil { out[k] = pair.value }
    }
  }

  /// What to call it in lists: its own label when it has one, else its app.
  /// System items without a label get a plain name instead of "MenuBarAgent".
  var displayName: String { Self.nickname(for: key) ?? ownName }

  /// What it's called without any nickname.
  var ownName: String {
    let l = label.trimmingCharacters(in: .whitespacesAndNewlines)
    let short = l.count > 40 ? String(l.prefix(39)) + "…" : l
    let isSystem = ["MenuBarAgent", "SystemUIServer", "ControlCenter", "Control Center"].contains(app)
    let appName = isSystem ? L("macOS icon") : app
    if short.isEmpty || short == app { return appName }
    return isSystem ? short : L("%@: %@", appName, short)
  }
}

extension BarItem {
  /// The nicknames in use (`TuckSettings.iconNicknames`), set whenever
  /// settings change; read from wherever names are shown.
  private static let nicknames = OSAllocatedUnfairLock(initialState: [String: String]())
  static func setNicknames(_ names: [String: String]) { nicknames.withLock { $0 = names } }
  static func nickname(for key: String) -> String? { nicknames.withLock { $0[key] } }
}

/// Numbers each icon among same-app, same-label siblings, left to right, so
/// `BarItem.key` and `matchItem` can tell them apart.
func numberSiblings(_ items: [BarItem]) -> [BarItem] {
  var out = items
  let groups = Dictionary(grouping: items.indices) { "\(items[$0].pid)|\(BarItem.steadyLabel(items[$0].label))" }
  for (_, indices) in groups {
    for (n, i) in indices.sorted(by: { items[$0].frame.minX < items[$1].frame.minX }).enumerated() {
      out[i].ordinal = n
    }
  }
  return out
}

/// The same icon in a fresh scan: same app, label (numbers aside) and
/// place among its siblings. Positions change between scans; those don't.
func matchItem(_ item: BarItem, in items: [BarItem]) -> Int? {
  let label = BarItem.steadyLabel(item.label)
  return items.firstIndex { $0.pid == item.pid && BarItem.steadyLabel($0.label) == label && $0.ordinal == item.ordinal }
}

/// What to call an icon known only by its saved `BarItem.key`
/// ("bundle.id|label|ordinal"), for icons not in the current scan.
func displayName(forKey key: String) -> String {
  if let nick = BarItem.nickname(for: key) { return nick }
  let parts = key.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
  guard parts.count == 3 else { return key }
  let owner = parts[0].split(separator: ".").last.map(String.init) ?? parts[0]
  // A number left out of the key shows as "…": "CPU …%".
  let base = parts[1].isEmpty ? owner : parts[1].replacingOccurrences(of: "#", with: "…")
  let n = Int(parts[2]) ?? 0
  return n > 0 ? "\(base) (\(n + 1))" : base
}

/// The icon a saved `BarItem.key` names, in a fresh scan.
func matchKey(_ key: String, in items: [BarItem]) -> Int? {
  items.firstIndex { $0.key == key }
}

/// Icons the notch hides: macOS still reports their place, under the
/// camera housing, but draws nothing there. `notch` is in the same
/// top-left-origin coordinates as Accessibility.
func itemsUnderNotch(_ items: [BarItem], notch: CGRect?) -> [BarItem] {
  guard let notch, notch.width > 0 else { return [] }
  return items.filter { $0.frame.width > 0 && $0.frame.midX > notch.minX && $0.frame.midX < notch.maxX }
}

/// Icons sitting left of the divider (tucked), nearest the divider first.
/// `hiddenDividerMinX` splits off the always-hidden section when present.
func tuckedItems(_ items: [BarItem], dividerMinX: CGFloat, hiddenDividerMinX: CGFloat? = nil) -> [BarItem] {
  items
    .filter { $0.frame.maxX <= dividerMinX + 2 && $0.frame.width > 0 }
    .filter { hiddenDividerMinX == nil || $0.frame.minX >= hiddenDividerMinX! - 2 }
    .sorted { $0.frame.minX > $1.frame.minX }
}

extension NSScreen {
  /// A notch in the top edge, where the menu bar splits around the camera.
  var hasNotch: Bool { safeAreaInsets.top > 0 }

  /// Accessibility measures from the top-left of the main display:
  /// subtract a y from this to turn it into AppKit's bottom-left one.
  static var accessibilityTop: CGFloat? { screens.first?.frame.maxY }
}
