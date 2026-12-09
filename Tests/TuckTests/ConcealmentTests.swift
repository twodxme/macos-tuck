import CoreGraphics
import Testing
@testable import Tuck

/// Readings from a 1920-point external display (x from -1920; the bar at
/// y -525 in Accessibility's coordinates), open, the arrow's right edge at
/// -504: four tucked apps left of it, iStat Menus (four icons) and one
/// other app right of it, then Control Center and the clock. One icon sits
/// on the laptop's bar (y 10).
@Suite struct ConcealmentTests {
  func item(_ id: String, _ x: CGFloat, _ w: CGFloat, y: CGFloat = -525, app: String? = nil) -> BarItem {
    BarItem(app: app ?? id, label: "", frame: CGRect(x: x, y: y, width: w, height: 24), pid: 1, bundleID: id)
  }

  var bar: [BarItem] {
    [item("io.tailscale.ipn.macsys", -725, 24), item("de.milchimgemuesefach.Display-Menu", -687, 26),
     item("com.fiplab.memoryclean3", -655, 70), item("com.google.drivefs", -587, 34),
     item("com.bjango.istatmenus.status", -497, 57, app: "iStat Menus Menubar"),
     item("com.bjango.istatmenus.status", -426, 27, app: "iStat Menus Menubar"),
     item("com.bjango.istatmenus.status", -385, 79, app: "iStat Menus Menubar"),
     item("com.robinebers.openusage", -300, 70),
     item("com.bjango.istatmenus.status", -224, 27, app: "iStat Menus Menubar"),
     item("com.apple.MenuBarAgent", -182, 26), item("com.apple.MenuBarAgent", -140, 120)]
  }
  let arrow: CGFloat = -504

  @Test func shownAppsAreThoseRightOfTheArrowPlusTuck() {
    let shown = Concealment.shownApps(bar, shownFrom: arrow)
    #expect(shown == ["com.bjango.istatmenus.status", "com.robinebers.openusage", "com.twodxme.tuck", "com.twodxme.tuck.dev"])
    // macOS's own items aren't apps to allow; they're kept as system items.
    #expect(!shown.contains("com.apple.MenuBarAgent"))
  }

  @Test func iconsOnAnotherDisplaysBarAreSetApart() {
    let laptop = item("com.anysphere.sand", 1273, 51, y: 10)
    let (on, elsewhere) = Concealment.split(bar + [laptop], barY: -528)
    #expect(on.count == bar.count)
    #expect(elsewhere.map(\.bundleID) == ["com.anysphere.sand"])
  }

  @Test func anAppOnBothSidesStaysAndIsNamed() {
    let both = bar + [item("com.robinebers.openusage", -760, 20)]
    #expect(Concealment.shownApps(both, shownFrom: arrow).contains("com.robinebers.openusage"))
    #expect(Concealment.splitApps(both, shownFrom: arrow) == ["com.robinebers.openusage"])
    #expect(Concealment.splitApps(bar, shownFrom: arrow).isEmpty)
  }

  @Test func gapFollowsTheLayout() {
    #expect(Concealment.iconGap(bar, shownFrom: arrow) == 14)
  }

  @Test func onlyMacOSItemsThatVanishedCountAsAllowance() {
    let gap = Concealment.iconGap(bar, shownFrom: arrow)
    // Clock and Control Center stay: nothing vanished.
    let systemNow = bar.filter { $0.bundleID == "com.apple.MenuBarAgent" }
    #expect(Concealment.lostSystemWidth(before: bar, after: systemNow, shownFrom: arrow, gap: gap) == 0)
    // A Focus icon left the bar (macOS can't keep it): its width plus a gap.
    var focus = item("com.apple.MenuBarAgent", -212, 24); focus.label = "Focus"
    #expect(Concealment.lostSystemWidth(before: bar + [focus], after: systemNow, shownFrom: arrow, gap: gap) == 24 + gap)
    // Kept items (Wi-Fi, say) still there: no allowance for them.
    var wifi = item("com.apple.MenuBarAgent", -212, 24); wifi.label = "Wi-Fi"
    #expect(Concealment.lostSystemWidth(before: bar + [wifi], after: systemNow + [wifi], shownFrom: arrow, gap: gap) == 0)
  }

  /// Measured: tucked away under the restriction, the arrow moved 246
  /// points right, iStat Menus' four icons and their gaps.
  @Test func theAppMacOSCouldNotKeepIsFoundByWidth() {
    let running: Set<String> = ["com.bjango.istatmenus.status", "com.robinebers.openusage"]
    func suspects(_ lost: CGFloat, _ r: Set<String> = running) -> [String] {
      Concealment.suspects(bar, shownFrom: arrow, lost: lost, running: r)
    }
    #expect(suspects(246) == ["com.bjango.istatmenus.status"])
    #expect(suspects(84) == ["com.robinebers.openusage"])
    // Both: 246 + 84.
    #expect(Set(suspects(330)) == ["com.bjango.istatmenus.status", "com.robinebers.openusage"])
    // Nothing that wide: unnamed.
    #expect(suspects(600).isEmpty)
    // An app that quit took its icons along: not the restriction's doing.
    #expect(suspects(84, ["com.bjango.istatmenus.status"]).isEmpty)
  }

  @Test func helpersAreNamedForTheirApp() {
    #expect(Concealment.appName(fromProcess: "iStat Menus Menubar") == "iStat Menus")
    #expect(Concealment.appName(fromProcess: "Dropbox Helper") == "Dropbox")
    #expect(Concealment.appName(fromProcess: "Bartender") == "Bartender")
    // A name that's only the suffix stays.
    #expect(Concealment.appName(fromProcess: "Helper") == "Helper")
  }

  @Test func systemItemsAreTheNineMacOSCanKeep() {
    #expect(MenuBarRestriction.systemItems.map(\.intValue) == Array(0...8))
  }
}
