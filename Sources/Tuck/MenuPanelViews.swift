import AppKit

// The panel's building blocks: its window, cards, rows and buttons.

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

@MainActor func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular,
                   color: NSColor = .labelColor, mono: Bool = false) -> NSTextField {
  let l = NSTextField(labelWithString: text)
  l.font = mono ? .monospacedDigitSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
  l.textColor = color
  l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
  return l
}

@MainActor func symbolImage(_ name: String, size: CGFloat, weight: NSFont.Weight) -> NSImage {
  let config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
  return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) ?? NSImage()
}

@MainActor func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight, width: CGFloat?) -> NSImageView {
  let v = NSImageView(image: symbolImage(name, size: size, weight: weight))
  v.contentTintColor = .labelColor
  if let width { pin(v, width: width) }
  return v
}

/// The arrow's emoji, standing in for its symbol.
@MainActor func emojiLabel(_ text: String, width: CGFloat, alpha: CGFloat) -> NSTextField {
  let l = label(text, size: 12)
  l.alignment = .center
  l.alphaValue = alpha
  pin(l, width: width + 4)
  return l
}

@MainActor func pin(_ v: NSView, width: CGFloat? = nil, height: CGFloat? = nil) {
  v.translatesAutoresizingMaskIntoConstraints = false
  if let width { v.widthAnchor.constraint(equalToConstant: width).isActive = true }
  if let height { v.heightAnchor.constraint(equalToConstant: height).isActive = true }
}

/// Small uppercase accent title, with an optional value on the right.
@MainActor func sectionTitle(_ title: String, value: String? = nil) -> NSView {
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
@MainActor func column(_ views: [NSView], spacing: CGFloat, inset: CGFloat) -> NSStackView {
  let s = NSStackView(views: views)
  s.orientation = .vertical
  s.alignment = .leading
  s.spacing = spacing
  s.edgeInsets = NSEdgeInsets(top: inset, left: inset, bottom: inset, right: inset)
  for v in views { v.widthAnchor.constraint(equalTo: s.widthAnchor, constant: -2 * inset).isActive = true }
  return s
}

@MainActor func fill(_ child: NSView, in parent: NSView) {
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
final class PanelCard: NSVisualEffectView {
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
  final class Tint: NSView {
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

/// The accent dot on a new icon in the grid.
final class NewDot: NSView {
  override func draw(_ dirtyRect: NSRect) {
    NSColor.controlAccentColor.setFill()
    NSBezierPath(ovalIn: bounds).fill()
  }
}

/// A rounded, faintly filled card holding rows.
final class CardView: NSView {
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
final class HoverButton: NSView {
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
final class OptionRow: NSView {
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
