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
  /// How many icons the notch hides.
  var hiddenByNotch = 0
  /// A tucked icon opened often enough to suggest untucking it.
  var suggestion: BarItem?

  var toggle: () -> Void = {}
  var toggleAll: () -> Void = {}
  var openTucked: (BarItem) -> Void = { _ in }
  var untuck: (BarItem) -> Void = { _ in }
  var dismissSuggestion: (BarItem) -> Void = { _ in }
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
    if let version = model.update {
      rows.append(HoverButton(
        style: .plain, height: 24, inset: 10,
        views: [symbol("arrow.down.circle", size: 12, weight: .regular, width: 16),
                label(L("Update to Tuck %@", version), size: 12)],
        help: Updater.canInstallInPlace ? L("Install it and restart Tuck")
          : Updater.installedWithHomebrew ? L("Copy the brew upgrade command") : L("Download it in your browser")
      ) { [weak self] in self?.close(); self?.model.installUpdate() })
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
        rows.append(row)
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
    if model.hiddenByNotch > 0 {
      let n = model.hiddenByNotch
      let note = label(n == 1 ? L("1 icon is hidden behind the notch. Tuck some away to make room.")
                              : L("%d icons are hidden behind the notch. Tuck some away to make room.", n),
                       size: 11, color: .secondaryLabelColor)
      note.lineBreakMode = .byWordWrapping
      note.maximumNumberOfLines = 2
      rows.append(note)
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

/// Borderless panels can't become key by default; this one must, for Escape
/// and keyboard navigation. Non-activating, so the front app keeps focus.
final class DrawerWindow: NSPanel {
  var onCancel: () -> Void = {}
  override var canBecomeKey: Bool { true }
  override func cancelOperation(_ sender: Any?) { onCancel() }

  /// ↑ and ↓ step through the rows, as in a menu.
  override func keyDown(with event: NSEvent) {
    switch event.keyCode {
    case 125: selectNextKeyView(nil)
    case 126: selectPreviousKeyView(nil)
    default: super.keyDown(with: event)
    }
  }
}

// MARK: - building blocks

@MainActor private func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular,
                   color: NSColor = .labelColor, mono: Bool = false) -> NSTextField {
  let l = NSTextField(labelWithString: text)
  l.font = mono ? .monospacedDigitSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
  l.textColor = color
  l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
  return l
}

@MainActor private func symbolImage(_ name: String, size: CGFloat, weight: NSFont.Weight) -> NSImage {
  let config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
  return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) ?? NSImage()
}

@MainActor private func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight, width: CGFloat?) -> NSImageView {
  let v = NSImageView(image: symbolImage(name, size: size, weight: weight))
  v.contentTintColor = .labelColor
  if let width { pin(v, width: width) }
  return v
}

/// The arrow's emoji, standing in for its symbol.
@MainActor private func emojiLabel(_ text: String, width: CGFloat, alpha: CGFloat) -> NSTextField {
  let l = label(text, size: 12)
  l.alignment = .center
  l.alphaValue = alpha
  pin(l, width: width + 4)
  return l
}

@MainActor private func pin(_ v: NSView, width: CGFloat? = nil, height: CGFloat? = nil) {
  v.translatesAutoresizingMaskIntoConstraints = false
  if let width { v.widthAnchor.constraint(equalToConstant: width).isActive = true }
  if let height { v.heightAnchor.constraint(equalToConstant: height).isActive = true }
}

/// Small uppercase accent title, with an optional value on the right.
@MainActor private func sectionTitle(_ title: String, value: String? = nil) -> NSView {
  let t = NSTextField(labelWithAttributedString: NSAttributedString(string: title.uppercased(), attributes: [
    .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .kern: 0.4, .foregroundColor: NSColor.controlAccentColor,
  ]))
  var views: [NSView] = [t, NSView()]
  if let value { views.append(label(value, size: 12, weight: .medium, mono: true)) }
  let row = NSStackView(views: views)
  row.alignment = .firstBaseline
  row.edgeInsets = NSEdgeInsets(top: 0, left: 2, bottom: 0, right: 2)
  row.setAccessibilityElement(true)
  row.setAccessibilityRole(.staticText)
  row.setAccessibilityLabel([title, value].compactMap { $0 }.joined(separator: ", "))
  return row
}

/// Stacks views top to bottom, each as wide as the stack minus its insets.
@MainActor private func column(_ views: [NSView], spacing: CGFloat, inset: CGFloat) -> NSStackView {
  let s = NSStackView(views: views)
  s.orientation = .vertical
  s.alignment = .leading
  s.spacing = spacing
  s.edgeInsets = NSEdgeInsets(top: inset, left: inset, bottom: inset, right: inset)
  for v in views { v.widthAnchor.constraint(equalTo: s.widthAnchor, constant: -2 * inset).isActive = true }
  return s
}

@MainActor private func fill(_ child: NSView, in parent: NSView) {
  parent.addSubview(child)
  child.translatesAutoresizingMaskIntoConstraints = false
  NSLayoutConstraint.activate([
    child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
    child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
    child.topAnchor.constraint(equalTo: parent.topAnchor),
    child.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
  ])
}

/// Carries the card's drop shadow; it's what slides.
final class ShadowView: NSView {
  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.shadowColor = NSColor.black.cgColor
    layer?.shadowOpacity = 0.28
    layer?.shadowRadius = 12
    layer?.shadowOffset = CGSize(width: 0, height: -6)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layout() {
    super.layout()
    layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 13, cornerHeight: 13, transform: nil)
  }
}

