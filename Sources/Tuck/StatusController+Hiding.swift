import AppKit

/// When Tuck tucks away by itself, and what opens it: the auto-hide timer,
/// app switches, ⌘-drags, the shortcut's tap-or-hold, and hover mode.
/// Everything here exists only in the state that needs it (nothing polls
/// while tucked).
extension StatusController {
  // MARK: - timers

  /// A main-run-loop timer. The tolerance lets macOS fold Tuck's wakeups
  /// into ones it is doing anyway.
  func timer(_ interval: TimeInterval, tolerance: TimeInterval, repeats: Bool = false,
                     _ body: @escaping @MainActor (StatusController) -> Void) -> Timer {
    let t = Timer(timeInterval: interval, repeats: repeats) { [weak self] _ in
      MainActor.assumeIsolated { if let self { body(self) } }
    }
    t.tolerance = tolerance
    RunLoop.main.add(t, forMode: .common)
    return t
  }

  // MARK: - auto-hide

  func restartAutoHide() {
    autoHideTimer?.invalidate(); autoHideTimer = nil
    autoHideWaited = false
    guard expanded, settings.openOn == .click, settings.autoHide else { return }
    autoHideTimer = timer(TimeInterval(settings.autoHideSeconds), tolerance: 0.5) { $0.autoHideFired() }
  }

  private func autoHideFired() {
    // Never collapse under the pointer or out from under an open menu
    // (say, the dropdown of an icon that was just revealed).
    // With the grace on, a moment more once they've gone.
    let (step, waited) = TuckLogic.autoHideStep(pointerInBar: pointerInMenuBar(), menuOpen: menuOpen(),
                                                waited: autoHideWaited, grace: settings.autoHideGrace)
    autoHideWaited = waited
    switch step {
    case .wait(let seconds): autoHideTimer = timer(seconds, tolerance: 0.3) { $0.autoHideFired() }
    case .collapse: autoCollapse()
    }
  }

