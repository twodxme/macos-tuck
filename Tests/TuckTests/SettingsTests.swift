import Foundation
import Testing
@testable import Tuck

@Suite final class SettingsTests {
  /// The suites this test made, removed when it ends (swift-testing makes a
  /// new instance per test and drops it afterwards).
  private var made: [TestDefaults] = []

  deinit { made.forEach { $0.done() } }

  func defaults() -> UserDefaults {
    let t = TestDefaults()
    made.append(t)
    return t.defaults
  }

  @Test func emptyDefaultsGiveDefaults() {
    #expect(TuckSettings.load(from: defaults()) == TuckSettings())
  }

  @Test func roundTrip() {
    let d = defaults()
    var s = TuckSettings()
    s.openOn = .hover; s.autoHide = false; s.autoHideSeconds = 42; s.startOpen = true
    s.iconStyle = .triangle; s.arrowEmoji = "🦊"; s.fadeEmojiWhenOpen = false; s.showDivider = false; s.showTooltip = false; s.hotKey = .ctrlOptCmdT
    s.collapseOnAppSwitch = false; s.openWhileDragging = true; s.alwaysHidden = true
    s.trackTucked = true; s.showCount = false; s.quickOpenHotKey = .optCmdSlash; s.spacing = .tight
    s.keepOpenWithoutNotch = true; s.fillWithoutNotch = false; s.hideWithMacOS = false; s.hideUnkeepable = true; s.revealNewIcons = false; s.iconShortcuts = ["com.x|Wi-Fi|0": 3]
    s.layoutShortcuts = ["Work": 1, "Home": 2]
    s.suggestUntuck = false; s.warnAboutNotch = false; s.tuckedAsIcons = true; s.autoCheckUpdates = true; s.autoInstallUpdates = true
    s.suggestTucking = false; s.layoutsInMenu = false; s.layoutOtherwise = "Home"
    s.tidyLayout = "Home"; s.hideTuckedSystemItems = false; s.showFrontAppIcons = true; s.showForMinutes = 30; s.explainCallPause = false; s.cleanBarWhenMirroring = false; s.iconNicknames = ["com.x|Wi-Fi|0": "Net"]; s.autoHideGrace = false; s.showWhatsNew = false
    s.layoutRules = [.init(when: .externalDisplay, layout: "Desk"), .init(when: .appRunning("us.zoom.xos"), layout: "Call"),
                     .init(when: .time(start: 22 * 60, end: 7 * 60), layout: "Night")]
    s.save(to: d)
    #expect(TuckSettings.load(from: d) == s)
  }

  @Test func junkFallsBack() {
    let d = defaults()
    d.set("<b>sideways</b>", forKey: TuckSettings.Key.openOn)
    d.set("nope", forKey: TuckSettings.Key.iconStyle)
    d.set("ctrl-alt-delete", forKey: TuckSettings.Key.hotKey)
    d.set(99_999, forKey: TuckSettings.Key.autoHideSeconds)
    let s = TuckSettings.load(from: d)
    #expect(s.openOn == .click)
    #expect(s.iconStyle == .chevron)
    #expect(s.hotKey == .optCmdBackslash)
    #expect(s.autoHideSeconds == 300)
  }

  @Test func secondsClamp() {
    #expect(TuckSettings.clampSeconds(0) == 1)
    #expect(TuckSettings.clampSeconds(-5) == 1)
    #expect(TuckSettings.clampSeconds(301) == 300)
    #expect(TuckSettings.clampSeconds(30) == 30)
  }

  @Test func arrowPointsWhereItOpens() {
    #expect(IconStyle.chevron.symbol(open: false) == "chevron.left")
    #expect(IconStyle.chevron.symbol(open: true) == "chevron.right")
    #expect(IconStyle.dots.symbol(open: true) == "ellipsis")
  }

  @Test func neverCollapseOverTheArrow() {
    #expect(canCollapse(dividerMinX: 100, arrowMinX: 140))
    #expect(!canCollapse(dividerMinX: 160, arrowMinX: 140))
    #expect(!canCollapse(dividerMinX: nil, arrowMinX: 140))
    #expect(!canCollapse(dividerMinX: 100, arrowMinX: nil))
  }

  /// Each reset names the items afresh (macOS 27 keeps positions by name,
  /// out of Tuck's reach); before any reset they keep their first names,
  /// so an update doesn't move anyone's arrow.
  @MainActor @Test func resetNamesItemsAfresh() {
    #expect(StatusController.itemName("Arrow", generation: 0) == AppVariant.itemPrefix + "Arrow")
    #expect(StatusController.itemName("Divider", generation: 2) == AppVariant.itemPrefix + "Divider2")
  }

