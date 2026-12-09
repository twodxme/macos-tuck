import AppKit
import os

private let log = Logger(subsystem: AppVariant.bundleID, category: "status")

/// What hiding with macOS's restriction is up to, for Settings.
enum RestrictionStatus: Equatable {
  case off, unavailable, needsAccess, paused, learning, hiding
  /// macOS couldn't keep these shown apps' icons (named when Tuck can tell
  /// which), so the divider hides instead.
  case blocked([String])
  /// As `blocked`, but set to hide those apps too while tucked away
  /// (`hideUnkeepable`): the restriction hides, and the divider only open.
  case hidingAnyway([String])
  /// Ready, but nothing to hide right now (open).
  case ready
}

/// Hiding with macOS 27's visibility restriction (`MenuBarRestriction`)
/// rather than the stretched divider, where it can.
///
/// The restriction names the apps to keep, so Tuck needs to know whose
/// icons are shown: scans (Accessibility) find the apps with an icon right
/// of the arrow (tucked away) or right of the always-hidden divider (open).
/// Every app seen shown is remembered until it's seen tucked, so an app
/// that launches later (at login, say) keeps its place. Scans made with no
/// restriction held are taken as they are. While one is held, hidden icons
/// report where they were when hidden, which still tells their side, so a
/// scan then follows icons dragged across before tucking away.
///
/// Each restricted mode is checked once macOS has applied it, against
/// Tuck's own arrow, whose frame is always current: the same icons are
/// right of it, so its distance from the display's right edge stays put,
/// give or take macOS's own items a restriction can't keep (measured from
/// MenuBarAgent, which reports its items as they are). Moved further, macOS
/// hid shown icons: an app it can't tell apart (iStat Menus before 7.5.1,
/// started by a launch agent, is one). Tuck then hides with the divider
/// while that app shows (or, when it can't tell which, while that set of
/// apps shows), remembered with versions so an update tries again. With
/// `hideUnkeepable` on, tucked away it hides with the restriction anyway,
/// that app included (no « button); open, the divider hides, so it shows.
///
/// Until a first scan, and whenever the restriction can't be used, the
/// divider stretches as before. Not used while a camera or microphone is on
/// (`CaptureWatch`): macOS's indicator for them would leave the bar too.
extension StatusController {
  private static let blockedKey = "restrictionBlocked"
  private static let shownKey = "restrictionShown"

  /// Every condition for using the restriction but knowing whose icons to keep.
  var mayConceal: Bool {
    settings.hideWithMacOS && MenuBarRestriction.isAvailable && TuckedScanner.isTrusted && !captureWatch.inUse
  }

  /// Whether `mode` hides anything: tucked away, or open with the
  /// always-hidden section in place.
  func hides(_ mode: Mode) -> Bool {
    mode == .collapsed || (mode == .open && hasHiddenSection && hiddenSectionLeftOfDivider)
  }

  /// The apps to keep on the bar in `mode`, or nil to hide with the divider
  /// (or not at all).
  func concealSet(for mode: Mode) -> Set<String>? {
    // A scan this session first: the checks compare with it.
    guard mayConceal, hides(mode), shownArrowInset != nil else { return nil }
    guard let set = mode == .collapsed ? shownApps : openShownApps,
          !isBlocked(set) || (mode == .collapsed && settings.hideUnkeepable) else { return nil }
    return set.union(Concealment.ownBundleIDs)
  }

