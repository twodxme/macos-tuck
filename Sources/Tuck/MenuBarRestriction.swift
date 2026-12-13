import AppKit
import os

private let log = Logger(subsystem: AppVariant.bundleID, category: "restriction")

/// macOS 27's own way to take apps' icons off the menu bar: a visibility
/// restriction, held through MenuBarAgent (the one exam mode uses). Every
/// app not named keeps its icons off the bar until the restriction ends.
///
/// Why Tuck wants it: hiding icons by stretching the divider makes macOS 27
/// overflow them, and it then shows its own « button for them at the left
/// end of the icons, which on a display without a notch is right after the
/// front app's menu. Taken off the bar, nothing overflows and no « appears.
///
/// It's undocumented (MenuBarClient.framework, private), so everything is
/// looked up at run time: on a macOS without it, or one that changed it,
/// `isAvailable` is false and Tuck stretches the divider as before. macOS
/// ends the restriction the moment Tuck lets go of it, quits or crashes, so
/// icons can't be left hidden. No entitlement is needed.
///
/// macOS keeps or hides an app's icons together, not one by one; and of its
/// own items it can keep only those in `systemItems` (Focus, Now Playing,
/// the camera and microphone indicator and Live Activities leave the bar
/// while a restriction is held).
@MainActor
final class MenuBarRestriction {
  /// Every system item a restriction can keep: MenuBarClientCore's
  /// MBSystemItemIdentifier, an Int enum the configuration takes as numbers
  /// (as of macOS 27.2: 0 battery, 1 bluetooth, 2 clock, 3 displays,
  /// 4 keyboard, 5 volume, 6 wifi, 7 screenMirroring, 8 primaryBentoBox, the
  /// Control Center button). Passed as names instead, macOS keeps none of
  /// them, and other apps' icons go too.
  nonisolated static let systemItems: [NSNumber] = (0...8).map { NSNumber(value: $0) }

  private static let framework = "/System/Library/PrivateFrameworks/MenuBarClient.framework/Versions/A/MenuBarClient"
  private static let configInit = NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")
  private static let activate = NSSelectorFromString("activateWithConfiguration:completionHandler:")
  private static let invalidate = NSSelectorFromString("invalidate")

