import AppKit
import os

private let log = Logger(subsystem: AppVariant.bundleID, category: "status")

/// Tuck's status items, right to left:
///
///   [ hidden icons ] [ hidden divider ⋮ ] [ tucked icons ] [ divider | ] [ arrow ‹ ] [ visible icons ]
///
/// macOS gives apps no way to hide another app's menu bar item, so Tuck
/// stretches a divider (about half the screen; see `collapsedDividerLength`)
/// and everything left of it is pushed off screen. ⌘-dragging an icon across
/// a divider moves it between sections. Same trick as Hidden Bar, Dozer, Ice.
///
/// The hidden divider exists only while the always-hidden section is on.
///
/// Resource rule: nothing polls while tucked away. Timers exist only while
/// open (auto-hide, hover watch); listeners are notification- or
/// event-driven and installed only in the state that needs them.
@MainActor
final class StatusController: NSObject {
  typealias Mode = Tuck.Mode

  // Not constants: "Reset layout" removes and recreates them.
  private var arrow: NSStatusItem
  private var divider: NSStatusItem
  private var hiddenDivider: NSStatusItem?

  private var autoHideTimer: Timer?
  private var hoverOpenTimer: Timer?
  private var hoverWatch: Timer?
  private var scanTimer: Timer?
  private var trackingArea: NSTrackingArea?
  private var lastPointerInBar = Date()
  private var appSwitchObserver: NSObjectProtocol?
  private var dragMonitor: Any?
  private var launchObserver: NSObjectProtocol?
  private var arrowScreenObserver: NSObjectProtocol?
  private var peek: (wasCollapsed: Bool, at: Date)?
  /// Apps launched since the last new-icon check, checked together.
  private var pendingIconChecks: Set<String> = []
  private var iconCheck: DispatchWorkItem?
  /// A new-icon peek is under way: nothing tucks away by itself meanwhile.
  private var peeking = false
  /// Found a new icon: hover mode stays open until then, so it's seen.
  private var holdOpenUntil: Date?

  private(set) var mode: Mode = .open
  /// The divider sits right of the arrow, so Tuck can't collapse; the
  /// arrow's tooltip says how to fix it. Kept until a collapse works.
  private var misplaced = false
  var isMisplaced: Bool { misplaced }
  var expanded: Bool { mode.expanded }

  /// Tucked icons from the last scan (only when `trackTucked` is on).
  private(set) var tucked: [TuckedScanner.Found] = []
  /// Icons the last scan found under the notch, where macOS draws nothing.
  private(set) var hiddenByNotch: [BarItem] = []
  /// Keys of tucked icons that turned up after their app launched (see
  /// `revealNewIcons`); marked as new until Tuck tucks away.
  private(set) var newIconKeys: Set<String> = []
  var onTuckedChange: ([BarItem]) -> Void = { _ in }
  /// A tucked icon was opened through Tuck (for the usage suggestions).
  var onOpenedTucked: (BarItem) -> Void = { _ in }

  var settings: TuckSettings { didSet { apply(old: oldValue) } }
  var onOpenSettings: (SettingsPane?) -> Void = { _ in }
  /// Tuck's menu panel: shown/hidden under the arrow, and whether it's up.
  var onToggleMenu: (NSStatusBarButton) -> Void = { _ in }
  var isMenuShown: () -> Bool = { false }
  /// Mode or tucked list changed (the panel mirrors both).
  var onStateChange: () -> Void = {}
  var hasHiddenSection: Bool { hiddenDivider != nil }

  private static let layoutOKKey = "layoutOK"
  /// Bundle IDs Tuck has already checked for an icon (see `revealNewIcons`).
  private static let knownOwnersKey = "knownIconOwners"
  private static let autosaveNames = ["Arrow", "Divider", "HiddenDivider"].map { AppVariant.itemPrefix + $0 }

  /// The first-run guide is up: Tuck stays open, so the divider it points
  /// at stays visible.
  var guiding: Bool