  /// Holds or lets go of the restriction for the mode being set (`old` and
  /// whether it was concealed: the state before), ahead of its lengths.
  /// True when it hides this mode (dividers don't stretch). Coming from a
  /// stretched divider, it takes the icons off first and only then sets the
  /// mode again to let the divider go, so nothing shows in between.
  func applyConcealment(for mode: Mode, from old: Mode, wasConcealed: Bool) -> Bool {
    watchCapture(settings.hideWithMacOS && MenuBarRestriction.isAvailable)
    guard let set = concealSet(for: mode) else {
      restriction.release()
      watchMenuBarAgent(false)
      return false
    }
    watchMenuBarAgent(true)
    let check: @MainActor () -> Void = { [weak self] in self?.scheduleCheck() }
    if restriction.isHeld, restriction.allowed == set {
      if !wasConcealed || old != mode { check() }
      return true
    }
    if hides(old), !wasConcealed {
      // The divider hides right now: keep it until macOS has taken over.
      restriction.hold(allowing: set) { [weak self] in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
          guard let self, self.mode == mode, self.restriction.allowed == set else { return }
          self.setMode(mode)
        }
      }
      return false
    }
    restriction.hold(allowing: set, activated: check)
    return true
  }

  /// After a mode change: learn whose icons are shown, unless a restriction
  /// is held (its check scans instead).
  func scheduleShownAppsScan() {
    guard settings.hideWithMacOS, MenuBarRestriction.isAvailable, TuckedScanner.isTrusted, !restriction.isHeld else { return }
    restrictionScan?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.scanShownApps() }
    restrictionScan = work
    // Revealed icons take a moment to report where they are.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
  }

  /// Once macOS has applied a restriction (plus a moment for the bar to
  /// lay out), check it and follow icons dragged across.
  private func scheduleCheck() {
    restrictionScan?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.checkConcealment() }
    restrictionScan = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
  }

  /// Where the arrow is, for measuring: its right edge, the bar's height in
  /// Accessibility's coordinates, and its distance from the display's right
  /// edge. Nil until the bar has placed it.
  private var arrowPlace: (maxX: CGFloat, barY: CGFloat, inset: CGFloat)? {
    guard let window = arrow.button?.window, let screen = window.screen,
          TuckLogic.isPlaced(window.frame, screens: NSScreen.screens.map(\.frame)) else { return nil }
    let top = NSScreen.screens.first?.frame.maxY ?? 0
    return (window.frame.maxX, top - window.frame.maxY, screen.frame.maxX - window.frame.maxX)
  }

  private func scanShownApps() {
    restrictionScan = nil
    guard !restriction.isHeld else { return }
    guard let place = arrowPlace else { scheduleShownAppsScan(); return }
    let hiddenMaxX = hasHiddenSection ? hiddenDivider?.button?.window?.frame.maxX : nil
    let scannedIn = mode
    TuckedScanner.scan { [weak self] found in
      guard let self, self.mode == scannedIn, !self.restriction.isHeld else { return }
      // Only this bar's icons can be placed in a section; any another
      // display reports are kept, never hidden on a guess.
      let (items, elsewhere) = Concealment.split(found.map(\.item), barY: place.barY)
      let kept = Set(elsewhere.compactMap(\.bundleID)).subtracting([Concealment.menuBarAgent])
      let before = (self.shownApps, self.openShownApps)
      self.shownApps = Self.learn(items, shownFrom: place.maxX, into: self.shownApps).union(kept)
      if let h = hiddenMaxX { self.openShownApps = Self.learn(items, shownFrom: h, into: self.openShownApps).union(kept) }
      self.saveShownApps()
      self.shownArrowInset = place.inset
      self.arrowScanMaxX = place.maxX
      self.shownScan = items
      self.splitApps = Concealment.splitApps(items, shownFrom: place.maxX)
      if before.0 != self.shownApps || before.1 != self.openShownApps { self.onStateChange() }
      // Hiding with the divider until now: over to the restriction.
      if self.hides(self.mode), self.concealSet(for: self.mode) != nil { self.setMode(self.mode) }
    }
  }

  /// `known` updated by a scan: apps with an icon right of `x` join, apps
  /// with icons only left of it leave, apps not seen stay as they were.
  private static func learn(_ items: [BarItem], shownFrom x: CGFloat, into known: Set<String>?) -> Set<String> {
    let shown = Concealment.shownApps(items, shownFrom: x).subtracting(Concealment.ownBundleIDs)
    let seen = Set(items.compactMap(\.bundleID))
    return (known ?? []).subtracting(seen).union(shown)
  }

  /// Under the restriction, once macOS has applied it: the arrow should be
  /// as far from the display's edge as when the shown apps were scanned.
  /// Closer, beyond what macOS's own unkeepable items explain, shown icons
  /// were hidden: back to the divider for them. Otherwise, follow icons
  /// dragged across since the last scan.
  private func checkConcealment() {
    restrictionScan = nil
    guard concealed, restriction.isHeld, let set = restriction.allowed, let place = arrowPlace else { return }
    let checkedIn = mode
    TuckedScanner.scan { [weak self] found in
      guard let self, self.concealed, self.mode == checkedIn, self.restriction.allowed == set,
            let now = self.arrowPlace else { return }
      let items = Concealment.split(found.map(\.item), barY: now.barY).bar
      if let expected = self.shownArrowInset, let x = self.arrowScanMaxX {
        let gap = Concealment.iconGap(self.shownScan, shownFrom: x)
        let allowance = Concealment.lostSystemWidth(before: self.shownScan, after: items, shownFrom: x, gap: gap)
        let moved = expected - now.inset
        if moved > allowance + 8 {
          let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
          let suspects = Concealment.suspects(self.shownScan, shownFrom: x, lost: moved - allowance, running: running)
          self.blockedNames = suspects.map { id in self.shownScan.first { $0.bundleID == id }?.app ?? id }
          self.block(suspects.isEmpty ? set : Set(suspects), whole: suspects.isEmpty)
          guard checkedIn == .collapsed, self.settings.hideUnkeepable else {
            log.info("restriction hid shown icons (arrow moved \(Int(moved), privacy: .public)): using the divider")
            self.setMode(self.mode)
            return
          }
          // Set to hide them too while tucked away: keep the restriction.
          log.info("restriction hid shown icons (arrow moved \(Int(moved), privacy: .public)): hiding them anyway, as set")
          self.onStateChange()
        }
      }
      // Hidden icons report where they were when hidden: still the right
      // side, so an icon dragged across before tucking away is followed.
      let boundary = checkedIn == .collapsed ? place.maxX : (self.hiddenDivider?.button?.window?.frame.maxX ?? place.maxX)
      let learned = Self.learn(items, shownFrom: boundary, into: checkedIn == .collapsed ? self.shownApps : self.openShownApps)
      if checkedIn == .collapsed { self.shownApps = learned } else { self.openShownApps = learned }
      self.saveShownApps()
      if let next = self.concealSet(for: checkedIn), next != set {
        log.info("following icons moved across")
        self.restriction.hold(allowing: next)
      }
    }
  }

  // MARK: - remembered state

  /// Remembers that the restriction can't keep `apps` (the culprits, or
  /// with `whole` the full set shown), with each one's version: an update
  /// changes it, and Tuck tries again. Added to what's already remembered.
  private func block(_ apps: Set<String>, whole: Bool) {
    var stored = UserDefaults.standard.dictionary(forKey: Self.blockedKey) ?? [:]
    let ids = apps.subtracting(Concealment.ownBundleIDs)
    if whole {
      var sets = stored["sets"] as? [[String: String]] ?? []
      sets.append(Dictionary(uniqueKeysWithValues: ids.map { ($0, Self.version(of: $0)) }))
      stored["sets"] = Array(sets.suffix(4))
    } else {
      var culprits = stored["apps"] as? [String: String] ?? [:]
      for id in ids { culprits[id] = Self.version(of: id) }
      stored["apps"] = culprits
    }
    var names = Set(stored["names"] as? [String] ?? [])
    names.formUnion(blockedNames)
    stored["names"] = names.sorted()
    UserDefaults.standard.set(stored, forKey: Self.blockedKey)
  }

  /// Showing `set` would hide an app the restriction can't keep: a culprit
  /// among them, or exactly a set blocked whole, at the same versions.
  private func isBlocked(_ set: Set<String>) -> Bool {
    guard let stored = UserDefaults.standard.dictionary(forKey: Self.blockedKey) else { return false }
    let apps = set.subtracting(Concealment.ownBundleIDs)
    let culprits = stored["apps"] as? [String: String] ?? [:]
    if culprits.contains(where: { id, version in apps.contains(id) && Self.version(of: id) == version }) { return true }
    let sets = stored["sets"] as? [[String: String]] ?? []
    return sets.contains { versions in
      Set(versions.keys) == apps && apps.allSatisfy { versions[$0] == Self.version(of: $0) }
    }
  }

  /// The names saved with the blocks, after a relaunch.
  private var storedBlockedNames: [String] {
    UserDefaults.standard.dictionary(forKey: Self.blockedKey)?["names"] as? [String] ?? []
  }

  /// Settings' Try Again: forget the blocks and hide that way again.
  func retryRestriction() {
    UserDefaults.standard.removeObject(forKey: Self.blockedKey)
    blockedNames = []
    setMode(mode)
  }

  private static func version(of bundleID: String) -> String {
    guard let url = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.bundleURL,
          let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")) else { return "?" }
    return "\(info["CFBundleShortVersionString"] ?? "?") (\(info["CFBundleVersion"] ?? "?"))"
  }

  /// The apps seen shown while tucked away, kept across launches (the
  /// always-hidden section's are relearned at each open).
  func loadShownApps() {
    if let saved = UserDefaults.standard.stringArray(forKey: Self.shownKey) { shownApps = Set(saved) }
  }

  private func saveShownApps() {
    guard let shown = shownApps else { return }
    UserDefaults.standard.set(shown.sorted(), forKey: Self.shownKey)
  }

  // MARK: - status

  var restrictionStatus: RestrictionStatus {
    guard settings.hideWithMacOS else { return .off }
    guard MenuBarRestriction.isAvailable else { return .unavailable }
    guard TuckedScanner.isTrusted else { return .needsAccess }
    if captureWatch.inUse { return .paused }
    if let set = shownApps, isBlocked(set) {
      let names = (blockedNames.isEmpty ? storedBlockedNames : blockedNames).map(Concealment.appName(fromProcess:))
      return settings.hideUnkeepable ? .hidingAnyway(names) : .blocked(names)
    }
    if concealed { return .hiding }
    return shownApps == nil ? .learning : .ready
  }

  /// One line for Copy Diagnostics.
  var restrictionSummary: String {
    var parts: [String]
    switch restrictionStatus {
    case .off: return "off"
    case .unavailable: return "unavailable"
    case .needsAccess: return "needs Accessibility"
    case .paused: return "paused (camera or microphone on)"
    case .learning: parts = ["not scanned yet"]
    case .ready: parts = ["ready"]
    case .hiding: parts = ["hiding"]
    case .blocked(let names): parts = ["blocked by \(names.isEmpty ? "an app" : "\(names.count) app(s)")"]
    case .hidingAnyway(let names): parts = ["hiding \(names.isEmpty ? "an app" : "\(names.count) app(s)") it can't keep, as set"]
    }
    if let n = restriction.allowed?.count { parts.append("\(n) apps shown") }
    if !splitApps.isEmpty { parts.append("\(splitApps.count) apps on both sides") }
    return parts.joined(separator: ", ")
  }

  // MARK: - watching

  /// A camera or microphone came on or went off.
  private func watchCapture(_ on: Bool) {
    if on { captureWatch.start() } else { captureWatch.stop() }
  }

  func captureChanged(_ inUse: Bool) {
    log.info("camera or microphone \(inUse ? "on" : "off", privacy: .public)")
    if hides(mode) { setMode(mode) } else { onStateChange() }
  }

  /// macOS refused the restriction: back to the divider.
  func restrictionFailed() {
    if concealed { setMode(mode) } else { onStateChange() }
  }

  /// MenuBarAgent restarting drops the restriction with it: ask again.
  private func watchMenuBarAgent(_ on: Bool) {
    if on, agentWatch == nil {
      menuBarAgentPID = Self.currentMenuBarAgentPID()
      agentWatch = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
        DispatchQueue.main.async {
          MainActor.assumeIsolated {
            // Only a new, real process counts: the lookup can come back
            // empty for a moment while MenuBarAgent runs on.
            guard let self, self.restriction.isHeld, let pid = Self.currentMenuBarAgentPID(),
                  pid != self.menuBarAgentPID else { return }
            let first = self.menuBarAgentPID == nil
            self.menuBarAgentPID = pid
            guard !first else { return }
            log.info("MenuBarAgent restarted")
            self.restriction.renew()
          }
        }
      }
    } else if !on, let w = agentWatch {
      w.invalidate()
      agentWatch = nil
    }
  }

  private static func currentMenuBarAgentPID() -> pid_t? {
    NSRunningApplication.runningApplications(withBundleIdentifier: Concealment.menuBarAgent).first?.processIdentifier
  }
}
