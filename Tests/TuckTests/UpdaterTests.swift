import CryptoKit
import Foundation
import Testing
@testable import Tuck

@Suite struct UpdaterTests {
  @Test func versionOrder() {
    #expect(isNewer("1.3.0", than: "1.2.3"))
    #expect(isNewer("v1.10", than: "1.9.9"))   // numeric, not alphabetical
    #expect(isNewer("1.3.1", than: "1.3"))
    #expect(!isNewer("1.3", than: "1.3.0"))      // same version
    #expect(!isNewer("1.2.9", than: "1.3.0"))
    #expect(isNewer("1.0.0", than: "dev"))       // a dev build is older than any release
    #expect(!isNewer("nightly", than: "1.0.0"))  // nonsense is never newer
  }

  /// GitHub's "latest release" answer for v1.3.0, trimmed to the fields used.
  static let latest = """
  {"tag_name": "v1.3.0",
   "html_url": "https://github.com/twodxme/macos-tuck/releases/tag/v1.3.0",
   "body": "**Full Changelog**: https://github.com/twodxme/macos-tuck/compare/v1.2.3...v1.3.0",
   "assets": [
    {"name": "Tuck.zip", "browser_download_url": "https://github.com/twodxme/macos-tuck/releases/download/v1.3.0/Tuck.zip"},
    {"name": "Tuck.zip.sha256", "browser_download_url": "https://github.com/twodxme/macos-tuck/releases/download/v1.3.0/Tuck.zip.sha256"}
   ]}
  """

  @Test func readsGitHubsAnswer() throws {
    let r = try #require(parseRelease(Data(Self.latest.utf8)))
    #expect(r.version == "1.3.0")
    #expect(r.zipURL.lastPathComponent == "Tuck.zip")
    #expect(r.checksumURL?.lastPathComponent == "Tuck.zip.sha256")
    #expect(r.pageURL.absoluteString.hasSuffix("/v1.3.0"))
  }

  @Test func readsTheSignatureAsset() throws {
    let json = Self.latest.replacingOccurrences(of: #"{"name": "Tuck.zip.sha256""#, with:
      #"{"name": "Tuck.zip.sig", "browser_download_url": "https://example.com/Tuck.zip.sig"}, {"name": "Tuck.zip.sha256""#)
    let r = try #require(parseRelease(Data(json.utf8)))
    #expect(r.signatureURL?.lastPathComponent == "Tuck.zip.sig")
    #expect(parseRelease(Data(Self.latest.utf8))?.signatureURL == nil)
  }

  @Test func updateSignatures() throws {
    let key = Curve25519.Signing.PrivateKey()
    let pub = key.publicKey.rawRepresentation.base64EncodedString()
    let zip = Data("pretend this is Tuck.zip".utf8)
    let sig = try key.signature(for: zip).base64EncodedString() + "\n" // as the .sig file holds it
    #expect(verifyUpdateSignature(zip, signature: sig, publicKey: pub))
    // Tampered zip, someone else's key, or junk: refused.
    #expect(!verifyUpdateSignature(Data("tampered".utf8), signature: sig, publicKey: pub))
    let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
    #expect(!verifyUpdateSignature(zip, signature: sig, publicKey: other))
    #expect(!verifyUpdateSignature(zip, signature: "not base64!", publicKey: pub))
  }

  @MainActor @Test func theBuiltInKeyIsUsable() {
    let raw = Data(base64Encoded: Updater.updatePublicKey)
    #expect(raw?.count == 32)
    #expect((try? Curve25519.Signing.PublicKey(rawRepresentation: raw ?? Data())) != nil)
  }

  @Test func refusesAReleaseWithoutTheZip() {
    let json = #"{"tag_name": "v9", "html_url": "https://example.com", "assets": []}"#
    #expect(parseRelease(Data(json.utf8)) == nil)
    #expect(parseRelease(Data("not json".utf8)) == nil)
  }

  @Test func readsShasumLines() {
    let line = "a28861e09764a6769b4a15ac094ac0480bbb22d06c63ff0b92629e4570c67818  Tuck.zip\n"
    #expect(checksum(fromShasumLine: line) == "a28861e09764a6769b4a15ac094ac0480bbb22d06c63ff0b92629e4570c67818")
    #expect(checksum(fromShasumLine: "abc  Tuck.zip") == nil)
    #expect(checksum(fromShasumLine: "") == nil)
  }

  @Test func updatesStayOffByDefault() {
    let s = TuckSettings()
    #expect(!s.autoCheckUpdates && !s.autoInstallUpdates)
  }

  @Test func onlyACertificateCanVouchForAnUpdate() {
    // Tuck's self-signed release certificate, as codesign prints it.
    #expect(requirementNamesCertificate(#"identifier "com.twodxme.tuck" and certificate root = H"dcde1b8a52296fe2ba2fb51ecf1c8bd7362a0634""#))
    // A Developer ID signature.
    #expect(requirementNamesCertificate(#"identifier "com.twodxme.tuck" and anchor apple generic and certificate leaf[subject.OU] = "ABCDE12345""#))
    // Ad-hoc: only this build's own hashes.
    #expect(!requirementNamesCertificate(#"cdhash H"691ee6b07920ecbb2bcd1f11335c7fc4aa7217e7" or cdhash H"7b42fb946ff054fdd17a5bf06a86c956e8db694c""#))
    #expect(!requirementNamesCertificate(""))
  }
}
