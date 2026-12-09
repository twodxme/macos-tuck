import CoreGraphics
import Testing
@testable import Tuck

/// The decisions behind hiding with macOS's restriction: what scans learn,
/// which apps to keep, what a check finds, the remembered blocks (with
/// versions, so an update tries again) and the status Settings shows.
@Suite struct RestrictionTests {
  func item(_ id: String, _ x: CGFloat, _ w: CGFloat = 24) -> BarItem {
    BarItem(app: id, label: "", frame: CGRect(x: x, y: 0, width: w, height: 24), pid: 1, bundleID: id)
  }

  let istat = "com.bjango.istatmenus.status", drive = "com.google.drivefs", clock = "com.example.clock"

  // MARK: learning

  @Test func learnAddsShownDropsTuckedKeepsUnseen() {
    // The arrow at 100: iStat right of it, Drive left; Clock not on the bar now.
    let items = [item(drive, 50), item(istat, 120), item(Concealment.menuBarAgent, 200)]
    let learned = Concealment.learn(items, shownFrom: 100, into: [drive, clock])
    #expect(learned == [istat, clock])
  }

  @Test func learnStartsFromNothingAndLeavesTuckOut() {
    let items = [item(istat, 120), item("com.twodxme.tuck", 110)]
    #expect(Concealment.learn(items, shownFrom: 100, into: nil) == [istat])
  }

  @Test func learnKeepsAnAppWithIconsOnBothSides() {
    let items = [item(istat, 50), item(istat, 120)]
    #expect(Concealment.learn(items, shownFrom: 100, into: []) == [istat])
  }

  // MARK: which modes hide

  @Test func hidesTuckedAwayAndOpenOnlyWithTheHiddenSection() {
    #expect(Concealment.hides(.collapsed, hiddenSectionInPlace: false))
    #expect(Concealment.hides(.open, hiddenSectionInPlace: true))
    #expect(!Concealment.hides(.open, hiddenSectionInPlace: false))
    #expect(!Concealment.hides(.all, hiddenSectionInPlace: true))
  }

  // MARK: the apps to keep

  func keep(mayConceal: Bool = true, hides: Bool = true, scanned: Bool = true, shown: Set<String>? = ["a"],
            collapsed: Bool = true, hideUnkeepable: Bool = false, blocked: Bool = false) -> Set<String>? {
    Concealment.keepSet(mayConceal: mayConceal, hides: hides, scanned: scanned, shown: shown,
                        collapsed: collapsed, hideUnkeepable: hideUnkeepable, isBlocked: { _ in blocked })
  }

  @Test func keepsTheShownAppsPlusTuck() {
    #expect(keep() == Set(["a"]).union(Concealment.ownBundleIDs))
  }

  @Test func noRestrictionWhenItCantOrNeedntBeUsed() {
    #expect(keep(mayConceal: false) == nil)
    #expect(keep(hides: false) == nil)
    #expect(keep(scanned: false) == nil)  // no scan this session to check against
    #expect(keep(shown: nil) == nil)
  }

  @Test func blockedAppsMeanTheDividerUnlessHiddenAnywayWhileTucked() {
    #expect(keep(blocked: true) == nil)
    #expect(keep(hideUnkeepable: true, blocked: true) != nil)
    // Open, the blocked app must show: the divider, whatever the setting.
    #expect(keep(collapsed: false, hideUnkeepable: true, blocked: true) == nil)
  }

  // MARK: the check

  @Test func checkAllowsMacOSsOwnItemsAndAFewPoints() {
    #expect(Concealment.outcome(moved: 0, allowance: 0, collapsed: true, hideUnkeepable: false) == .kept)
    #expect(Concealment.outcome(moved: 8, allowance: 0, collapsed: true, hideUnkeepable: false) == .kept)
    #expect(Concealment.outcome(moved: 60, allowance: 55, collapsed: true, hideUnkeepable: false) == .kept)
    #expect(Concealment.outcome(moved: 9, allowance: 0, collapsed: true, hideUnkeepable: false) == .useDivider)
  }

  @Test func checkHidesAnywayOnlyTuckedAwayWithTheSetting() {
    #expect(Concealment.outcome(moved: 90, allowance: 0, collapsed: true, hideUnkeepable: true) == .hideAnyway)
    #expect(Concealment.outcome(moved: 90, allowance: 0, collapsed: false, hideUnkeepable: true) == .useDivider)
  }

