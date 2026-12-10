import CryptoKit
import Foundation
import Security

/// Downloads a release and proves it's Tuck's before anything is unpacked
/// into place (see `Updater`'s doc): checksum, update signature, bundle ID
/// and version, code signature. Its inputs are what the running copy
/// trusts, so tests can give it their own server, key and app.
struct UpdateVerifier: @unchecked Sendable { // URLSession and SecRequirement are thread-safe
  var session: URLSession
  /// The update key's public half; empty for a copy without one.
  var publicKey: String
  /// The running copy's certificate requirement, if it has one.
  var requirement: SecRequirement?
  /// The bundle ID the download must have: the running copy's.
  var bundleID: String?

  func downloadAndVerify(_ release: Release, into dir: URL) async throws -> URL {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

    // 1. The zip, and the checksum published beside it.
    guard let sumURL = release.checksumURL else { throw UpdateError(L("The release has no checksum.")) }
    let (sumData, _) = try await session.data(from: sumURL)
    guard let expected = checksum(fromShasumLine: String(decoding: sumData, as: UTF8.self)) else {
      throw UpdateError(L("The release's checksum is unreadable."))
    }
    let (tmp, _) = try await session.download(from: release.zipURL)
    let zip = dir.appendingPathComponent("Tuck.zip")
    try FileManager.default.moveItem(at: tmp, to: zip)
    // Reading and hashing a few megabytes: off the main thread, so the
    // menu bar doesn't stall.
    let (zipData, digest) = try await Task.detached(priority: .userInitiated) { try Self.readAndHash(zip) }.value
    guard digest == expected else { throw UpdateError(L("The download doesn't match its checksum.")) }

    // 2. Signed with Tuck's update key: required once this copy has one.
    var signed = false
    if requiresUpdateSignature(publicKey: publicKey), release.signatureURL == nil {
      throw UpdateError(L("The download isn't signed with Tuck's update key."))
    }
    if let sigURL = release.signatureURL {
      let (sigData, sigResponse) = try await session.data(from: sigURL)
      guard (sigResponse as? HTTPURLResponse)?.statusCode == 200,
            verifyUpdateSignature(zipData, signature: String(decoding: sigData, as: UTF8.self),
                                  publicKey: publicKey) else {
        throw UpdateError(L("The download isn't signed with Tuck's update key."))
      }
      signed = true
    }

    // 3. Unpacked with the same tool that packed it.
    try await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path])
    let app = dir.appendingPathComponent("Tuck.app")

    // 4. Really Tuck, really that version.
    let info = Bundle(url: app)?.infoDictionary
    guard bundleID != nil, info?["CFBundleIdentifier"] as? String == bundleID else {
      throw UpdateError(L("The download isn't Tuck."))
    }
    guard info?["CFBundleShortVersionString"] as? String == release.version else {
      throw UpdateError(L("The download's version doesn't match the release."))
    }

    // 5. Its code signature intact, and, if this copy is signed with a
    //    certificate, signed with the same one.
    //    A strict check of every file: off the main thread too.
    let requirement = Requirement(value: requirement)
    let validity = await Task.detached(priority: .userInitiated) { Self.codeValidity(of: app, requirement) }.value
    guard let validity else { throw UpdateError(L("The download's signature is unreadable.")) }
    guard validity == errSecSuccess else {
      throw UpdateError(self.requirement == nil ? L("The download's code signature is broken.")
                                                    : L("The download isn't signed by Tuck's certificate."))
    }
    // Neither the update key nor a certificate vouched for it: don't install.
    guard signed || self.requirement != nil else {
      throw UpdateError(L("This release isn't signed, so Tuck can't verify it. Download it instead."))
    }
    return app
  }

  /// A file's bytes and their SHA-256, as hex.
  nonisolated private static func readAndHash(_ url: URL) throws -> (Data, String) {
    let data = try Data(contentsOf: url)
    return (data, SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
  }

  /// A SecRequirement is immutable once made, so safe to read from
  /// another thread; the box says so to the compiler.
  struct Requirement: @unchecked Sendable { let value: SecRequirement? }

  /// The strict code signature check of every file in `app`, against
  /// `requirement` when there is one; nil if the signature is unreadable.
  nonisolated private static func codeValidity(of app: URL, _ requirement: Requirement) -> OSStatus? {
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return nil }
    let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
    return SecStaticCodeCheckValidity(code, flags, requirement.value)
  }

  private static func run(_ tool: String, _ args: [String]) async throws {
    try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
      let p = Process()
      p.executableURL = URL(fileURLWithPath: tool)
      p.arguments = args
      p.terminationHandler = { proc in
        proc.terminationStatus == 0 ? cont.resume() : cont.resume(throwing: UpdateError(L("Couldn't unpack the download.")))
      }
      do { try p.run() } catch { cont.resume(throwing: error) }
    }
  }
}
