import Foundation
import Testing
@testable import Tuck

/// Every help link lands on a heading the README has, as GitHub names it.
@Suite struct HelpTests {
  static let readme = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("README.md")

  /// GitHub's anchor for a heading: lowercased, punctuation dropped, spaces to hyphens.
  static func anchor(_ heading: String) -> String {
    String(heading.lowercased().unicodeScalars.compactMap { c -> Character? in
      if c == " " { return "-" }
      if c == "-" || c == "_" || CharacterSet.alphanumerics.contains(c) { return Character(c) }
      return nil
    })
  }

  @Test func topicsMatchReadmeHeadings() throws {
    let headings = try String(contentsOf: Self.readme, encoding: .utf8)
      .split(separator: "\n")
      .filter { $0.hasPrefix("#") }
      .map { Self.anchor(String($0.drop { $0 == "#" }.dropFirst())) }
    for topic in [Help.Topic.all, .wrongWayRound, .cantStay, .focus] {
      #expect(headings.contains(topic.rawValue), "no README heading for #\(topic.rawValue)")
      #expect(Help.url(topic).absoluteString.hasSuffix("#\(topic.rawValue)"))
    }
  }
}