  // MARK: remembered blocks

  @Test func aCulpritBlocksAnySetWithItAtTheSameVersion() {
    var list = Concealment.BlockList()
    list.block([istat], whole: false, names: ["iStat Menus Menubar"]) { _ in "7.30" }
    #expect(list.blocks([istat, drive]) { _ in "7.30" })
    #expect(!list.blocks([drive]) { _ in "7.30" })
    #expect(list.names == ["iStat Menus Menubar"])
  }

  @Test func anUpdateGetsAnotherTry() {
    var list = Concealment.BlockList()
    list.block([istat], whole: false, names: []) { _ in "7.30 (1)" }
    #expect(!list.blocks([istat]) { _ in "7.5.1 (2)" })
  }

  @Test func aWholeSetBlocksOnlyThatExactSetAtThoseVersions() {
    var list = Concealment.BlockList()
    let versions = [istat: "7.30", drive: "100"]
    list.block([istat, drive, "com.twodxme.tuck"], whole: true, names: []) { versions[$0]! }
    #expect(list.blocks([istat, drive, "com.twodxme.tuck.dev"]) { versions[$0]! })  // Tuck never counts
    #expect(!list.blocks([istat]) { versions[$0]! })
    #expect(!list.blocks([istat, drive, clock]) { versions[$0] ?? "1" })
    #expect(!list.blocks([istat, drive]) { $0 == drive ? "101" : versions[$0]! })
  }

  @Test func onlyTheLastFourWholeSetsAreKept() {
    var list = Concealment.BlockList()
    for n in 1...6 { list.block(["app\(n)"], whole: true, names: []) { _ in "1" } }
    #expect(list.sets.count == 4)
    #expect(!list.blocks(["app1"]) { _ in "1" })
    #expect(list.blocks(["app6"]) { _ in "1" })
  }

  @Test func namesGatherWithoutRepeats() {
    var list = Concealment.BlockList()
    list.block([istat], whole: false, names: ["b", "a"]) { _ in "1" }
    list.block([drive], whole: false, names: ["a", "c"]) { _ in "1" }
    #expect(list.names == ["a", "b", "c"])
  }

  @Test func blockListSurvivesTheDefaultsRoundTrip() {
    var list = Concealment.BlockList()
    list.block([istat], whole: false, names: ["iStat"]) { _ in "7.30" }
    list.block([drive, clock], whole: true, names: []) { _ in "2" }
    #expect(Concealment.BlockList(list.stored) == list)
    // Before any block, and from a default written by an older Tuck with only some keys.
    #expect(Concealment.BlockList(nil) == Concealment.BlockList())
    #expect(Concealment.BlockList(["apps": [istat: "7.30"]]).blocks([istat]) { _ in "7.30" })
  }

  // MARK: status

  func status(hideWithMacOS: Bool = true, available: Bool = true, trusted: Bool = true, capture: Bool = false,
              blocked: [String]? = nil, hideUnkeepable: Bool = false, concealed: Bool = false,
              scanned: Bool = true) -> RestrictionStatus {
    .from(hideWithMacOS: hideWithMacOS, available: available, trusted: trusted, captureInUse: capture,
          blocked: blocked, hideUnkeepable: hideUnkeepable, concealed: concealed, scanned: scanned)
  }

  @Test func statusChecksTheSettingAndMacOSFirst() {
    #expect(status(hideWithMacOS: false, available: false) == .off)
    #expect(status(available: false, trusted: false) == .unavailable)
    #expect(status(trusted: false, capture: true) == .needsAccess)
    #expect(status(capture: true, blocked: ["iStat"]) == .paused)
  }

  @Test func statusNamesBlockedApps() {
    #expect(status(blocked: ["iStat"], concealed: true) == .blocked(["iStat"]))
    #expect(status(blocked: ["iStat"], hideUnkeepable: true) == .hidingAnyway(["iStat"]))
  }

  @Test func statusOtherwiseSaysWhatItsDoing() {
    #expect(status(concealed: true) == .hiding)
    #expect(status() == .ready)
    #expect(status(scanned: false) == .learning)
  }
}
