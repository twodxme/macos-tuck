import Foundation
import Testing
@testable import Tuck

@Suite struct LayoutRuleTests {
  let desk = LayoutRule(when: .externalDisplay, layout: "Desk")
  let zoom = LayoutRule(when: .appRunning("us.zoom.xos"), layout: "Call")
  let night = LayoutRule(when: .time(start: 22 * 60, end: 7 * 60), layout: "Night")
  let work = LayoutRule(when: .time(start: 9 * 60, end: 17 * 60), layout: "Work")
  let unplugged = LayoutRule(when: .onBattery, layout: "Light")

  @Test func batteryRuleHoldsOnlyUnplugged() {
    #expect(unplugged.holds(in: .init(onBattery: true)))
    #expect(!unplugged.holds(in: .init(onBattery: false)))
    #expect(LayoutRule.chosen([unplugged, desk], otherwise: "Home", in: .init(externalDisplay: true, onBattery: true)) == "Light")
    #expect(LayoutRule.chosen([unplugged], otherwise: "Home", in: .init()) == "Home")
    #expect(LayoutRule.secondsToNextBoundary([unplugged], minute: 0) == nil)
  }

  @Test func firstRuleThatHoldsWins() {
    var c = LayoutRule.Context(externalDisplay: true, running: ["us.zoom.xos"], minute: 10 * 60)
    #expect(LayoutRule.chosen([zoom, desk], otherwise: "", in: c) == "Call")
    #expect(LayoutRule.chosen([desk, zoom], otherwise: "", in: c) == "Desk")
    c.running = []
    #expect(LayoutRule.chosen([zoom, desk], otherwise: "", in: c) == "Desk")
  }

  @Test func otherwiseOrNothing() {
    let c = LayoutRule.Context(minute: 12 * 60)
    #expect(LayoutRule.chosen([desk, zoom], otherwise: "Home", in: c) == "Home")
    #expect(LayoutRule.chosen([desk, zoom], otherwise: "", in: c) == nil)
  }

  @Test func timesRunPastMidnight() {
    #expect(night.holds(in: .init(minute: 23 * 60)))
    #expect(night.holds(in: .init(minute: 3 * 60)))
    #expect(!night.holds(in: .init(minute: 7 * 60)))
    #expect(!night.holds(in: .init(minute: 12 * 60)))
    #expect(work.holds(in: .init(minute: 9 * 60)))
    #expect(!work.holds(in: .init(minute: 17 * 60)))
    #expect(!LayoutRule(when: .time(start: 600, end: 600), layout: "x").holds(in: .init(minute: 600)))
  }

  @Test func oneTimerToTheNextChange() {
    #expect(LayoutRule.secondsToNextBoundary([desk], minute: 0) == nil)
    #expect(LayoutRule.secondsToNextBoundary([work], minute: 8 * 60, second: 30) == TimeInterval(60 * 60 - 30))
    #expect(LayoutRule.secondsToNextBoundary([work, night], minute: 18 * 60) == TimeInterval(4 * 3600))
    #expect(LayoutRule.secondsToNextBoundary([night], minute: 23 * 60) == TimeInterval(8 * 3600))
    // At a boundary, the next is a day on, not now.
    #expect(LayoutRule.secondsToNextBoundary([work], minute: 9 * 60) == TimeInterval(8 * 3600))
  }

  @Test func storedRulesRoundTripAndJunkIsDropped() {
    for rule in [desk, zoom, night, unplugged] { #expect(LayoutRule(plist: rule.plist) == rule) }
    #expect(LayoutRule(plist: ["when": "time", "start": 2000, "end": 3, "layout": "x"]) == nil)
    #expect(LayoutRule(plist: ["when": "app", "layout": "x"]) == nil)
    #expect(LayoutRule(plist: ["when": "display", "layout": ""]) == nil)
    #expect(LayoutRule(plist: ["when": "moon", "layout": "x"]) == nil)
    #expect(LayoutRule(plist: "display") == nil)
  }
}

@Suite struct ClickLogTests {
  let day: TimeInterval = 24 * 3600
  let now = Date(timeIntervalSince1970: 1_800_000_000)

