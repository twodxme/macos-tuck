import Foundation
import Testing
@testable import Tuck

@Suite struct TuckLogicTests {
  @Test func toggling() {
    #expect(TuckLogic.toggled(.collapsed) == .open)
    #expect(TuckLogic.toggled(.open) == .collapsed)
    #expect(TuckLogic.toggled(.all) == .collapsed)
  }

  @Test func optionClick() {
    #expect(TuckLogic.toggledAll(.collapsed, hasHiddenSection: true) == .all)
    #expect(TuckLogic.toggledAll(.open, hasHiddenSection: true) == .all)
    #expect(TuckLogic.toggledAll(.all, hasHiddenSection: true) == .open)
    // No hidden section: a plain toggle.
    #expect(TuckLogic.toggledAll(.collapsed, hasHiddenSection: false) == .open)
    #expect(TuckLogic.toggledAll(.open, hasHiddenSection: false) == .collapsed)
  }

  @Test func expandKeepsAllShowing() {
    #expect(TuckLogic.expanded(from: .collapsed) == .open)
    #expect(TuckLogic.expanded(from: .open) == .open)
    #expect(TuckLogic.expanded(from: .all) == .all)
  }

  @Test func dividerLengths() {
    #expect(TuckLogic.lengths(.collapsed, hiddenSectionOK: true) == (.stretch, .fit))
    #expect(TuckLogic.lengths(.open, hiddenSectionOK: true) == (.fit, .stretch))
    // Hidden divider on the wrong side: never stretched.
    #expect(TuckLogic.lengths(.open, hiddenSectionOK: false) == (.fit, .fit))
    #expect(TuckLogic.lengths(.all, hiddenSectionOK: true) == (.fit, .fit))
  }

  @Test func peekOnlyFromTuckedAndOnlyWhenHeld() {
    #expect(TuckLogic.peekEnds(wasCollapsed: true, heldFor: 0.6))
    #expect(!TuckLogic.peekEnds(wasCollapsed: true, heldFor: 0.1))  // a tap: stays open
    #expect(!TuckLogic.peekEnds(wasCollapsed: false, heldFor: 2))   // closing tap, held: stays closed
  }

  @Test func autoHideWaits() {
    #expect(TuckLogic.autoHideShouldWait(pointerInBar: true, menuOpen: false))
    #expect(TuckLogic.autoHideShouldWait(pointerInBar: false, menuOpen: true))
    #expect(!TuckLogic.autoHideShouldWait(pointerInBar: false, menuOpen: false))
  }

  @Test func autoHideGivesAMomentAfterThePointerLeaves() {
    func step(_ inBar: Bool, waited: Bool, grace: Bool = true) -> (TuckLogic.AutoHideStep, waited: Bool) {
      TuckLogic.autoHideStep(pointerInBar: inBar, menuOpen: false, waited: waited, grace: grace)
    }
    #expect(step(true, waited: false) == (.wait(1), true))
    #expect(step(false, waited: true) == (.wait(TuckLogic.autoHideGraceSeconds), false))
    #expect(step(false, waited: false) == (.collapse, false))
    #expect(step(false, waited: true, grace: false) == (.collapse, false))
    // Never waited for the pointer: tucks away on time, no grace.
    #expect(TuckLogic.autoHideStep(pointerInBar: false, menuOpen: false, waited: false, grace: true).0 == .collapse)
  }

  @Test func hoverSteps() {
    #expect(TuckLogic.hoverStep(pointerInBar: true, menuOpen: false, sinceInBar: 0) == .check(after: 0.15))
    #expect(TuckLogic.hoverStep(pointerInBar: false, menuOpen: true, sinceInBar: 5) == .check(after: 0.6))
    #expect(TuckLogic.hoverStep(pointerInBar: false, menuOpen: false, sinceInBar: 0.2) == .check(after: 0.15))
    #expect(TuckLogic.hoverStep(pointerInBar: false, menuOpen: false, sinceInBar: 0.5) == .collapse)
  }

  @Test func stayOpenWithoutANotch() {
    #expect(TuckLogic.mayCollapseOnItsOwn(keepOpenWithoutNotch: false, screenHasNotch: false))
    #expect(TuckLogic.mayCollapseOnItsOwn(keepOpenWithoutNotch: true, screenHasNotch: true))
    #expect(!TuckLogic.mayCollapseOnItsOwn(keepOpenWithoutNotch: true, screenHasNotch: false))
  }