  /// The classes and methods are all there, on macOS 27 or later.
  static let isAvailable: Bool = {
    guard ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0)),
          dlopen(framework, RTLD_NOW) != nil,
          let config = NSClassFromString("MBAssessmentModeConfiguration") as? NSObject.Type,
          let assertion = NSClassFromString("MBAssessmentModeAssertion") as? NSObject.Type else { return false }
    return config.instancesRespond(to: configInit)
      && assertion.instancesRespond(to: activate) && assertion.instancesRespond(to: invalidate)
  }()

  private var assertion: NSObject?
  /// The apps the restriction held keeps on the bar; nil while none is held.
  private(set) var allowed: Set<String>?
  var isHeld: Bool { assertion != nil }

  /// macOS refused or dropped a restriction (Tuck goes back to the divider).
  var onFailure: () -> Void = {}

  /// Restrictions replaced but not yet ended: each ends once its successor
  /// is in place, so nothing flashes back in between.
  private var retiring: [NSObject] = []

  /// Keeps only `bundleIDs`' icons (and the system items) on the bar.
  /// `activated` runs once macOS has taken the rest off. Asking again with
  /// the same apps does nothing; with others, the old restriction ends only
  /// once the new one is in place.
  func hold(allowing bundleIDs: Set<String>, activated: @escaping @MainActor () -> Void = {}) {
    hold(bundleIDs, again: false, activated: activated)
  }

  private func hold(_ bundleIDs: Set<String>, again: Bool, activated: @escaping @MainActor () -> Void) {
    guard Self.isAvailable else { return }
    if bundleIDs == allowed, assertion != nil, !again { activated(); return }
    guard let configClass = NSClassFromString("MBAssessmentModeConfiguration") as? NSObject.Type,
          let assertionClass = NSClassFromString("MBAssessmentModeAssertion") as? NSObject.Type else { return }
    // alloc's object goes to init as a raw pointer: init takes it over and
    // returns its own (+1), which ARC then owns.
    typealias Init = @convention(c) (UnsafeMutableRawPointer, Selector, NSArray, NSArray) -> Unmanaged<AnyObject>?
    typealias Activate = @convention(c) (AnyObject, Selector, AnyObject, @escaping @Sendable @convention(block) (AnyObject?) -> Void) -> Void
    // macOS's own items to keep: those named in the set ("system:2"), or
    // every one it can keep when none are.
    let named = bundleIDs.compactMap(Concealment.systemItem(fromToken:))
    let system = named.isEmpty ? Self.systemItems : named.sorted().map { NSNumber(value: $0) }
    let apps = bundleIDs.filter { Concealment.systemItem(fromToken: $0) == nil }
    guard let initIMP = configClass.instanceMethod(for: Self.configInit),
          let activateIMP = assertionClass.instanceMethod(for: Self.activate),
          let blank = configClass.perform(NSSelectorFromString("alloc")),
          let config = unsafeBitCast(initIMP, to: Init.self)(blank.toOpaque(), Self.configInit, system as NSArray,
                                                              apps.sorted() as NSArray)?.takeRetainedValue() else { return }
    let new = assertionClass.init()
    if let old = assertion { retiring.append(old) }
    assertion = new
    allowed = bundleIDs
    let token = ObjectIdentifier(new)
    // Called on whatever queue macOS likes: hop to the main one.
    unsafeBitCast(activateIMP, to: Activate.self)(new, Self.activate, config) { reply in
      let error = (reply as? NSError).map { $0.localizedDescription }
      DispatchQueue.main.async {
        MainActor.assumeIsolated { [weak self] in
          guard let self, let new = self.assertion, ObjectIdentifier(new) == token else { return }
          // In place (or refused): what it replaced can go now.
          self.retiring.forEach(Self.end)
          self.retiring = []
          if let error {
            log.error("restriction refused: \(error, privacy: .public)")
            self.assertion = nil
            self.allowed = nil
            self.onFailure()
          } else {
            log.info("restriction held: \(bundleIDs.count, privacy: .public) apps shown")
            activated()
          }
        }
      }
    }
  }

  /// Every icon back on the bar.
  func release() {
    retiring.forEach(Self.end)
    retiring = []
    guard let a = assertion else { return }
    assertion = nil
    allowed = nil
    Self.end(a)
    log.info("restriction released")
  }

  /// Held, but macOS may have lost it (MenuBarAgent restarted): ask again,
  /// the new one first, as with any change.
  func renew() {
    guard let ids = allowed else { return }
    hold(ids, again: true, activated: {})
  }

  private static func end(_ a: NSObject) {
    if a.responds(to: invalidate) { a.perform(invalidate) }
  }
}

/// Which apps keep their icons on the bar, from where a scan found them.
/// Pure, for tests.
enum Concealment {
  /// Tuck's own bundle IDs (the release and the Dev build side by side):
  /// always shown, or one would hide the other's arrow.
  static let ownBundleIDs: Set<String> = ["com.twodxme.tuck", "com.twodxme.tuck.dev"]

  /// macOS's own items a restriction can keep, by the identifier their
  /// menu bar item carries ("com.apple.menuextra.clock"), as the numbers
  /// `MenuBarRestriction.systemItems` lists. Several spellings, since only
  /// some are confirmed; an item not recognized is always kept.
  static let systemItemNames: [(String, Int)] = [
    ("battery", 0), ("bluetooth", 1), ("clock", 2), ("screenmirroring", 7), ("airplay", 7), ("display", 3),
    ("textinput", 4), ("keyboard", 4), ("sound", 5), ("volume", 5), ("wifi", 6), ("airport", 6), ("controlcenter", 8),
  ]

  static func systemItem(forIdentifier id: String) -> Int? {
    let last = (id.split(separator: ".").last.map(String.init) ?? id).lowercased()
    return systemItemNames.first { last.contains($0.0) }?.1
  }