  /// Checked when a timer fires or an app switches, and by hover mode's
  /// check while open; not on a schedule of its own.
  private func menuOpen() -> Bool {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
          let top = NSScreen.screens.first?.frame.maxY else { return false }
    let windows = list.compactMap { w -> WindowSnapshot? in
      guard let layer = w[kCGWindowLayer as String] as? Int,
            let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { return nil }
      return WindowSnapshot(layer: layer, bounds: CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0))
    }
    // Each display's menu bar, in the window list's top-left coordinates.
    let bars = NSScreen.screens.map { s in
      CGRect(x: s.frame.minX, y: top - s.frame.maxY, width: s.frame.width, height: Self.barHeight(s))
    }
    return dropdownOpen(windows, bars: bars)
  }

  // MARK: - collapse on app switch

  func watchAppSwitches(_ on: Bool) {
    if on, settings.collapseOnAppSwitch, appSwitchObserver == nil {
      appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
      ) { [weak self] note in
        // Tuck itself coming forward (Settings, quick open) isn't a switch.
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        guard app?.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        MainActor.assumeIsolated { self?.appSwitched() }
      }
    } else if !on || !settings.collapseOnAppSwitch, let o = appSwitchObserver {
      NSWorkspace.shared.notificationCenter.removeObserver(o)
      appSwitchObserver = nil
    }
  }

  private func appSwitched() {
    // A click on a revealed icon can bring its app forward; that's not
    // "moving on", so leave it open while the pointer or a menu says so.
    // Checked a beat later so a menu that opens with the switch is seen.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
      guard let self, self.expanded, self.settings.openOn == .click,
            !self.pointerInMenuBar(), !self.menuOpen() else { return }
      self.autoCollapse()
    }
  }

  // MARK: - ⌘-drag to open

  /// While collapsed, a ⌘-press in the menu bar (the start of rearranging
  /// icons) opens Tuck so icons can be dropped into the tucked area. A
  /// global mouse-down monitor needs no permission; it exists only while
  /// collapsed and only if the setting is on.
  func watchDrags(_ on: Bool) {
    if on, settings.openWhileDragging, dragMonitor == nil {
      dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
        guard event.modifierFlags.contains(.command) else { return }
        MainActor.assumeIsolated {
          guard let self, !self.expanded, self.pointerInMenuBar() else { return }
          self.expand()
        }
      }
    } else if !on || !settings.openWhileDragging, let m = dragMonitor {
      NSEvent.removeMonitor(m)
      dragMonitor = nil
    }
  }

  // MARK: - shortcut: tap to toggle, hold to peek

  func hotKeyPressed() {
    peek = (wasCollapsed: !expanded, at: Date())
    toggle()
  }

  func hotKeyReleased() {
    // Held past a tap: it was a peek, so put things back.
    if let p = peek, TuckLogic.peekEnds(wasCollapsed: p.wasCollapsed, heldFor: Date().timeIntervalSince(p.at)) { collapse() }
    peek = nil
  }

  // MARK: - hover mode

  func installHoverTracking() {
    stopHoverWatch()
    hoverOpenTimer?.invalidate()
    hoverOpenTimer = nil
    if let area = trackingArea { arrow.button?.removeTrackingArea(area) }
    trackingArea = nil
    guard settings.openOn == .hover, let button = arrow.button else { return }
    // Only the arrow itself, not the blank space of a filled-out one.
    let area = arrowPad > 0
      ? NSTrackingArea(rect: NSRect(x: arrowPad, y: -20, width: 400, height: 80),
                       options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
      : NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
    button.addTrackingArea(area)
    trackingArea = area
    if expanded { startHoverWatch() }
  }

  /// Hover mode closes once the pointer has been off the menu bar for a
  /// moment. The watch runs only while open.
  func startHoverWatch() {
    guard settings.openOn == .hover, hoverWatch == nil else { return }
    lastPointerInBar = Date()
    scheduleHoverTick(after: 0.15)
  }

  private func scheduleHoverTick(after seconds: TimeInterval) {
    hoverWatch = timer(seconds, tolerance: seconds / 3) { $0.hoverTick() }
  }

  func stopHoverWatch() {
    hoverWatch?.invalidate()
    hoverWatch = nil
  }

  @objc func mouseEntered(with event: NSEvent) {
    guard settings.openOn == .hover, !expanded else { return }
    hoverOpenTimer?.invalidate()
    hoverOpenTimer = timer(0.15, tolerance: 0.03) { $0.expand() }
  }

  @objc func mouseExited(with event: NSEvent) {
    hoverOpenTimer?.invalidate()
  }

  /// A one-shot that re-arms itself: quick while the pointer may be
  /// leaving, slow while a dropdown holds Tuck open (asking the window
  /// server about every window ~7 times a second would be wasteful).
  private func hoverTick() {
    hoverWatch = nil
    guard settings.openOn == .hover, expanded else { return }
    if peeking || (holdOpenUntil ?? .distantPast) > Date() { scheduleHoverTick(after: 0.6); return }
    let inBar = pointerInMenuBar()
    let menu = !inBar && menuOpen()
    if inBar || menu { lastPointerInBar = Date() }
    switch TuckLogic.hoverStep(pointerInBar: inBar, menuOpen: menu, sinceInBar: Date().timeIntervalSince(lastPointerInBar)) {
    case .check(let after): scheduleHoverTick(after: after)
    case .collapse: autoCollapse()
    }
  }

  private func pointerInMenuBar() -> Bool {
    let p = NSEvent.mouseLocation
    guard let screen = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) else { return false }
    return p.y >= screen.frame.maxY - Self.barHeight(screen) - 2
  }

  static func barHeight(_ screen: NSScreen) -> CGFloat {
    max(NSStatusBar.system.thickness, screen.frame.maxY - screen.visibleFrame.maxY)
  }
}