  @Test func placementWorksLeftOfTheMainDisplay() {
    let main = CGRect(x: 0, y: 0, width: 2048, height: 1330)
    let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
    // Not placed yet: the x = 0 placeholder, or no width.
    #expect(!TuckLogic.isPlaced(CGRect(x: 0, y: 1300, width: 30, height: 24), screens: [main, left]))
    #expect(!TuckLogic.isPlaced(CGRect(x: 1500, y: 1300, width: 0, height: 24), screens: [main]))
    // On the main display, and on one with negative x (the old x > 0 check failed here).
    #expect(TuckLogic.isPlaced(CGRect(x: 1500, y: 1300, width: 30, height: 24), screens: [main, left]))
    #expect(TuckLogic.isPlaced(CGRect(x: -400, y: 1050, width: 30, height: 24), screens: [main, left]))
    // Pushed off every screen: not placed.
    #expect(!TuckLogic.isPlaced(CGRect(x: -5000, y: 1050, width: 30, height: 24), screens: [main, left]))
  }

  @Test func newIconPeeksOnlyForUnknownMenuBarApps() {
    #expect(TuckLogic.shouldRevealNewIcon(isAccessoryApp: true, bundleID: "com.new", known: ["com.old"]))
    #expect(!TuckLogic.shouldRevealNewIcon(isAccessoryApp: true, bundleID: "com.old", known: ["com.old"]))
    #expect(!TuckLogic.shouldRevealNewIcon(isAccessoryApp: false, bundleID: "com.safari", known: []))
    #expect(!TuckLogic.shouldRevealNewIcon(isAccessoryApp: true, bundleID: nil, known: []))
  }

  @Test func usageSuggestions() {
    let now = Date()
    var log = UsageLog()
    for i in 0..<5 { log.record("tailscale", at: now.addingTimeInterval(Double(-i) * 3600)) }
    for i in 0..<2 { log.record("dropbox", at: now.addingTimeInterval(Double(-i) * 3600)) }
    #expect(log.suggestion(among: ["tailscale", "dropbox"], now: now) == "tailscale")
    // Only tucked icons are candidates; dismissed ones never come back.
    #expect(log.suggestion(among: ["dropbox"], now: now) == nil)
    log.dismissed.insert("tailscale")
    #expect(log.suggestion(among: ["tailscale"], now: now) == nil)
  }

  @Test func usageForgetsAfterAWeek() {
    let now = Date()
    var log = UsageLog()
    for _ in 0..<6 { log.record("old", at: now.addingTimeInterval(-8 * 24 * 3600)) }
    log.trim(now: now)
    #expect(log.opens["old"] == nil)
    #expect(log.suggestion(among: ["old"], now: now) == nil)
  }

  @Test func usageRoundTrips() {
    let t = TestDefaults(), d = t.defaults
    defer { t.done() }
    var log = UsageLog()
    log.record("a")
    log.dismissed = ["b"]
    log.save(to: d)
    let back = UsageLog.load(from: d)
    #expect(back.opens["a"]?.count == 1)
    #expect(back.dismissed == ["b"])
  }
}

@Suite struct IconLayoutTests {
  func item(_ name: String, _ x: CGFloat) -> BarItem {
    BarItem(app: name, label: "", frame: CGRect(x: x, y: 0, width: 24, height: 24), pid: 1, bundleID: "com.\(name)")
  }

  @Test func movesToReachALayout() {
    let tucked = [item("slack", 100), item("dropbox", 130)]
    let visible = [item("zoom", 900), item("wifi", 930)]
    // Work: keep Dropbox and Zoom tucked, Slack in view.
    let want: Set = [item("dropbox", 0).key, item("zoom", 0).key, item("gone", 0).key]
    let m = IconLayouts.moves(tucked: tucked, visible: visible, want: want)
    #expect(m.tuck.map(\.app) == ["zoom"])
    #expect(m.untuck.map(\.app) == ["slack"])
    // Already there: nothing to do.
    let done = IconLayouts.moves(tucked: [item("dropbox", 0), item("zoom", 0)], visible: [item("slack", 0)], want: want)
    #expect(done.tuck.isEmpty && done.untuck.isEmpty)
  }

  @Test func layoutNamesFromLinks() {
    #expect(IconLayouts.name(fromLinkPath: "/Work") == "Work")
    #expect(IconLayouts.name(fromLinkPath: "/Deep%20Focus") == "Deep Focus")
    #expect(IconLayouts.name(fromLinkPath: "/") == nil)
  }

  @Test func layoutsRoundTrip() {
    let t = TestDefaults(), d = t.defaults
    defer { t.done() }
    var l = IconLayouts()
    l.layouts = ["Work": ["a|b|0"], "Home": []]
    l.save(to: d)
    #expect(IconLayouts.load(from: d) == l)
    #expect(l.names == ["Home", "Work"])
  }
}

/// What `setMode` does with the dividers, decided in `ModePlan`.
@Suite struct ModePlanTests {
  let modes: [Mode] = [.collapsed, .open, .all]

  func plan(_ new: Mode, from old: Mode = .open, concealed: Bool = false, fill: Bool = false,
            hiddenOK: Bool = true, hasHidden: Bool = true) -> ModePlan {
    ModePlan(new, from: old, concealed: concealed, fillWithoutNotch: fill,
             hiddenSectionOK: hiddenOK, hasHiddenDivider: hasHidden)
  }

