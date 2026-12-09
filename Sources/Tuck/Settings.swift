import Foundation

/// Arrow glyphs, as SF Symbol names: (points left, points right).
enum IconStyle: String, CaseIterable, Identifiable {
  case chevron, arrow, triangle, double, dots
  var id: String { rawValue }

  var label: String {
    switch self {
    case .chevron: return L("Chevron")
    case .arrow: return L("Arrow")
    case .triangle: return L("Triangle")
    case .double: return L("Double chevron")
    case .dots: return L("Dots")
    }
  }

  var symbols: (left: String, right: String) {
    switch self {
    case .chevron: return ("chevron.left", "chevron.right")
    case .arrow: return ("arrow.left", "arrow.right")
    case .triangle: return ("arrowtriangle.left.fill", "arrowtriangle.right.fill")
    case .double: return ("chevron.left.2", "chevron.right.2")
    case .dots: return ("ellipsis", "ellipsis")
    }
  }

  /// Collapsed, the arrow points to where the hidden icons will appear (left);
  /// open, back toward the divider.
  func symbol(open: Bool) -> String { open ? symbols.right : symbols.left }
}

enum OpenOn: String, CaseIterable, Identifiable {
  case click, hover
  var id: String { rawValue }
  var label: String { self == .click ? L("Click") : L("Hover") }
}

extension TuckSettings {
  /// What the arrow's emoji field keeps of `text`: its last character (so
  /// typing or picking another replaces the one there), nothing for blank.
  /// One character, emoji sequences (flags, skin tones, families) included.
  static func arrowEmoji(from text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines).last.map(String.init) ?? ""
  }

  /// Drawn in its own colors (an emoji), rather than as a template that
  /// follows the menu bar's light or dark look (a letter, digit or symbol).
  /// How strongly the emoji is drawn: faded while open, if set to.
  static let fadedEmojiAlpha: CGFloat = 0.45
  func emojiAlpha(open: Bool) -> CGFloat { open && fadeEmojiWhenOpen ? Self.fadedEmojiAlpha : 1 }

  static func isColorEmoji(_ text: String) -> Bool {
    text.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0 == "\u{FE0F}" }
  }
}

/// Global shortcut presets. A free-form recorder would need a lot of UI for
/// little gain; these cover the common picks and avoid system shortcuts.
enum HotKeyPreset: String, CaseIterable, Identifiable {
  case none, optCmdBackslash, ctrlOptCmdT, shiftCmdBackslash, ctrlOptBackslash, optCmdSlash, ctrlOptCmdO
  var id: String { rawValue }

  var label: String {
    switch self {
    case .none: return L("None")
    case .optCmdBackslash: return "⌥⌘\\"
    case .ctrlOptCmdT: return "⌃⌥⌘T"
    case .shiftCmdBackslash: return "⇧⌘\\"
    case .ctrlOptBackslash: return "⌃⌥\\"
    case .optCmdSlash: return "⌥⌘/"
    case .ctrlOptCmdO: return "⌃⌥⌘O"
    }
  }

  var combo: HotKeyCombo? {
    let cmd = HotKeyCombo.cmd, shift = HotKeyCombo.shift, opt = HotKeyCombo.opt, ctrl = HotKeyCombo.ctrl
    let backslash: UInt32 = 0x2A, t: UInt32 = 0x11, slash: UInt32 = 0x2C, o: UInt32 = 0x1F
    switch self {
    case .none: return nil
    case .optCmdBackslash: return HotKeyCombo(keyCode: backslash, modifiers: opt | cmd)
    case .ctrlOptCmdT: return HotKeyCombo(keyCode: t, modifiers: ctrl | opt | cmd)
    case .shiftCmdBackslash: return HotKeyCombo(keyCode: backslash, modifiers: shift | cmd)
    case .ctrlOptBackslash: return HotKeyCombo(keyCode: backslash, modifiers: ctrl | opt)
    case .optCmdSlash: return HotKeyCombo(keyCode: slash, modifiers: opt | cmd)
    case .ctrlOptCmdO: return HotKeyCombo(keyCode: o, modifiers: ctrl | opt | cmd)
    }
  }
}