  /// An arrow macOS hasn't put on screen (behind another app's stretched
  /// divider, another copy of Tuck's say) isn't a divider on the wrong side.
  @Test func offScreenIsNotTheWrongWayRound() {
    let screens = [CGRect(x: 0, y: 0, width: 2048, height: 1330)]
    func bar(_ x: CGFloat) -> CGRect { CGRect(x: x, y: 1294, width: 24, height: 36) }
    #expect(checkLayout(arrow: bar(1500), divider: bar(1470), screens: screens) == .ok)
    #expect(checkLayout(arrow: bar(1470), divider: bar(1500), screens: screens) == .wrongWayRound)
    // What macOS 27 reports for items it hasn't shown: x 0, below the display.
    let hidden = CGRect(x: 0, y: -44, width: 24, height: 44)
    #expect(checkLayout(arrow: hidden, divider: hidden, screens: screens) == .offScreen)
    #expect(checkLayout(arrow: hidden, divider: bar(1500), screens: screens) == .offScreen)
    #expect(checkLayout(arrow: nil, divider: bar(1470), screens: screens) == .offScreen)
    // A stretched divider reaching off the left edge is still left of the arrow.
    #expect(checkLayout(arrow: bar(1500), divider: CGRect(x: -400, y: 1294, width: 1880, height: 36), screens: screens) == .ok)
  }

  @Test func hotKeyCombos() {
    #expect(HotKeyPreset.none.combo == nil)
    #expect(HotKeyPreset.optCmdBackslash.combo?.keyCode == 0x2A)
    #expect(HotKeyPreset.optCmdBackslash.combo?.modifiers == (1 << 11 | 1 << 8))
  }

