import AppKit
import os

private let log = Logger(subsystem: AppVariant.bundleID, category: "status")

/// What hiding with macOS's restriction is up to, for Settings.
enum RestrictionStatus: Equatable {
  case off, unavailable, needsAccess, paused, learning, hiding
  /// macOS turned the restriction down: the divider hides until Try Again
  /// or the next time Tuck is opened or tucked away by hand.
  case refused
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
      && !restrictionRefused
  }

  /// Whether `mode` hides anything: tucked away, or open with the
  /// always-hidden section in place.
  func hides(_ mode: Mode) -> Bool {
    Concealment.hides(mode, hiddenSectionInPlace: hasHiddenSection && hiddenSectionLeftOfDivider)
  }

  /// The apps to keep on the bar in `mode`, or nil to hide with the divider
  /// (or not at all).
  func concealSet(for mode: Mode) -> Set<String>? {
    Concealment.keepSet(mayConceal: mayConceal, hides: hides(mode), scanned: shownArrowInset != nil,
                        shown: mode == .collapsed ? shownApps : openShownApps,
                        collapsed: mode == .collapsed, hideUnkeepable: settings.hideUnkeepable,
                        isBlocked: isBlocked, clean: cleanBar, extra: extraShown)
  }

  /// Shown on top while tucked away: apps brought out for a while, the
  /// front app's icons, and which of macOS's own items to keep.
  var extraShown: Set<String> {
    let now = Date()
    var extra = Set(shownForAWhile.filter { $0.value > now }.keys)
    if settings.showFrontAppIcons, let front = frontApp { extra.insert(front) }
    if settings.hideTuckedSystemItems { extra.formUnion(systemKeep) }
    return extra
  }

  /// What's shown on top changed: hold the restriction again if it hides
  /// the tucked-away bar now (no need to set the whole mode again).
  func refreshConcealment() {
    guard mode == .collapsed, concealed, restriction.isHeld, let set = concealSet(for: .collapsed),
          set != restriction.allowed else { return }
    restriction.hold(allowing: set)
  }

  // MARK: - clean bar, front app, shown for a while

  /// Every app's icons off the bar (tucked away), or back. Needs macOS's
  /// restriction; without it, this just tucks away.
  func toggleCleanBar() {
    if cleanBar { cleanBar = false; setMode(.collapsed); onStateChange(); return }
    if expanded { collapse() }
    cleanBar = mode == .collapsed
    setMode(mode)
    onStateChange()
  }

  /// The clean bar can hide every icon right now.
  var cleanBarWorks: Bool { mayConceal }

  /// Presenting: when the screen starts being mirrored, the clean bar comes
  /// on by itself, once; when mirroring ends, it goes off again if Tuck
  /// turned it on. Turning it off by hand meanwhile is left alone.
  func checkMirroring() {
    let now = Self.isMirroring
    guard now != mirroring else { return }
    mirroring = now
    if now {
      guard settings.cleanBarWhenMirroring, !cleanBar, cleanBarWorks else { return }
      log.info("screen mirrored: clean bar on")
      toggleCleanBar()
      cleanBarForMirroring = cleanBar
    } else if cleanBarForMirroring {
      cleanBarForMirroring = false
      log.info("mirroring ended: clean bar off")
      if cleanBar { toggleCleanBar() }
    }
  }

  /// Some display is mirrored (to a projector, a TV, AirPlay).
  static var isMirroring: Bool {
    var count: UInt32 = 0
    guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return false }
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return false }
    return ids.prefix(Int(count)).contains { CGDisplayIsInMirrorSet($0) != 0 }
  }

  func watchFrontAppIcons(_ on: Bool) {
    if on, frontAppObserver == nil {
      frontApp = Self.frontBundleID()
      frontAppObserver = NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated {
          guard let self else { return }
          self.frontApp = Self.frontBundleID()
          self.refreshConcealment()
        }
      }
    } else if !on {
      if let o = frontAppObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
      frontAppObserver = nil
      frontApp = nil
    }
  }

  private static func frontBundleID() -> String? {
    guard let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
          !Concealment.ownBundleIDs.contains(id) else { return nil }
    return id
  }

  /// Brings a tucked icon out for `settings.showForMinutes`, then tucks it
  /// away again. With the restriction its app is simply shown on top while
  /// tucked away; without, the icon is moved out and back.
  func showForAWhile(_ item: BarItem) {
    let until = Date().addingTimeInterval(TimeInterval(settings.showForMinutes * 60))
    if mayConceal, let id = item.bundleID {
      shownForAWhile[id] = until
      scheduleShownForAWhile()
      if expanded { collapse() } else { refreshConcealment() }
      onStateChange()
      return
    }
    untuck(item)
    let key = item.key
    DispatchQueue.main.asyncAfter(deadline: .now() + until.timeIntervalSinceNow) { [weak self] in
      self?.tuck([key])
    }
  }

  private func scheduleShownForAWhile() {
    shownForAWhileTimer?.invalidate()
    guard let next = shownForAWhile.values.min() else { shownForAWhileTimer = nil; return }
    let t = Timer(fire: next.addingTimeInterval(0.5), interval: 0, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        let now = Date()
        self.shownForAWhile = self.shownForAWhile.filter { $0.value > now }
        self.scheduleShownForAWhile()
        self.refreshConcealment()
        self.onStateChange()
      }
    }
    t.tolerance = 5
    RunLoop.main.add(t, forMode: .common)
    shownForAWhileTimer = t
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
    shownScanRetries = 0
    queueShownAppsScan()
  }

  private func queueShownAppsScan() {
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
    guard let place = arrowPlace else {
      // The bar hasn't placed the arrow yet: a few more tries (5 s), not
      // forever (no display, say). The next mode or screen change asks again.
      guard shownScanRetries < 10 else { log.info("shown apps scan: no arrow on screen, waiting"); return }
      shownScanRetries += 1
      queueShownAppsScan()
      return
    }
    shownScanRetries = 0
    let hiddenMaxX = hasHiddenSection ? hiddenDivider?.button?.window?.frame.maxX : nil
    let scannedIn = mode
    TuckedScanner.scan { [weak self] found in
      guard let self, self.mode == scannedIn, !self.restriction.isHeld else { return }
      // Only this bar's icons can be placed in a section; any another
      // display reports are kept, never hidden on a guess.
      let (items, elsewhere) = Concealment.split(found.map(\.item), barY: place.barY)
      let kept = Set(elsewhere.compactMap(\.bundleID)).subtracting([Concealment.menuBarAgent])
      let before = (self.shownApps, self.openShownApps)
      self.shownApps = Concealment.learn(items, shownFrom: place.maxX, into: self.shownApps).union(kept)
      if let h = hiddenMaxX { self.openShownApps = Concealment.learn(items, shownFrom: h, into: self.openShownApps).union(kept) }
      self.saveShownApps()
      self.shownArrowInset = place.inset
      self.arrowScanMaxX = place.maxX
      self.shownScan = items
      self.splitApps = Concealment.splitApps(items, shownFrom: place.maxX)
      // macOS reports its own items as they are, so a hidden one goes
      // missing while a restriction is held: learned only here, without.
      self.systemKeep = Concealment.systemKeep(items, shownFrom: place.maxX)
      if before.0 != self.shownApps || before.1 != self.openShownApps { self.onStateChange() }
      // Hiding with the divider until now: over to the restriction.
      if self.hides(self.mode), self.concealSet(for: self.mode) != nil { self.setMode(self.mode) }
    }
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
      // The clean bar hides shown icons on purpose: nothing to check.
      if self.cleanBar { return }
      if let expected = self.shownArrowInset, let x = self.arrowScanMaxX {
        let gap = Concealment.iconGap(self.shownScan, shownFrom: x)
        let allowance = Concealment.lostSystemWidth(before: self.shownScan, after: items, shownFrom: x, gap: gap)
        let moved = expected - now.inset
        let outcome = Concealment.outcome(moved: moved, allowance: allowance, collapsed: checkedIn == .collapsed,
                                          hideUnkeepable: self.settings.hideUnkeepable)
        if outcome != .kept {
          let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
          let suspects = Concealment.suspects(self.shownScan, shownFrom: x, lost: moved - allowance, running: running)
          self.blockedNames = suspects.map { id in self.shownScan.first { $0.bundleID == id }?.app ?? id }
          self.block(suspects.isEmpty ? set : Set(suspects), whole: suspects.isEmpty)
          guard outcome == .hideAnyway else {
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
      let learned = Concealment.learn(items, shownFrom: boundary, into: checkedIn == .collapsed ? self.shownApps : self.openShownApps)
      if checkedIn == .collapsed { self.shownApps = learned } else { self.openShownApps = learned }
      self.saveShownApps()
      if let next = self.concealSet(for: checkedIn), next != set {
        log.info("following icons moved across")
        self.restriction.hold(allowing: next)
      }
    }
  }

  // MARK: - remembered state

  /// The remembered blocks, read from defaults once and kept in memory:
  /// they're asked about at every mode change.
  private var blockList: Concealment.BlockList {
    get {
      if let cached = RestrictionCache.blockList { return cached }
      let list = Concealment.BlockList(UserDefaults.standard.dictionary(forKey: Self.blockedKey))
      RestrictionCache.blockList = list
      return list
    }
    set {
      RestrictionCache.blockList = newValue
      UserDefaults.standard.set(newValue.stored, forKey: Self.blockedKey)
    }
  }

  /// Remembers that the restriction can't keep `apps` (the culprits, or
  /// with `whole` the full set shown), with each one's version: an update
  /// changes it, and Tuck tries again. Added to what's already remembered.
  private func block(_ apps: Set<String>, whole: Bool) {
    blockList.block(apps, whole: whole, names: blockedNames, version: Self.version)
  }

  /// Showing `set` would hide an app the restriction can't keep.
  private func isBlocked(_ set: Set<String>) -> Bool {
    let list = blockList
    return (!list.apps.isEmpty || !list.sets.isEmpty) && list.blocks(set, version: Self.version)
  }

  /// Settings' Try Again: forget the blocks and hide that way again.
  func retryRestriction() {
    restrictionRefused = false
    UserDefaults.standard.removeObject(forKey: Self.blockedKey)
    RestrictionCache.blockList = nil
    blockedNames = []
    setMode(mode)
  }

  /// An app's version as it runs, read from its Info.plist once per
  /// process: an update means a new process, so a new read.
  private static func version(of bundleID: String) -> String {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
          let url = app.bundleURL else { return "?" }
    if let cached = RestrictionCache.versions[bundleID], cached.pid == app.processIdentifier { return cached.version }
    guard let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")) else { return "?" }
    let version = "\(info["CFBundleShortVersionString"] ?? "?") (\(info["CFBundleVersion"] ?? "?"))"
    RestrictionCache.versions[bundleID] = (app.processIdentifier, version)
    return version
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
    var blocked: [String]?
    if settings.hideWithMacOS, let set = shownApps, isBlocked(set) {
      blocked = (blockedNames.isEmpty ? blockList.names : blockedNames).map(Concealment.appName(fromProcess:))
    }
    return .from(hideWithMacOS: settings.hideWithMacOS, available: MenuBarRestriction.isAvailable,
                 trusted: TuckedScanner.isTrusted, captureInUse: captureWatch.inUse,
                 refused: restrictionRefused, blocked: blocked,
                 hideUnkeepable: settings.hideUnkeepable, concealed: concealed, scanned: shownApps != nil)
  }

  /// One line for Copy Diagnostics.
  var restrictionSummary: String {
    var parts: [String]
    switch restrictionStatus {
    case .off: return "off"
    case .unavailable: return "unavailable"
    case .needsAccess: return "needs Accessibility"
    case .refused: return "refused by macOS"
    case .paused: return "paused (camera or microphone on)"
    case .learning: parts = ["not scanned yet"]
    case .ready: parts = ["ready"]
    case .hiding: parts = ["hiding"]
    case .blocked(let names): parts = ["blocked by \(names.isEmpty ? "an app" : "\(names.count) app(s)")"]
    case .hidingAnyway(let names): parts = ["hiding \(names.isEmpty ? "an app" : "\(names.count) app(s)") it can't keep, as set"]
    }
    if let allowed = restriction.allowed {
      let system = allowed.filter { Concealment.systemItem(fromToken: $0) != nil }.count
      parts.append("\(allowed.count - system) apps shown")
      if system > 0 { parts.append("\(9 - system) of macOS's items hidden") }
    }
    if cleanBar { parts.append("clean bar") }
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

  /// macOS refused the restriction: back to the divider, and no asking
  /// again on every mode change (it would refuse again, in a loop, with
  /// nothing hidden meanwhile). Asked again on Try Again, or when someone
  /// opens or tucks away by hand.
  func restrictionFailed() {
    restrictionRefused = true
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

/// What the restriction's checks would otherwise read from disk at every
/// mode change.
@MainActor private enum RestrictionCache {
  static var blockList: Concealment.BlockList?
  static var versions: [String: (pid: pid_t, version: String)] = [:]
}
