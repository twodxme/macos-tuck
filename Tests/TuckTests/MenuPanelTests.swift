import AppKit
import Testing
@testable import Tuck

/// Draws Tuck's menu in its different states, outside any window, and
/// checks the layout holds: fixed width, nothing ambiguous, more rows make
/// it taller. Each state is also written to .build/menu-snapshots/ as a
/// PNG to look over by eye (pixel comparisons would break with every
/// macOS release's rendering changes).
@MainActor @Suite struct MenuPanelTests {
  static let out = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent(".build/menu-snapshots")

  func item(_ name: String, _ x: CGFloat) -> BarItem {
    BarItem(app: name, label: "", frame: CGRect(x: x, y: 0, width: 24, height: 24), pid: 1, bundleID: "com.example.\(name)")
  }

  func card(_ configure: (PanelModel, inout TuckSettings) -> Void) -> NSView {
    let panelModel = PanelModel()
    var s = TuckSettings()
    configure(panelModel, &s)
    let settings = SettingsModel(settings: s, updater: Updater())
    let view = MenuPanel(model: panelModel, settings: settings).previewCard()
    view.frame = NSRect(origin: .zero, size: view.fittingSize)
    view.layoutSubtreeIfNeeded()
    return view
  }

  func ambiguous(_ v: NSView) -> [NSView] {
    (v.hasAmbiguousLayout ? [v] : []) + v.subviews.flatMap(ambiguous)
  }

  func snapshot(_ v: NSView, _ name: String) throws {
    try FileManager.default.createDirectory(at: Self.out, withIntermediateDirectories: true)
    guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
    v.cacheDisplay(in: v.bounds, to: rep)
    try rep.representation(using: .png, properties: [:])?.write(to: Self.out.appendingPathComponent("\(name).png"))
  }

  @Test func statesLayOutCleanly() throws {
    let states: [(String, (PanelModel, inout TuckSettings) -> Void)] = [
      ("tucked", { _, _ in }),
      ("open", { m, _ in m.expanded = true }),
      ("tracking-empty", { _, s in s.trackTucked = true }),
      ("tracking-full", { m, s in
        s.trackTucked = true
        m.tucked = (0..<6).map { item("app\($0)", CGFloat(100 + $0 * 30)) }
        m.newIconKeys = [m.tucked[0].key]
        m.suggestion = m.tucked[1]
        m.hiddenByNotch = [item("app0", 500), item("app1", 530)]
        m.unused = [item("app6", 900)]
      }),
      ("grid", { m, s in
        s.trackTucked = true
        m.tuckedAsIcons = true
        m.tucked = (0..<30).map { item("app\($0)", CGFloat(100 + $0 * 30)) }
        m.newIconKeys = [m.tucked[2].key]
      }),
      ("everything", { m, s in
        s.trackTucked = true; s.alwaysHidden = true
        m.hasHiddenSection = true; m.misplaced = true; m.update = "9.9"
        m.tucked = (0..<12).map { item("app\($0)", CGFloat(100 + $0 * 30)) }
      }),
    ]
    var heights: [String: CGFloat] = [:]
    for (name, configure) in states {
      let v = card(configure)
      #expect(v.frame.width == MenuPanel.width, "\(name): width \(v.frame.width)")
      #expect(v.frame.height > 100 && v.frame.height < 900, "\(name): height \(v.frame.height)")
      #expect(ambiguous(v).isEmpty, "\(name): ambiguous layout in \(ambiguous(v).map { String(describing: type(of: $0)) })")
      heights[name] = v.frame.height
      try snapshot(v, name)
    }
    // More to show, more room: rows really are added, not squeezed.
    #expect(heights["tracking-full"]! > heights["tracking-empty"]!)
    #expect(heights["everything"]! > heights["tracking-full"]!)
  }

  // MARK: - what it shows and does

  /// Its buttons hold the panel weakly: keep each one alive for the test.
  final class Keep { var panels: [MenuPanel] = [] }
  let keep = Keep()