/// Menu bar icon spacing, written to the macOS-wide preferences
/// `NSStatusItemSpacing` / `NSStatusItemSelectionPadding` (current host).
/// Apps read them at launch, so it takes effect as they relaunch, fully
/// after logging out. Tighter spacing fits more icons beside the notch.
enum IconSpacing: String, CaseIterable, Identifiable {
  case system, compact, tight
  var id: String { rawValue }
  var label: String {
    switch self {
    case .system: return L("macOS default")
    case .compact: return L("Compact")
    case .tight: return L("Tight")
    }
  }
  /// (spacing, selection padding), or nil to remove the override.
  var values: (spacing: Int, padding: Int)? {
    switch self {
    case .system: return nil
    case .compact: return (8, 8)
    case .tight: return (4, 4)
    }
  }
}

/// A key and Carbon modifier mask: a global shortcut.
struct HotKeyCombo: Equatable, Sendable {
  var keyCode: UInt32
  var modifiers: UInt32

  static let cmd: UInt32 = 1 << 8, shift: UInt32 = 1 << 9, opt: UInt32 = 1 << 11, ctrl: UInt32 = 1 << 12

  /// Virtual key codes (ANSI layout) for the names a custom shortcut may use.
  static let keyCodes: [String: UInt32] = {
    var k: [String: UInt32] = [
      "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07, "c": 0x08, "v": 0x09,
      "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "y": 0x10, "t": 0x11, "o": 0x1F, "u": 0x20, "i": 0x22,
      "p": 0x23, "l": 0x25, "j": 0x26, "k": 0x28, "n": 0x2D, "m": 0x2E,
      "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "5": 0x17, "6": 0x16, "7": 0x1A, "8": 0x1C, "9": 0x19, "0": 0x1D,
      "-": 0x1B, "=": 0x18, "[": 0x21, "]": 0x1E, "'": 0x27, ";": 0x29, "\\": 0x2A, ",": 0x2B, "/": 0x2C, ".": 0x2F, "`": 0x32,
      "space": 0x31, "return": 0x24, "tab": 0x30, "escape": 0x35, "delete": 0x33,
      "left": 0x7B, "right": 0x7C, "down": 0x7D, "up": 0x7E,
    ]
    let f: [UInt32] = [0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F]
    for (i, code) in f.enumerated() { k["f\(i + 1)"] = code }
    k["backslash"] = 0x2A; k["slash"] = 0x2C; k["comma"] = 0x2B; k["period"] = 0x2F
    return k
  }()

  /// Parses "ctrl+opt+space" style text (also cmd/command, opt/option/alt,
  /// ctrl/control, shift). Needs at least one of ⌘, ⌥ or ⌃: a bare key or
  /// ⇧-key would swallow ordinary typing system-wide.
  init?(parsing text: String) {
    let parts = text.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
    guard let keyName = parts.last, let code = HotKeyCombo.keyCodes[keyName] else { return nil }
    var mods: UInt32 = 0
    for m in parts.dropLast() {
      switch m {
      case "cmd", "command": mods |= HotKeyCombo.cmd
      case "opt", "option", "alt": mods |= HotKeyCombo.opt
      case "ctrl", "control": mods |= HotKeyCombo.ctrl
      case "shift": mods |= HotKeyCombo.shift
      default: return nil
      }
    }
    guard mods & (HotKeyCombo.cmd | HotKeyCombo.opt | HotKeyCombo.ctrl) != 0 else { return nil }
    self.init(keyCode: code, modifiers: mods)
  }

  init(keyCode: UInt32, modifiers: UInt32) {
    self.keyCode = keyCode
    self.modifiers = modifiers
  }

  /// ⌃⌥1 … ⌃⌥9: the shortcuts that open a single tucked icon.
  static func iconSlot(_ n: Int) -> HotKeyCombo? {
    guard TuckSettings.iconSlots.contains(n), let code = keyCodes[String(n)] else { return nil }
    return HotKeyCombo(keyCode: code, modifiers: ctrl | opt)
  }

  /// ⌃⌥⇧n, applying a saved layout.
  static func layoutSlot(_ n: Int) -> HotKeyCombo? {
    guard TuckSettings.iconSlots.contains(n), let code = keyCodes[String(n)] else { return nil }
    return HotKeyCombo(keyCode: code, modifiers: ctrl | opt | shift)
  }
}