  @Test func saveWritesOnlyWhatDiffers() {
    let d = defaults()
    var s = TuckSettings()
    s.save(to: d)
    for key in TuckSettings.Key.all { #expect(d.object(forKey: key) == nil, "\(key) written at its default") }
    s.autoHideSeconds = 30
    s.save(to: d)
    #expect(d.integer(forKey: TuckSettings.Key.autoHideSeconds) == 30)
    #expect(d.object(forKey: TuckSettings.Key.autoHide) == nil)
    // Back to the default: the key goes, so a future default can apply.
    s.autoHideSeconds = 10
    s.save(to: d)
    #expect(d.object(forKey: TuckSettings.Key.autoHideSeconds) == nil)
  }

  @Test func customHotKeyParsing() {
    let c = HotKeyCombo(parsing: "ctrl+opt+space")
    #expect(c == HotKeyCombo(keyCode: 0x31, modifiers: HotKeyCombo.ctrl | HotKeyCombo.opt))
    #expect(HotKeyCombo(parsing: " Command + Shift + K ") == HotKeyCombo(keyCode: 0x28, modifiers: HotKeyCombo.cmd | HotKeyCombo.shift))
    #expect(HotKeyCombo(parsing: "cmd+f12")?.keyCode == 0x6F)
    #expect(HotKeyCombo(parsing: "cmd+backslash")?.keyCode == 0x2A)
    // Would swallow typing, or isn't a key: refused.
    #expect(HotKeyCombo(parsing: "space") == nil)
    #expect(HotKeyCombo(parsing: "shift+a") == nil)
    #expect(HotKeyCombo(parsing: "hyper+a") == nil)
    #expect(HotKeyCombo(parsing: "cmd+banana") == nil)
  }

  @Test func customHotKeyIsAnExpertKey() {
    let d = defaults()
    d.set("ctrl+opt+space", forKey: TuckSettings.Key.customHotKey)
    var s = TuckSettings.load(from: d)
    #expect(s.toggleCombo == HotKeyCombo(parsing: "ctrl+opt+space"))
    #expect(s.hotKeyLabel == "Custom")
    s.autoHide = false
    s.save(to: d)
    #expect(d.string(forKey: TuckSettings.Key.customHotKey) == "ctrl+opt+space") // left alone
    d.set("nonsense", forKey: TuckSettings.Key.customHotKey)
    #expect(TuckSettings.load(from: d).toggleCombo == HotKeyPreset.optCmdBackslash.combo)
  }

  @Test func quickOpenClashesWithCustomShortcutToo() {
    var s = TuckSettings()
    s.customHotKey = HotKeyPreset.optCmdSlash.combo
    s.quickOpenHotKey = .optCmdSlash
    #expect(s.effectiveQuickOpenHotKey == .none)
  }

  @Test func iconShortcutsAreValidated() {
    let raw: [String: Any] = ["a": 1, "b": 1, "c": 12, "d": "x", "e": 9]
    let valid = TuckSettings.validIconShortcuts(raw)
    #expect(valid == ["a": 1, "e": 9]) // one icon per slot, 1–9 only
    #expect(HotKeyCombo.iconSlot(3) == HotKeyCombo(keyCode: 0x14, modifiers: HotKeyCombo.ctrl | HotKeyCombo.opt))
    #expect(HotKeyCombo.iconSlot(0) == nil)
    // Layouts: the same digits with ⇧ too, so the two never collide.
    #expect(HotKeyCombo.layoutSlot(3) == HotKeyCombo(keyCode: 0x14, modifiers: HotKeyCombo.ctrl | HotKeyCombo.opt | HotKeyCombo.shift))
    #expect(HotKeyCombo.layoutSlot(3) != HotKeyCombo.iconSlot(3))
    #expect(HotKeyCombo.layoutSlot(10) == nil)
  }

  @Test func tooltipDescribesMode() {
    var s = TuckSettings()
    #expect(s.tooltip(open: false).hasPrefix("Show tucked icons\nTucks itself away after 10 seconds"))
    s.autoHideSeconds = 1
    #expect(s.tooltip(open: true).contains("after 1 second\n"))
    s.openOn = .hover
    #expect(s.tooltip(open: true).contains("pointer is over it"))
  }

  @Test func collapsedLengthStaysUnderHalfTheScreen() {
    // The notched 2048-point display it was measured on: 880–1000 works.
    let notched = collapsedDividerLength(screenWidth: 2048, rightOfNotch: 898.5)
    #expect(notched > 880 && notched < 1000)
    // No notch: just under half the screen.
    #expect(collapsedDividerLength(screenWidth: 1920, rightOfNotch: nil) == 920)
    // Never over the ceiling, never silly small.
    #expect(collapsedDividerLength(screenWidth: 1000, rightOfNotch: 900) == 460)
    #expect(collapsedDividerLength(screenWidth: 200, rightOfNotch: nil) == 200)
  }

  @Test func fillLayoutFitsTheFrontAppsMenu() {
    // The 1920-point external display it was measured on, divider capped
    // at 920. A terminal's short menu leaves 100 beyond it: the arrow
    // fills 56, leaving 44 for «.
    #expect(fillLayout(room: 1020, stretch: 920, screenWidth: 1920, arrowWidth: 28) == (920, 56))
    // A browser's wide menu: the divider shrinks to fit instead of being
    // dropped, no padding.
    #expect(fillLayout(room: 760, stretch: 920, screenWidth: 1920, arrowWidth: 28) == (716, 0))
    // A very short menu: padding capped like the divider.
    #expect(fillLayout(room: 2120, stretch: 920, screenWidth: 1920, arrowWidth: 28) == (920, 892))
    // Too little left over to be worth padding, or padding not allowed.
    #expect(fillLayout(room: 970, stretch: 920, screenWidth: 1920, arrowWidth: 28) == (920, 0))
    #expect(fillLayout(room: 1020, stretch: 920, screenWidth: 1920, arrowWidth: 28, padAllowed: false) == (920, 0))
    // After a drop, more slack.
    #expect(fillLayout(room: 1020, stretch: 920, screenWidth: 1920, arrowWidth: 28, slack: 24) == (920, 32))
    // No room at all: a token divider, never negative.
    #expect(fillLayout(room: 10, stretch: 920, screenWidth: 1920, arrowWidth: 28) == (20, 0))
  }

  @Test func newSettingsDefaultsAndJunk() {
    let d = defaults()
    let s0 = TuckSettings.load(from: d)
    #expect(s0.collapseOnAppSwitch && !s0.openWhileDragging && !s0.alwaysHidden && !s0.trackTucked)
    #expect(s0.spacing == .system && s0.quickOpenHotKey == .none && s0.collapsedLengthOverride == 0)
    d.set("roomy", forKey: TuckSettings.Key.spacing)
    d.set(42.0, forKey: TuckSettings.Key.collapsedLength)       // too small to be real
    #expect(TuckSettings.load(from: d).spacing == .system)
    #expect(TuckSettings.load(from: d).collapsedLengthOverride == 0)
    d.set(1200.0, forKey: TuckSettings.Key.collapsedLength)
    #expect(TuckSettings.load(from: d).collapsedLengthOverride == 1200)
  }

  @Test func siblingsAreToldApart() {
    func item(_ x: CGFloat, label: String = "", pid: pid_t = 7) -> BarItem {
      BarItem(app: "MenuBarAgent", label: label, frame: CGRect(x: x, y: 0, width: 24, height: 24), pid: pid)
    }
    // Two unlabeled icons from one app, listed right to left.
    let scan1 = numberSiblings([item(300), item(200), item(250, label: "Wi-Fi")])
    #expect(scan1.map(\.ordinal) == [1, 0, 0])
    // Next scan, everything shifted: the second unlabeled icon is still found.
    let scan2 = numberSiblings([item(120), item(220), item(170, label: "Wi-Fi")])
    let target = scan1[0]
    #expect(matchItem(target, in: scan2) == 1)
    #expect(matchKey(target.key, in: scan2) == 1)
    #expect(scan1[0].key != scan1[1].key)
  }

  @Test func namesForSavedIconKeys() {
    #expect(displayName(forKey: "com.tailscale.ipn.macsys|Tailscale|0") == "Tailscale")
    #expect(displayName(forKey: "com.example.helper||0") == "helper")   // unlabeled: the bundle's last part
    #expect(displayName(forKey: "com.example.helper||1") == "helper (2)") // its second icon
    #expect(displayName(forKey: "garbage") == "garbage")
  }

  @Test func notchHidesWhatSitsUnderIt() {
    func item(_ x: CGFloat) -> BarItem { BarItem(app: "A", label: "", frame: CGRect(x: x, y: 0, width: 24, height: 24), pid: 1) }
    let notch = CGRect(x: 900, y: 0, width: 200, height: 38)
    #expect(itemsUnderNotch([item(850), item(950), item(1150)], notch: notch).map(\.frame.minX) == [950])
    #expect(itemsUnderNotch([item(950)], notch: nil).isEmpty)
  }

  @Test func overrideWinsAndIsNeverSaved() {
    #expect(collapsedDividerLength(screenWidth: 2048, rightOfNotch: 898.5, override: 1200) == 1200)
    let d = defaults()
    var s = TuckSettings(); s.collapsedLengthOverride = 1500
    s.save(to: d)
    #expect(d.object(forKey: TuckSettings.Key.collapsedLength) == nil)
  }

  @Test func quickOpenNeverShadowsTheMainShortcut() {
    var s = TuckSettings()
    s.quickOpenHotKey = s.hotKey
    #expect(s.effectiveQuickOpenHotKey == .none)
    s.quickOpenHotKey = .optCmdSlash
    #expect(s.effectiveQuickOpenHotKey == .optCmdSlash)
  }

  @Test func spacingValues() {
    #expect(IconSpacing.system.values == nil)
    #expect(IconSpacing.tight.values! == (4, 4))
  }

  @Test func dropdownDetection() {
    let bars = [CGRect(x: 0, y: 0, width: 2048, height: 43.5)]
    // Nothing but the menu bar's own strips: closed.
    #expect(!dropdownOpen([WindowSnapshot(layer: 24, bounds: CGRect(x: 0, y: 0, width: 2048, height: 43.5)),
                           WindowSnapshot(layer: 25, bounds: CGRect(x: 1400, y: 0, width: 30, height: 43.5))],
                          bars: bars))
    // A pop-up menu (Tuck's own measured at layer 101, y -30): open.
    #expect(dropdownOpen([WindowSnapshot(layer: 101, bounds: CGRect(x: 1441, y: -30, width: 340, height: 278))],
                         bars: bars))
    // A floating panel hanging from the bar (a status item popover): open.
    #expect(dropdownOpen([WindowSnapshot(layer: 8, bounds: CGRect(x: 1500, y: 44, width: 300, height: 400))],
                         bars: bars))
    // An ordinary window, or a floating one mid-screen: closed.
    #expect(!dropdownOpen([WindowSnapshot(layer: 0, bounds: CGRect(x: 0, y: 44, width: 800, height: 600)),
                           WindowSnapshot(layer: 3, bounds: CGRect(x: 400, y: 400, width: 300, height: 300))],
                          bars: bars))
  }

  @Test func dropdownOnASecondDisplay() {
    // A second display below the main one: its menu bar starts at y 1330.
    let bars = [CGRect(x: 0, y: 0, width: 2048, height: 43.5), CGRect(x: 0, y: 1330, width: 1920, height: 25)]
    // A popover hanging from that display's bar: open.
    #expect(dropdownOpen([WindowSnapshot(layer: 8, bounds: CGRect(x: 1500, y: 1356, width: 300, height: 400))],
                         bars: bars))
    // A floating window in the middle of that display: closed.
    #expect(!dropdownOpen([WindowSnapshot(layer: 3, bounds: CGRect(x: 600, y: 1800, width: 300, height: 300))],
                          bars: bars))
  }

  @Test func tuckedAreThoseLeftOfTheDivider() {
    func item(_ name: String, _ x: CGFloat, _ w: CGFloat = 24) -> BarItem {
      BarItem(app: name, label: "", frame: CGRect(x: x, y: 0, width: w, height: 24), pid: 1)
    }
    let items = [item("A", 1286), item("B", 1357), item("C", 1457), item("Visible", 1539)]
    // Divider at 1489: A, B, C are tucked, nearest the divider first.
    #expect(tuckedItems(items, dividerMinX: 1489).map(\.app) == ["C", "B", "A"])
    // With the hidden divider at 1340, A is always-hidden, not tucked.
    #expect(tuckedItems(items, dividerMinX: 1489, hiddenDividerMinX: 1340).map(\.app) == ["C", "B"])
  }

  @Test func displayNames() {
    let r = CGRect(x: 0, y: 0, width: 20, height: 20)
    #expect(BarItem(app: "Tailscale", label: "", frame: r, pid: 1).displayName == "Tailscale")
    #expect(BarItem(app: "Google Drive", label: "Google Drive", frame: r, pid: 1).displayName == "Google Drive")
    #expect(BarItem(app: "iStat Menus Menubar", label: "CPU 19%", frame: r, pid: 1).displayName == "iStat Menus Menubar: CPU 19%")
    #expect(BarItem(app: "MenuBarAgent", label: "", frame: r, pid: 1).displayName == "macOS icon")
    #expect(BarItem(app: "MenuBarAgent", label: "Wi-Fi", frame: r, pid: 1).displayName == "Wi-Fi")
  }

  @Test func arrowEmojiKeepsOneCharacter() {
    #expect(TuckSettings.arrowEmoji(from: "") == "")
    #expect(TuckSettings.arrowEmoji(from: "  \n") == "")
    #expect(TuckSettings.arrowEmoji(from: "🦊") == "🦊")
    // Typing or picking another after the first replaces it.
    #expect(TuckSettings.arrowEmoji(from: "🦊🐙") == "🐙")
    // Sequences count as one: a flag, a skin tone, a family.
    #expect(TuckSettings.arrowEmoji(from: "🇳🇱") == "🇳🇱")
    #expect(TuckSettings.arrowEmoji(from: "👍🏽") == "👍🏽")
    #expect(TuckSettings.arrowEmoji(from: "👨‍👩‍👧") == "👨‍👩‍👧")
    #expect(TuckSettings.arrowEmoji(from: " T ") == "T")
  }

  @Test func emojiDrawInColorAndCharactersFollowTheMenuBar() {
    #expect(TuckSettings.isColorEmoji("🦊"))
    #expect(TuckSettings.isColorEmoji("❤️"))
    #expect(!TuckSettings.isColorEmoji("T"))
    #expect(!TuckSettings.isColorEmoji("→"))
    #expect(!TuckSettings.isColorEmoji("1"))
  }

  @Test func aStoredEmojiIsCleanedOnLoad() {
    let d = defaults()
    d.set("ab🦊", forKey: TuckSettings.Key.arrowEmoji)
    #expect(TuckSettings.load(from: d).arrowEmoji == "🦊")
  }

  @Test func theEmojiFadesOnlyWhileOpenAndOnlyIfSet() {
    var s = TuckSettings()
    #expect(s.emojiAlpha(open: false) == 1)
    #expect(s.emojiAlpha(open: true) == TuckSettings.fadedEmojiAlpha)
    s.fadeEmojiWhenOpen = false
    #expect(s.emojiAlpha(open: true) == 1)
  }

  @Test func nicknamesAreTidiedAndShownInsteadOfTheName() {
    #expect(TuckSettings.nickname("  Backup  ") == "Backup")
    #expect(TuckSettings.nickname("   ") == nil)
    #expect(TuckSettings.nickname(String(repeating: "x", count: 99))?.count == TuckSettings.nicknameLimit)
    #expect(TuckSettings.validNicknames(["a|b|0": "  Net ", "c|d|0": "", "e|f|0": 3]) == ["a|b|0": "Net"])

    let item = BarItem(app: "Helper", label: "Item-0", frame: .zero, pid: 1, bundleID: "com.example.helper")
    BarItem.setNicknames([item.key: "Backup"])
    defer { BarItem.setNicknames([:]) }
    #expect(item.displayName == "Backup")
    #expect(item.ownName != "Backup")
    #expect(displayName(forKey: item.key) == "Backup")
  }
}
