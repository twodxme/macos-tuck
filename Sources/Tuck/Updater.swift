import AppKit
import CryptoKit
import os

private let log = Logger(subsystem: AppVariant.bundleID, category: "update")

/// A published release, as GitHub's API describes it.
struct Release: Equatable, Sendable {
  var version: String
  var pageURL: URL
  var zipURL: URL
  var checksumURL: URL?
  /// Tuck.zip.sig: the zip's Ed25519 signature (see scripts/update-key.swift).
  var signatureURL: URL? = nil
  var notes: String
}

/// Whether this copy needs a download's Ed25519 signature: always, once
/// it has the update key built in. A missing or unreachable signature
/// file then stops the install; it never downgrades to the certificate
/// check alone, which would leave one key between Tuck and a forged update.
func requiresUpdateSignature(publicKey: String) -> Bool { !publicKey.isEmpty }

/// Checks a release zip's Ed25519 signature (base64, as Tuck.zip.sig holds
/// it) against a public key (base64, raw 32 bytes).
func verifyUpdateSignature(_ data: Data, signature: String, publicKey: String) -> Bool {
  guard let sig = Data(base64Encoded: signature.trimmingCharacters(in: .whitespacesAndNewlines)),
        let raw = Data(base64Encoded: publicKey),
        let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else { return false }
  return key.isValidSignature(sig, for: data)
}

/// Is `candidate` a later version than `current`? Numeric, part by part
/// ("1.10" is after "1.9"); a leading "v" is ignored. An unparseable
/// current version (a "dev" build) counts as older than any release.
func isNewer(_ candidate: String, than current: String) -> Bool {
  func parts(_ v: String) -> [Int]? {
    let trimmed = v.hasPrefix("v") ? String(v.dropFirst()) : v
    let p = trimmed.split(separator: ".").map { Int($0) }
    return p.isEmpty || p.contains(nil) ? nil : p.compactMap { $0 }
  }
  guard let c = parts(candidate) else { return false }
  guard let cur = parts(current) else { return true }
  for i in 0..<max(c.count, cur.count) {
    let a = i < c.count ? c[i] : 0, b = i < cur.count ? cur[i] : 0
    if a != b { return a > b }
  }
  return false
}

/// Does a designated requirement name a signing certificate? An ad-hoc
/// signature's names only the code's own hashes ("cdhash H\"…\""), which
/// change with every build and prove nothing about the next one.
func requirementNamesCertificate(_ requirement: String) -> Bool {
  let r = requirement.trimmingCharacters(in: .whitespaces)
  guard !r.isEmpty, !r.hasPrefix("cdhash") else { return false }
  return r.contains("certificate") || r.contains("anchor apple")
}

/// The version a github.com/…/releases/latest redirect lands on
/// (".../releases/tag/v1.3.0" → "1.3.0"). Nil if it lands anywhere else,
/// such as the release list when there's no release.
func versionFromReleasePage(_ url: URL) -> String? {
  guard url.host == "github.com" else { return nil }
  let parts = url.pathComponents
  guard let i = parts.lastIndex(of: "tag"), i + 1 < parts.count else { return nil }
  let tag = parts[i + 1]
  let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
  return version.isEmpty ? nil : version
}

/// Where a release's page and files live, from its version alone.
func release(version: String, signed: Bool) -> Release {
  let base = "https://github.com/twodxme/macos-tuck/releases"
  let download = "\(base)/download/v\(version)/"
  return Release(version: version,
                 pageURL: URL(string: "\(base)/tag/v\(version)")!,
                 zipURL: URL(string: download + "Tuck.zip")!,
                 checksumURL: URL(string: download + "Tuck.zip.sha256")!,
                 signatureURL: signed ? URL(string: download + "Tuck.zip.sig")! : nil,
                 notes: "")
}

/// Whether a Homebrew cask install receipt (INSTALL_RECEIPT.json) comes
/// from Tuck's tap, not Homebrew's unrelated `tuck` cask.
func caskReceiptIsTuck(_ data: Data) -> Bool {
  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
  let tap = (json?["source"] as? [String: Any])?["tap"] as? String
  return tap?.lowercased() == "twodxme/tap"
}

