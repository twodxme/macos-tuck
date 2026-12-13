import AppKit

/// Tuck's help is the Troubleshooting section of its page on GitHub: one
/// copy, kept with the README, opened in the browser only when asked.
enum Help {
  /// Entries in the README's Troubleshooting section, by their heading's anchor.
  enum Topic: String {
    case all = "troubleshooting"
    case wrongWayRound = "nothing-tucks-away-the-divider-is-right-of-the-arrow"
    case cantStay = "one-apps-icons-stay-or-macos-hides-icons-it-shouldnt"
    case focus = "switch-layouts-with-a-focus"
  }

  static func url(_ topic: Topic = .all) -> URL {
    URL(string: "https://github.com/twodxme/macos-tuck#\(topic.rawValue)")!
  }

  @MainActor static func open(_ topic: Topic = .all) {
    NSWorkspace.shared.open(url(topic))
  }
}