/// Every setting, read from and written to UserDefaults, validated so a bad
/// value written with `defaults write` lands on the default instead of
/// breaking the app. Pure logic lives here so tests can cover it.
struct TuckSettings: Equatable {
  var openOn: OpenOn = .click
  var autoHide = true
  var autoHideSeconds = 10
  var startOpen = false
  var iconStyle: IconStyle = .chevron
  /// An emoji (or any one character) drawn in place of the arrow, open and
  /// tucked away alike; empty for the arrow `iconStyle` picks.
  var arrowEmoji = ""
  /// The emoji is drawn faded while open, so open and tucked away look
  /// different (an emoji doesn't turn around like the arrow).
  var fadeEmojiWhenOpen = true
  var showDivider = true
  var showTooltip = true
  var hotKey: HotKeyPreset = .optCmdBackslash
  /// Tuck away as soon as another app comes to the front.
  var collapseOnAppSwitch = true
  /// Open while ⌘-dragging icons in the menu bar, so they can be dropped
  /// into the tucked area. Off by default: it listens for mouse presses.
  var openWhileDragging = false
  /// A second, always-hidden section left of the tucked one; ⌥-click the
  /// arrow (or use tuck://all) to show it.
  var alwaysHidden = false
  /// Count, list and quick-open tucked icons. Needs Accessibility.
  var trackTucked = false
  var showCount = true
  var quickOpenHotKey: HotKeyPreset = .none
  var spacing: IconSpacing = .system
  /// Don't tuck away by itself (at launch, on a timer, on app switch) while
  /// the menu bar is on a display without a notch, where there's room.
  var keepOpenWithoutNotch = false
  /// On a display without a notch, size the tucked-away divider (and the
  /// arrow's blank space) to the front app's menu, so icons neither sit at
  /// the far left nor all come back when an app with a long menu comes
  /// forward (see `fillLayout`). Needs Accessibility, to measure the menu.
  var fillWithoutNotch = true
  /// On macOS 27, take tucked icons off the menu bar with macOS's own
  /// visibility restriction instead of pushing them past the divider, so
  /// macOS shows no « button for them (see `MenuBarRestriction`). Needs
  /// Accessibility, to see which apps' icons are shown.
  var hideWithMacOS = true
  /// When macOS can't keep a shown app's icons on the bar while it hides
  /// the tucked ones (iStat Menus before 7.5.1), hide that app too while
  /// tucked away rather than fall back to the divider and its « button.
  /// Open, the divider still hides, so every shown icon shows.
  var hideUnkeepable = false
  /// When an app Tuck hasn't seen add an icon launches, peek so its new
  /// icon (which macOS puts at the far left, behind the divider) is seen.
  /// Needs tracking.
  var revealNewIcons = true
  /// Offer to untuck an icon opened often (counts stay on this Mac).
  var suggestUntuck = true
  /// Say in the menu when icons are hidden behind the notch.
  var warnAboutNotch = true
  /// Ask GitHub for a newer Tuck once a day. Off by default: Tuck stays
  /// off the network unless asked.
  var autoCheckUpdates = false
  /// Install a newer Tuck found by those checks without asking (only when
  /// it can verify the download; see `Updater`).
  var autoInstallUpdates = false
  /// Tucked icons with a shortcut of their own: `BarItem.key` → n, for ⌃⌥n.
  var iconShortcuts: [String: Int] = [:]
  /// Saved layouts with a shortcut: layout name → n, for ⌃⌥⇧n.
  var layoutShortcuts: [String: Int] = [:]
  /// Expert override for the collapsed divider width (points; 0 = automatic),
  /// for displays where the automatic width doesn't hide everything. Only
  /// settable with `defaults write`, never from the UI.
  var collapsedLengthOverride: Double = 0
  /// Expert override for the main shortcut ("ctrl+opt+space"), beyond the
  /// presets. Only settable with `defaults write`.
  var customHotKey: HotKeyCombo?

  static let secondsRange = 1...300
  static let iconSlots = 1...9