  /// Every switch, every way: the bar never holds two stretched dividers,
  /// not even between setting one length and the other.
  @Test func neverTwoStretchedDividers() {
    for new in modes {
      for old in modes {
        for concealed in [false, true] {
          for hiddenOK in [false, true] {
            let p = plan(new, from: old, concealed: concealed, hiddenOK: hiddenOK)
            #expect(!(p.divider == .stretch && p.hidden == .stretch), "\(old) → \(new)")
            // Whichever stretches is set second, after the other has shrunk.
            let first = p.hiddenFirst ? p.hidden : p.divider
            #expect(first == .fit, "\(old) → \(new) stretches before shrinking")
          }
        }
      }
    }
  }

  /// Hidden by macOS's restriction, nothing stretches and the fill stays off.
  @Test func macOSHidingStretchesNothing() {
    for new in modes {
      let p = plan(new, concealed: true, fill: true)
      #expect(p.divider == .fit && p.hidden == .fit && !p.hiddenStretched)
      #expect(!p.restoreFill && !p.measureFill)
    }
  }

  @Test func tuckingAwayStretchesTheDivider() {
    let p = plan(.collapsed, fill: true)
    #expect(p.divider == .stretch && p.hidden == .fit)
    #expect(p.restoreFill && p.measureFill)
    #expect(!p.scan)
    #expect(!plan(.collapsed, fill: false).measureFill)
  }

  /// The always-hidden divider stretches only while plain open, left of the
  /// divider, and when there is one.
  @Test func theHiddenDividerStretchesOnlyWhenItCan() {
    #expect(plan(.open).hiddenStretched)
    #expect(plan(.open, fill: true).measureFill)
    #expect(!plan(.open, hiddenOK: false).hiddenStretched)
    #expect(!plan(.open, hasHidden: false).hiddenStretched)
    #expect(!plan(.all).hiddenStretched)
    #expect(!plan(.open, fill: true, hiddenOK: false).measureFill)
  }

  /// Scans run on opening and on showing the always-hidden icons, not on
  /// every re-apply.
  @Test func scansOnOpening() {
    #expect(plan(.open, from: .collapsed).scan)
    #expect(plan(.all, from: .collapsed).scan)
    #expect(plan(.all, from: .open).scan)
    #expect(!plan(.open, from: .open).scan)
    #expect(!plan(.open, from: .all).scan)
    #expect(!plan(.all, from: .all).scan)
    #expect(!plan(.collapsed, from: .open).scan)
  }

  // Icons named by a live reading keep their key as it changes.

  @Test func numbersAreLeftOutOfKeys() {
    #expect(BarItem.steadyLabel("CPU 13%") == "CPU #%")
    #expect(BarItem.steadyLabel("Upload 29 KB/s, Download 1,024 KB/s") == "Upload # KB/s, Download # KB/s")
    #expect(BarItem.steadyLabel("Fri 9:41 PM") == "Fri # PM")
    #expect(BarItem.steadyLabel("Wi-Fi") == "Wi-Fi")
    let a = BarItem(app: "iStat", label: "CPU 13%", frame: .zero, pid: 1, bundleID: "com.bjango.istatmenus.status")
    var b = a; b.label = "CPU 87%"
    #expect(a.key == b.key)
    #expect(matchItem(a, in: [b]) == 0)
  }

  @Test func oldKeysWithNumbersStillMatch() {
    #expect(BarItem.steadyKey("com.x|CPU 13%|0") == "com.x|CPU #%|0")
    #expect(BarItem.steadyKey("com.x|Wi-Fi|0") == "com.x|Wi-Fi|0")
    #expect(BarItem.steadyKey("odd") == "odd")
    #expect(BarItem.steadyKeys(["com.x|CPU 1%|0": 1, "com.x|Mem 2%|0": 2]) == ["com.x|CPU #%|0": 1, "com.x|Mem #%|0": 2])
    #expect(displayName(forKey: "com.x|CPU #%|0") == "CPU …%")

    let d = UserDefaults(suiteName: "steady-keys-test")!
    defer { d.removePersistentDomain(forName: "steady-keys-test") }
    d.set(["Work": ["com.x|CPU 13%|0"]], forKey: IconLayouts.key)
    #expect(IconLayouts.load(from: d).layouts["Work"] == ["com.x|CPU #%|0"])
    d.set(["com.x|CPU 13%|0": 3], forKey: TuckSettings.Key.iconShortcuts)
    d.set(["com.x|CPU 13%|0": "Load"], forKey: TuckSettings.Key.iconNicknames)
    let s = TuckSettings.load(from: d)
    #expect(s.iconShortcuts == ["com.x|CPU #%|0": 3])
    #expect(s.iconNicknames == ["com.x|CPU #%|0": "Load"])
  }
}
