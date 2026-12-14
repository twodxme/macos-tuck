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

  @Test func versionFromTheLatestRedirect() {
    // Where github.com/…/releases/latest lands.
    #expect(versionFromReleasePage(URL(string: "https://github.com/twodxme/macos-tuck/releases/tag/v1.3.0")!) == "1.3.0")
    #expect(versionFromReleasePage(URL(string: "https://github.com/twodxme/macos-tuck/releases/tag/2.0")!) == "2.0")
    // No release yet: it lands on the list. Anywhere else isn't trusted.
    #expect(versionFromReleasePage(URL(string: "https://github.com/twodxme/macos-tuck/releases")!) == nil)
    #expect(versionFromReleasePage(URL(string: "https://example.com/releases/tag/v9.9")!) == nil)
    #expect(versionFromReleasePage(URL(string: "https://github.com/twodxme/macos-tuck/releases/tag/v2.0%20beta")!) == nil)
  }

  @Test func releaseLinksFromAVersion() {
    let r = release(version: "1.4.0", signed: true)
    #expect(r.zipURL.absoluteString == "https://github.com/twodxme/macos-tuck/releases/download/v1.4.0/Tuck.zip")
    #expect(r.checksumURL?.lastPathComponent == "Tuck.zip.sha256")
    #expect(r.signatureURL?.lastPathComponent == "Tuck.zip.sig")
    #expect(r.pageURL.absoluteString.hasSuffix("/releases/tag/v1.4.0"))
    #expect(release(version: "1.3.0", signed: false).signatureURL == nil)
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

  @MainActor @Test func aCopyWithTheUpdateKeyAlwaysNeedsTheSignature() {
    // A missing .sig never falls back to the certificate check alone.
    #expect(requiresUpdateSignature(publicKey: Updater.updatePublicKey))
    #expect(!requiresUpdateSignature(publicKey: ""))
  }

  @Test func homebrewReceiptMustNameTucksTap() {
    func receipt(_ tap: String) -> Data { Data(#"{"source": {"tap": "\#(tap)", "version": "1.4.10"}}"#.utf8) }
    #expect(caskReceiptIsTuck(receipt("twodxme/tap")))
    #expect(!caskReceiptIsTuck(receipt("homebrew/cask")))  // Homebrew's other `tuck`
    #expect(!caskReceiptIsTuck(Data("not json".utf8)))
  }
}
