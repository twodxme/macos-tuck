import ApplicationServices

/// Reading other apps' menu bars through Accessibility: the one place for
/// the calls the scanner, the fill and Copy Diagnostics all make. Safe off
/// the main thread; each app gets a short timeout, so a hung app can't
/// stall Tuck.
enum AXReader {
  /// An app's own menu (File, Edit…).
  static let appMenu = kAXMenuBarAttribute as String
  /// An app's menu bar icons (status items).
  static let extras = "AXExtrasMenuBar"

  /// The items of one of `pid`'s menu bars (`appMenu` or `extras`), with
  /// their frames in Accessibility's top-left coordinates. Empty if they
  /// can't be read.
  nonisolated static func items(pid: pid_t, bar: String, timeout: Float = 0.25) -> [(element: AXUIElement, frame: CGRect)] {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, timeout)
    guard let bar = element(app, bar), let kids: [AXUIElement] = attribute(bar, kAXChildrenAttribute) else { return [] }
    return kids.compactMap { kid in frame(of: kid).map { (kid, $0) } }
  }

  /// The on-screen frames of `items(pid:bar:)` within `screen`, left to
  /// right. Horizontal positions read the same in both coordinate systems.
  nonisolated static func frames(pid: pid_t, bar: String, within screen: CGRect) -> [CGRect] {
    items(pid: pid, bar: bar).map(\.frame)
      .filter { $0.width > 0 && $0.minX >= screen.minX - 1 && $0.minX < screen.maxX }
      .sorted { $0.minX < $1.minX }
  }

  nonisolated static func attribute<T>(_ el: AXUIElement, _ name: String) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, name as CFString, &value) == .success else { return nil }
    return value as? T
  }

  /// An attribute holding another element. Checked by type: a cast to a
  /// CoreFoundation type always succeeds.
  nonisolated static func element(_ el: AXUIElement, _ name: String) -> AXUIElement? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, name as CFString, &value) == .success, let value,
          CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
  }

  nonisolated static func frame(of el: AXUIElement) -> CGRect? {
    var value: CFTypeRef?, p = CGPoint.zero, s = CGSize.zero
    guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &value) == .success, let pos = value,
          CFGetTypeID(pos) == AXValueGetTypeID(), AXValueGetValue(pos as! AXValue, .cgPoint, &p) else { return nil }
    value = nil
    guard AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &value) == .success, let size = value,
          CFGetTypeID(size) == AXValueGetTypeID(), AXValueGetValue(size as! AXValue, .cgSize, &s) else { return nil }
    return CGRect(origin: p, size: s)
  }
}
