import AppKit
import OSLog

private let log = Logger(subsystem: AppVariant.bundleID, category: "status")

/// Filling the menu bar on a display without a notch.
///
/// The stretched divider has to reach from the arrow to the front app's
/// menu. Short of it (an external display: macOS 27 drops an item half the
/// screen wide, so the divider stops just under half), icons left of it sit
/// at the far left in plain view. Past it (an app with a long menu, like a
/// browser), macOS drops the divider and every icon comes back. So both are
/// sized to the front app's menu, read through Accessibility, and again
/// whenever another app comes forward: the divider up to its ceiling, and
/// the arrow, right against it, takes the rest as blank space on its left
/// (`fillLayout`). While open, the always-hidden divider is sized the same
/// way (`hiddenDividerLength`). And measured again when the arrow moves, or
/// a window opens or comes forward in the front app (its menu may change).
extension StatusController {
  /// Something is stretched that the fill sizes.
  var fillActive: Bool { settings.fillWithoutNotch && ((mode == .collapsed && !concealed) || hiddenStretched) }

  /// Works out the layout once the bar has laid out the last one.
  func scheduleFill(after delay: Double = 0.15) {
    fillWork?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.updateFill() }
    fillWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
  }

  /// Back to a plain arrow, at once (opening, or the setting turned off).
  /// Lengths are set by whoever changes the mode, which starts measuring
  /// again if something is still stretched.
  func clearFill() {
    fillWork?.cancel(); fillWork = nil
    menuCheck?.cancel(); menuCheck = nil
    watchFrontMenu(nil)
    watchFrontApp(false)
    dividerFill = nil
    guard arrowPad != 0 else { return }
    arrowPad = 0
    refresh()
    installHoverTracking()
  }

  /// Reads the bar off the main thread: asking Accessibility about Tuck's
  /// own items is answered on the main thread, so asking from it would
  /// wait on itself.
  private func updateFill() {
    fillWork = nil
    guard (mode == .collapsed && !concealed) || hiddenStretched else { return }
    let collapsed = mode == .collapsed
    watchFrontApp(settings.fillWithoutNotch)
    watchArrow(settings.fillWithoutNotch)
    let stretch = stretchLength()
    guard settings.fillWithoutNotch, TuckedScanner.isTrusted,
          let screen = menuBarScreen, screen.safeAreaInsets.top == 0,
          let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
          let arrowMaxX = arrow.button?.window?.frame.maxX else {
      collapsed ? apply(divider: stretch, pad: 0) : applyHidden(stretch)
      return
    }
    let screenFrame = screen.frame, pid = ProcessInfo.processInfo.processIdentifier
    let hiddenMaxX = hiddenDivider?.button?.window?.frame.maxX
    // The other apps' menus barely change: read them now and then, not at
    // every measure (one collapse can measure several times).
    let readOthers = menuEdgesReadAt.map { Date().timeIntervalSince($0) > 180 } ?? true
    let others = !readOthers ? [] : NSWorkspace.shared.runningApplications
      .filter { $0.activationPolicy == .regular && $0.processIdentifier != front }.map(\.processIdentifier)
    if readOthers { menuEdgesReadAt = Date() }
    DispatchQueue.global(qos: .userInitiated).async {
      let menuMaxX = Self.appMenuMaxX(pid: front, within: screenFrame)
      let own = Self.itemSpans(pid: pid, within: screenFrame)
      DispatchQueue.main.async { [weak self] in
        guard let self, (self.mode == .collapsed) == collapsed, self.fillActive else { return }
        if let menuMaxX { self.menuEdges[front] = menuMaxX }
        if collapsed {
          self.fillCollapsed(FillReading(menuMaxX: menuMaxX, own: own, arrowMaxX: arrowMaxX),
                             stretch: stretch, screenWidth: screenFrame.width)
        } else {
          self.fillOpen(menuMaxX: menuMaxX, own: own, hiddenMaxX: hiddenMaxX,
                        stretch: stretch, screenWidth: screenFrame.width)
        }
        self.watchFrontMenu(front)
      }
      // Every other app's menu too, for a layout the moment it comes
      // forward (backgrounded apps' menus read where they'd sit).
      guard !others.isEmpty else { return }
      var edges: [pid_t: CGFloat] = [:]
      for p in others { edges[p] = Self.appMenuMaxX(pid: p, within: screenFrame) }
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        // Quit apps go; the rest are replaced.
        let running = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        self.menuEdges = self.menuEdges.filter { running.contains($0.key) }.merging(edges) { _, new in new }
      }
    }
  }

  private func fillCollapsed(_ reading: FillReading, stretch: CGFloat, screenWidth: CGFloat) {
    let slack = fillMemory.slack
    defer {
      if fillMemory.slack != slack { log.info("divider dropped; slack \(Int(self.fillMemory.slack), privacy: .public)") }
    }
    switch fillMemory.decide(reading, divider: divider.length, pad: arrowPad, stretch: stretch,
                             screenWidth: screenWidth, canRetry: fillChecks > 0,
                             now: Date().timeIntervalSinceReferenceDate) {
    case .layout(let d, let p): apply(divider: d, pad: p)
    case .retry: fillChecks -= 1; scheduleFill()
    case .keep: break
    case .flip: log.info("fill: holding; the last change would be undone")
    }
  }

  private func fillOpen(menuMaxX: CGFloat?, own: [ClosedRange<CGFloat>], hiddenMaxX: CGFloat?,
                        stretch: CGFloat, screenWidth: CGFloat) {
    guard let menuMaxX else { applyHidden(stretch); return }
    // Its right edge, where the shown icons start: from its window, or as
    // last seen if macOS dropped it.
    guard let right = hiddenMaxX.flatMap({ x in own.contains { abs($0.upperBound - x) < 3 } ? x : nil }) ?? hiddenRight
    else { return }
    let shown = own.contains { abs($0.upperBound - right) < 3 && $0.upperBound - $0.lowerBound >= 15 }
    if !shown, let made = hiddenMenuMaxX, abs(made - menuMaxX) < 2 {
      hiddenSlack = min(hiddenSlack + 24, 192)
      log.info("hidden divider dropped; slack \(Int(self.hiddenSlack), privacy: .public)")
    }
    hiddenRight = right
    hiddenMenuMaxX = menuMaxX
    applyHidden(hiddenDividerLength(right: right, menuMaxX: menuMaxX, stretch: stretch,
                                    screenWidth: screenWidth, slack: hiddenSlack))
  }

  /// Another app came forward: lay out for its menu at once, from what's
  /// known, before macOS has the chance to drop a divider for a menu too
  /// long for it; then measure to make sure.
  private func frontAppChanged(_ app: NSRunningApplication?) {
    guard fillActive else { return }
    // One Tuck hasn't read: read everyone's at the next measure.
    if let pid = app?.processIdentifier, menuEdges[pid] == nil { menuEdgesReadAt = nil }
    if let pid = app?.processIdentifier, let edge = menuEdges[pid], let screen = menuBarScreen,
       screen.safeAreaInsets.top == 0 {
      if mode == .collapsed,
         let l = fillMemory.layout(menuMaxX: edge, stretch: stretchLength(), screenWidth: screen.frame.width) {
        apply(divider: l.divider, pad: l.pad)
      } else if hiddenStretched, let right = hiddenRight {
        applyHidden(hiddenDividerLength(right: right, menuMaxX: edge, stretch: stretchLength(),
                                        screenWidth: screen.frame.width, slack: hiddenSlack))
      }
    }
    fillChecks = 3
    scheduleFill(after: 0.1)
  }

  private func apply(divider length: CGFloat, pad: CGFloat) {
    guard mode == .collapsed,
          abs(pad - arrowPad) >= 1 || abs(length - divider.length) >= 1 else { return }
    // Changed: check again once the bar has moved, a few times at most.
    if fillChecks > 0 { fillChecks -= 1; scheduleFill() }
    log.info("fill: divider \(Int(length), privacy: .public) padding \(Int(pad), privacy: .public)")
    fillMemory.applied(replacing: (divider.length, arrowPad), now: Date().timeIntervalSinceReferenceDate)
    fillAppliedAt = Date()
    lastArrowPad = pad
    dividerFill = length
    lastDividerFill = length
    // Shrink first, so the two together never outgrow the room.
    let padFirst = pad < arrowPad
    if !padFirst { divider.length = length }
    arrowPad = pad
    refresh()
    installHoverTracking()
    if padFirst { divider.length = length }
  }

  private func applyHidden(_ length: CGFloat) {
    guard hiddenStretched, let h = hiddenDivider, abs(h.length - length) >= 1 else { return }
    if fillChecks > 0 { fillChecks -= 1; scheduleFill() }
    log.info("fill: hidden divider \(Int(length), privacy: .public)")
    hiddenFill = length
    h.length = length
  }

  /// The arrow moved or changed size without Tuck asking: icons right of
  /// it came or went. Measure again. Not for the fill's own changes (just
  /// after one): those already measure again, and measuring for them too
  /// could feed on itself.
  private func watchArrow(_ on: Bool) {
    // Watching another window (Reset Layout made a new arrow), or off: let go.
    if !on || arrowObservedWindow !== arrow.button?.window {
      arrowMoveObservers.forEach(NotificationCenter.default.removeObserver)
      arrowMoveObservers = []
      arrowObservedWindow = nil
    }
    if on, arrowMoveObservers.isEmpty, let window = arrow.button?.window {
      arrowObservedWindow = window
      arrowMoveObservers = [NSWindow.didMoveNotification, NSWindow.didResizeNotification].map { name in
        NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated {
            guard let self, self.fillActive,
                  self.fillAppliedAt.map({ Date().timeIntervalSince($0) > 1 }) ?? true else { return }
            self.fillChecks = max(self.fillChecks, 2)
            self.scheduleFill(after: 0.3)
          }
        }
      }
    }
  }

  /// Follows the front app's windows through Accessibility: a menu
  /// changes length with the window in front (a browser's settings window
  /// has fewer menus, say), and no app switch announces it. No polling:
  /// one question each time a window opens or comes forward.
  private func watchFrontMenu(_ pid: pid_t?) {
    guard pid != menuObservedPid else { return }
    if let o = menuObserver {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes)
      menuObserver = nil
    }
    menuObservedPid = nil
    guard let pid else { return }
    var made: AXObserver?
    // Delivered on the main run loop; Tuck's controller lives as long as Tuck.
    guard AXObserverCreate(pid, { _, _, _, refcon in
      guard let refcon else { return }
      let me = Unmanaged<StatusController>.fromOpaque(refcon).takeUnretainedValue()
      MainActor.assumeIsolated { me.frontWindowsChanged() }
    }, &made) == .success, let made else { return }
    let app = AXUIElementCreateApplication(pid)
    let me = Unmanaged.passUnretained(self).toOpaque()
    for n in [kAXFocusedWindowChangedNotification, kAXWindowCreatedNotification] {
      AXObserverAddNotification(made, app, n as CFString, me)
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .commonModes)
    menuObserver = made
    menuObservedPid = pid
  }

  /// A window opened or came forward in the front app: if its menu's
  /// length changed, measure everything again.
  private func frontWindowsChanged() {
    menuCheck?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.checkFrontMenu() }
    menuCheck = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)   // the menu follows the window
  }

  private func checkFrontMenu() {
    menuCheck = nil
    guard fillActive, TuckedScanner.isTrusted, let screen = menuBarScreen, screen.safeAreaInsets.top == 0,
          let front = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
    let known = mode == .collapsed ? fillMemory.menuMaxX : hiddenMenuMaxX
    let frame = screen.frame
    DispatchQueue.global(qos: .userInitiated).async {
      let edge = Self.appMenuMaxX(pid: front, within: frame)
      DispatchQueue.main.async { [weak self] in
        guard let self, self.fillActive, let edge, known.map({ abs($0 - edge) >= 2 }) ?? true else { return }
        self.fillChecks = 3
        self.scheduleFill()
      }
    }
  }

  /// The right edge of an app's menus within `screen`, from Accessibility
  /// (horizontal positions read the same in both coordinate systems). Nil
  /// if they can't be read.
  nonisolated private static func appMenuMaxX(pid: pid_t, within screen: CGRect) -> CGFloat? {
    let el = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(el, 0.25)
    var bar: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, kAXMenuBarAttribute as CFString, &bar) == .success,
          let bar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
    return spans(of: bar as! AXUIElement, within: screen).map(\.upperBound).max()
  }

  /// Where an app's menu bar items are within `screen`, left to right.
  nonisolated private static func itemSpans(pid: pid_t, within screen: CGRect) -> [ClosedRange<CGFloat>] {
    let el = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(el, 0.25)
    var bar: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, "AXExtrasMenuBar" as CFString, &bar) == .success,
          let bar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
    return spans(of: bar as! AXUIElement, within: screen)
  }

  nonisolated private static func spans(of bar: AXUIElement, within screen: CGRect) -> [ClosedRange<CGFloat>] {
    var kids: CFTypeRef?
    guard AXUIElementCopyAttributeValue(bar, kAXChildrenAttribute as CFString, &kids) == .success,
          let items = kids as? [AXUIElement] else { return [] }
    return items.compactMap { item in
      var pos: CFTypeRef?, size: CFTypeRef?
      guard AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &pos) == .success,
            AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &size) == .success,
            let pos, let size else { return nil }
      var p = CGPoint.zero, s = CGSize.zero
      AXValueGetValue(pos as! AXValue, .cgPoint, &p)
      AXValueGetValue(size as! AXValue, .cgSize, &s)
      guard s.width > 0, p.x >= screen.minX - 1, p.x < screen.maxX else { return nil }
      return p.x...(p.x + s.width)
    }.sorted { $0.lowerBound < $1.lowerBound }
  }

  /// Another app's menu is another width: measure again.
  private func watchFrontApp(_ on: Bool) {
    if on, fillObserver == nil {
      fillObserver = NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
      ) { [weak self] note in
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        MainActor.assumeIsolated { self?.frontAppChanged(app) }
      }
    } else if !on, let o = fillObserver {
      NSWorkspace.shared.notificationCenter.removeObserver(o)
      fillObserver = nil
    }
  }

  /// One line for Copy Diagnostics.
  var fillSummary: String {
    guard settings.fillWithoutNotch else { return "off" }
    var parts = ["divider \(Int(divider.length))", "padding \(Int(arrowPad))"]
    if fillMemory.slack > 0 { parts.append("slack \(Int(fillMemory.slack))") }
    if let m = fillMemory.menuMaxX, let screen = menuBarScreen { parts.append("menu edge \(Int(m - screen.frame.minX))") }
    parts.append("\(menuEdges.count) app menus known")
    return parts.joined(separator: ", ")
  }

  /// True for a point (screen coordinates) over the arrow's blank part.
  func overArrowPadding(_ x: CGFloat) -> Bool {
    guard arrowPad > 0, let frame = arrow.button?.window?.frame else { return false }
    return x < frame.minX + arrowPad
  }

  /// The arrow image with `arrowPad` of blank space on its left.
  func padded(_ image: NSImage?) -> NSImage? {
    guard let image, arrowPad > 0 else { return image }
    let pad = arrowPad, size = image.size
    let out = NSImage(size: NSSize(width: size.width + pad, height: size.height), flipped: false) { _ in
      image.draw(in: NSRect(x: pad, y: 0, width: size.width, height: size.height))
      return true
    }
    out.isTemplate = image.isTemplate
    out.accessibilityDescription = image.accessibilityDescription
    return out
  }
}