  @Test func unusedMeansSeenLongAgoAndNotClickedSince() {
    var log = ClickLog()
    log.saw(["a|x|0", "b|y|0", "c|z|0", "com.apple.clock|Clock|0"], at: now - 40 * day)
    log.clicked("a|x|0", at: now - 2 * day)
    log.clicked("b|y|0", at: now - 35 * day)
    log.saw(["d|new|0"], at: now - 3 * day)
    #expect(log.unused(among: ["a|x|0", "b|y|0", "c|z|0", "d|new|0", "com.apple.clock|Clock|0"], now: now) == ["b|y|0", "c|z|0"])
    log.dismissed.insert("c|z|0")
    #expect(log.unused(among: ["b|y|0", "c|z|0"], now: now) == ["b|y|0"])
  }

  @Test func seeingAgainKeepsTheFirstDate() {
    var log = ClickLog()
    let first = log.saw(["a"], at: now - 40 * day), again = log.saw(["a"], at: now)
    #expect(first && !again)
    #expect(log.firstSeen["a"] == now - 40 * day)
  }

  @Test func savesAndLoads() {
    let t = TestDefaults()
    defer { t.done() }
    var log = ClickLog()
    log.saw(["a"], at: now); log.clicked("b", at: now); log.dismissed = ["c"]
    log.save(to: t.defaults)
    #expect(ClickLog.load(from: t.defaults) == log)
    ClickLog().save(to: t.defaults)
    #expect(t.defaults.object(forKey: ClickLog.key) == nil)
  }
}

@Suite struct SettingsBackupTests {
  @Test func backupMovesSettingsAndLayoutsOnly() throws {
    let from = TestDefaults(), to = TestDefaults()
    defer { from.done(); to.done() }
    var s = TuckSettings()
    s.autoHideSeconds = 42; s.layoutOtherwise = "Home"
    s.layoutRules = [.init(when: .externalDisplay, layout: "Desk")]
    s.save(to: from.defaults)
    IconLayouts(layouts: ["Home": ["a|b|0"]]).save(to: from.defaults)
    from.defaults.set(["x": [1.0]], forKey: UsageLog.opensKey) // this Mac's, not carried
    to.defaults.set(true, forKey: TuckSettings.Key.alwaysHidden) // not in the backup: back to default

    try SettingsBackup.restore(SettingsBackup.export(from: from.defaults), into: to.defaults)
    #expect(TuckSettings.load(from: to.defaults) == s)
    #expect(IconLayouts.load(from: to.defaults).layouts == ["Home": ["a|b|0"]])
    #expect(to.defaults.object(forKey: UsageLog.opensKey) == nil)
  }

  @Test func otherFilesAreRefused() {
    let t = TestDefaults()
    defer { t.done() }
    t.defaults.set(5, forKey: TuckSettings.Key.autoHideSeconds)
    #expect(throws: SettingsBackup.ImportError.self) { try SettingsBackup.restore(Data("hello".utf8), into: t.defaults) }
    #expect(t.defaults.integer(forKey: TuckSettings.Key.autoHideSeconds) == 5)
  }
}

@Suite struct HiderImportTests {
  func item(_ app: String, _ x: CGFloat, pid: pid_t) -> BarItem {
    BarItem(app: app, label: "", frame: CGRect(x: x, y: 0, width: 24, height: 24), pid: pid)
  }

  /// Left of the hider's divider (its second item from the right) is hidden;
  /// its own items and icons right of the divider aren't.
  @Test func iconsLeftOfItsDividerAreHidden() {
    let hider: pid_t = 99
    let items = [
      item("always", 100, pid: 1), item("hiderAlways", 130, pid: hider),
      item("hidden1", 160, pid: 2), item("hidden2", 190, pid: 3),
      item("hiderDivider", 220, pid: hider), item("shown", 250, pid: 4), item("hiderToggle", 280, pid: hider),
    ]
    #expect(HiderImport.hidden(in: items, hiderPID: hider).map(\.app) == ["always", "hidden1", "hidden2"])
  }

