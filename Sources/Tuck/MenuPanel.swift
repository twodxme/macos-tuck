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
  /// Icons the notch hides.
  var hiddenByNotch: [BarItem] = []
  /// A camera or microphone is on, so the restriction is paused and the «
  /// can be back: say so, so it doesn't look broken.
  var pausedForCall = false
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
  private let model: PanelModel
  private let settings: SettingsModel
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

  // MARK: - content

  /// The card as the panel would show it now, outside any window: for
  /// tests that lay it out and draw it.
  func previewCard() -> NSView { PanelCard(content: content()) }

  private func content() -> [NSView] {
    var cards = [header()]
    if settings.s.trackTucked { cards.append(tuckedCard()) }
    if !model.layouts.isEmpty { cards.append(layoutsCard()) }
    cards.append(optionsCard())
    cards.append(footer())
    return cards
  }

  private var statusText: String {
    Self.statusText(showingAll: model.showingAll, expanded: model.expanded,
                    tracking: settings.s.trackTucked, tucked: model.tucked.count)
  }

  /// The header's state: how many are tucked, when Tuck keeps a list.
  static func statusText(showingAll: Bool, expanded: Bool, tracking: Bool, tucked n: Int) -> String {
    if showingAll { return L("All shown") }
    if expanded { return L("Showing") }
    return tracking && n > 0 ? L("%d tucked", n) : L("Tucked")
  }

  /// The tucked icons listed by name; the rest are counted, with a way to
  /// Settings, so the panel stays short.
  static let listLimit = 10
  static func listing(_ count: Int) -> (listed: Int, more: Int) {
    (min(count, listLimit), max(0, count - listLimit))
  }

  /// The window's left edge (`width` wide, shadow margins included):
  /// centered under the arrow's drawn part (`inset` is blank space on its
  /// left), kept 6 points inside the screen, shadow margins aside.
  static func originX(under anchor: CGRect, inset: CGFloat, width: CGFloat, screen: CGRect) -> CGFloat {
    let inset = min(max(inset, 0), anchor.width)
    let x = anchor.minX + inset + (anchor.width - inset) / 2 - width / 2
    return min(max(x, screen.minX + 6 - margin), screen.maxX - 6 - width + margin)
  }

  private func header() -> NSView {
    let s = settings.s
    var rows: [NSView] = [sectionTitle(L("Tuck"), value: statusText)]
    let hotKey = s.hotKeyLabel.map { label($0, size: 11, weight: .medium, color: .secondaryLabelColor) }
    rows.append(HoverButton(
      style: .primary, height: 30, inset: 10,
      views: [s.arrowEmoji.isEmpty
                ? symbol(s.iconStyle.symbol(open: model.expanded), size: 11, weight: .bold, width: 14)
                : emojiLabel(s.arrowEmoji, width: 14, alpha: s.emojiAlpha(open: model.expanded)),
              label(model.expanded ? L("Tuck Away") : L("Show Tucked Icons"), size: 13, weight: .medium)],
      trailing: hotKey,
      help: model.expanded ? L("Tuck the icons left of the divider away") : L("Show the icons tucked left of the divider")
    ) { [weak self] in self?.model.toggle(); self?.close() })
    // The shortcut shown on its right, for VoiceOver too.
    if let shortcut = s.hotKeyLabel { rows.last?.setAccessibilityHelp(L("Shortcut: %@", shortcut)) }
    if model.hasHiddenSection {
      rows.append(HoverButton(
        style: .plain, height: 24, inset: 10,
        views: [symbol(model.showingAll ? "eye.slash" : "eye", size: 12, weight: .regular, width: 16),
                label(model.showingAll ? L("Hide Always-Hidden Icons") : L("Show Always-Hidden Icons Too"), size: 12)],
        help: L("Same as ⌥-clicking the arrow")
      ) { [weak self] in self?.model.toggleAll(); self?.close() })
    }
    if model.cleanBarAvailable || model.cleanBar {
      rows.append(HoverButton(
        style: .plain, height: 24, inset: 10,
        views: [symbol(model.cleanBar ? "menubar.arrow.down.rectangle" : "sparkles", size: 12, weight: .regular, width: 16),
                label(model.cleanBar ? L("Bring Icons Back") : L("Clean Bar"), size: 12)],
        help: model.cleanBar ? L("Show every icon again") : L("Hide every app's icon, for presenting or sharing your screen. macOS's own stay.")
      ) { [weak self] in self?.close(); self?.model.toggleCleanBar() })
    }
    if let version = model.update {
      rows.append(HoverButton(
        style: .plain, height: 24, inset: 10,
        views: [symbol("arrow.down.circle", size: 12, weight: .regular, width: 16),
                label(L("Update to Tuck %@", version), size: 12)],
        help: Updater.canInstallInPlace ? L("Install it and restart Tuck")
          : Updater.installedWithHomebrew ? L("Copy the brew upgrade command") : L("Download it in your browser")
      ) { [weak self] in self?.close(); self?.model.installUpdate() })
    }
    if model.pausedForCall {
      let note = label(L("A camera or microphone is on, so macOS may show its « button for now. It goes again when they're off."),
                       size: 11, color: .secondaryLabelColor)
      note.lineBreakMode = .byWordWrapping
      note.maximumNumberOfLines = 3
      let icon = symbol("video.fill", size: 10, weight: .regular, width: 16)
      let row = NSStackView(views: [icon, note])
      row.alignment = .top
      row.spacing = 4
      row.setAccessibilityElement(true)
      row.setAccessibilityLabel(note.stringValue)
      rows.append(row)
    }
    if model.misplaced {
      let note = label(L("Tuck's divider is right of its arrow, so nothing can be tucked away."),
                       size: 11, color: .secondaryLabelColor)
      note.lineBreakMode = .byWordWrapping
      note.maximumNumberOfLines = 3
      rows.append(note)
      rows.append(HoverButton(
        style: .plain, height: 24, inset: 10,
        views: [symbol("arrow.uturn.backward", size: 12, weight: .regular, width: 16), label(L("Reset Arrow and Divider"), size: 12)],
        help: L("Put the arrow and divider back in order")
      ) { [weak self] in self?.close(); self?.model.resetLayout() })
    }
    return CardView(rows: rows)
  }

  private func tuckedCard() -> NSView {
    var rows: [NSView] = [sectionTitle(L("Tucked"), value: model.tucked.isEmpty ? nil : "\(model.tucked.count)")]
    if !TuckedScanner.isTrusted {
      rows.append(HoverButton(
        style: .plain, height: 24, inset: 6,
        views: [symbol("lock", size: 12, weight: .regular, width: 16), label(L("Allow Accessibility to list icons"), size: 12)]
      ) { [weak self] in TuckedScanner.requestTrust(); self?.close() })
    } else if model.tucked.isEmpty {
      let note = label(L("No tucked icons yet. Open Tuck once to list them."), size: 11, color: .secondaryLabelColor)
      note.lineBreakMode = .byWordWrapping
      note.maximumNumberOfLines = 2
      rows.append(note)
    } else {
      for item in model.tucked.prefix(Self.listing(model.tucked.count).listed) {
        let name = label(item.displayName, size: 12)
        name.lineBreakMode = .byTruncatingTail
        let isNew = model.newIconKeys.contains(item.key)
        let badge = isNew ? label(L("New"), size: 10, weight: .semibold, color: .controlAccentColor) : nil
        let row = HoverButton(style: .plain, height: 24, inset: 6, views: [itemIcon(item), name], trailing: badge,
                              help: L("Open %@", item.displayName)) { [weak self] in
          self?.close()
          self?.model.openTucked(item)
        }
        // VoiceOver: what it is, that it's new, and what pressing does.
        row.setAccessibilityLabel(isNew ? L("%@, new", item.displayName) : item.displayName)
        row.setAccessibilityHelp(L("Opens its menu"))
        if model.showForMinutes > 0 {
          let minutes = model.showForMinutes
          let later = HoverButton(style: .plain, height: 24, inset: 0, views: [symbol("timer", size: 11, weight: .regular, width: nil)],
                                  centered: true, help: L("Show it for %d minutes, then tuck it away again", minutes)) { [weak self] in
            self?.close()
            self?.model.showForAWhile(item)
          }
          later.setAccessibilityLabel(L("Show %@ for %d minutes", item.displayName, minutes))
          pin(later, width: 24)
          let line = NSStackView(views: [row, later])
          line.spacing = 2
          rows.append(line)
        } else {
          rows.append(row)
        }
      }
    }
    if case let more = Self.listing(model.tucked.count).more, more > 0 {
      rows.append(HoverButton(style: .plain, height: 22, inset: 6,
                              views: [label(L("and %d more…", more), size: 11, color: .secondaryLabelColor)],
                              help: L("See them all in Settings")) { [weak self] in
        self?.close(); self?.model.openTuckedSettings()
      })
    }
    if let item = model.suggestion {
      rows.append(suggestionRow(item))
    }
    if !model.hiddenByNotch.isEmpty {
      let items = model.hiddenByNotch
      rows.append(contentsOf: tip(
        items.count == 1 ? L("%@ is hidden behind the notch.", items[0].displayName)
                         : L("%d icons are hidden behind the notch: %@.", items.count, Self.names(items)),
        help: L("Move them left of the divider, out of the way"),
        act: { [weak self] in self?.close(); self?.model.tuckAway(items) }))
    }
    if !model.unused.isEmpty {
      let items = model.unused
      rows.append(contentsOf: tip(
        items.count == 1 ? L("You haven't clicked %@ in a month.", items[0].displayName)
                         : L("You haven't clicked %d icons in a month: %@.", items.count, Self.names(items)),
        help: L("Move them left of the divider, out of the way"),
        act: { [weak self] in self?.close(); self?.model.tuckAway(items) },
        dismiss: { [weak self] in self?.model.dismissUnused(items) }))
    }
    return CardView(rows: rows)
  }

  /// Up to three names, then how many more.
  /// The call note shows while tucked away, when the restriction is
  /// paused for a camera or microphone, and the note is wanted.
  static func showsCallNote(_ status: RestrictionStatus, expanded: Bool, wanted: Bool) -> Bool {
    guard wanted, !expanded, case .paused = status else { return false }
    return true
  }

  static func names(_ items: [BarItem]) -> String {
    let shown = items.prefix(3).map(\.displayName)
    let list = ListFormatter.localizedString(byJoining: shown)
    return items.count > 3 ? L("%@ and %d more", list, items.count - 3) : list
  }

  /// A note with a Tuck Away button (and a way to say no for good).
  private func tip(_ text: String, help: String, act: @escaping () -> Void, dismiss: (() -> Void)? = nil) -> [NSView] {
    let note = label(text, size: 11, color: .secondaryLabelColor)
    note.lineBreakMode = .byWordWrapping
    note.maximumNumberOfLines = 3
    let button = HoverButton(style: .primary, height: 22, inset: 8, views: [label(L("Tuck Away"), size: 11, weight: .medium)],
                             centered: true, help: help, action: act)
    button.setAccessibilityLabel(L("Tuck Away"))
    var views: [NSView] = [NSView(), button]
    if let dismiss {
      let no = HoverButton(style: .plain, height: 22, inset: 0, views: [symbol("xmark", size: 9, weight: .semibold, width: nil)],
                           centered: true, help: L("Don't suggest these again"), action: dismiss)
      no.setAccessibilityLabel(L("Don't suggest these again"))
      pin(no, width: 22)
      views.append(no)
    }
    let row = NSStackView(views: views)
    row.spacing = 4
    return [note, row]
  }

  /// Saved layouts, one click each.
  private func layoutsCard() -> NSView {
    var rows: [NSView] = [sectionTitle(L("Layouts"))]
    for name in model.layouts {
      let row = HoverButton(style: .plain, height: 24, inset: 6,
                            views: [symbol("square.stack", size: 12, weight: .regular, width: 16), label(name, size: 12)],
                            help: L("Apply %@", name)) { [weak self] in
        self?.close()
        self?.model.applyLayout(name)
      }
      row.setAccessibilityLabel(L("Apply %@", name))
      rows.append(row)
    }
    return CardView(rows: rows)
  }

  private func itemIcon(_ item: BarItem) -> NSImageView {
    let icon = NSImageView(image: item.icon ?? symbolImage("menubar.rectangle", size: 11, weight: .regular))
    icon.contentTintColor = .secondaryLabelColor
    icon.imageScaling = .scaleProportionallyUpOrDown
    pin(icon, width: 16, height: 16)
    return icon
  }

  /// "You open this a lot: untuck it?", with a way to say no for good.
  private func suggestionRow(_ item: BarItem) -> NSView {
    let text = label(L("You often open %@.", item.displayName), size: 11, color: .secondaryLabelColor)
    text.lineBreakMode = .byTruncatingTail
    let untuck = HoverButton(style: .primary, height: 22, inset: 8, views: [label(L("Untuck"), size: 11, weight: .medium)],
                             centered: true, help: L("Move it right of the arrow, always in view")) { [weak self] in
      self?.close()
      self?.model.untuck(item)
    }
    pin(untuck, width: 64)
    untuck.setAccessibilityLabel(L("Untuck %@", item.displayName))
    let dismiss = HoverButton(style: .plain, height: 22, inset: 0, views: [symbol("xmark", size: 9, weight: .semibold, width: nil)],
                              centered: true, help: L("Don't suggest this one again")) { [weak self] in
      self?.model.dismissSuggestion(item)
    }
    dismiss.setAccessibilityLabel(L("Don't suggest this one again"))
    pin(dismiss, width: 22)
    text.setAccessibilityLabel(L("Suggestion: you often open %@", item.displayName))
    let row = NSStackView(views: [text, NSView(), untuck, dismiss])
    row.spacing = 4
    row.edgeInsets = NSEdgeInsets(top: 0, left: 2, bottom: 0, right: 0)
    return row
  }

  private func optionsCard() -> NSView {
    let s = settings.s
    return CardView(rows: [
      sectionTitle(L("Options")),
      OptionRow(title: L("Tuck away automatically"), detail: s.autoHide ? L("after %ds", s.autoHideSeconds) : nil, isOn: s.autoHide) { [weak self] on in
        self?.settings.s.autoHide = on
      },
      OptionRow(title: L("Tuck away on app switch"), isOn: s.collapseOnAppSwitch) { [weak self] on in
        self?.settings.s.collapseOnAppSwitch = on
      },
      OptionRow(title: L("Always-hidden section"), isOn: s.alwaysHidden) { [weak self] on in
        self?.settings.s.alwaysHidden = on
      },
    ])
  }

  private func footer() -> NSView {
    let items: [(String, String, () -> Void)] = [
      ("gearshape", L("Settings…"), { [weak self] in self?.close(); self?.model.openSettings() }),
      ("questionmark.circle", L("How to Tuck Icons"), { [weak self] in self?.close(); self?.model.showHelp() }),
      ("lifepreserver", L("Troubleshooting"), { [weak self] in self?.close(); Help.open() }),
      ("power", L("Quit Tuck"), { NSApp.terminate(nil) }),
    ]
    let buttons = items.map { name, help, action -> NSView in
      let b = HoverButton(style: .plain, height: 28, inset: 0, radius: 7,
                          views: [symbol(name, size: 13, weight: .regular, width: nil)], centered: true, help: help, action: action)
      b.setAccessibilityLabel(help)
      return b
    }
    let row = NSStackView(views: buttons)
    row.distribution = .fillEqually
    row.spacing = 0
    row.edgeInsets = NSEdgeInsets(top: 2, left: 0, bottom: 0, right: 0)
    return row
  }
}