  /// A system item as an entry in a keep set, which otherwise holds bundle IDs.
  static func systemToken(_ n: Int) -> String { "system:\(n)" }
  static func systemItem(fromToken s: String) -> Int? {
    s.hasPrefix("system:") ? Int(s.dropFirst(7)) : nil
  }

  /// macOS's own items to keep while tucked away: all it can keep but
  /// those dragged left of `shownFrom` (the arrow), as keep-set entries;
  /// empty when none were, so every one is kept.
  static func systemKeep(_ items: [BarItem], shownFrom x: CGFloat) -> Set<String> {
    let tucked = Set(items.filter { $0.frame.minX < x - 2 }.compactMap { $0.systemID.flatMap(systemItem(forIdentifier:)) })
    guard !tucked.isEmpty else { return [] }
    let shown = Set(items.filter { $0.frame.minX >= x - 2 }.compactMap { $0.systemID.flatMap(systemItem(forIdentifier:)) })
    // One item number can stand for several icons: kept if any is shown.
    return Set((0...8).filter { !tucked.contains($0) || shown.contains($0) }.map(systemToken))
  }

  /// The app's name for a menu bar helper's process name: iStat Menus'
  /// icons belong to "iStat Menus Menubar", which people know as iStat Menus.
  static func appName(fromProcess name: String) -> String {
    for suffix in [" Menubar", " Menu Bar", " MenuBar", " Helper", " Agent", " Status"]
    where name.count > suffix.count && name.hasSuffix(suffix) {
      return String(name.dropLast(suffix.count))
    }
    return name
  }

  /// Apps with an icon at or right of `shownFrom` (the arrow's right edge
  /// while tucked away; the always-hidden divider's while open), plus Tuck.
  /// An app with icons on both sides stays: macOS keeps or hides an app
  /// whole, and hiding an icon someone chose to show would be worse.
  static func shownApps(_ items: [BarItem], shownFrom x: CGFloat) -> Set<String> {
    Set(items.filter { $0.frame.minX >= x - 2 }.compactMap(\.bundleID))
      .subtracting([menuBarAgent]).union(ownBundleIDs)
  }

  static let menuBarAgent = "com.apple.MenuBarAgent"

  /// The icons on the menu bar at `y` (Accessibility's top-left
  /// coordinates), and the rest: icons another display reports, whose
  /// positions say nothing about this bar's sections.
  static func split(_ items: [BarItem], barY y: CGFloat) -> (bar: [BarItem], elsewhere: [BarItem]) {
    let on = items.filter { abs($0.frame.minY - y) < 40 }
    return (on, items.filter { abs($0.frame.minY - y) >= 40 })
  }

  /// The room macOS's own items right of the arrow took before
  /// (`before`) that they no longer take (`after`, read while restricted:
  /// MenuBarAgent reports its items as they are). A restriction can't keep
  /// Focus, Now Playing and the like, so the arrow may move right by this
  /// much without anything else having gone. Matched by label and width.
  static func lostSystemWidth(before: [BarItem], after: [BarItem], shownFrom x: CGFloat, gap: CGFloat) -> CGFloat {
    func system(_ items: [BarItem], _ x: CGFloat) -> [BarItem] {
      items.filter { $0.bundleID == menuBarAgent && $0.frame.minX >= x - 2 }
    }
    var remaining = system(after, -.greatestFiniteMagnitude)
    var lost: CGFloat = 0
    for item in system(before, x) {
      if let i = remaining.firstIndex(where: { BarItem.steadyLabel($0.label) == BarItem.steadyLabel(item.label) && abs($0.frame.width - item.frame.width) < 2 }) {
        remaining.remove(at: i)
      } else {
        lost += item.frame.width + gap
      }
    }
    return lost
  }