  enum Key {
    static let openOn = "openOn", autoHide = "autoHide", autoHideSeconds = "autoHideSeconds"
    static let startOpen = "startOpen", iconStyle = "iconStyle", showDivider = "showDivider"
    static let arrowEmoji = "arrowEmoji", fadeEmojiWhenOpen = "fadeEmojiWhenOpen"
    static let showTooltip = "showTooltip", hotKey = "hotKey"
    static let collapseOnAppSwitch = "collapseOnAppSwitch", openWhileDragging = "openWhileDragging"
    static let alwaysHidden = "alwaysHidden", trackTucked = "trackTucked", showCount = "showCount"
    static let quickOpenHotKey = "quickOpenHotKey", spacing = "spacing"
    static let keepOpenWithoutNotch = "keepOpenWithoutNotch", revealNewIcons = "revealNewIcons"
    static let fillWithoutNotch = "fillWithoutNotch", hideWithMacOS = "hideWithMacOS"
    static let hideUnkeepable = "hideUnkeepable"
    static let layoutShortcuts = "layoutShortcuts"
    static let iconShortcuts = "iconShortcuts", suggestUntuck = "suggestUntuck", warnAboutNotch = "warnAboutNotch"
    static let autoCheckUpdates = "autoCheckUpdates", autoInstallUpdates = "autoInstallUpdates"
    static let collapsedLength = "collapsedLength", customHotKey = "customHotKey"
    /// Every key a setting is loaded from, for watching `defaults write`.
    static let all = [openOn, autoHide, autoHideSeconds, startOpen, iconStyle, arrowEmoji, fadeEmojiWhenOpen, showDivider, showTooltip, hotKey,
                      collapseOnAppSwitch, openWhileDragging, alwaysHidden, trackTucked, showCount,
                      quickOpenHotKey, spacing, keepOpenWithoutNotch, fillWithoutNotch, hideWithMacOS, hideUnkeepable, revealNewIcons, iconShortcuts,
                      layoutShortcuts,
                      suggestUntuck, warnAboutNotch, autoCheckUpdates, autoInstallUpdates,
                      collapsedLength, customHotKey]
  }

  static func clampSeconds(_ value: Int) -> Int {
    min(secondsRange.upperBound, max(secondsRange.lowerBound, value))
  }

  static func load(from d: UserDefaults) -> TuckSettings {
    var s = TuckSettings()
    func bool(_ key: String, _ fallback: Bool) -> Bool { d.object(forKey: key) == nil ? fallback : d.bool(forKey: key) }
    s.openOn = OpenOn(rawValue: d.string(forKey: Key.openOn) ?? "") ?? s.openOn
    s.autoHide = bool(Key.autoHide, s.autoHide)
    if d.object(forKey: Key.autoHideSeconds) != nil {
      s.autoHideSeconds = clampSeconds(d.integer(forKey: Key.autoHideSeconds))
    }
    s.startOpen = bool(Key.startOpen, s.startOpen)
    s.iconStyle = IconStyle(rawValue: d.string(forKey: Key.iconStyle) ?? "") ?? s.iconStyle
    s.arrowEmoji = Self.arrowEmoji(from: d.string(forKey: Key.arrowEmoji) ?? "")
    s.fadeEmojiWhenOpen = bool(Key.fadeEmojiWhenOpen, s.fadeEmojiWhenOpen)
    s.showDivider = bool(Key.showDivider, s.showDivider)
    s.showTooltip = bool(Key.showTooltip, s.showTooltip)
    s.hotKey = HotKeyPreset(rawValue: d.string(forKey: Key.hotKey) ?? "") ?? s.hotKey
    s.collapseOnAppSwitch = bool(Key.collapseOnAppSwitch, s.collapseOnAppSwitch)
    s.openWhileDragging = bool(Key.openWhileDragging, s.openWhileDragging)
    s.alwaysHidden = bool(Key.alwaysHidden, s.alwaysHidden)
    s.trackTucked = bool(Key.trackTucked, s.trackTucked)
    s.showCount = bool(Key.showCount, s.showCount)
    s.quickOpenHotKey = HotKeyPreset(rawValue: d.string(forKey: Key.quickOpenHotKey) ?? "") ?? s.quickOpenHotKey
    s.spacing = IconSpacing(rawValue: d.string(forKey: Key.spacing) ?? "") ?? s.spacing
    s.keepOpenWithoutNotch = bool(Key.keepOpenWithoutNotch, s.keepOpenWithoutNotch)
    s.fillWithoutNotch = bool(Key.fillWithoutNotch, s.fillWithoutNotch)
    s.hideWithMacOS = bool(Key.hideWithMacOS, s.hideWithMacOS)
    s.hideUnkeepable = bool(Key.hideUnkeepable, s.hideUnkeepable)
    s.revealNewIcons = bool(Key.revealNewIcons, s.revealNewIcons)
    s.suggestUntuck = bool(Key.suggestUntuck, s.suggestUntuck)
    s.warnAboutNotch = bool(Key.warnAboutNotch, s.warnAboutNotch)
    s.autoCheckUpdates = bool(Key.autoCheckUpdates, s.autoCheckUpdates)
    s.autoInstallUpdates = bool(Key.autoInstallUpdates, s.autoInstallUpdates)
    s.iconShortcuts = validIconShortcuts(d.dictionary(forKey: Key.iconShortcuts) ?? [:])
    s.layoutShortcuts = validIconShortcuts(d.dictionary(forKey: Key.layoutShortcuts) ?? [:])
    let override = d.double(forKey: Key.collapsedLength)
    s.collapsedLengthOverride = (100...5000).contains(override) ? override : 0
    s.customHotKey = d.string(forKey: Key.customHotKey).flatMap(HotKeyCombo.init(parsing:))
    return s
  }