  func card(_ model: PanelModel, _ s: TuckSettings = TuckSettings()) -> NSView {
    let panel = MenuPanel(model: model, settings: SettingsModel(settings: s, updater: Updater()))
    keep.panels.append(panel)
    let view = panel.previewCard()
    view.frame = NSRect(origin: .zero, size: view.fittingSize)
    view.layoutSubtreeIfNeeded()
    return view
  }

  func buttons(_ v: NSView) -> [NSView] {
    (v.accessibilityRole() == .button ? [v] : []) + v.subviews.flatMap(buttons)
  }

  func labels(_ v: NSView) -> [String] { buttons(v).compactMap { $0.accessibilityLabel() } }

  func texts(_ v: NSView) -> [String] {
    ((v as? NSTextField).map { [$0.stringValue] } ?? []) + v.subviews.flatMap(texts)
  }

  func press(_ label: String, in v: NSView) {
    let b = buttons(v).first { $0.accessibilityLabel() == label }
    #expect(b != nil, "no button \(label) among \(labels(v))")
    _ = b?.accessibilityPerformPress()
  }

  @Test func statusSaysHowManyAreTuckedOnlyWhenTracking() {
    #expect(MenuPanel.statusText(showingAll: true, expanded: true, tracking: true, tucked: 3) == "All shown")
    #expect(MenuPanel.statusText(showingAll: false, expanded: true, tracking: true, tucked: 3) == "Showing")
    #expect(MenuPanel.statusText(showingAll: false, expanded: false, tracking: true, tucked: 3) == "3 tucked")
    #expect(MenuPanel.statusText(showingAll: false, expanded: false, tracking: true, tucked: 0) == "Tucked")
    #expect(MenuPanel.statusText(showingAll: false, expanded: false, tracking: false, tucked: 3) == "Tucked")
  }

  @Test func listsTenThenCountsTheRest() {
    #expect(MenuPanel.listing(0) == (0, 0))
    #expect(MenuPanel.listing(10) == (10, 0))
    #expect(MenuPanel.listing(13) == (10, 3))
  }

  @Test func gridShowsFourRowsOfIconsEachNamed() {
    #expect(MenuPanel.listing(13, asIcons: true) == (13, 0))
    #expect(MenuPanel.listing(30, asIcons: true) == (28, 2))
    let m = PanelModel()
    m.tuckedAsIcons = true
    m.tucked = (0..<3).map { item("app\($0)", CGFloat(100 + $0 * 30)) }
    m.newIconKeys = [m.tucked[2].key]
    var s = TuckSettings()
    s.trackTucked = true
    let names = labels(card(m, s))
    #expect(names.contains("app0"))
    #expect(names.contains("app2, new"))
  }