  /// The space between neighboring icons right of `x`, as laid out (it
  /// follows the spacing setting).
  static func iconGap(_ items: [BarItem], shownFrom x: CGFloat) -> CGFloat {
    let sorted = items.filter { $0.frame.minX >= x - 2 }.sorted { $0.frame.minX < $1.frame.minX }
    let gaps = zip(sorted, sorted.dropFirst()).map { $1.frame.minX - $0.frame.maxX }.filter { $0 > 0 && $0 < 40 }.sorted()
    return gaps.isEmpty ? 8 : gaps[gaps.count / 2]
  }

  /// The shown apps (bundle IDs) whose icons, together, take the room the
  /// arrow moved by (`lost`): the ones macOS couldn't keep. One app, else
  /// two; empty if nothing fits. Only apps in `running`: one that quit
  /// took its icons with it, which is no fault of the restriction.
  static func suspects(_ items: [BarItem], shownFrom x: CGFloat, lost: CGFloat, running: Set<String>) -> [String] {
    let gap = iconGap(items, shownFrom: x)
    var widths: [String: CGFloat] = [:]
    for i in items where i.frame.minX >= x - 2 && i.bundleID != menuBarAgent {
      guard let id = i.bundleID, !ownBundleIDs.contains(id), running.contains(id) else { continue }
      widths[id, default: 0] += i.frame.width + gap
    }
    let tolerance = max(12, lost * 0.08)
    let one = widths.filter { abs($0.value - lost) <= tolerance }.map(\.key)
    if !one.isEmpty { return one.sorted() }
    let names = widths.keys.sorted()
    for (i, a) in names.enumerated() {
      for b in names.dropFirst(i + 1) where abs(widths[a]! + widths[b]! - lost) <= tolerance { return [a, b] }
    }
    return []
  }

  /// Apps whose icons sit on both sides of `x`: their hidden ones stay on
  /// the bar (for Settings to mention).
  static func splitApps(_ items: [BarItem], shownFrom x: CGFloat) -> Set<String> {
    let shown = Set(items.filter { $0.frame.minX >= x - 2 }.compactMap(\.bundleID))
    let hidden = Set(items.filter { $0.frame.minX < x - 2 }.compactMap(\.bundleID))
    return shown.intersection(hidden)
  }

  /// `known` updated by a scan: apps with an icon right of `x` join, apps
  /// with icons only left of it leave, apps not seen stay as they were.
  static func learn(_ items: [BarItem], shownFrom x: CGFloat, into known: Set<String>?) -> Set<String> {
    let shown = shownApps(items, shownFrom: x).subtracting(ownBundleIDs)
    let seen = Set(items.compactMap(\.bundleID))
    return (known ?? []).subtracting(seen).union(shown)
  }

  /// Whether `mode` hides anything: tucked away, or open with the
  /// always-hidden section in place left of the divider.
  static func hides(_ mode: Mode, hiddenSectionInPlace: Bool) -> Bool {
    mode == .collapsed || (mode == .open && hiddenSectionInPlace)
  }

  /// The apps to keep on the bar, or nil to hide with the divider (or not
  /// at all). `shown` is what scans learned for this mode; `scanned`,
  /// whether this session has scanned yet (the check compares with it).
  /// Blocked apps make it the divider, unless set to hide them anyway
  /// (`hideUnkeepable`), which applies while tucked away only.
  /// `clean`: the clean bar, every app's icons off (tucked away only).
  /// `extra`: apps shown on top while tucked away (the front app, icons
  /// shown for a while) and macOS's own items to keep (`systemKeep`).
  /// Whether the restriction may be used at all. Never while a camera or
  /// microphone is on: macOS's indicator for them would leave the bar too.
  static func mayConceal(hideWithMacOS: Bool, available: Bool, trusted: Bool, captureInUse: Bool, refused: Bool) -> Bool {
    hideWithMacOS && available && trusted && !captureInUse && !refused
  }