  init(settings: TuckSettings, guiding: Bool = false) {
    self.settings = settings
    self.guiding = guiding
    (arrow, divider) = Self.makeItems()
    super.init()
    configureItems()

    syncHiddenDivider()
    NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                           name: NSApplication.didChangeScreenParametersNotification, object: nil)
    apply(old: nil)
    startUp()
  }

  /// The arrow is created first, so it sits right of the divider. Autosave
  /// names keep wherever the user ⌘-drags them across launches.
  private static func makeItems() -> (arrow: NSStatusItem, divider: NSStatusItem) {
    let arrow = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    arrow.autosaveName = AppVariant.itemPrefix + "Arrow"
    let divider = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    divider.autosaveName = AppVariant.itemPrefix + "Divider"
    return (arrow, divider)
  }

  private func configureItems() {
    if let button = arrow.button {
      button.target = self
      button.action = #selector(arrowClicked(_:))
      // Toggle on press, like the system's own menu bar items. The menu
      // opens on release: opening it on press nested its tracking inside
      // the button's, which then waited forever for a mouse-up the menu had
      // already eaten, and Tuck stopped answering (tuck:// links included).
      button.sendAction(on: [.leftMouseDown, .leftMouseUp, .rightMouseUp])
      button.imagePosition = .imageLeading
      button.contentTintColor = AppVariant.arrowTint
    }
    // Not disabled: macOS dims a disabled status button. With no action,
    // clicks on it simply do nothing.
    divider.button?.toolTip = "Tuck divider: ⌘-drag icons to its left to tuck them"
    divider.button?.setAccessibilityLabel("Tuck divider")
    watchArrowScreen()
  }

  /// Puts Tuck's items back in their first-launch order (arrow, then the
  /// divider just left of it), for when they've been dragged the wrong way
  /// round. Forgetting the saved positions and recreating the items does
  /// it without Accessibility: macOS places new items in creation order.
  func resetLayout() {
    log.info("reset layout")
    let hadHidden = hiddenDivider != nil
    if let h = hiddenDivider { NSStatusBar.system.removeStatusItem(h); hiddenDivider = nil }
    NSStatusBar.system.removeStatusItem(divider)
    NSStatusBar.system.removeStatusItem(arrow)
    let d = UserDefaults.standard
    for name in Self.autosaveNames {
      d.removeObject(forKey: "NSStatusItem Preferred Position \(name)")
      d.removeObject(forKey: "NSStatusItem Visible \(name)")
    }
    d.removeObject(forKey: Self.layoutOKKey)
    (arrow, divider) = Self.makeItems()
    configureItems()
    if hadHidden { syncHiddenDivider() }
    installHoverTracking()
    mode = .open
    misplaced = false
    setMode(.open)
    waitForLayout(tries: 50)
  }

  // MARK: - launch

  /// Collapse as soon as the items are laid out, so tucked icons don't
  /// flash at login. When the last session ended with a sound layout, the
  /// divider is stretched straight away and checked once laid out.
  private func startUp() {
    guard !settings.startOpen, mayCollapseOnItsOwn else { setMode(.open); return }
    if UserDefaults.standard.bool(forKey: Self.layoutOKKey) {
      setMode(.collapsed)
    }
    waitForLayout(tries: 50)
  }

  private func waitForLayout(tries: Int) {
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
      // the arrow landed on screen rather than being pushed off by it.
      if TuckLogic.isPlaced(a, screens: screens) { return }
      guard tries > 0 else {
        log.info("arrow never landed on screen: \(NSStringFromRect(a), privacy: .public)")
        UserDefaults.standard.set(false, forKey: Self.layoutOKKey)
        expand(misplaced: true)
        return
      }
      retry()
      return
    }
    if TuckLogic.isPlaced(a, screens: screens), TuckLogic.isPlaced(d, screens: screens), a.minX != d.minX {
      if !layoutOK() { expand(misplaced: true) }
      else if !settings.startOpen, mayCollapseOnItsOwn { setMode(.collapsed, misplaced: false) }
      else { setMode(mode, misplaced: false) }
      return
    }
    guard tries > 0 else { expand(misplaced: true); return }
    retry()
  }

  private func layoutOK() -> Bool {
    let ok = canCollapse(dividerMinX: divider.button?.window?.frame.minX,
                         arrowMinX: arrow.button?.window?.frame.minX)
    if UserDefaults.standard.object(forKey: Self.layoutOKKey) as? Bool != ok {
      UserDefaults.standard.set(ok, forKey: Self.layoutOKKey)
    }
    if !ok {
      log.info("layout not ok: arrow=\(NSStringFromRect(self.arrow.button?.window?.frame ?? .zero), privacy: .public) divider=\(NSStringFromRect(self.divider.button?.window?.frame ?? .zero), privacy: .public)")
    }
    return ok
  }

  // MARK: - state

  func toggle() { TuckLogic.toggled(mode) == .collapsed ? collapse() : expand() }

  /// ⌥-click: show the always-hidden icons too, or back to plain open.
  func toggleAll() {
    let next = TuckLogic.toggledAll(mode, hasHiddenSection: hiddenDivider != nil)
    next == .collapsed ? collapse() : setMode(next)
  }

  func expand() { expand(misplaced: false) }

  private func expand(misplaced: Bool) {
    setMode(TuckLogic.expanded(from: mode), misplaced: misplaced)
  }

  /// Tucks away for a reason other than a click or the shortcut (timer,
  /// app switch, hover), unless this display is one to stay open on.
  private func autoCollapse() {
    guard mayCollapseOnItsOwn, !peeking else { return }
    collapse()
  }

  /// See `TuckSettings.keepOpenWithoutNotch`.
  private var mayCollapseOnItsOwn: Bool {
    !guiding && TuckLogic.mayCollapseOnItsOwn(keepOpenWithoutNotch: settings.keepOpenWithoutNotch,
                                  screenHasNotch: (menuBarScreen?.safeAreaInsets.top ?? 0) > 0)
  }

  /// The divider's button, for the first-run guide to point at.
  var dividerButton: NSStatusBarButton? { divider.button }

  /// Shows the guide's divider: open, and nothing tucks away meanwhile.
  func beginGuide() {
    guiding = true
    expand()
  }

  /// The guide is done: auto-hide and the rest carry on as usual.
  func endGuide() {
    guiding = false
    setMode(mode)
  }

  /// The display whose menu bar holds Tuck's items right now.
  private var menuBarScreen: NSScreen? { arrow.button?.window?.screen ?? NSScreen.main }

  func collapse() {
    guard layoutOK() else {
      // The divider is on the wrong side of the arrow: stretching it would
      // push the arrow off screen too. Stay open; the tooltip explains.
      expand(misplaced: true)
      log.info("collapse refused: divider not left of arrow")
      return
    }
    setMode(.collapsed, misplaced: false)
  }

  /// `misplaced` nil keeps the current state (re-applying after a settings
  /// change shouldn't forget a known bad layout).
  private func setMode(_ new: Mode, misplaced: Bool? = nil) {
    let old = mode
    let wasExpanded = expanded
    mode = new
    if let misplaced { self.misplaced = misplaced }
    log.info("mode \(String(describing: new), privacy: .public)\(self.misplaced ? " (misplaced)" : "", privacy: .public)")
    // Content first, then lengths, so the bar lays out once.
    if !new.expanded { newIconKeys = []; holdOpenUntil = nil }
    refresh()
    let lengths = TuckLogic.lengths(new, hiddenSectionOK: new == .open && hiddenSectionOK())
    // Order matters: shrink before stretching, so the bar never holds two
    // stretched dividers at once.
    func length(_ l: TuckLogic.Length) -> CGFloat { l == .stretch ? stretchLength() : NSStatusItem.variableLength }
    if new == .collapsed {
      hiddenDivider?.length = length(lengths.hidden)
      divider.length = length(lengths.divider)
    } else {
      divider.length = length(lengths.divider)
      hiddenDivider?.length = length(lengths.hidden)
    }

    if expanded {
      restartAutoHide()
      startHoverWatch()
      watchAppSwitches(true)
      watchDrags(false)
      watchLaunches(false)
      if !wasExpanded || (new == .all && old != .all) { scheduleScan() }
    } else {
      autoHideTimer?.invalidate(); autoHideTimer = nil
      scanTimer?.invalidate(); scanTimer = nil
      stopHoverWatch()
      watchAppSwitches(false)
      watchDrags(true)
      watchLaunches(true)
    }
    onStateChange()
  }

  /// How far a divider stretches, for the screen the items are on.
  private func stretchLength() -> CGFloat {
    guard let screen = menuBarScreen else { return 900 }
    return collapsedDividerLength(screenWidth: screen.frame.width,
                                  rightOfNotch: screen.auxiliaryTopRightArea?.width,
                                  override: settings.collapsedLengthOverride)
  }

  /// A new display or resolution changes the width that works.
  @objc private func screensChanged() {
    if mode == .collapsed { divider.length = stretchLength() }
    if mode == .open, let h = hiddenDivider, hiddenSectionOK() { h.length = stretchLength() }
    // Moved to a display to stay open on (no notch, if asked).
    if mode == .collapsed, !mayCollapseOnItsOwn { expand() }
  }

  /// The menu bar follows the active display, and Tuck's items move with
  /// it; the width that hides icons there may differ. Watched on the
  /// arrow's window, which is the one that moves.
  private func watchArrowScreen() {
    if let o = arrowScreenObserver { NotificationCenter.default.removeObserver(o) }
    arrowScreenObserver = NotificationCenter.default.addObserver(
      forName: NSWindow.didChangeScreenNotification, object: arrow.button?.window, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.screensChanged() }
    }
  }

  private func apply(old: TuckSettings?) {
    if old?.alwaysHidden != settings.alwaysHidden { syncHiddenDivider() }
    if old?.openOn != settings.openOn { installHoverTracking() }
    if old?.trackTucked != settings.trackTucked {
      if settings.trackTucked { TuckedScanner.requestTrust(); scheduleScan() } else { setTucked([]); hiddenByNotch = [] }
    }
    // Re-apply lengths, listeners and labels, but not for settings that
    // don't touch them (shortcuts, spacing, start open).
    if var unrelated = old {
      unrelated.hotKey = settings.hotKey
      unrelated.quickOpenHotKey = settings.quickOpenHotKey
      unrelated.spacing = settings.spacing
      unrelated.startOpen = settings.startOpen
      unrelated.iconShortcuts = settings.iconShortcuts
      unrelated.keepOpenWithoutNotch = settings.keepOpenWithoutNotch
      if unrelated != settings { setMode(mode) }
    }
    // Just asked to stay open on this display: open now.
    if let old, old.keepOpenWithoutNotch != settings.keepOpenWithoutNotch, mode == .collapsed, !mayCollapseOnItsOwn {
      expand()
    }
  }

  // MARK: - always-hidden section

  private func syncHiddenDivider() {
    if settings.alwaysHidden, hiddenDivider == nil {
      // Created after the divider, so a fresh one lands just left of it.
      let h = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
      h.autosaveName = AppVariant.itemPrefix + "HiddenDivider"
      hiddenDivider = h
    } else if !settings.alwaysHidden, let h = hiddenDivider {
      NSStatusBar.system.removeStatusItem(h)
      hiddenDivider = nil
      if mode == .all { mode = .open }
    }
    if let h = hiddenDivider {
      h.button?.toolTip = "Tuck hidden divider: icons left of it stay hidden until you ⌥-click the arrow"
      h.button?.setAccessibilityLabel("Tuck always-hidden divider")
    }
  }

  /// Stretching the hidden divider only makes sense left of the divider.
  private func hiddenSectionOK() -> Bool {
    guard let h = hiddenDivider?.button?.window?.frame.minX else { return false }
    return canCollapse(dividerMinX: h, arrowMinX: divider.button?.window?.frame.minX)
  }

  // MARK: - drawing

  private static let countFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)

  private func refresh() {
    if let button = arrow.button {
      button.image = arrowImage(open: expanded)
      button.toolTip = misplaced
        ? "Drag Tuck's divider to the left of its arrow (hold ⌘ and drag) so it can tuck icons away."
        : (settings.showTooltip ? settings.tooltip(open: expanded) : nil)
      button.setAccessibilityLabel(expanded ? "Tuck icons away" : "Show tucked icons")
      let count = tucked.count
      if !expanded, settings.trackTucked, settings.showCount, count > 0 {
        button.attributedTitle = NSAttributedString(string: "\(count)", attributes: [
          .font: Self.countFont,
          .baselineOffset: 1,
        ])
        button.setAccessibilityValue("\(count) tucked")
      } else {
        button.title = ""
        button.setAccessibilityValue(nil)
      }
    }
    if let button = divider.button {
      // Collapsed it's ~950 points of nothing: a hidden button keeps the
      // width but skips drawing it.
      button.isHidden = !expanded
      button.image = expanded && settings.showDivider ? Self.dividerImage : nil
      button.title = expanded && !settings.showDivider ? " " : ""
    }
    if let button = hiddenDivider?.button {
      // Visible only in .all, where it marks the hidden section's edge.
      button.isHidden = mode != .all
      button.image = mode == .all ? Self.hiddenDividerImage : nil
    }
  }

  /// Symbol images, built once per style and state rather than every toggle.
  private var imageCache: [String: NSImage] = [:]
  private func arrowImage(open: Bool) -> NSImage? {
    let name = settings.iconStyle.symbol(open: open)
    if let cached = imageCache[name] { return cached }
    let image = NSImage(systemSymbolName: name, accessibilityDescription: open ? "Tuck icons away" : "Show tucked icons")
    image?.isTemplate = true
    imageCache[name] = image
    return image
  }

  /// A 2-point bar, 16 tall, drawn as a template so it follows the menu
  /// bar's light/dark appearance at full strength.
  static let dividerImage: NSImage = barImage(dashed: false, description: "Tuck divider")
  /// The same bar, dashed, for the always-hidden edge.
  static let hiddenDividerImage: NSImage = barImage(dashed: true, description: "Tuck always-hidden divider")

  private static func barImage(dashed: Bool, description: String) -> NSImage {
    let image = NSImage(size: NSSize(width: 8, height: 16), flipped: false) { rect in
      NSColor.black.setFill()
      let x = (rect.width - 2) / 2
      if dashed {
        for y in stride(from: 0.0, to: rect.height, by: 4) {
          NSBezierPath(roundedRect: NSRect(x: x, y: y, width: 2, height: 2.5), xRadius: 1, yRadius: 1).fill()
        }
      } else {
        NSBezierPath(roundedRect: NSRect(x: x, y: 0, width: 2, height: rect.height), xRadius: 1, yRadius: 1).fill()
      }
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = description
    return image
  }

  // MARK: - timers

  /// A main-run-loop timer. The tolerance lets macOS fold Tuck's wakeups
  /// into ones it is doing anyway.
  private func timer(_ interval: TimeInterval, tolerance: TimeInterval, repeats: Bool = false,
                     _ body: @escaping @MainActor (StatusController) -> Void) -> Timer {
    let t = Timer(timeInterval: interval, repeats: repeats) { [weak self] _ in
      MainActor.assumeIsolated { if let self { body(self) } }
    }
    t.tolerance = tolerance
    RunLoop.main.add(t, forMode: .common)
    return t
  }

  // MARK: - auto-hide

  private func restartAutoHide() {
    autoHideTimer?.invalidate(); autoHideTimer = nil
    guard expanded, settings.openOn == .click, settings.autoHide else { return }
    autoHideTimer = timer(TimeInterval(settings.autoHideSeconds), tolerance: 0.5) { $0.autoHideFired() }
  }

  private func autoHideFired() {
    // Never collapse under the pointer or out from under an open menu
    // (say, the dropdown of an icon that was just revealed).
    if TuckLogic.autoHideShouldWait(pointerInBar: pointerInMenuBar(), menuOpen: menuOpen()) {
      autoHideTimer = timer(1, tolerance: 0.3) { $0.autoHideFired() }
      return
    }
    autoCollapse()
  }

  /// Checked only when a timer fires or an app switches, never polled.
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

  private func watchAppSwitches(_ on: Bool) {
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
  private func watchDrags(_ on: Bool) {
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

  private func installHoverTracking() {
    stopHoverWatch()
    hoverOpenTimer?.invalidate()
    if let area = trackingArea { arrow.button?.removeTrackingArea(area) }
    trackingArea = nil
    guard settings.openOn == .hover, let button = arrow.button else { return }
    let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
    button.addTrackingArea(area)
    trackingArea = area
    if expanded { startHoverWatch() }
  }

  /// Hover mode closes once the pointer has been off the menu bar for a
  /// moment. The watch runs only while open.
  private func startHoverWatch() {
    guard settings.openOn == .hover, hoverWatch == nil else { return }
    lastPointerInBar = Date()
    scheduleHoverTick(after: 0.15)
  }

  private func scheduleHoverTick(after seconds: TimeInterval) {
    hoverWatch = timer(seconds, tolerance: seconds / 3) { $0.hoverTick() }
  }

  private func stopHoverWatch() {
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

  private static func barHeight(_ screen: NSScreen) -> CGFloat {
    max(NSStatusBar.system.thickness, screen.frame.maxY - screen.visibleFrame.maxY)
  }

  // MARK: - tracking tucked icons (opt-in, Accessibility)

  /// Scan once the bar has settled after opening. Hidden icons only exist
  /// for Accessibility while on screen, so this never runs while collapsed.
  private var canScan: Bool { settings.trackTucked && TuckedScanner.isTrusted }

  private func scheduleScan() {
    scanTimer?.invalidate(); scanTimer = nil
    guard canScan, expanded else { return }
    scanTimer = timer(0.45, tolerance: 0.1) { $0.scan() }
  }

  private func scan(then: (() -> Void)? = nil) {
    guard canScan, expanded,
          let dividerFrame = divider.button?.window?.frame else { then?(); return }
    let dividerX = dividerFrame.minX
    let hiddenX = hiddenDivider?.button?.window?.frame.minX
    let includeHidden = mode == .all
    let notch = notchRect()
    TuckedScanner.scan { [weak self] found in
      guard let self, self.expanded else { then?(); return }
      let items = found.map(\.item)
      self.rememberOwners(items)
      self.hiddenByNotch = itemsUnderNotch(items, notch: notch)
      let tuckedSet = tuckedItems(items, dividerMinX: dividerX, hiddenDividerMinX: includeHidden ? nil : hiddenX)
      self.setTucked(tuckedSet.compactMap { t in found.first { $0.item == t } })
      then?()
    }
  }

  private func setTucked(_ list: [TuckedScanner.Found]) {
    let changed = list.map(\.item) != tucked.map(\.item)
    tucked = list
    guard changed else { return }
    refresh()
    onTuckedChange(list.map(\.item))
    onStateChange()
  }

  /// The notch on the menu bar's display, in Accessibility's top-left
  /// coordinates; nil without one.
  private func notchRect() -> CGRect? {
    guard let screen = menuBarScreen, screen.safeAreaInsets.top > 0,
          let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
          let top = NSScreen.screens.first?.frame.maxY else { return nil }
    let minX = screen.frame.minX + left.width, maxX = screen.frame.maxX - right.width
    guard maxX > minX else { return nil }
    return CGRect(x: minX, y: top - screen.frame.maxY, width: maxX - minX, height: Self.barHeight(screen))
  }

  /// Open, wait for the bar to settle, scan, then hand over the fresh list.
  func withFreshScan(_ body: @escaping ([TuckedScanner.Found]) -> Void) {
    guard canScan else { body([]); return }
    if expanded {
      scan { [weak self] in body(self?.tucked ?? []) }
      return
    }
    expand(); scanTimer?.invalidate(); scanTimer = nil
    whenSettled { [weak self] in
      guard let self else { return }
      self.scan { body(self.tucked) }
    }
  }

  /// Calls back once the divider's frame has stopped changing: the bar has
  /// relaid out after a length change. At least 0.3 s (revealed icons take
  /// that long to report positions), at most 0.8 s.
  private func whenSettled(_ body: @escaping () -> Void) {
    let start = Date()
    var last = divider.button?.window?.frame
    var steady = 0
    func check() {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
        guard let self else { return }
        let now = self.divider.button?.window?.frame
        steady = now == last ? steady + 1 : 0
        last = now
        let elapsed = Date().timeIntervalSince(start)
        if (elapsed >= 0.3 && steady >= 2) || elapsed >= 0.8 { body() } else { check() }
      }
    }
    check()
  }

  /// Quick open: a menu of tucked icons under the arrow. Type to jump to
  /// one (menus do type-select natively), Return opens its own menu.
  /// Dismissed without a choice, Tuck tucks away again if it was before.
  func quickOpen() {
    guard settings.trackTucked else { onOpenSettings(.tucked); return }
    guard TuckedScanner.isTrusted else { TuckedScanner.requestTrust(); return }
    let wasCollapsed = !expanded
    withFreshScan { [weak self] list in
      guard let self, let button = self.arrow.button else { return }
      let menu = NSMenu(title: "Tucked icons")
      if list.isEmpty {
        menu.addItem(withTitle: "No tucked icons", action: nil, keyEquivalent: "")
      }
      for f in list {
        let item = NSMenuItem(title: f.item.displayName, action: #selector(self.quickOpenChose(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = Box(f) // not an index: a scan may replace the list while the menu is up
        menu.addItem(item)
      }
      NSApp.activate(ignoringOtherApps: true)
      // Runs the menu until it closes; true if something was chosen.
      let chose = menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
      if !chose, wasCollapsed, self.expanded { self.collapse() }
    }
  }

  /// Carries a value through `representedObject`.
  private final class Box<T>: NSObject {
    let value: T
    init(_ value: T) { self.value = value }
  }

  @objc private func quickOpenChose(_ sender: NSMenuItem) {
    guard let target = (sender.representedObject as? Box<TuckedScanner.Found>)?.value else { return }
    onOpenedTucked(target.item)
    // Let our menu finish closing before opening theirs.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { TuckedScanner.press(target) }
  }

  /// Moves a tucked icon right of the arrow with the same ⌘-drag a person
  /// would use, then rescans.
  func untuck(_ item: BarItem) {
    withFreshScan { [weak self] list in
      guard let self, let i = matchItem(item, in: list.map(\.item)),
            let arrowFrame = self.arrow.button?.window?.frame,
            let top = NSScreen.screens.first?.frame.maxY else { return }
      let found = list[i]
      let from = CGPoint(x: found.item.frame.midX, y: found.item.frame.midY)
      // Accessibility and CGEvent use a top-left origin; window frames don't.
      let to = CGPoint(x: arrowFrame.maxX + 6, y: top - arrowFrame.midY)
      TuckedScanner.commandDrag(from: from, to: to) { [weak self] in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.scan() }
      }
    }
  }

  /// Opens a tucked icon's own menu. It's re-found once Tuck is open:
  /// positions from a scan made before collapsing are stale.
  func openTucked(_ target: BarItem) {
    withFreshScan { [weak self] list in
      guard let i = matchItem(target, in: list.map(\.item)) else { return }
      self?.onOpenedTucked(list[i].item)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { TuckedScanner.press(list[i]) }
    }
  }

  /// Opens the tucked icon a per-icon shortcut names (`BarItem.key`).
  func openTucked(key: String) {
    guard canScan else { return }
    withFreshScan { [weak self] list in
      guard let i = matchKey(key, in: list.map(\.item)) else { return }
      self?.onOpenedTucked(list[i].item)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { TuckedScanner.press(list[i]) }
    }
  }

  // MARK: - new icons

  /// macOS puts a new app's icon at the far left of the status area: behind
  /// the divider while tucked away, never seen. So while tucked, a launch of
  /// a menu bar app Tuck hasn't checked before makes it peek: if the app
  /// added a tucked icon, Tuck stays open with it marked new; if not, it
  /// tucks away again. Event-driven, and only while tucked.
  private func watchLaunches(_ on: Bool) {
    let want = on && settings.trackTucked && settings.revealNewIcons
    if want, launchObserver == nil {
      launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
      ) { [weak self] note in
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        let accessory = app?.activationPolicy == .accessory
        let bundleID = app?.bundleIdentifier
        MainActor.assumeIsolated { self?.appLaunched(bundleID: bundleID, accessory: accessory) }
      }
    } else if !want, let o = launchObserver {
      NSWorkspace.shared.notificationCenter.removeObserver(o)
      launchObserver = nil
    }
  }

  private var knownOwners: Set<String> {
    get { Set(UserDefaults.standard.stringArray(forKey: Self.knownOwnersKey) ?? []) }
    set { UserDefaults.standard.set(newValue.sorted(), forKey: Self.knownOwnersKey) }
  }

  private func rememberOwners(_ items: [BarItem]) {
    let ids = Set(items.compactMap(\.bundleID))
    if !ids.isSubset(of: knownOwners) { knownOwners.formUnion(ids) }
  }

  private func appLaunched(bundleID: String?, accessory: Bool) {
    guard canScan,
          TuckLogic.shouldRevealNewIcon(isAccessoryApp: accessory, bundleID: bundleID, known: knownOwners),
          let bundleID else { return }
    // Apps launched close together (at login, say) are checked in one peek,
    // a moment after the last, giving them time to create their icons.
    pendingIconChecks.insert(bundleID)
    iconCheck?.cancel()
    let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.checkNewIcons() } }
    iconCheck = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
  }

  private func checkNewIcons() {
    let ids = pendingIconChecks
    pendingIconChecks = []
    guard canScan, !ids.isEmpty else { return }
    // Checked once per app, icon or not, so a helper without one never
    // makes Tuck peek again.
    knownOwners.formUnion(ids)
    let wasCollapsed = !expanded
    if wasCollapsed {
      log.info("peeking for new icons from \(ids.sorted().joined(separator: ", "), privacy: .public)")
      // Open everything: an icon may have landed in the always-hidden section.
      hiddenDivider != nil ? setMode(.all) : expand()
      scanTimer?.invalidate(); scanTimer = nil
    }
    peeking = true
    whenSettled { [weak self] in
      self?.scan {
        guard let self else { return }
        self.peeking = false
        let new = self.tucked.filter { $0.item.bundleID.map(ids.contains) ?? false }.map(\.item.key)
        if new.isEmpty {
          if wasCollapsed, self.expanded { self.collapse() }
        } else {
          self.newIconKeys.formUnion(new)
          self.holdOpenUntil = Date().addingTimeInterval(TimeInterval(max(self.settings.autoHideSeconds, 5)))
          self.restartAutoHide()
          self.onStateChange()
        }
      }
    }
  }

  // MARK: - clicks and menu

  @objc private func arrowClicked(_ sender: NSStatusBarButton) {
    guard let event = NSApp.currentEvent else { return }
    // On macOS 27 the menu bar hands status items clicks with the modifier
    // flags stripped, so also ask the keyboard what's held right now.
    let flags = event.modifierFlags.union(NSEvent.modifierFlags)
    switch event.type {
    case .rightMouseUp:
      showMenu()
    case .leftMouseUp:
      if flags.contains(.control) { showMenu() }
    case .leftMouseDown:
      if flags.contains(.control) { return }
      // A click on the arrow while the panel is up just closes it, as with
      // any menu.
      if isMenuShown() { showMenu(); return }
      flags.contains(.option) ? toggleAll() : toggle()
    default:
      break
    }
  }

  /// Also tuck://menu.
  func showMenu() {
    guard let button = arrow.button else { return }
    onToggleMenu(button)
  }
}
