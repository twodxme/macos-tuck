import AppKit
import Testing
@testable import Tuck

/// Copy Diagnostics promises no icon names, app names or anything personal.
@MainActor @Suite(.serialized) struct DiagnosticsTests {
  @Test func reportNamesNoIconsLayoutsOrHome() {
    let d = UserDefaults.standard
    let keys = [TuckSettings.Key.iconShortcuts, TuckSettings.Key.layoutShortcuts]
    let before = keys.map { d.object(forKey: $0) }
    defer { for (k, v) in zip(keys, before) { v == nil ? d.removeObject(forKey: k) : d.set(v, forKey: k) } }
    d.set(["Secret App|Secret Label|0": 1, "Other App||0": 2], forKey: TuckSettings.Key.iconShortcuts)
    d.set(["My Private Layout": 1], forKey: TuckSettings.Key.layoutShortcuts)

    let state = Diagnostics.State(mode: "collapsed", misplaced: false, tuckedCount: 3, hiddenByNotch: 0, fill: "off")
    let report = Diagnostics.report(state: state, bar: ["100…124 (24) app", "130…160 (30) Tuck arrow"], log: "(nothing logged)")

    for secret in ["Secret App", "Secret Label", "Other App", "My Private Layout", NSHomeDirectory()] {
      #expect(!report.contains(secret), "report contains \(secret)")
    }
    #expect(report.contains("\(TuckSettings.Key.iconShortcuts): 2 icon(s)"))
    #expect(report.contains("\(TuckSettings.Key.layoutShortcuts): 1 layout(s)"))
    #expect(report.contains("Tucked icons: 3"))
  }
}
