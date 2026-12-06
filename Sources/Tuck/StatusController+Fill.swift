import AppKit
import OSLog

private let log = Logger(subsystem: AppVariant.bundleID, category: "status")

/// Filling the menu bar while tucked away on a display without a notch.
///
/// The stretched divider has to reach from the arrow to the front app's
/// menu. Short of it (an external display: macOS 27 drops an item half the
/// screen wide, so the divider stops just under half), icons left of it sit
/// at the far left in plain view. Past it (an app with a long menu, like a
/// browser), macOS drops the divider and every icon comes back. So both are
/// sized to the front app's menu, read through Accessibility, and again
/// whenever another app comes forward: the divider up to its ceiling, and
/// the arrow, right against it, takes the rest as blank space on its left
/// (`fillLayout`).
extension StatusController {
  /// Works out the layout once the bar has laid out the last one.
  func scheduleFill(after delay: Double = 0.15) {
    fillWork?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.updateFill() }
    fillWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
  }

  /// Back to a plain arrow, at once (opening, or the setting turned off).
  /// The divider's length is set by whoever changes the mode.
  func clearFill() {
    fillWork?.cancel(); fillWork = nil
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
    guard mode == .collapsed else { return }
    watchFrontApp(settings.fillWithoutNotch)
    let stretch = stretchLength()
    guard settings.fillWithoutNotch, TuckedScanner.isTrusted,
          let screen = menuBarScreen, screen.safeAreaInsets.top == 0,
          let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
          let arrowMaxX = arrow.button?.window?.frame.maxX else { apply(divider: stretch, pad: 0); return }
    let screenFrame = screen.frame, pid = ProcessInfo.processInfo.processIdentifier
    let others = NSWorkspace.shared.runningApplications
      .filter { $0.activationPolicy == .regular && $0.processIdentifier != front }.map(\.processIdentifier)
    DispatchQueue.global(qos: .userInitiated).async {
      let menuMaxX = Self.appMenuMaxX(pid: front, within: screenFrame)
      let own = Self.itemSpans(pid: pid, within: screenFrame)
      DispatchQueue.main.async { [weak self] in
        guard let self, self.mode == .collapsed else { return }
        if let menuMaxX { self.menuEdges[front] = menuMaxX }
        let reading = FillReading(menuMaxX: menuMaxX, own: own, arrowMaxX: arrowMaxX)
        let slack = self.fillMemory.slack
        defer {
          if self.fillMemory.slack != slack { log.info("divider dropped; slack \(Int(self.fillMemory.slack), privacy: .public)") }
        }
        switch self.fillMemory.decide(reading, divider: self.divider.length, pad: self.arrowPad, stretch: stretch,
                                      screenWidth: screenFrame.width, canRetry: self.fillChecks > 0) {
        case .layout(let d, let p): self.apply(divider: d, pad: p)
        case .retry: self.fillChecks -= 1; self.scheduleFill()
        case .keep: break
        }
      }
      // Every other app's menu too, for a layout the moment it comes
      // forward (backgrounded apps' menus read where they'd sit).
      var edges: [pid_t: CGFloat] = [:]
      for p in others { edges[p] = Self.appMenuMaxX(pid: p, within: screenFrame) }
      DispatchQueue.main.async { [weak self] in
        self?.menuEdges.merge(edges) { _, new in new }
      }
    }
  }

  /// Another app came forward: lay out for its menu at once, from what's
  /// known, before macOS has the chance to drop the divider for a menu
  /// too long for it; then measure to make sure.
  private func frontAppChanged(_ app: NSRunningApplication?) {
    guard mode == .collapsed else { return }
    if let pid = app?.processIdentifier, let edge = menuEdges[pid], let screen = menuBarScreen,
       screen.safeAreaInsets.top == 0,
       let l = fillMemory.layout(menuMaxX: edge, stretch: stretchLength(), screenWidth: screen.frame.width) {
      apply(divider: l.divider, pad: l.pad)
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