/// The panel itself: menu material, denser than a stock menu, with a
/// hairline border, holding the cards.
private final class PanelCard: NSVisualEffectView {
  init(content: [NSView]) {
    super.init(frame: .zero)
    material = .menu
    blendingMode = .behindWindow
    state = .active
    wantsLayer = true
    layer?.cornerRadius = 13
    layer?.cornerCurve = .continuous
    layer?.masksToBounds = true
    fill(Tint(), in: self)
    let stack = column(content, spacing: 6, inset: 8)
    fill(stack, in: self)
    stack.widthAnchor.constraint(equalToConstant: MenuPanel.width).isActive = true
  }
  required init?(coder: NSCoder) { fatalError() }

  /// Darkens the material so busy windows behind don't show through.
  private final class Tint: NSView {
    override func draw(_ dirtyRect: NSRect) {
      NSColor.windowBackgroundColor.withAlphaComponent(0.55).setFill()
      bounds.fill()
      NSColor.labelColor.withAlphaComponent(0.12).setStroke()
      let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: 13, yRadius: 13)
      p.lineWidth = 0.5
      p.stroke()
    }
  }
}

/// A rounded, faintly filled card holding rows.
private final class CardView: NSView {
  init(rows: [NSView]) {
    super.init(frame: .zero)
    fill(column(rows, spacing: 6, inset: 8), in: self)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(_ dirtyRect: NSRect) {
    let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: 9, yRadius: 9)
    NSColor.labelColor.withAlphaComponent(0.055).setFill()
    p.fill()
    NSColor.labelColor.withAlphaComponent(0.07).setStroke()
    p.lineWidth = 0.5
    p.stroke()
  }
}

/// A row that acts as a button: no fill until hovered, like a menu item
/// (`.plain`), or tinted with the accent (`.primary`). Keyboard and
/// VoiceOver use it like a button.
private final class HoverButton: NSView {
  enum Style { case primary, plain }
  private let style: Style
  private let radius: CGFloat
  private let action: () -> Void
  private var hovering = false { didSet { needsDisplay = true } }
  private var pressed = false { didSet { needsDisplay = true } }

  init(style: Style, height: CGFloat, inset: CGFloat, radius: CGFloat = 6, views: [NSView], trailing: NSView? = nil,
       centered: Bool = false, help: String? = nil, action: @escaping () -> Void) {
    self.style = style
    self.radius = radius
    self.action = action
    super.init(frame: .zero)
    var all = views
    if let trailing { all += [NSView(), trailing] } else if !centered { all.append(NSView()) }
    let row = NSStackView(views: all)
    row.spacing = 8
    row.edgeInsets = NSEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
    if centered {
      addSubview(row)
      row.translatesAutoresizingMaskIntoConstraints = false
      row.centerXAnchor.constraint(equalTo: centerXAnchor).isActive = true
      row.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
    } else {
      fill(row, in: self)
    }
    pin(self, height: height)
    toolTip = help
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel(views.compactMap { ($0 as? NSTextField)?.stringValue }.joined(separator: " "))
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                   owner: self, userInfo: nil))
  }
  required init?(coder: NSCoder) { fatalError() }

  override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
  override func mouseEntered(with event: NSEvent) { hovering = true }
  override func mouseExited(with event: NSEvent) { hovering = false }
  override func mouseDown(with event: NSEvent) { pressed = true }
  override func mouseUp(with event: NSEvent) {
    pressed = false
    if bounds.contains(convert(event.locationInWindow, from: nil)) { action() }
  }

  override var acceptsFirstResponder: Bool { true }
  override func keyDown(with event: NSEvent) {
    if [" ", "\r"].contains(event.charactersIgnoringModifiers) { action() } else { super.keyDown(with: event) }
  }
  override var focusRingMaskBounds: NSRect { bounds }
  override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill() }
  override func accessibilityPerformPress() -> Bool { action(); return true }

  override func draw(_ dirtyRect: NSRect) {
    let color: NSColor, alpha: CGFloat
    switch style {
    case .primary: color = .controlAccentColor; alpha = pressed ? 0.42 : hovering ? 0.3 : 0.2
    case .plain: color = .labelColor; alpha = pressed ? 0.16 : hovering ? 0.09 : 0
    }
    guard alpha > 0 else { return }
    color.withAlphaComponent(alpha).setFill()
    NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
  }
}

/// Title, optional detail, and a small switch on the right. Clicking
/// anywhere on the row flips it.
private final class OptionRow: NSView {
  private let toggle = NSSwitch()
  private let changed: (Bool) -> Void

  init(title: String, detail: String? = nil, isOn: Bool, changed: @escaping (Bool) -> Void) {
    self.changed = changed
    super.init(frame: .zero)
    toggle.controlSize = .mini
    toggle.state = isOn ? .on : .off
    toggle.target = self
    toggle.action = #selector(flipped)
    toggle.setAccessibilityLabel(title)
    // VoiceOver reads what's written beside the name too ("after 10s").
    if let detail { toggle.setAccessibilityHelp(detail) }
    var views: [NSView] = [label(title, size: 12)]
    if let detail { views.append(label(detail, size: 11, color: .secondaryLabelColor)) }
    views += [NSView(), toggle]
    let row = NSStackView(views: views)
    row.spacing = 6
    row.edgeInsets = NSEdgeInsets(top: 0, left: 2, bottom: 0, right: 2)
    fill(row, in: self)
    pin(self, height: 20)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func hitTest(_ point: NSPoint) -> NSView? {
    guard frame.contains(point) else { return nil }
    let inSwitch = toggle.convert(point, from: superview)
    return toggle.bounds.contains(inSwitch) ? toggle : self
  }
  override func mouseDown(with event: NSEvent) {} // claim it, so mouseUp comes here
  override func mouseUp(with event: NSEvent) {
    guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
    toggle.state = toggle.state == .on ? .off : .on
    flipped()
  }
  @objc private func flipped() { changed(toggle.state == .on) }
}