/// The hex digest in a `shasum -a 256` line ("<hex>  Tuck.zip").
func checksum(fromShasumLine text: String) -> String? {
  let hex = text.split(whereSeparator: \.isWhitespace).first.map(String.init)?.lowercased()
  guard let hex, hex.count == 64, hex.allSatisfy(\.isHexDigit) else { return nil }
  return hex
}

/// Checks GitHub for a newer Tuck and installs it. Opt-in: nothing here
/// touches the network unless someone clicks Check for Updates or turns
/// on automatic checks.
///
/// An update installed in place skips macOS's first-launch check, so it
/// must prove it comes from Tuck's releases: the zip carries an Ed25519
/// signature made with Tuck's update key, checked against the public key
/// built into this copy (as Sparkle does), and required. If this copy is
/// also signed with a certificate, the download must be signed with the
/// same one. A copy that can do neither opens the download in the browser,
/// where macOS's usual first-launch check applies.
@MainActor
final class Updater: ObservableObject {
  enum State: Equatable {
    case idle
    case checking
    case upToDate(checked: Date)
    case available(Release)
    case installing(Release)
    case failed(String)
    /// Something to tell, not an error (the brew command was copied).
    case note(String)
  }

  @Published private(set) var state: State = .idle
  /// A newer version than this one, from the last check that found one.
  /// Kept through notes and failed installs, so the menu keeps offering it.
  @Published private(set) var available: Release?
  /// An install under way: one at a time, whatever a check in flight does
  /// to `state` meanwhile.
  private var installing = false
  var onChange: () -> Void = {}

  /// The public half of Tuck's update key (scripts/update-key.swift).
  static let updatePublicKey = "zzutOSN8/kW6CwnWafGMEXuWu0WJi+m+w9mAbWSgRd0="

  /// Not GitHub's API, whose limit (60 requests an hour per address) a
  /// shared network uses up: the plain releases page redirects to the
  /// latest release, whose version is in the address it lands on.
  static let latestURL = URL(string: "https://github.com/twodxme/macos-tuck/releases/latest")!
  static let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
  private static let lastCheckKey = "lastUpdateCheck"

  private var scheduler: NSBackgroundActivityScheduler?

