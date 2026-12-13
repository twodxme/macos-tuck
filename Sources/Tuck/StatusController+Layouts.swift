import AppKit
import os

private let log = Logger(subsystem: AppVariant.bundleID, category: "layouts")

/// Applying a saved layout (`IconLayouts`): one ⌘-drag at a time, untucking
/// first, rescanning after each move, since every move shifts the rest.
extension StatusController {
  /// At most this many moves per apply, so a layout that can't be reached
  /// (an icon macOS won't move) can't loop.
  private static let maxLayoutMoves = 24

  /// A fresh scan with only the tucked section out: in `.all` mode the
  /// tucked list would include the always-hidden icons, which a layout
  /// never moves.
  func withPlainOpenScan(_ body: @escaping ([TuckedScanner.Found]) -> Void) {
    if mode == .all { setMode(.open) }
    withFreshScan(body)
  }

  /// A layout is being applied, or an icon dragged: nothing else should move icons now.
  var movingIcons: Bool { layoutRun != nil || TuckedScanner.isDragging }

  /// Tucks these icons away, leaving the rest as they are: the notch
  /// warning's and the tidy-up tip's Tuck Them.
  func tuck(_ keys: Set<String>) {
    guard canScan, !movingIcons else { return }
    let wasCollapsed = !expanded
    withPlainOpenScan { [weak self] list in
      self?.applyLayout(Set(list.map(\.item.key)).union(keys), wasCollapsed: wasCollapsed)
    }
  }

  func applyLayout(_ want: Set<String>, move: Int = 0, wasCollapsed: Bool? = nil) {
    guard canScan else { return }
    if move == 0 {
      // One at a time: two interleaved would drag icons back and forth.
      guard !movingIcons else { log.info("layout: already moving icons"); return }
      layoutRun = LayoutRun(wasCollapsed: wasCollapsed ?? !expanded)
    }
    guard move < Self.maxLayoutMoves else { log.info("layout: gave up after \(move) moves"); finishLayout(); return }
    withPlainOpenScan { [weak self] _ in
      guard let self else { return }
      guard let arrowFrame = self.arrow.button?.window?.frame,
            let dividerFrame = self.divider.button?.window?.frame,
            let top = NSScreen.screens.first?.frame.maxY else { self.finishLayout(); return }
      // Horizontal positions read the same in both coordinate systems.
      let visible = self.lastFound.filter { $0.item.frame.minX >= arrowFrame.maxX - 2 }
      let moves = IconLayouts.moves(tucked: self.tucked.map(\.item), visible: visible.map(\.item), want: want)
      let y = top - arrowFrame.midY
      let step: (TuckedScanner.Found, CGPoint)?
      if let next = moves.untuck.first, let f = self.tucked.first(where: { $0.item == next }) {
        step = (f, CGPoint(x: arrowFrame.maxX + 6, y: y))          // right of the arrow: in view
      } else if let next = moves.tuck.first, let f = visible.first(where: { $0.item == next }) {
        step = (f, CGPoint(x: dividerFrame.minX - 8, y: y))        // left of the divider: tucked
      } else {
        step = nil
      }
      guard let (found, to) = step else {
        let secs = Date().timeIntervalSince(self.layoutRun?.started ?? Date())
        log.info("layout applied in \(move, privacy: .public) moves, \(String(format: "%.1f", secs), privacy: .public) s")
        self.finishLayout()
        return
      }
      let from = CGPoint(x: found.item.frame.midX, y: found.item.frame.midY)
      TuckedScanner.commandDrag(from: from, to: to) { [weak self] in
        // Next move as soon as the bar has stopped moving, not after a
        // fixed wait: the icon crossing shifts the divider, then settles.
        // Next move as soon as the bar has stopped moving, not after a
        // fixed wait: the icon crossing shifts the divider, then settles.
        self?.whenSettled(atLeast: 0.2) { self?.applyLayout(want, move: move + 1) }
      }
    }
  }

  /// Done (or given up): tucked away again if it was before.
  private func finishLayout() {
    let wasCollapsed = layoutRun?.wasCollapsed ?? false
    layoutRun = nil
    if wasCollapsed { collapse() }
  }
}