  /// Keeps entries whose slot is 1–9, one per slot (icons or layouts).
  static func validIconShortcuts(_ raw: [String: Any]) -> [String: Int] {
    var out: [String: Int] = [:], taken = Set<Int>()
    for (key, value) in raw.sorted(by: { $0.key < $1.key }) {
      guard let n = value as? Int, iconSlots.contains(n), !taken.contains(n) else { continue }
      out[key] = n
      taken.insert(n)
    }
    return out
  }

  /// Writes only what differs from the defaults and removes the rest, so a
  /// later version's better default still reaches people who once changed
  /// some other setting. Expert keys are hand-set and never touched.
  func save(to d: UserDefaults) {
    let base = TuckSettings()
    func put<T: Equatable>(_ value: T, _ fallback: T, _ key: String, _ stored: Any) {
      if value == fallback { d.removeObject(forKey: key) } else { d.set(stored, forKey: key) }
    }
    put(openOn, base.openOn, Key.openOn, openOn.rawValue)
    put(autoHide, base.autoHide, Key.autoHide, autoHide)
    let seconds = TuckSettings.clampSeconds(autoHideSeconds)
    put(seconds, base.autoHideSeconds, Key.autoHideSeconds, seconds)
    put(startOpen, base.startOpen, Key.startOpen, startOpen)
    put(iconStyle, base.iconStyle, Key.iconStyle, iconStyle.rawValue)
    put(arrowEmoji, base.arrowEmoji, Key.arrowEmoji, arrowEmoji)
    put(fadeEmojiWhenOpen, base.fadeEmojiWhenOpen, Key.fadeEmojiWhenOpen, fadeEmojiWhenOpen)
    put(showDivider, base.showDivider, Key.showDivider, showDivider)
    put(showTooltip, base.showTooltip, Key.showTooltip, showTooltip)
    put(hotKey, base.hotKey, Key.hotKey, hotKey.rawValue)
    put(collapseOnAppSwitch, base.collapseOnAppSwitch, Key.collapseOnAppSwitch, collapseOnAppSwitch)
    put(openWhileDragging, base.openWhileDragging, Key.openWhileDragging, openWhileDragging)
    put(alwaysHidden, base.alwaysHidden, Key.alwaysHidden, alwaysHidden)
    put(trackTucked, base.trackTucked, Key.trackTucked, trackTucked)
    put(showCount, base.showCount, Key.showCount, showCount)
    put(quickOpenHotKey, base.quickOpenHotKey, Key.quickOpenHotKey, quickOpenHotKey.rawValue)
    put(spacing, base.spacing, Key.spacing, spacing.rawValue)
    put(keepOpenWithoutNotch, base.keepOpenWithoutNotch, Key.keepOpenWithoutNotch, keepOpenWithoutNotch)
    put(fillWithoutNotch, base.fillWithoutNotch, Key.fillWithoutNotch, fillWithoutNotch)
    put(hideWithMacOS, base.hideWithMacOS, Key.hideWithMacOS, hideWithMacOS)
    put(hideUnkeepable, base.hideUnkeepable, Key.hideUnkeepable, hideUnkeepable)
    put(revealNewIcons, base.revealNewIcons, Key.revealNewIcons, revealNewIcons)
    put(suggestUntuck, base.suggestUntuck, Key.suggestUntuck, suggestUntuck)
    put(warnAboutNotch, base.warnAboutNotch, Key.warnAboutNotch, warnAboutNotch)
    put(autoCheckUpdates, base.autoCheckUpdates, Key.autoCheckUpdates, autoCheckUpdates)
    put(autoInstallUpdates, base.autoInstallUpdates, Key.autoInstallUpdates, autoInstallUpdates)
    put(iconShortcuts, base.iconShortcuts, Key.iconShortcuts, iconShortcuts)
    put(layoutShortcuts, base.layoutShortcuts, Key.layoutShortcuts, layoutShortcuts)
    // collapsedLengthOverride and customHotKey are never written: they stay
    // hand-set expert keys.
  }