  /// No cookies, no cache, no stored credentials: each request stands alone.
  /// Made on first use, so a Tuck that never checks never creates one.
  private lazy var session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.httpAdditionalHeaders = ["User-Agent": "Tuck/\(Updater.currentVersion)"]
    config.timeoutIntervalForRequest = 30
    return URLSession(configuration: config)
  }()

  // MARK: - can this copy update itself?

  /// The running app's designated requirement, if it names a certificate
  /// (not ad-hoc, whose requirement is just its own code hash).
  static let selfRequirement: SecRequirement? = {
    var code: SecCode?
    guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
    var staticCode: SecStaticCode?
    guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
    var req: SecRequirement?
    guard SecCodeCopyDesignatedRequirement(staticCode, [], &req) == errSecSuccess, let req else { return nil }
    var text: CFString?
    SecRequirementCopyString(req, [], &text)
    guard let text = text as String?, requirementNamesCertificate(text) else { return nil }
    return req
  }()

  /// True when this copy can install updates by itself (see the type's doc):
  /// it runs from a real, writable app bundle and has a way to verify one.
  static var canInstallInPlace: Bool {
    Bundle.main.bundleURL.pathExtension == "app" && !isTranslocated && !AppVariant.isDev
      && (!updatePublicKey.isEmpty || selfRequirement != nil)
  }

  /// Installed by Tuck's Homebrew cask. Homebrew's own `tuck` cask (another
  /// app) uses the same Caskroom folder, so the install receipt must name
  /// Tuck's tap; a Homebrew too old to write receipts goes by the folder.
  static var installedWithHomebrew: Bool {
    ["/opt/homebrew/Caskroom/tuck", "/usr/local/Caskroom/tuck"].contains { room in
      guard FileManager.default.fileExists(atPath: room) else { return false }
      guard let receipt = FileManager.default.contents(atPath: room + "/.metadata/INSTALL_RECEIPT.json") else { return true }
      return caskReceiptIsTuck(receipt)
    }
  }

  /// The full name: Homebrew's own `tuck` cask is another app.
  static let brewCommand = "brew upgrade --cask twodxme/tap/tuck"

  /// When Tuck last asked GitHub, if ever.
  static var lastChecked: Date? {
    let t = UserDefaults.standard.double(forKey: lastCheckKey)
    return t > 0 ? Date(timeIntervalSince1970: t) : nil
  }

  /// Launched straight from a download, macOS runs a read-only copy from a
  /// randomized path; there's nothing there to replace.
  private static var isTranslocated: Bool { Bundle.main.bundlePath.contains("/AppTranslocation/") }

  // MARK: - checking

  /// Daily checks while `on`, scheduled by macOS around its own work (and
  /// power), so they cost no wakeups of Tuck's own.
  func scheduleChecks(_ on: Bool, then found: @escaping @MainActor (Release) -> Void) {
    scheduler?.invalidate()
    scheduler = nil
    // Tuck Dev never updates itself (its bundle ID isn't the release's).
    guard on, !AppVariant.isDev else { return }
    let s = NSBackgroundActivityScheduler(identifier: AppVariant.bundleID + ".updatecheck")
    s.repeats = true
    s.interval = 24 * 3600
    s.tolerance = 6 * 3600
    s.qualityOfService = .utility
    s.schedule { [weak self] completion in
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard let self else { completion(.finished); return }
          Task {
            if let r = await self.check() { found(r) }
            completion(.finished)
          }
        }
      }
    }
    scheduler = s
    // First check soon after turning it on (or launching) if a day has passed.
    let last = UserDefaults.standard.double(forKey: Self.lastCheckKey)
    if Date().timeIntervalSince1970 - last > 24 * 3600 {
      Task { if let r = await check() { found(r) } }
    }
  }

  /// Asks GitHub for the latest release. Returns it when it's newer.
  @discardableResult
  func check() async -> Release? {
    if case .installing = state { return nil }
    set(.checking)
    do {
      var request = URLRequest(url: Self.latestURL)
      request.httpMethod = "HEAD"
      let (_, response) = try await session.data(for: request)
      let http = response as? HTTPURLResponse
      if let code = http?.statusCode, code == 403 || code == 429 {
        throw UpdateError(L("GitHub is busy right now. Try again later."))
      }
      guard http?.statusCode == 200, let landed = http?.url, let version = versionFromReleasePage(landed) else {
        throw UpdateError(L("GitHub didn't describe a release Tuck can use."))
      }
      // Its signature is fetched, and required, when installing.
      let release = Tuck.release(version: version, signed: !Self.updatePublicKey.isEmpty)
      UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)
      log.info("latest release \(release.version, privacy: .public), running \(Self.currentVersion, privacy: .public)")
      // An install started while this asked: leave its state alone.
      if installing { return nil }
      if isNewer(release.version, than: Self.currentVersion) {
        available = release
        set(.available(release))
        return release
      }
      available = nil
      set(.upToDate(checked: Date()))
      return nil
    } catch {
      if !installing { set(.failed(L("Couldn't check: %@", error.localizedDescription))) }
      return nil
    }
  }

  // MARK: - installing

  /// Installs `release` in place and relaunches, or, when this copy can't
  /// verify a download (see the type's doc), opens it in the browser.
  func install(_ release: Release) {
    guard !installing else { return } // one at a time
    // Decided before downloading anything: a release this copy has no way
    // to verify (no signature, no certificate to match) is never unpacked.
    guard Self.canInstallInPlace, release.signatureURL != nil || Self.selfRequirement != nil, !AppVariant.isDev else {
      if Self.installedWithHomebrew {
        // Homebrew installed this copy: let it do the update, so its record stays right.
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.brewCommand, forType: .string)
        set(.note(L("Copied “%@”: paste it in Terminal to update.", Self.brewCommand)))
      } else {
        NSWorkspace.shared.open(release.zipURL)
      }
      return
    }
    installing = true
    set(.installing(release))
    Task {
      defer { installing = false }
      let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tuck-update-\(UUID().uuidString)")
      defer { try? FileManager.default.removeItem(at: dir) }
      do {
        let app = try await downloadAndVerify(release, into: dir)
        try replaceRunningApp(with: app)
        // Now, not in the defer: relaunching quits Tuck before that runs.
        try? FileManager.default.removeItem(at: dir)
        if !relaunch() {
          set(.note(L("Tuck %@ is installed. Quit Tuck and open it again to start using it.", release.version)))
        }
      } catch {
        log.error("update failed: \(error.localizedDescription, privacy: .public)")
        set(.failed(L("Couldn't install %@: %@", release.version, error.localizedDescription)))
      }
    }
  }

  private func downloadAndVerify(_ release: Release, into dir: URL) async throws -> URL {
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
    if requiresUpdateSignature(publicKey: Self.updatePublicKey), release.signatureURL == nil {
      throw UpdateError(L("The download isn't signed with Tuck's update key."))
    }
    if let sigURL = release.signatureURL {
      let (sigData, sigResponse) = try await session.data(from: sigURL)
      guard (sigResponse as? HTTPURLResponse)?.statusCode == 200,
            verifyUpdateSignature(zipData, signature: String(decoding: sigData, as: UTF8.self),
                                  publicKey: Self.updatePublicKey) else {
        throw UpdateError(L("The download isn't signed with Tuck's update key."))
      }
      signed = true
    }

    // 3. Unpacked with the same tool that packed it.
    try await run("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path])
    let app = dir.appendingPathComponent("Tuck.app")

    // 4. Really Tuck, really that version.
    let info = Bundle(url: app)?.infoDictionary
    guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else {
      throw UpdateError(L("The download isn't Tuck."))
    }
    guard info?["CFBundleShortVersionString"] as? String == release.version else {
      throw UpdateError(L("The download's version doesn't match the release."))
    }

    // 5. Its code signature intact, and, if this copy is signed with a
    //    certificate, signed with the same one.
    //    A strict check of every file: off the main thread too.
    let requirement = Requirement(value: Self.selfRequirement)
    let validity = await Task.detached(priority: .userInitiated) { Self.codeValidity(of: app, requirement) }.value
    guard let validity else { throw UpdateError(L("The download's signature is unreadable.")) }
    guard validity == errSecSuccess else {
      throw UpdateError(Self.selfRequirement == nil ? L("The download's code signature is broken.")
                                                    : L("The download isn't signed by Tuck's certificate."))
    }
    // Neither the update key nor a certificate vouched for it: don't install.
    guard signed || Self.selfRequirement != nil else {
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
  private struct Requirement: @unchecked Sendable { let value: SecRequirement? }

  /// The strict code signature check of every file in `app`, against
  /// `requirement` when there is one; nil if the signature is unreadable.
  nonisolated private static func codeValidity(of app: URL, _ requirement: Requirement) -> OSStatus? {
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return nil }
    let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
    return SecStaticCodeCheckValidity(code, flags, requirement.value)
  }

  /// Swaps the new app in where this one lives, in one step.
  private func replaceRunningApp(with app: URL) throws {
    let target = Bundle.main.bundleURL
    _ = try FileManager.default.replaceItemAt(target, withItemAt: app, backupItemName: nil, options: [])
    log.info("installed update at \(target.path, privacy: .public)")
  }

  /// Opens the new copy once this one has quit (one Tuck at a time). False,
  /// with Tuck still running, if the helper couldn't start: quitting then
  /// would leave nothing to open it again.
  private func relaunch() -> Bool {
    let pid = ProcessInfo.processInfo.processIdentifier
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"",
                   Bundle.main.bundlePath]
    do { try p.run() } catch {
      log.error("relaunch failed: \(error.localizedDescription, privacy: .public)")
      return false
    }
    NSApp.terminate(nil)
    return true
  }

  private func run(_ tool: String, _ args: [String]) async throws {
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

  private func set(_ s: State) {
    state = s
    onChange()
  }
}

struct UpdateError: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}
