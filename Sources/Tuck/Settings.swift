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

  /// How strongly the emoji is drawn: faded while open, if set to.
  static let fadedEmojiAlpha: CGFloat = 0.45
  func emojiAlpha(open: Bool) -> CGFloat { open && fadeEmojiWhenOpen ? Self.fadedEmojiAlpha : 1 }

  /// Drawn in its own colors (an emoji), rather than as a template that
  /// follows the menu bar's light or dark look (a letter, digit or symbol).
  static func isColorEmoji(_ text: String) -> Bool {
    text.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0 == "\u{FE0F}" }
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

/// Every setting, read from and written to UserDefaults, validated so a bad
/// value written with `defaults write` lands on the default instead of
/// breaking the app. Pure logic lives here so tests can cover it.
struct TuckSettings: Equatable {
  var openOn: OpenOn = .click
  var autoHide = true
  var autoHideSeconds = 10
  /// Auto-hide waits a moment after the pointer leaves the menu bar or a
  /// menu closes, rather than tucking away at once.
  var autoHideGrace = true
  /// After an update, show what's new in Tuck's menu once.
  var showWhatsNew = true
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
  /// Tuck's menu shows tucked icons as a grid of app icons, not names.
  var tuckedAsIcons = false
  /// Offer to tuck away shown icons not clicked in a month (click times
  /// stay on this Mac). Needs tracking: it listens for clicks in the menu bar.
  var suggestTucking = true
  /// Saved layouts as one-click buttons in Tuck's menu.
  var layoutsInMenu = true
  /// "Change by itself": layouts applied when the Mac's situation changes,
  /// first matching rule wins (see `LayoutRule`).
  var layoutRules: [LayoutRule] = []
  /// The layout applied when no rule holds; empty leaves things as they are.
  var layoutOtherwise = ""
  /// Tidy on schedule: once a week, when no rule holds, apply this layout
  /// again, so icons dragged across since drift back. Empty: off.
  var tidyLayout = ""
  /// On macOS 27, hide macOS's own items (Wi-Fi, battery, clock…) dragged
  /// left of the divider too, while tucked away with the restriction.
  var hideTuckedSystemItems = true
  /// On macOS 27, while tucked away, show the front app's own icons.
  var showFrontAppIcons = false
  /// Say in the menu why the « is back while a camera or microphone is on.
  var explainCallPause = true
  /// Turn on the Clean Bar by itself while the screen is mirrored (to a
  /// projector or TV), and off again after.
  var cleanBarWhenMirroring = true
  /// How long "Show for a while" brings a tucked icon out, in minutes.
  var showForMinutes = 10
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
  /// Names the person gave icons: `BarItem.key` → nickname, shown in
  /// Tuck's lists instead of the icon's own name.
  var iconNicknames: [String: String] = [:]
  /// Expert override for the collapsed divider width (points; 0 = automatic),
  /// for displays where the automatic width doesn't hide everything. Only
  /// settable with `defaults write`, never from the UI.
  var collapsedLengthOverride: Double = 0
  /// Expert override for the main shortcut ("ctrl+opt+space"), beyond the
  /// presets. Only settable with `defaults write`.
  var customHotKey: HotKeyCombo?

