import AppKit

/// The arrow and dividers as drawn (images, count, tooltip), and what a
/// click on the arrow does.
extension StatusController {
  // MARK: - drawing

  private static let countFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)

  func refresh() {
    if let button = arrow.button {
      button.image = expanded ? arrowImage(open: true) : padded(arrowImage(open: false))
      button.toolTip = isMisplaced
        ? L("Drag Tuck's divider to the left of its arrow (hold ⌘ and drag) so it can tuck icons away.")
        : (settings.showTooltip ? settings.tooltip(open: expanded) : nil)
      button.setAccessibilityLabel(expanded ? L("Tuck icons away") : L("Show tucked icons"))
      let count = tucked.count
      if !expanded, settings.trackTucked, settings.showCount, count > 0 {
        button.attributedTitle = NSAttributedString(string: "\(count)", attributes: [
          .font: Self.countFont,
          .baselineOffset: 1,
        ])
        button.setAccessibilityValue(L("%d tucked", count))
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

  private func arrowImage(open: Bool) -> NSImage? {
    let emoji = settings.arrowEmoji
    let alpha = settings.emojiAlpha(open: open)
    let name = emoji.isEmpty ? settings.iconStyle.symbol(open: open) : "emoji:\(emoji):\(alpha)"
    // Keyed by state too: Dots uses one symbol for both, with different descriptions.
    let key = "\(name)|\(open)"
    if let cached = imageCache[key] { return cached }
    let description = open ? L("Tuck icons away") : L("Show tucked icons")
    let image = emoji.isEmpty
      ? NSImage(systemSymbolName: name, accessibilityDescription: description)
      : Self.emojiImage(emoji, alpha: alpha, description: description)
    if emoji.isEmpty { image?.isTemplate = true }
    imageCache[key] = image
    return image
  }

  /// `text` (one emoji or character) as a menu bar image, the height of a
  /// symbol: in its own colors if an emoji, else a template that follows the
  /// menu bar's light or dark look like the arrows do.
  static func emojiImage(_ text: String, alpha: CGFloat = 1, description: String) -> NSImage {
    let string = NSAttributedString(string: text, attributes: [
      .font: NSFont.systemFont(ofSize: 14),
      .foregroundColor: NSColor.black,
    ])
    let size = string.size()
    let image = NSImage(size: NSSize(width: max(ceil(size.width), 12), height: 18), flipped: false) { rect in
      NSGraphicsContext.current?.cgContext.setAlpha(alpha)
      string.draw(at: NSPoint(x: (rect.width - size.width) / 2, y: (rect.height - size.height) / 2))
      return true
    }
    image.isTemplate = !TuckSettings.isColorEmoji(text)
    image.accessibilityDescription = description
    return image
  }

  /// A 2-point bar, 16 tall, drawn as a template so it follows the menu
  /// bar's light/dark appearance at full strength.
  static let dividerImage: NSImage = barImage(dashed: false, description: L("Tuck divider"))
  /// The same bar, dashed, for the always-hidden edge.
  static let hiddenDividerImage: NSImage = barImage(dashed: true, description: L("Tuck always-hidden divider"))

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

  // MARK: - clicks and menu

  @objc func arrowClicked(_ sender: NSStatusBarButton) {
    let mouse: Set<NSEvent.EventType> = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp]
    guard let event = NSApp.currentEvent, mouse.contains(event.type) else {
      // Pressed without a click: VoiceOver, Full Keyboard Access or another
      // Accessibility client. There's no click to read, so act as one.
      if isMenuShown() { showMenu() } else { toggle() }
      return
    }
    // On macOS 27 the menu bar hands status items clicks with the modifier
    // flags stripped, so also ask the keyboard what's held right now.
    let flags = event.modifierFlags.union(NSEvent.modifierFlags)
    // The blank part of a filled-out arrow is empty menu bar to the eye.
    // Only for a real click: where the pointer rests says nothing otherwise.
    if overArrowPadding(NSEvent.mouseLocation.x) { return }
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