  static func keepSet(mayConceal: Bool, hides: Bool, scanned: Bool, shown: Set<String>?,
                      collapsed: Bool, hideUnkeepable: Bool, isBlocked: (Set<String>) -> Bool,
                      clean: Bool = false, extra: Set<String> = []) -> Set<String>? {
    guard mayConceal, hides else { return nil }
    if clean && collapsed { return ownBundleIDs }
    guard scanned, let shown else { return nil }
    guard !isBlocked(shown) || (collapsed && hideUnkeepable) else { return nil }
    return shown.union(ownBundleIDs).union(collapsed ? extra : [])
  }

  /// What a check under the restriction found.
  enum CheckOutcome: Equatable {
    /// The arrow stayed put (within what macOS's own items explain).
    case kept
    /// Shown icons went: block them and hide with the divider.
    case useDivider
    /// Shown icons went, but they're set to be hidden too while tucked
    /// away: block them and keep the restriction.
    case hideAnyway
  }

  /// The arrow moved `moved` points toward the edge; macOS's own items
  /// account for `allowance` of it. More than 8 beyond means shown icons
  /// were hidden.
  static func outcome(moved: CGFloat, allowance: CGFloat, collapsed: Bool, hideUnkeepable: Bool) -> CheckOutcome {
    guard moved > allowance + 8 else { return .kept }
    return collapsed && hideUnkeepable ? .hideAnyway : .useDivider
  }

  /// The apps the restriction couldn't keep, remembered with their versions
  /// (in the `restrictionBlocked` default), so an update gets another try.
  /// Either culprits found by width, or, when Tuck couldn't tell which, the
  /// whole set that was shown (the last four).
  struct BlockList: Equatable {
    /// Culprit bundle ID → version.
    var apps: [String: String] = [:]
    /// Sets blocked whole: bundle ID → version, for each app in the set.
    var sets: [[String: String]] = []
    /// The names to show in Settings.
    var names: [String] = []

    init() {}

    init(_ stored: [String: Any]?) {
      apps = stored?["apps"] as? [String: String] ?? [:]
      sets = stored?["sets"] as? [[String: String]] ?? []
      names = stored?["names"] as? [String] ?? []
    }

    var stored: [String: Any] { ["apps": apps, "sets": sets, "names": names] }

    /// Adds `ids` (Tuck itself never counts) at their current versions.
    mutating func block(_ ids: Set<String>, whole: Bool, names more: [String], version: (String) -> String) {
      let ids = ids.subtracting(ownBundleIDs)
      if whole {
        sets.append(Dictionary(uniqueKeysWithValues: ids.map { ($0, version($0)) }))
        sets = Array(sets.suffix(4))
      } else {
        for id in ids { apps[id] = version(id) }
      }
      names = Set(names).union(more).sorted()
    }

    /// Showing `set` would hide an app the restriction can't keep: a
    /// culprit among them, or exactly a set blocked whole, each at the
    /// version it was blocked at.
    func blocks(_ set: Set<String>, version: (String) -> String) -> Bool {
      let ids = set.subtracting(ownBundleIDs)
      if apps.contains(where: { id, v in ids.contains(id) && version(id) == v }) { return true }
      return sets.contains { versions in
        Set(versions.keys) == ids && ids.allSatisfy { versions[$0] == version($0) }
      }
    }
  }
}

extension RestrictionStatus {
  /// Settings offers Try Again.
  var offersRetry: Bool {
    switch self {
    case .blocked, .refused: true
    default: false
    }
  }

  /// The status from what Tuck knows; `blocked` is nil unless the shown
  /// apps are blocked, else the names to give.
  static func from(hideWithMacOS: Bool, available: Bool, trusted: Bool, captureInUse: Bool, refused: Bool = false,
                   blocked: [String]?, hideUnkeepable: Bool, concealed: Bool, scanned: Bool) -> RestrictionStatus {
    guard hideWithMacOS else { return .off }
    guard available else { return .unavailable }
    guard trusted else { return .needsAccess }
    if captureInUse { return .paused }
    if refused { return .refused }
    if let names = blocked { return hideUnkeepable ? .hidingAnyway(names) : .blocked(names) }
    if concealed { return .hiding }
    return scanned ? .ready : .learning
  }
}