  /// The main shortcut: the expert override if set, else the preset.
  var toggleCombo: HotKeyCombo? { customHotKey ?? hotKey.combo }

  /// The quick-open shortcut, unless it clashes with the main one.
  var effectiveQuickOpenHotKey: HotKeyPreset {
    quickOpenHotKey.combo == nil || quickOpenHotKey.combo == toggleCombo ? .none : quickOpenHotKey
  }

  /// What the main shortcut is called in Settings and the menu.
  var hotKeyLabel: String? {
    if customHotKey != nil { return L("Custom") }
    return hotKey == .none ? nil : hotKey.label
  }

  func tooltip(open: Bool) -> String {
    let first = open ? L("Tuck icons away") : L("Show tucked icons")
    let second: String
    switch (openOn, autoHide) {
    case (.hover, _): second = L("Opens while the pointer is over it")
    case (.click, true): second = autoHideSeconds == 1 ? L("Tucks itself away after 1 second")
                                                       : L("Tucks itself away after %d seconds", autoHideSeconds)
    case (.click, false): second = L("Stays open until you close it")
    }
    let third = alwaysHidden ? L("⌥-click to show hidden icons too") + "\n" : ""
    return "\(first)\n\(second)\n\(third)" + L("Right-click for Tuck's menu")
  }
}

/// The one rule that keeps Tuck from hiding itself: collapsing only makes
/// sense while the divider sits to the left of the arrow. If the user has
/// dragged them the other way round, stretching the divider would push the
/// arrow off screen with no way back.
func canCollapse(dividerMinX: CGFloat?, arrowMinX: CGFloat?) -> Bool {
  guard let d = dividerMinX, let a = arrowMinX else { return false }
  return d < a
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

  /// Names this icon across scans and launches (pids and positions change).
  var key: String { "\(bundleID ?? app)|\(label)|\(ordinal)" }

  /// What to call it in lists: its own label when it has one, else its app.
  /// System items without a label get a plain name instead of "MenuBarAgent".
  var displayName: String {
    let l = label.trimmingCharacters(in: .whitespacesAndNewlines)
    let short = l.count > 40 ? String(l.prefix(39)) + "…" : l
    let isSystem = ["MenuBarAgent", "SystemUIServer", "ControlCenter", "Control Center"].contains(app)
    let appName = isSystem ? L("System item") : app
    if short.isEmpty || short == app { return appName }
    return isSystem ? short : "\(appName): \(short)"
  }
}

/// Numbers each icon among same-app, same-label siblings, left to right, so
/// `BarItem.key` and `matchItem` can tell them apart.
func numberSiblings(_ items: [BarItem]) -> [BarItem] {
  var out = items
  let groups = Dictionary(grouping: items.indices) { "\(items[$0].pid)|\(items[$0].label)" }
  for (_, indices) in groups {
    for (n, i) in indices.sorted(by: { items[$0].frame.minX < items[$1].frame.minX }).enumerated() {
      out[i].ordinal = n
    }
  }
  return out
}

/// The same icon in a fresh scan: same app, label and place among its
/// siblings. Positions change between scans; those three don't.
func matchItem(_ item: BarItem, in items: [BarItem]) -> Int? {
  items.firstIndex { $0.pid == item.pid && $0.label == item.label && $0.ordinal == item.ordinal }
}

/// What to call an icon known only by its saved `BarItem.key`
/// ("bundle.id|label|ordinal"), for icons not in the current scan.
func displayName(forKey key: String) -> String {
  let parts = key.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
  guard parts.count == 3 else { return key }
  let owner = parts[0].split(separator: ".").last.map(String.init) ?? parts[0]
  let base = parts[1].isEmpty ? owner : parts[1]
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
