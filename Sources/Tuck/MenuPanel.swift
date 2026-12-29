import AppKit

/// What the panel shows. The app delegate keeps it current and calls
/// `MenuPanel.refresh()` when it changes while the panel is up.
@MainActor
final class PanelModel {
  var expanded = false
  var showingAll = false
  var hasHiddenSection = false
  var tucked: [BarItem] = []
  /// The divider sits right of the arrow, so Tuck can't tuck anything away.
  var misplaced = false
  /// Tucked icons that turned up with a freshly launched app.
  var newIconKeys: Set<String> = []
  /// Tucked icons as a grid of app icons, not a list of names.
  var tuckedAsIcons = false
  /// Icons the notch hides.
  var hiddenByNotch: [BarItem] = []
  /// A camera or microphone is on, so the restriction is paused and the «
  /// can be back: say so, so it doesn't look broken.
  var pausedForCall = false
  /// After an update: the new version and its highlights, until seen.
  var whatsNew: (version: String, items: [String])?
  var seeWhatsNew: () -> Void = {}
  var dismissWhatsNew: () -> Void = {}
  /// Saved layouts, for one-click buttons (empty: no card).
  var layouts: [String] = []
  /// Shown icons nobody has clicked in a month (the tidy-up tip).
  var unused: [BarItem] = []
  /// A tucked icon opened often enough to suggest untucking it.
  var suggestion: BarItem?

  var toggle: () -> Void = {}
  var toggleAll: () -> Void = {}
  var openTucked: (BarItem) -> Void = { _ in }
  var untuck: (BarItem) -> Void = { _ in }
  var dismissSuggestion: (BarItem) -> Void = { _ in }
  var tuckAway: ([BarItem]) -> Void = { _ in }
  /// The clean bar can be offered (macOS 27's restriction, usable now), and whether it's on.
  var cleanBarAvailable = false
  var cleanBar = false
  var toggleCleanBar: () -> Void = {}
  /// Minutes "show for a while" lasts; 0 hides its buttons.
  var showForMinutes = 0
  var showForAWhile: (BarItem) -> Void = { _ in }
  var applyLayout: (String) -> Void = { _ in }
  var dismissUnused: ([BarItem]) -> Void = { _ in }
  var resetLayout: () -> Void = {}
  /// A newer Tuck, found by a check (its version).
  var update: String?
  var installUpdate: () -> Void = {}
  var openTuckedSettings: () -> Void = {}
  var openSettings: () -> Void = {}
  var showHelp: () -> Void = {}
}

/// Tuck's menu: a panel of cards that slides down out of the menu bar under
/// the arrow, like a drawer.
///
/// Plain AppKit on purpose: it opens far more often than Settings. Measured
/// against the SwiftUI version it was replacing: ~3 MB less memory once
/// used, and a 40 KB smaller binary.
///
/// The window never moves. The card slides inside it and the window's top
/// edge clips it, so it appears to come out from under the bar.
@MainActor
final class MenuPanel {
  let model: PanelModel
  let settings: SettingsModel
  private var window: DrawerWindow?
  private var slider: ShadowView?
  private var monitors: [Any] = []
  private var resignObserver: NSObjectProtocol?
  /// The arrow's window: its clicks are left to the arrow, which toggles.
  private weak var anchorWindow: NSWindow?

  static let width: CGFloat = 280
  /// Room for the shadow on the sides and bottom, and a hairline gap on top.
  static let margin: CGFloat = 18, gap: CGFloat = 3
  static let openDuration = 0.3, closeDuration = 0.16

  init(model: PanelModel, settings: SettingsModel) {
    self.model = model
    self.settings = settings
  }

  var isShown: Bool { window != nil }
  /// Blank space on the arrow's left (a filled-out arrow): the panel
  /// centers under the arrow itself.
  var anchorInset: () -> CGFloat = { 0 }

  func toggle(under button: NSStatusBarButton) { isShown ? close() : show(under: button) }

