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
        m.hiddenByNotch = 2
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
}
