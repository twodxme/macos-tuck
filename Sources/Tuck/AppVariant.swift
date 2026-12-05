import AppKit

/// Release Tuck, or "Tuck Dev" (`scripts/build-app.sh --dev`): the same app
/// under its own bundle ID, so it runs next to an installed Tuck without
/// either one quitting. Its own settings domain, its own menu bar items
/// (and their saved positions), its own URL scheme (tuck-dev://), and an
/// orange arrow so you can tell the two apart.
enum AppVariant {
  static let bundleID = Bundle.main.bundleIdentifier ?? "com.twodxme.tuck"
  static let isDev = bundleID.hasSuffix(".dev")

  /// Prefix for status item autosave names, so the two never share positions.
  static let itemPrefix = isDev ? "TuckDev" : "Tuck"

  /// The arrow's tint: nil (the menu bar's own color) for release.
  static var arrowTint: NSColor? { isDev ? .systemOrange : nil }
}