  @Test func withoutItsDividerNothingIsHidden() {
    #expect(HiderImport.hidden(in: [item("a", 100, pid: 1), item("toggle", 200, pid: 9)], hiderPID: 9).isEmpty)
  }
}

@Suite struct CleanBarAndSystemItemTests {
  func agent(_ id: String, _ x: CGFloat) -> BarItem {
    var b = BarItem(app: "MenuBarAgent", label: "", frame: CGRect(x: x, y: 0, width: 24, height: 24), pid: 5, bundleID: Concealment.menuBarAgent)
    b.systemID = id
    return b
  }

  @Test func systemItemsByIdentifier() {
    #expect(Concealment.systemItem(forIdentifier: "com.apple.menuextra.clock") == 2)
    #expect(Concealment.systemItem(forIdentifier: "com.apple.menuextra.controlcenter") == 8)
    #expect(Concealment.systemItem(forIdentifier: "com.apple.menuextra.wifi") == 6)
    #expect(Concealment.systemItem(forIdentifier: "com.apple.menuextra.screenmirroring") == 7)
    #expect(Concealment.systemItem(forIdentifier: "com.apple.menuextra.focus") == nil)
    #expect(Concealment.systemItem(fromToken: Concealment.systemToken(4)) == 4)
    #expect(Concealment.systemItem(fromToken: "com.example.app") == nil)
  }

  /// Only items dragged left of the arrow go; unknown and shown ones stay.
  @Test func tuckedSystemItemsAreLeftOff() {
    let arrow: CGFloat = 1000
    #expect(Concealment.systemKeep([agent("com.apple.menuextra.clock", 1200)], shownFrom: arrow).isEmpty)
    let keep = Concealment.systemKeep([agent("com.apple.menuextra.wifi", 600), agent("com.apple.menuextra.focus", 650),
                                       agent("com.apple.menuextra.clock", 1200)], shownFrom: arrow)
    #expect(keep == Set([0, 1, 2, 3, 4, 5, 7, 8].map(Concealment.systemToken)))
  }

  @Test func cleanBarKeepsOnlyTuckTuckedAway() {
    let shown: Set<String> = ["com.example.a"]
    func keep(clean: Bool, collapsed: Bool, extra: Set<String> = []) -> Set<String>? {
      Concealment.keepSet(mayConceal: true, hides: true, scanned: true, shown: shown, collapsed: collapsed,
                          hideUnkeepable: false, isBlocked: { _ in false }, clean: clean, extra: extra)
    }
    #expect(keep(clean: true, collapsed: true) == Concealment.ownBundleIDs)
    #expect(keep(clean: false, collapsed: true, extra: ["com.example.front"]) == shown.union(Concealment.ownBundleIDs).union(["com.example.front"]))
    // Open (always-hidden section): extras don't apply, nor the clean bar.
    #expect(keep(clean: true, collapsed: false, extra: ["com.example.front"]) == shown.union(Concealment.ownBundleIDs))
  }
}

@Suite struct HealthCheckTests {
  @Test func memoryWellPastUsualOffersRestart() {
    #expect(HealthCheck.findings(.init(memoryMB: 40)).isEmpty)
    #expect(HealthCheck.findings(.init(memoryMB: HealthCheck.memoryLimitMB)).isEmpty)
    let f = HealthCheck.findings(.init(memoryMB: 160))
    #expect(f.map(\.id) == ["memory"])
    #expect(f.first?.fix == .restart)
    #expect(f.first?.text.contains("160") == true)
    // A real reading of this process.
    #expect((HealthCheck.footprintMB() ?? 0) > 0)
  }

  @Test func allClearFindsNothing() {
    #expect(HealthCheck.findings(.init()).isEmpty)
  }