  static let secondsRange = 1...300
  static let minutesRange = 1...240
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
    static let suggestTucking = "suggestTucking", layoutsInMenu = "layoutsInMenu"
    static let layoutRules = "layoutRules", layoutOtherwise = "layoutOtherwise"
    static let tidyLayout = "tidyLayout", hideTuckedSystemItems = "hideTuckedSystemItems"
    static let showFrontAppIcons = "showFrontAppIcons", showForMinutes = "showForMinutes"
    static let explainCallPause = "explainCallPause", cleanBarWhenMirroring = "cleanBarWhenMirroring"
    static let iconNicknames = "iconNicknames", autoHideGrace = "autoHideGrace", showWhatsNew = "showWhatsNew"
    static let iconShortcuts = "iconShortcuts", suggestUntuck = "suggestUntuck", warnAboutNotch = "warnAboutNotch"
    static let tuckedAsIcons = "tuckedAsIcons"
    static let autoCheckUpdates = "autoCheckUpdates", autoInstallUpdates = "autoInstallUpdates"
    static let collapsedLength = "collapsedLength", customHotKey = "customHotKey"
    /// Every key a setting is loaded from, for watching `defaults write`.
    static let all = [openOn, autoHide, autoHideSeconds, startOpen, iconStyle, arrowEmoji, fadeEmojiWhenOpen, showDivider, showTooltip, hotKey,
                      collapseOnAppSwitch, openWhileDragging, alwaysHidden, trackTucked, showCount,
                      quickOpenHotKey, spacing, keepOpenWithoutNotch, fillWithoutNotch, hideWithMacOS, hideUnkeepable, revealNewIcons, iconShortcuts,
                      layoutShortcuts, suggestTucking, layoutsInMenu, layoutRules, layoutOtherwise,
                      tidyLayout, hideTuckedSystemItems, showFrontAppIcons, showForMinutes, explainCallPause, cleanBarWhenMirroring, iconNicknames, autoHideGrace, showWhatsNew,
                      suggestUntuck, warnAboutNotch, tuckedAsIcons, autoCheckUpdates, autoInstallUpdates,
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
    s.autoHideGrace = bool(Key.autoHideGrace, s.autoHideGrace)
    s.showWhatsNew = bool(Key.showWhatsNew, s.showWhatsNew)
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
    s.tuckedAsIcons = bool(Key.tuckedAsIcons, s.tuckedAsIcons)
    s.suggestTucking = bool(Key.suggestTucking, s.suggestTucking)
    s.layoutsInMenu = bool(Key.layoutsInMenu, s.layoutsInMenu)
    s.layoutRules = (d.array(forKey: Key.layoutRules) ?? []).compactMap(LayoutRule.init(plist:))
    s.layoutOtherwise = d.string(forKey: Key.layoutOtherwise) ?? ""
    s.tidyLayout = d.string(forKey: Key.tidyLayout) ?? ""
    s.hideTuckedSystemItems = bool(Key.hideTuckedSystemItems, s.hideTuckedSystemItems)
    s.showFrontAppIcons = bool(Key.showFrontAppIcons, s.showFrontAppIcons)
    s.explainCallPause = bool(Key.explainCallPause, s.explainCallPause)
    s.cleanBarWhenMirroring = bool(Key.cleanBarWhenMirroring, s.cleanBarWhenMirroring)
    if d.object(forKey: Key.showForMinutes) != nil {
      s.showForMinutes = min(minutesRange.upperBound, max(minutesRange.lowerBound, d.integer(forKey: Key.showForMinutes)))
    }
    s.autoCheckUpdates = bool(Key.autoCheckUpdates, s.autoCheckUpdates)
    s.autoInstallUpdates = bool(Key.autoInstallUpdates, s.autoInstallUpdates)
    s.iconShortcuts = validIconShortcuts(BarItem.steadyKeys(d.dictionary(forKey: Key.iconShortcuts) ?? [:]))
    s.layoutShortcuts = validIconShortcuts(d.dictionary(forKey: Key.layoutShortcuts) ?? [:])
    s.iconNicknames = validNicknames(BarItem.steadyKeys(d.dictionary(forKey: Key.iconNicknames) ?? [:]))
    let override = d.double(forKey: Key.collapsedLength)
    s.collapsedLengthOverride = (100...5000).contains(override) ? override : 0
    s.customHotKey = d.string(forKey: Key.customHotKey).flatMap(HotKeyCombo.init(parsing:))
    return s
  }

  /// Longest nickname kept, in characters.
  static let nicknameLimit = 40

  /// A nickname as typed, tidied: trimmed and cut to `nicknameLimit`; nil
  /// when nothing's left, which means "use the icon's own name".
  static func nickname(_ raw: String) -> String? {
    let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    return t.isEmpty ? nil : String(t.prefix(nicknameLimit))
  }

  static func validNicknames(_ raw: [String: Any]) -> [String: String] {
    raw.reduce(into: [:]) { out, pair in
      if let s = pair.value as? String, let n = nickname(s) { out[pair.key] = n }
    }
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
    put(tuckedAsIcons, base.tuckedAsIcons, Key.tuckedAsIcons, tuckedAsIcons)
    put(suggestTucking, base.suggestTucking, Key.suggestTucking, suggestTucking)
    put(layoutsInMenu, base.layoutsInMenu, Key.layoutsInMenu, layoutsInMenu)
    put(layoutRules, base.layoutRules, Key.layoutRules, layoutRules.map(\.plist))
    put(layoutOtherwise, base.layoutOtherwise, Key.layoutOtherwise, layoutOtherwise)
    put(tidyLayout, base.tidyLayout, Key.tidyLayout, tidyLayout)
    put(hideTuckedSystemItems, base.hideTuckedSystemItems, Key.hideTuckedSystemItems, hideTuckedSystemItems)
    put(showFrontAppIcons, base.showFrontAppIcons, Key.showFrontAppIcons, showFrontAppIcons)
    put(explainCallPause, base.explainCallPause, Key.explainCallPause, explainCallPause)
    put(cleanBarWhenMirroring, base.cleanBarWhenMirroring, Key.cleanBarWhenMirroring, cleanBarWhenMirroring)
    put(showForMinutes, base.showForMinutes, Key.showForMinutes, showForMinutes)
    put(autoCheckUpdates, base.autoCheckUpdates, Key.autoCheckUpdates, autoCheckUpdates)
    put(autoInstallUpdates, base.autoInstallUpdates, Key.autoInstallUpdates, autoInstallUpdates)
    put(iconShortcuts, base.iconShortcuts, Key.iconShortcuts, iconShortcuts)
    put(layoutShortcuts, base.layoutShortcuts, Key.layoutShortcuts, layoutShortcuts)
    put(iconNicknames, base.iconNicknames, Key.iconNicknames, iconNicknames)
    put(autoHideGrace, base.autoHideGrace, Key.autoHideGrace, autoHideGrace)
    put(showWhatsNew, base.showWhatsNew, Key.showWhatsNew, showWhatsNew)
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
    let third = alwaysHidden ? L("⌥-click to show always-hidden icons too") + "\n" : ""
    return "\(first)\n\(second)\n\(third)" + L("Right-click for Tuck's menu")
  }
}
