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
    DispatchQueue.global(qos: .userInitiated).async {
      let menuMaxX = Self.appMenuMaxX(pid: front, within: screenFrame)
      let own = Self.itemSpans(pid: pid, within: screenFrame)
      DispatchQueue.main.async { [weak self] in
        guard let self, self.mode == .collapsed else { return }
        if let l = self.wantedLayout(menuMaxX: menuMaxX, own: own, arrowMaxX: arrowMaxX,
                                     stretch: stretch, screenWidth: screenFrame.width) {
          self.apply(divider: l.divider, pad: l.pad)
        }
      }
    }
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

  /// The layout for the bar as it is, or nil to keep the current one
  /// (the bar hasn't settled, or can't be read).
  private func wantedLayout(menuMaxX: CGFloat?, own: [ClosedRange<CGFloat>], arrowMaxX: CGFloat,
                            stretch: CGFloat, screenWidth: CGFloat) -> (divider: CGFloat, pad: CGFloat)? {
    guard let a = own.first(where: { abs($0.upperBound - arrowMaxX) < 3 }) else {
      // Mid-move: the arrow isn't where its window says yet. Try again.
      if fillChecks > 0 { fillChecks -= 1; scheduleFill() }
      return nil
    }
    guard let menuMaxX else { return (stretch, 0) }
    // The bar lags what Tuck last set, and moves in steps (the arrow can
    // grow before it moves over): measure only once the arrow shows the
    // padding last set, its right edge where it was. Otherwise the padding
    // gets counted twice. A few tries; after that the arrow itself changed
    // (its count, icons right of it), so take it as it is.
    let width = a.upperBound - a.lowerBound
    if arrowPad == 0, arrowPlainWidth == nil { arrowPlainWidth = width }
    var shown = width - (arrowPlainWidth ?? width - arrowPad)
    let edgeHeld = arrowRightEdge.map { abs($0 - a.upperBound) <= 3 } ?? true
    if abs(shown - arrowPad) > 3 || !edgeHeld {
      if fillChecks > 0 { fillChecks -= 1; scheduleFill(); return nil }
      arrowPlainWidth = width - arrowPad
      shown = arrowPad
    }
    arrowRightEdge = a.upperBound
    if arrowPad == 0 { arrowPlainWidth = width }
    let plain = width - shown
    // The divider: left of the arrow, as long as last set or (the bar
    // still catching up) the widest item there; tucked icons have gone to «.
    let left = own.filter { $0.upperBound <= a.lowerBound + 1 }
    let d = left.last(where: { abs(($0.upperBound - $0.lowerBound) - divider.length) < 5 })
      ?? left.filter { $0.upperBound - $0.lowerBound >= 100 }.max { ($0.upperBound - $0.lowerBound) < ($1.upperBound - $1.lowerBound) }
    if d == nil, let made = fillMenuMaxX, abs(made - menuMaxX) < 2 {
      // macOS dropped it with a layout made for this very menu: leave
      // more room than worked out.
      fillSlack = min(fillSlack + 24, 192)
      log.info("divider dropped; slack \(Int(self.fillSlack), privacy: .public)")
    }
    fillMenuMaxX = menuMaxX
    // Padding only with nothing between divider and arrow: blank space
    // with an icon in the middle of it would look broken. Without the
    // padding the divider would end 6 points left of the plain arrow.
    let adjacent = d.map { abs(a.lowerBound - $0.upperBound) < 12 } ?? true
    let dividerRight = d.map { $0.upperBound + shown } ?? (a.upperBound - plain - 6)
    let l = fillLayout(room: dividerRight - menuMaxX, stretch: stretch, screenWidth: screenWidth,
                       arrowWidth: plain, padAllowed: adjacent, slack: fillSlack)
    log.debug("fill: menu \(Int(menuMaxX)) divider \(d.map { "\(Int($0.lowerBound))…\(Int($0.upperBound))" } ?? "dropped", privacy: .public) arrow \(Int(a.lowerBound))…\(Int(a.upperBound)) shown \(Int(shown)) → \(Int(l.divider)) + \(Int(l.pad))")
    return l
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
      ) { [weak self] _ in
        MainActor.assumeIsolated {
          self?.fillChecks = 3
          self?.scheduleFill(after: 0.05)
        }
      }
    } else if !on, let o = fillObserver {
      NSWorkspace.shared.notificationCenter.removeObserver(o)
      fillObserver = nil
    }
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
