import Foundation
import Testing
@testable import Tuck

@Suite struct LocalizationTests {
  static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

  /// Every L("...") in the sources has a translation in every language,
  /// with the same placeholders (scripts/strings.py --check).
  @Test func everyStringIsTranslated() throws {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    p.arguments = ["python3", Self.root.appendingPathComponent("scripts/strings.py").path, "--check"]
    let err = Pipe()
    p.standardError = err
    try p.run()
    p.waitUntilExit()
    let problems = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    #expect(p.terminationStatus == 0, "\(problems)")
  }

  /// The generated files are what the table says (someone edited the
  /// table but didn't run scripts/strings.py, or the reverse), and parse.
  @Test func generatedFilesParse() throws {
    for lang in ["de", "fr", "es", "ja", "zh-Hans"] {
      let url = Self.root.appendingPathComponent("Resources/\(lang).lproj/Localizable.strings")
      let dict = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: String]
      #expect((dict?.count ?? 0) >= 200, "\(lang) has \(dict?.count ?? 0) strings")
      #expect(dict?["Tuck %@ is available"]?.contains("%@") == true, "\(lang)")
    }
  }

  /// Without a translation, the English key comes back, formatted.
  @Test func fallsBackToEnglish() {
    #expect(L("Tuck %@ is available", "9.9") == "Tuck 9.9 is available")
    #expect(L("%d tucked", 3) == "3 tucked")
  }
}
