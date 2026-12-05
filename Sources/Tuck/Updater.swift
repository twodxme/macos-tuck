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
  var notes: String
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

/// Reads GitHub's "latest release" answer. Nil unless it has Tuck.zip.
func parseRelease(_ data: Data) -> Release? {
  guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let tag = json["tag_name"] as? String,
        let page = (json["html_url"] as? String).flatMap(URL.init(string:)),
        let assets = json["assets"] as? [[String: Any]] else { return nil }
  func asset(_ name: String) -> URL? {
    assets.first { $0["name"] as? String == name }
      .flatMap { $0["browser_download_url"] as? String }
      .flatMap(URL.init(string:))
  }
  guard let zip = asset("Tuck.zip") else { return nil }
  let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
  return Release(version: version, pageURL: page, zipURL: zip, checksumURL: asset("Tuck.zip.sha256"),
                 notes: json["body"] as? String ?? "")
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
/// Installing in place is allowed only when the running Tuck is signed
/// with a certificate and the download is signed with the same one, so a
/// tampered release can't install itself. An ad-hoc signed Tuck (the
/// default until the release certificate is set up) has nothing stable to
/// compare against; it opens the download in the browser instead, where
/// macOS's usual first-launch check applies.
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
  /// Something to show in the menu: a newer version than this one.
  var available: Release? {
    switch state {
    case .available(let r), .installing(let r): return r
    default: return nil
    }
  }
  var onChange: () -> Void = {}

  static let latestURL = URL(string: "https://api.github.com/repos/twodxme/macos-tuck/releases/latest")!
  static let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
  private static let lastCheckKey = "lastUpdateCheck"

  private var scheduler: NSBackgroundActivityScheduler?

  /// No cookies, no cache, no stored credentials: each request stands alone.
  private let session: URLSession = {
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

  /// True when this copy can install updates by itself (see the type's doc).
  static var canInstallInPlace: Bool {
    selfRequirement != nil && Bundle.main.bundleURL.pathExtension == "app" && !isTranslocated
  }

  /// Installed by Homebrew's cask (it keeps a record in its Caskroom).
  static var installedWithHomebrew: Bool {
    ["/opt/homebrew/Caskroom/tuck", "/usr/local/Caskroom/tuck"].contains { FileManager.default.fileExists(atPath: $0) }
  }

  static let brewCommand = "brew upgrade --cask tuck"

  /// Launched straight from a download, macOS runs a read-only copy from a
  /// randomized path; there's nothing there to replace.
  private static var isTranslocated: Bool { Bundle.main.bundlePath.contains("/AppTranslocation/") }

  // MARK: - checking

  /// Daily checks while `on`, scheduled by macOS around its own work (and
  /// power), so they cost no wakeups of Tuck's own.
  func scheduleChecks(_ on: Bool, then found: @escaping @MainActor (Release) -> Void) {
    scheduler?.invalidate()
    scheduler = nil
    guard on else { return }
    let s = NSBackgroundActivityScheduler(identifier: "com.twodxme.tuck.updatecheck")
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
      request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
      let (data, response) = try await session.data(for: request)
      guard (response as? HTTPURLResponse)?.statusCode == 200, let release = parseRelease(data) else {
        throw UpdateError("GitHub didn't describe a release Tuck can use.")
      }
      UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)
      log.info("latest release \(release.version, privacy: .public), running \(Self.currentVersion, privacy: .public)")
      if isNewer(release.version, than: Self.currentVersion) {
        set(.available(release))
        return release
      }
      set(.upToDate(checked: Date()))
      return nil
    } catch {
      set(.failed("Couldn't check: \(error.localizedDescription)"))
      return nil
    }
  }

  // MARK: - installing

  /// Installs `release` in place and relaunches, or, when this copy can't
  /// verify a download (see the type's doc), opens it in the browser.
  func install(_ release: Release) {
    guard Self.canInstallInPlace else {
      if Self.installedWithHomebrew {
        // Homebrew installed this copy: let it do the update, so its record stays right.
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.brewCommand, forType: .string)
        set(.note("Copied \"\(Self.brewCommand)\": paste it in Terminal to update."))
      } else {
        NSWorkspace.shared.open(release.zipURL)
      }
      return
    }
    set(.installing(release))
    Task {
      do {
        let app = try await downloadAndVerify(release)
        try replaceRunningApp(with: app)
        relaunch()
      } catch {
        log.error("update failed: \(error.localizedDescription, privacy: .public)")
        set(.failed("Couldn't install \(release.version): \(error.localizedDescription)"))
      }
    }
  }

  private func downloadAndVerify(_ release: Release) async throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tuck-update-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

    // 1. The zip, and the checksum published beside it.
    guard let sumURL = release.checksumURL else { throw UpdateError("The release has no checksum.") }
    let (sumData, _) = try await session.data(from: sumURL)
    guard let expected = checksum(fromShasumLine: String(decoding: sumData, as: UTF8.self)) else {
      throw UpdateError("The release's checksum is unreadable.")
    }
    let (tmp, _) = try await session.download(from: release.zipURL)
    let zip = dir.appendingPathComponent("Tuck.zip")
    try FileManager.default.moveItem(at: tmp, to: zip)
    let digest = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
    guard digest == expected else { throw UpdateError("The download doesn't match its checksum.") }

    // 2. Unpacked with the same tool that packed it.
    try await run("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path])
    let app = dir.appendingPathComponent("Tuck.app")

    // 3. Really Tuck, really that version.
    let info = Bundle(url: app)?.infoDictionary
    guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else {
      throw UpdateError("The download isn't Tuck.")
    }
    guard info?["CFBundleShortVersionString"] as? String == release.version else {
      throw UpdateError("The download's version doesn't match the release.")
    }

    // 4. Intact, and signed with the same certificate as this copy.
    guard let requirement = Self.selfRequirement else { throw UpdateError("This copy can't verify updates.") }
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else {
      throw UpdateError("The download's signature is unreadable.")
    }
    let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
    guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
      throw UpdateError("The download isn't signed by Tuck's certificate.")
    }
    return app
  }

  /// Swaps the new app in where this one lives, in one step.
  private func replaceRunningApp(with app: URL) throws {
    let target = Bundle.main.bundleURL
    _ = try FileManager.default.replaceItemAt(target, withItemAt: app, backupItemName: nil, options: [])
    log.info("installed update at \(target.path, privacy: .public)")
  }

  /// Opens the new copy once this one has quit (one Tuck at a time).
  private func relaunch() {
    let pid = ProcessInfo.processInfo.processIdentifier
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"",
                   Bundle.main.bundlePath]
    try? p.run()
    NSApp.terminate(nil)
  }

  private func run(_ tool: String, _ args: [String]) async throws {
    try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
      let p = Process()
      p.executableURL = URL(fileURLWithPath: tool)
      p.arguments = args
      p.terminationHandler = { proc in
        proc.terminationStatus == 0 ? cont.resume() : cont.resume(throwing: UpdateError("Couldn't unpack the download."))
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
