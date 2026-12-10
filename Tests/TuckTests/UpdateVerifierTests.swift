import CryptoKit
import Foundation
import Testing
@testable import Tuck

/// Serves canned responses by URL, for URLSessions made with it.
final class StubServer: URLProtocol, @unchecked Sendable {
  nonisolated(unsafe) private static var responses: [URL: (status: Int, body: Data)] = [:]
  private static let lock = NSLock()

  static func serve(_ url: URL, status: Int = 200, _ body: Data) {
    lock.lock(); responses[url] = (status, body); lock.unlock()
  }

  static var session: URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [StubServer.self]
    return URLSession(configuration: config)
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}
  override func startLoading() {
    Self.lock.lock()
    let r = request.url.flatMap { Self.responses[$0] } ?? (404, Data())
    Self.lock.unlock()
    let response = HTTPURLResponse(url: request.url!, statusCode: r.status, httpVersion: nil, headerFields: nil)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: r.body)
    client?.urlProtocolDidFinishLoading(self)
  }
}

/// The install path end to end, short of replacing the running app: a
/// signed (ad-hoc) Tuck.app zipped as a release, served with its checksum
/// and update signature, then broken one way at a time.
@Suite struct UpdateVerifierTests {
  static let bundleID = "com.twodxme.tuck.test"
  let key = Curve25519.Signing.PrivateKey()
  /// Each test its own host, so tests running at once don't share files.
  let base = URL(string: "https://\(UUID().uuidString).test/v9.9.9/")!

  enum Break { case none, checksum, signature, signatureMissing, bundleID, version, codeSignature }

  /// Builds and serves a release, broken as asked, and returns it with a
  /// verifier that trusts this test's key.
  func serve(_ broken: Break = .none, version: String = "9.9.9") throws -> (Release, UpdateVerifier, URL) {
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("tuck-verify-\(UUID().uuidString)")
    let app = work.appendingPathComponent("Tuck.app")
    try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"),
                                     to: app.appendingPathComponent("Contents/MacOS/Tuck"))
    let info: [String: Any] = [
      "CFBundleIdentifier": broken == .bundleID ? "com.example.other" : Self.bundleID,
      "CFBundleShortVersionString": broken == .version ? "9.9.8" : version,
      "CFBundleExecutable": "Tuck", "CFBundlePackageType": "APPL",
    ]
    let plist = app.appendingPathComponent("Contents/Info.plist")
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
    try run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
    if broken == .codeSignature {
      // Edited after signing, as a tampered download would be.
      var edited = info
      edited["LSUIElement"] = true
      try PropertyListSerialization.data(fromPropertyList: edited, format: .xml, options: 0).write(to: plist)
    }
    let zip = work.appendingPathComponent("Tuck.zip")
    try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", app.path, zip.path])
    let data = try Data(contentsOf: zip)

    let sum = SHA256.hash(data: broken == .checksum ? Data("other".utf8) : data).map { String(format: "%02x", $0) }.joined()
    let signed = broken == .signature ? Data("other".utf8) : data
    let sig = try key.signature(for: signed).base64EncodedString() + "\n"
    let release = Release(version: version, pageURL: base, zipURL: base.appendingPathComponent("Tuck.zip"),
                          checksumURL: base.appendingPathComponent("Tuck.zip.sha256"),
                          signatureURL: base.appendingPathComponent("Tuck.zip.sig"), notes: "")
    StubServer.serve(release.zipURL, data)
    StubServer.serve(release.checksumURL!, Data("\(sum)  Tuck.zip\n".utf8))
    if broken == .signatureMissing {
      StubServer.serve(release.signatureURL!, status: 404, Data("Not Found".utf8))
    } else {
      StubServer.serve(release.signatureURL!, Data(sig.utf8))
    }
    let verifier = UpdateVerifier(session: StubServer.session,
                                  publicKey: key.publicKey.rawRepresentation.base64EncodedString(),
                                  requirement: nil, bundleID: Self.bundleID)
    return (release, verifier, work.appendingPathComponent("unpacked"))
  }

  /// The message an install stops with, or nil if it went through.
  func failure(_ broken: Break) async throws -> String? {
    let (release, verifier, dir) = try serve(broken)
    defer { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }
    do {
      let app = try await verifier.downloadAndVerify(release, into: dir)
      #expect(Bundle(url: app)?.bundleIdentifier == Self.bundleID)
      return nil
    } catch {
      return error.localizedDescription
    }
  }

  @Test func aGoodReleaseInstalls() async throws {
    #expect(try await failure(.none) == nil)
  }

  @Test func aDownloadThatDoesntMatchItsChecksumStops() async throws {
    #expect(try await failure(.checksum) == "The download doesn't match its checksum.")
  }

  @Test func aDownloadSignedWithAnotherKeyStops() async throws {
    #expect(try await failure(.signature) == "The download isn't signed with Tuck's update key.")
  }

  @Test func aMissingSignatureFileStops() async throws {
    #expect(try await failure(.signatureMissing) == "The download isn't signed with Tuck's update key.")
  }

  @Test func anotherAppStops() async throws {
    #expect(try await failure(.bundleID) == "The download isn't Tuck.")
  }

  @Test func theWrongVersionStops() async throws {
    #expect(try await failure(.version) == "The download's version doesn't match the release.")
  }

  @Test func anAppEditedAfterSigningStops() async throws {
    #expect(try await failure(.codeSignature) == "The download's code signature is broken.")
  }

  /// A copy with neither an update key nor a certificate can't vouch for
  /// anything, even an intact release with no signature file.
  @Test func nothingToVouchForItStops() async throws {
    var (release, verifier, dir) = try serve()
    defer { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }
    release.signatureURL = nil
    verifier.publicKey = ""
    await #expect(throws: UpdateError.self) { try await verifier.downloadAndVerify(release, into: dir) }
  }

  /// With the update key built in, a release without a signature file stops
  /// before anything is unpacked.
  @Test func aReleaseWithoutASignatureStopsWhenTheKeyIsBuiltIn() async throws {
    var (release, verifier, dir) = try serve()
    defer { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }
    release.signatureURL = nil
    do {
      _ = try await verifier.downloadAndVerify(release, into: dir)
      Issue.record("installed an unsigned release")
    } catch {
      #expect(error.localizedDescription == "The download isn't signed with Tuck's update key.")
      #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("Tuck.app").path))
    }
  }

  private func run(_ tool: String, _ args: [String]) throws {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = args
    p.standardError = FileHandle.nullDevice
    try p.run()
    p.waitUntilExit()
    #expect(p.terminationStatus == 0, "\(tool) \(args)")
  }
}