  @Test func sitsUnderTheArrowAndStaysOnScreen() {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let w = MenuPanel.width + 2 * MenuPanel.margin
    // Centered under the arrow.
    let x = MenuPanel.originX(under: CGRect(x: 700, y: 876, width: 40, height: 24), inset: 0, width: w, screen: screen)
    #expect(x + w / 2 == 720)
    // Under the drawn part of a filled-out arrow (blank space on its left).
    let filled = MenuPanel.originX(under: CGRect(x: 600, y: 876, width: 140, height: 24), inset: 100, width: w, screen: screen)
    #expect(filled + w / 2 == 720)
    // Near either edge, kept 6 points in (the shadow margin may go past).
    #expect(MenuPanel.originX(under: CGRect(x: 1420, y: 876, width: 20, height: 24), inset: 0, width: w, screen: screen)
            == 1440 - 6 - w + MenuPanel.margin)
    #expect(MenuPanel.originX(under: CGRect(x: 0, y: 876, width: 20, height: 24), inset: 0, width: w, screen: screen)
            == 6 - MenuPanel.margin)
    // On a display left of the main one.
    let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
    #expect(MenuPanel.originX(under: CGRect(x: -1920, y: 1056, width: 20, height: 24), inset: 0, width: w, screen: left)
            == -1920 + 6 - MenuPanel.margin)
  }

  @Test func mainButtonFollowsTheStateAndToggles() {
    let m = PanelModel()
    var toggled = 0
    m.toggle = { toggled += 1 }
    press("Show Tucked Icons", in: card(m))
    m.expanded = true
    press("Tuck Away", in: card(m))
    #expect(toggled == 2)
  }

  @Test func optionalRowsShowOnlyWhenTheyApply() {
    let plain = labels(card(PanelModel()))
    #expect(!plain.contains { $0.contains("Always-Hidden") })
    #expect(!plain.contains { $0.hasPrefix("Update to Tuck") })
    #expect(!plain.contains("Reset Arrow and Divider"))

    let m = PanelModel()
    m.hasHiddenSection = true; m.update = "9.9"; m.misplaced = true
    var calls: [String] = []
    m.toggleAll = { calls.append("all") }
    m.installUpdate = { calls.append("update") }
    m.resetLayout = { calls.append("reset") }
    let v = card(m)
    press("Show Always-Hidden Icons Too", in: v)
    press("Update to Tuck 9.9", in: v)
    press("Reset Arrow and Divider", in: v)
    #expect(calls == ["all", "update", "reset"])
    #expect(texts(v).contains("Tuck's divider is right of its arrow, so nothing can be tucked away."))

    m.showingAll = true
    #expect(labels(card(m)).contains("Hide Always-Hidden Icons"))
  }

  @Test func tuckedCardOnlyWhenTracking() {
    let m = PanelModel()
    #expect(!texts(card(m)).contains("TUCKED"))
    var s = TuckSettings()
    s.trackTucked = true
    #expect(texts(card(m, s)).contains("TUCKED"))
  }

  @Test func tuckedListOpensAndSuggests() throws {
    // Lists icons only with Accessibility; without it, it asks for it.
    var s = TuckSettings()
    s.trackTucked = true
    let m = PanelModel()
    m.tucked = (0..<12).map { item("app\($0)", CGFloat(100 + $0 * 30)) }
    guard TuckedScanner.isTrusted else {
      #expect(labels(card(m, s)).contains("Allow Accessibility to list icons"))
      return
    }
    m.newIconKeys = [m.tucked[0].key]
    m.suggestion = m.tucked[1]
    var opened: [String] = [], untucked: [String] = [], dismissed: [String] = [], settings = 0
    m.openTucked = { opened.append($0.app) }
    m.untuck = { untucked.append($0.app) }
    m.dismissSuggestion = { dismissed.append($0.app) }
    m.openTuckedSettings = { settings += 1 }
    let v = card(m, s)
    let names = labels(v)
    #expect(names.contains(m.tucked[0].displayName + ", new"))
    #expect(names.contains(m.tucked[9].displayName))
    #expect(!names.contains(m.tucked[10].displayName))
    press(m.tucked[2].displayName, in: v)
    press("and 2 more…", in: v)
    press("Untuck \(m.tucked[1].displayName)", in: v)
    press("Don't suggest this one again", in: v)
    #expect(opened == ["app2"] && untucked == ["app1"] && dismissed == ["app1"] && settings == 1)
  }

  @Test func notchNoteNamesIconsAndTucksThem() {
    var s = TuckSettings()
    s.trackTucked = true
    let m = PanelModel()
    var tucked: [[String]] = []
    m.tuckAway = { tucked.append($0.map(\.app)) }
    m.hiddenByNotch = [item("Dropbox", 500)]
    #expect(texts(card(m, s)).contains("Dropbox is hidden behind the notch."))
    m.hiddenByNotch = (0..<5).map { item("app\($0)", CGFloat(500 + $0 * 30)) }
    let v = card(m, s)
    #expect(texts(v).contains("5 icons are hidden behind the notch: app0, app1, and app2 and 2 more."))
    press("Tuck Away", in: v)
    #expect(tucked == [["app0", "app1", "app2", "app3", "app4"]])
  }

  @Test func tidyUpTipTucksOrForgets() {
    var s = TuckSettings()
    s.trackTucked = true
    let m = PanelModel()
    var tucked = 0, dismissed = 0
    m.tuckAway = { _ in tucked += 1 }
    m.dismissUnused = { _ in dismissed += 1 }
    m.unused = [item("Old", 900), item("Dusty", 930)]
    let v = card(m, s)
    #expect(texts(v).contains("You haven't clicked 2 icons in a month: Old and Dusty."))
    press("Tuck Away", in: v)
    press("Don't suggest these again", in: v)
    #expect(tucked == 1 && dismissed == 1)
  }

  @Test func showForAWhileAndCleanBar() {
    var s = TuckSettings()
    s.trackTucked = true
    let m = PanelModel()
    var shown: [String] = [], cleaned = 0
    m.tucked = [item("Slack", 500), item("Dropbox", 530)]
    m.showForMinutes = 10
    m.showForAWhile = { shown.append($0.app) }
    m.cleanBarAvailable = true
    m.toggleCleanBar = { cleaned += 1 }
    let v = card(m, s)
    #expect(ambiguous(v).isEmpty)
    #expect(v.frame.width == MenuPanel.width)
    press("Show Dropbox for 10 minutes", in: v)
    press("Clean Bar", in: v)
    #expect(shown == ["Dropbox"] && cleaned == 1)
    m.cleanBar = true
    #expect(labels(card(m, s)).contains("Bring Icons Back"))
    m.showForMinutes = 0
    #expect(!labels(card(m, s)).contains("Show Dropbox for 10 minutes"))
  }

  @Test func layoutsGetOneClickButtons() {
    let m = PanelModel()
    var applied: [String] = []
    m.applyLayout = { applied.append($0) }
    #expect(!labels(card(m)).contains("Apply Work"))
    m.layouts = ["Home", "Work"]
    let v = card(m)
    press("Apply Work", in: v)
    #expect(applied == ["Work"])
  }

  @Test func footerOpensSettingsAndHelp() {
    let m = PanelModel()
    var calls: [String] = []
    m.openSettings = { calls.append("settings") }
    m.showHelp = { calls.append("help") }
    let v = card(m)
    press("Settings…", in: v)
    press("How to Tuck Icons", in: v)
    #expect(calls == ["settings", "help"])
    #expect(labels(v).contains("Quit Tuck"))  // not pressed: it quits
  }

  @Test func callNoteOnlyWhilePausedAndTucked() {
    #expect(MenuPanel.showsCallNote(.paused, expanded: false, wanted: true))
    #expect(!MenuPanel.showsCallNote(.paused, expanded: true, wanted: true))
    #expect(!MenuPanel.showsCallNote(.paused, expanded: false, wanted: false))
    #expect(!MenuPanel.showsCallNote(.hiding, expanded: false, wanted: true))
  }

  @Test func callNoteMakesTheMenuTaller() throws {
    let plain = card { _, _ in }.fittingSize.height
    let noted = card { m, _ in m.pausedForCall = true }
    #expect(noted.fittingSize.height > plain)
    #expect(noted.fittingSize.width == MenuPanel.width)
    #expect(ambiguous(noted).isEmpty)
    try snapshot(noted, "call-note")
  }

  @Test func whatsNewCardShowsAndDismisses() throws {
    var dismissed = false
    let plain = card { _, _ in }.fittingSize.height
    let news = card { m, _ in
      m.whatsNew = ("1.4.21", ["Nicknames for icons", "Check for Problems"])
      m.dismissWhatsNew = { dismissed = true }
    }
    #expect(news.fittingSize.height > plain)
    #expect(news.fittingSize.width == MenuPanel.width)
    #expect(ambiguous(news).isEmpty)
    try snapshot(news, "whats-new")
    #expect(texts(news).contains("• Nicknames for icons"))
    press("Dismiss", in: news)
    #expect(dismissed)
  }
}