  func show(under button: NSStatusBarButton) {
    guard window == nil, let anchor = button.window else { return }
    anchorWindow = anchor

    let w = DrawerWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    w.isOpaque = false
    w.backgroundColor = .clear
    w.hasShadow = false // the card draws its own, so it slides with it
    w.level = .popUpMenu
    w.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
    w.isReleasedWhenClosed = false
    w.onCancel = { [weak self] in self?.close() }
    w.autorecalculatesKeyViewLoop = true
    w.setAccessibilityLabel(L("Tuck"))
    let clip = NSView()
    clip.wantsLayer = true
    clip.layer?.masksToBounds = true
    w.contentView = clip
    window = w

    let slider = ShadowView()
    clip.addSubview(slider)
    self.slider = slider
    layOut(anchor: anchor)

    // Start above the window's top edge, then slide down into place.
    let home = slider.frame
    let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    if !still { slider.frame.origin.y = clip.bounds.height + 8 }
    slider.alphaValue = still ? 0 : 0.4
    w.makeKeyAndOrderFront(nil)
    w.makeFirstResponder(nil) // no focus ring until someone presses Tab or an arrow key
    NSAnimationContext.runAnimationGroup { ctx in
      ctx.duration = still ? 0.12 : Self.openDuration
      // Quick out, long settle: the feel of a light spring without overshoot.
      ctx.timingFunction = still ? CAMediaTimingFunction(name: .easeOut) : CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
      slider.animator().frame = home
      slider.animator().alphaValue = 1
    }
    installMonitors()
    // Like a menu, it goes away when something else takes the keyboard
    // (⌘-Tab, Mission Control, another app's window).
    // Ignored for a moment after opening, while the click that opened it
    // (which macOS 27 routes through MenuBarAgent) settles.
    let opened = Date()
    resignObserver = NotificationCenter.default.addObserver(
      forName: NSWindow.didResignKeyNotification, object: w, queue: .main
    ) { [weak self] _ in
      guard Date().timeIntervalSince(opened) > 0.3 else { return }
      MainActor.assumeIsolated { self?.close() }
    }
  }

  func close() {
    guard let w = window, let slider else { return }
    window = nil
    self.slider = nil
    removeMonitors()
    if let o = resignObserver { NotificationCenter.default.removeObserver(o); resignObserver = nil }
    let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let top = w.contentView?.bounds.height ?? 0
    NSAnimationContext.runAnimationGroup({ ctx in
      ctx.duration = Self.closeDuration
      ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
      if !still { slider.animator().frame.origin.y = top + 8 }
      slider.animator().alphaValue = still ? 0 : 0.4
    }, completionHandler: { MainActor.assumeIsolated { w.orderOut(nil) } })
  }

  /// Rebuilds the cards in place, for state that changed while open.
  func refresh() {
    guard let anchor = anchorWindow, window != nil else { return }
    // After the current event: a switch may be mid-action.
    DispatchQueue.main.async { [weak self] in self?.layOut(anchor: anchor) }
  }

  /// Builds the card and sizes the window: centered under the arrow, top
  /// edge against the menu bar, kept on screen.
  private func layOut(anchor: NSWindow) {
    guard let w = window, let slider, let screen = anchor.screen ?? NSScreen.main else { return }
    let card = PanelCard(content: content())
    let size = card.fittingSize
    let m = Self.margin
    let outer = NSSize(width: size.width + 2 * m, height: size.height + m + Self.gap)
    let x = Self.originX(under: anchor.frame, inset: anchorInset(), width: outer.width, screen: screen.frame)
    w.setFrame(NSRect(x: x, y: anchor.frame.minY - outer.height, width: outer.width, height: outer.height), display: false)
    slider.frame = NSRect(x: m, y: m, width: size.width, height: size.height)
    slider.subviews.forEach { $0.removeFromSuperview() }
    card.frame = slider.bounds
    card.autoresizingMask = [.width, .height]
    slider.addSubview(card)
  }

  /// Any click outside the panel closes it, as a menu would.
  private func installMonitors() {
    let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    // On macOS 27 a click on the arrow reaches MenuBarAgent first, so it
    // shows up here as a click in another app; leave those to the arrow.
    if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        if let a = self.anchorWindow?.frame, a.contains(NSEvent.mouseLocation) { return }
        self.close()
      }
    }) { monitors.append(g) }
    if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
      let target = event.window.map(ObjectIdentifier.init)
      MainActor.assumeIsolated {
        guard let self, let w = self.window else { return }
        let mine = [w, self.anchorWindow].compactMap { $0 }.map(ObjectIdentifier.init)
        if let target, mine.contains(target) { return }
        self.close()
      }
      return event
    }) { monitors.append(l) }
  }

  private func removeMonitors() {
    monitors.forEach(NSEvent.removeMonitor)
    monitors = []
  }
}