  @Test func theOverflowSettingOffIsFoundAndFixable() {
    let f = HealthCheck.findings(.init(restriction: .blocked(["iStat Menus"]), hideUnkeepable: false))
    #expect(f.map(\.id) == ["blocked"])
    #expect(f.first?.fix == .hideUnkeepable)
    #expect(f.first?.text.contains("iStat Menus") == true)
    // Already on: nothing to say.
    #expect(HealthCheck.findings(.init(restriction: .blocked(["iStat Menus"]), hideUnkeepable: true)).isEmpty)
  }

  @Test func eachProblemHasItsFix() {
    let f = HealthCheck.findings(.init(restriction: .refused, misplaced: true, trusted: false, needsTrust: true,
                                       otherHider: "Ice", otherTuckRunning: true, shortcutClash: true, update: "9.9"))
    let fixes = Dictionary(uniqueKeysWithValues: f.map { ($0.id, $0.fix) })
    #expect(fixes["misplaced"] == .resetLayout)
    #expect(fixes["access"] == .openAccessibility)
    #expect(fixes["refused"] == .retryRestriction)
    #expect(fixes["hider"] == .open(.general))
    #expect(fixes["shortcut"] == .open(.general))
    #expect(fixes["update"] == .update)
    #expect(fixes["twoTucks"] == .some(nil))
    #expect(f.allSatisfy { ($0.fix == nil) == ($0.fixLabel == nil) })
  }

  @Test func aCallIsSaidButNeedsNoFix() {
    let f = HealthCheck.findings(.init(restriction: .paused))
    #expect(f.map(\.id) == ["paused"])
    #expect(f.first?.fix == nil)
  }

  @Test func accessibilityOnlyMattersWhenSomethingNeedsIt() {
    #expect(HealthCheck.findings(.init(trusted: false, needsTrust: false)).isEmpty)
  }
}

@Suite struct WhatsNewTests {
  let log = """
  # Changelog

  ## 1.4.21

  - **Nicknames for icons.** Click a name.
  - **Check for Problems.** A button.
  - Under the hood: tests.

  ## 1.4.20

  - **Older thing.** Not this one.
  """

  @Test func highlightsAreTheBoldLeadsOfThatVersion() {
    #expect(WhatsNew.highlights(changelog: log, version: "1.4.21") == ["Nicknames for icons", "Check for Problems"])
    #expect(WhatsNew.highlights(changelog: log, version: "1.4.20") == ["Older thing"])
    #expect(WhatsNew.highlights(changelog: log, version: "1.4.21", limit: 1) == ["Nicknames for icons"])
    #expect(WhatsNew.highlights(changelog: log, version: "9.9.9").isEmpty)
    #expect(WhatsNew.card(changelog: log, version: "1.4.21", english: true) == ["Nicknames for icons", "Check for Problems"])
    #expect(WhatsNew.card(changelog: log, version: "1.4.21", english: false) == [])   // title and link only
    #expect(WhatsNew.card(changelog: log, version: "9.9.9", english: true) == nil)
  }

  @Test func shownOnlyAfterAnUpdate() {
    #expect(!WhatsNew.shouldShow(lastSeen: nil, current: "1.4.21"))      // fresh install
    #expect(WhatsNew.shouldShow(lastSeen: "1.4.20", current: "1.4.21"))
    #expect(WhatsNew.shouldShow(lastSeen: "1.4.9", current: "1.4.10"))   // numbers, not text
    #expect(!WhatsNew.shouldShow(lastSeen: "1.4.21", current: "1.4.21"))
    #expect(!WhatsNew.shouldShow(lastSeen: "1.5.0", current: "1.4.21"))   // went back
  }

  @Test func theRealChangelogHasHighlightsForEachRelease() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("CHANGELOG.md")
    let text = try String(contentsOf: url, encoding: .utf8)
    #expect(!WhatsNew.highlights(changelog: text, version: "1.4.20").isEmpty)
  }
}
