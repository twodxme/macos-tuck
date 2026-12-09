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

  /// Counted wording follows the language's plural rules (French and
  /// Spanish say "1 rangée", "1 recogido"; French counts 0 as one too),
  /// read from the generated Localizable.stringsdict the way the app does.
  @Test func pluralsFollowTheLanguage() throws {
    func format(_ n: Int, in lang: String) throws -> String {
      // A bundle holding only this language's files, so it's the one used.
      let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tuck-plurals-\(UUID().uuidString).bundle")
      defer { try? FileManager.default.removeItem(at: dir) }
      let res = dir.appendingPathComponent("Contents/Resources")
      try FileManager.default.createDirectory(at: res, withIntermediateDirectories: true)
      let info: [String: Any] = ["CFBundleIdentifier": "tuck.tests.\(lang)", "CFBundleDevelopmentRegion": lang,
                                 "CFBundleLocalizations": [lang]]
      try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        .write(to: dir.appendingPathComponent("Contents/Info.plist"))
      try FileManager.default.copyItem(at: Self.root.appendingPathComponent("Resources/\(lang).lproj"),
                                       to: res.appendingPathComponent("\(lang).lproj"))
      let bundle = try #require(Bundle(url: dir))
      let key = bundle.localizedString(forKey: "%d tucked", value: nil, table: nil)
      return String(format: key, locale: Locale(identifier: lang), arguments: [n])
    }
    #expect(try format(1, in: "fr") == "1 rangée")
    #expect(try format(0, in: "fr") == "0 rangée")
    #expect(try format(3, in: "fr") == "3 rangées")
    #expect(try format(1, in: "es") == "1 recogido")
    #expect(try format(2, in: "es") == "2 recogidos")
    #expect(try format(1, in: "de") == "1 verstaut")
  }
}
