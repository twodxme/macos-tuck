import AppKit
import os

private let log = Logger(subsystem: AppVariant.bundleID, category: "status")

/// Getting Tuck's own items laid out: at launch, after Reset Arrow and
/// Divider, and while macOS keeps them off screen.
extension StatusController {
  /// Collapse as soon as the items are laid out, so tucked icons don't
  /// flash at login. When the last session ended with a sound layout, the
  /// divider is stretched straight away and checked once laid out.
  func startUp() {
    // Staying open (Start open, the first-run guide, a display without a
    // notch) still checks the layout, so a misplaced divider is noticed.
    guard !settings.startOpen, mayCollapseOnItsOwn else { setMode(.open); waitForLayout(tries: 50); return }
    if UserDefaults.standard.bool(forKey: Self.layoutOKKey) {
      setMode(.collapsed)
    }
    waitForLayout(tries: 50)
  }

  func waitForLayout(tries: Int) {
    // Fresh items report x = 0 until the bar has placed them; wait for
    // real, distinct positions before judging the layout.
    let a = arrow.button?.window?.frame ?? .zero, d = divider.button?.window?.frame ?? .zero
    let screens = NSScreen.screens.map(\.frame)
    func retry() {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in self?.waitForLayout(tries: tries - 1) }
    }
    if mode == .collapsed {
      // Collapsed from the first frame (the last layout was sound). A
      // stretched divider reports no useful position; what matters is that
      // the arrow landed on screen. If it didn't, open and judge the layout
      // properly: the divider may be the wrong way round, or something else
      // may be hiding Tuck.
      if TuckLogic.isPlaced(a, screens: screens) { return }
      guard tries > 0 else {
        log.info("arrow never landed on screen: \(NSStringFromRect(a), privacy: .public)")
        expand()
        waitForLayout(tries: 50)
        return
      }
      retry()
      return
    }
    if TuckLogic.isPlaced(a, screens: screens), TuckLogic.isPlaced(d, screens: screens), a.minX != d.minX {
      switch layoutCheck() {
      case .wrongWayRound: expand(misplaced: true)
      case .offScreen: waitUntilOnScreen()
      case .ok:
        if !settings.startOpen, mayCollapseOnItsOwn { setMode(.collapsed, misplaced: false) }
        else { setMode(mode, misplaced: false) }
      }
      return
    }
    guard tries > 0 else {
      // Not even the arrow on screen: hidden, not the wrong way round.
      if !TuckLogic.isPlaced(a, screens: screens) { waitUntilOnScreen() } else { expand(misplaced: true) }
      return
    }
    retry()
  }

  /// Tuck's layout as it stands. Remembered for the next launch, except
  /// while off screen, which says nothing about the layout.
  func layoutCheck() -> LayoutCheck {
    let a = arrow.button?.window?.frame, d = divider.button?.window?.frame
    let check = checkLayout(arrow: a, divider: d, screens: NSScreen.screens.map(\.frame))
    if check != .offScreen {
      let ok = check == .ok
      if UserDefaults.standard.object(forKey: Self.layoutOKKey) as? Bool != ok {
        UserDefaults.standard.set(ok, forKey: Self.layoutOKKey)
      }
    }
    if check != .ok {
      log.info("layout \(String(describing: check), privacy: .public): arrow=\(NSStringFromRect(a ?? .zero), privacy: .public) divider=\(NSStringFromRect(d ?? .zero), privacy: .public)")
    }
    return check
  }

  /// macOS hasn't shown Tuck's items (see `LayoutCheck.offScreen`). Stay
  /// open, and judge the layout again once the arrow moves on screen: an
  /// event, not a poll, so nothing runs meanwhile.
  func waitUntilOnScreen() {
    offScreen = true
    if !expanded || misplaced { expand(misplaced: false) }
    guard offScreenObserver == nil, let window = arrow.button?.window else { return }
    log.info("waiting for Tuck's items to come on screen")
    offScreenObserver = NotificationCenter.default.addObserver(
      forName: NSWindow.didMoveNotification, object: window, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, let frame = self.arrow.button?.window?.frame,
              TuckLogic.isPlaced(frame, screens: NSScreen.screens.map(\.frame)) else { return }
        self.stopWaitingForScreen()
        log.info("Tuck's items came on screen")
        self.waitForLayout(tries: 50)
      }
    }
  }

  func stopWaitingForScreen() {
    offScreen = false
    if let o = offScreenObserver { NotificationCenter.default.removeObserver(o); offScreenObserver = nil }
  }
}
