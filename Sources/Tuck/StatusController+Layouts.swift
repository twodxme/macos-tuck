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

  func applyLayout(_ want: Set<String>, move: Int = 0) {
    guard canScan else { return }
    guard move < Self.maxLayoutMoves else { log.info("layout: gave up after \(move) moves"); return }
    withPlainOpenScan { [weak self] _ in
      guard let self,
            let arrowFrame = self.arrow.button?.window?.frame,
            let dividerFrame = self.divider.button?.window?.frame,
            let top = NSScreen.screens.first?.frame.maxY else { return }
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
        log.info("layout applied in \(move) moves")
        return
      }
      let from = CGPoint(x: found.item.frame.midX, y: found.item.frame.midY)
      TuckedScanner.commandDrag(from: from, to: to) { [weak self] in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.applyLayout(want, move: move + 1) }
      }
    }
  }
}
