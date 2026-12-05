import AppKit

/// The first-run guide: a small card under Tuck's divider that teaches the
/// one gesture everything depends on (⌘-drag icons left of the divider),
/// while the divider pulses. Shown once, to new installs only; Settings →
/// Hiding (or tuck://guide) brings it back. It goes away with "Got it", or
/// by itself once the person ⌘-drags something in the menu bar.
@MainActor
final class Guide {
  /// Set once the guide has been seen (or Tuck was already in use).
  static let doneKey = "guideDone"

  static var isDone: Bool {
    get { UserDefaults.standard.bool(forKey: doneKey) }
    set { UserDefaults.standard.set(newValue, forKey: doneKey) }
  }

  /// Someone upgrading has used Tuck already: their layout is on record.
  static func markDoneIfAlreadyUsed() {
    let d = UserDefaults.standard
    let used = d.object(forKey: "layoutOK") != nil
      || d.object(forKey: "NSStatusItem Preferred Position \(AppVariant.itemPrefix)Arrow") != nil
    if used, !isDone { isDone = true }
  }

  private var window: DrawerWindow?
  private var monitor: Any?
  private weak var pulsing: NSView?
  var onFinish: () -> Void = {}

  var isShown: Bool { window != nil }

  /// Shows the card under `divider` (the divider's status bar button).
  /// False if it couldn't (no divider on screen).
  @discardableResult
  func show(under divider: NSStatusBarButton) -> Bool {
    close(finished: false)
    guard let anchor = divider.window, let screen = anchor.screen ?? NSScreen.main else { return false }

    let title = NSTextField(labelWithString: L("Tuck icons away"))
    title.font = .systemFont(ofSize: 13, weight: .semibold)
    let body = NSTextField(wrappingLabelWithString:
      L("Hold ⌘ and drag menu bar icons to the left of this line. Click the arrow to show or hide them."))
    body.font = .systemFont(ofSize: 12)
    body.textColor = .secondaryLabelColor
    body.preferredMaxLayoutWidth = 236
    let button = FirstClickButton(title: L("Got it"), target: nil, action: nil)
    button.bezelStyle = .rounded
    button.keyEquivalent = "\r"
    let close = ClosureTarget { [weak self] in self?.close(finished: true) }
    button.target = close
    button.action = #selector(ClosureTarget.fire)
    objc_setAssociatedObject(button, "target", close, .OBJC_ASSOCIATION_RETAIN)

    let buttonRow = NSStackView(views: [NSView(), button])
    let stack = NSStackView(views: [title, body, buttonRow])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 6
    stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 12, right: 14)
    buttonRow.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true
    stack.widthAnchor.constraint(equalToConstant: 264).isActive = true

    let card = NSVisualEffectView()
    card.material = .popover
    card.state = .active
    card.wantsLayer = true
    card.layer?.cornerRadius = 12
    card.layer?.cornerCurve = .continuous
    card.layer?.masksToBounds = true
    card.addSubview(stack)
    stack.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
      stack.topAnchor.constraint(equalTo: card.topAnchor),
      stack.bottomAnchor.constraint(equalTo: card.bottomAnchor),
    ])
    let size = card.fittingSize

    // A small upward pointer at the divider, then the card.
    let pointer: CGFloat = 8
    var x = anchor.frame.midX - size.width / 2
    x = min(max(x, screen.frame.minX + 8), screen.frame.maxX - 8 - size.width)
    let frame = NSRect(x: x, y: anchor.frame.minY - size.height - pointer - 4, width: size.width, height: size.height + pointer)
    // Key-capable, so "Got it" takes the first click (and, once clicked
    // into, Return and Escape work); non-activating and never made key on
    // its own, so the front app keeps the keyboard.
    let w = DrawerWindow(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    w.onCancel = { [weak self] in self?.close(finished: true) }
    w.isOpaque = false
    w.backgroundColor = .clear
    w.hasShadow = true
    w.level = .statusBar
    w.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
    w.isReleasedWhenClosed = false
    let content = PointerView(pointerX: anchor.frame.midX - x, pointerHeight: pointer)
    w.contentView = content
    content.addSubview(card)
    card.frame = NSRect(x: 0, y: 0, width: size.width, height: size.height)
    w.setAccessibilityLabel(L("Tuck guide"))
    w.orderFrontRegardless()
    window = w

    pulse(divider)
    NSAccessibility.post(element: w, notification: .announcementRequested, userInfo: [
      .announcement: L("Tuck: hold Command and drag menu bar icons to the left of Tuck's divider to tuck them away."),
      .priority: NSAccessibilityPriorityLevel.high.rawValue,
    ])

    // Learned it: a ⌘-drag in the menu bar ends the guide on its own.
    monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
      guard event.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.command) else { return }
      MainActor.assumeIsolated {
        guard let self, let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }),
              NSEvent.mouseLocation.y >= screen.visibleFrame.maxY - 2 else { return }
        self.close(finished: true)
      }
    }
    return true
  }

  /// `finished`: the person is done with it, so it's not shown again.
  func close(finished: Bool) {
    if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
    pulsing?.layer?.removeAnimation(forKey: "tuckGuidePulse")
    pulsing = nil
    window?.orderOut(nil)
    window = nil
    if finished {
      Guide.isDone = true
      onFinish()
    }
  }

  private func pulse(_ view: NSView) {
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
    view.wantsLayer = true
    let a = CABasicAnimation(keyPath: "opacity")
    a.fromValue = 1
    a.toValue = 0.25
    a.duration = 0.7
    a.autoreverses = true
    a.repeatCount = .infinity
    a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    view.layer?.add(a, forKey: "tuckGuidePulse")
    pulsing = view
  }
}

/// Draws the little pointer above the card, aimed at the divider.
private final class PointerView: NSView {
  let pointerX: CGFloat
  let pointerHeight: CGFloat
  init(pointerX: CGFloat, pointerHeight: CGFloat) {
    self.pointerX = pointerX
    self.pointerHeight = pointerHeight
    super.init(frame: .zero)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(_ dirtyRect: NSRect) {
    let top = bounds.maxY, base = top - pointerHeight
    let p = NSBezierPath()
    p.move(to: NSPoint(x: pointerX - pointerHeight, y: base))
    p.line(to: NSPoint(x: pointerX, y: top))
    p.line(to: NSPoint(x: pointerX + pointerHeight, y: base))
    p.close()
    NSColor.windowBackgroundColor.setFill()
    p.fill()
  }
}

/// A button in a panel that isn't key yet still acts on the first click.
private final class FirstClickButton: NSButton {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Lets a closure be an AppKit target-action.
@MainActor
final class ClosureTarget: NSObject {
  let action: () -> Void
  init(_ action: @escaping () -> Void) { self.action = action }
  @objc func fire() { action() }
}
