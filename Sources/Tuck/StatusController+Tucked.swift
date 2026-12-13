import AppKit
import os

private let log = Logger(subsystem: AppVariant.bundleID, category: "status")

/// Tracking tucked icons (opt-in, Accessibility): scans, quick open, untuck,
/// per-icon shortcuts, and peeking for new icons when menu bar apps launch.
extension StatusController {
  // MARK: - tracking tucked icons (opt-in, Accessibility)

  /// Scan once the bar has settled after opening. Hidden icons only exist
  /// for Accessibility while on screen, so this never runs while collapsed.
  var canScan: Bool { settings.trackTucked && TuckedScanner.isTrusted }

  func scheduleScan() {
    scanTimer?.invalidate(); scanTimer = nil
    guard canScan, expanded else { return }
    scanTimer = timer(0.45, tolerance: 0.1) { $0.scan() }
  }

  private func scan(then: (() -> Void)? = nil) {
    guard canScan, expanded,
          let dividerFrame = divider.button?.window?.frame else { then?(); return }
    let dividerX = dividerFrame.minX
    let hiddenX = hiddenDivider?.button?.window?.frame.minX
    let includeHidden = mode == .all
    let notch = notchRect()
    TuckedScanner.scan { [weak self] found in
      guard let self, self.expanded else { then?(); return }
      let items = found.map(\.item)
      self.lastFound = found
      self.onScanned(items)
      self.rememberOwners(items)
      self.hiddenByNotch = itemsUnderNotch(items, notch: notch)
      let tuckedSet = tuckedItems(items, dividerMinX: dividerX, hiddenDividerMinX: includeHidden ? nil : hiddenX)
      self.setTucked(tuckedSet.compactMap { t in found.first { $0.item == t } })
      then?()
    }
  }

  func setTucked(_ list: [TuckedScanner.Found]) {
    let changed = list.map(\.item) != tucked.map(\.item)
    tucked = list
    guard changed else { return }
    refresh()
    onTuckedChange(list.map(\.item))
    onStateChange()
  }

  /// The notch on the menu bar's display, in Accessibility's top-left
  /// coordinates; nil without one.
  private func notchRect() -> CGRect? {
    guard let screen = menuBarScreen, screen.safeAreaInsets.top > 0,
          let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
          let top = NSScreen.screens.first?.frame.maxY else { return nil }
    let minX = screen.frame.minX + left.width, maxX = screen.frame.maxX - right.width
    guard maxX > minX else { return nil }
    return CGRect(x: minX, y: top - screen.frame.maxY, width: maxX - minX, height: Self.barHeight(screen))
  }

  /// Icons shown right of the arrow at the last scan.
  var shownItems: [BarItem] {
    guard let arrowFrame = arrow.button?.window?.frame else { return [] }
    // Horizontal positions read the same in both coordinate systems.
    return lastFound.map(\.item).filter { $0.frame.minX >= arrowFrame.maxX - 2 }
  }

  /// Open, wait for the bar to settle, scan, then hand over the fresh list.
  func withFreshScan(_ body: @escaping ([TuckedScanner.Found]) -> Void) {
    guard canScan else { body([]); return }
    if expanded {
      scan { [weak self] in body(self?.tucked ?? []) }
      return
    }
    expand(); scanTimer?.invalidate(); scanTimer = nil
    whenSettled { [weak self] in
      guard let self else { return }
      self.scan { body(self.tucked) }
    }
  }

  /// Calls back once the divider's frame has stopped changing: the bar has
  /// relaid out after a length change or an icon move. At least `least`
  /// (revealed icons take 0.3 s to report positions), at most 0.8 s.
  func whenSettled(atLeast least: TimeInterval = 0.3, _ body: @escaping () -> Void) {
    let start = Date()
    var last = divider.button?.window?.frame
    var steady = 0
    func check() {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
        guard let self else { return }
        let now = self.divider.button?.window?.frame
        steady = now == last ? steady + 1 : 0
        last = now
        let elapsed = Date().timeIntervalSince(start)
        if (elapsed >= least && steady >= 2) || elapsed >= 0.8 { body() } else { check() }
      }
    }
    check()
  }

  /// Quick open: a menu of tucked icons under the arrow. Type to jump to
  /// one (menus do type-select natively), Return opens its own menu.
  /// Dismissed without a choice, Tuck tucks away again if it was before.
  func quickOpen() {
    guard settings.trackTucked else { onOpenSettings(.tucked); return }
    guard TuckedScanner.isTrusted else { TuckedScanner.requestTrust(); return }
    let wasCollapsed = !expanded
    withFreshScan { [weak self] list in
      guard let self, let button = self.arrow.button else { return }
      let menu = NSMenu(title: L("Tucked icons"))
      if list.isEmpty {
        menu.addItem(withTitle: L("No tucked icons"), action: nil, keyEquivalent: "")
      }
      for f in list {
        let item = NSMenuItem(title: f.item.displayName, action: #selector(self.quickOpenChose(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = Box(f) // not an index: a scan may replace the list while the menu is up
        menu.addItem(item)
      }
      NSApp.activate(ignoringOtherApps: true)
      // Runs the menu until it closes; true if something was chosen.
      let chose = menu.popUp(positioning: nil, at: NSPoint(x: self.arrowPad, y: button.bounds.maxY + 4), in: button)
      if !chose, wasCollapsed, self.expanded { self.collapse() }
    }
  }

  /// Carries a value through `representedObject`.
  private final class Box<T>: NSObject {
    let value: T
    init(_ value: T) { self.value = value }
  }

  @objc private func quickOpenChose(_ sender: NSMenuItem) {
    guard let target = (sender.representedObject as? Box<TuckedScanner.Found>)?.value else { return }
    onOpenedTucked(target.item)
    // Let our menu finish closing before opening theirs.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { TuckedScanner.press(target) }
  }

  /// Moves a tucked icon right of the arrow with the same ⌘-drag a person
  /// would use, then rescans.
  func untuck(_ item: BarItem) {
    // One move at a time: a layout or another untuck is still dragging.
    guard layoutRun == nil, !TuckedScanner.isDragging else { log.info("untuck: busy moving icons"); return }
    withFreshScan { [weak self] list in
      guard let self, self.layoutRun == nil, !TuckedScanner.isDragging,
            let i = matchItem(item, in: list.map(\.item)),
            let arrowFrame = self.arrow.button?.window?.frame,
            let top = NSScreen.screens.first?.frame.maxY else { return }
      let found = list[i]
      let from = CGPoint(x: found.item.frame.midX, y: found.item.frame.midY)
      // Accessibility and CGEvent use a top-left origin; window frames don't.
      let to = CGPoint(x: arrowFrame.maxX + 6, y: top - arrowFrame.midY)
      TuckedScanner.commandDrag(from: from, to: to) { [weak self] in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.scan() }
      }
    }
  }

  /// Opens a tucked icon's own menu. It's re-found once Tuck is open:
  /// positions from a scan made before collapsing are stale.
  func openTucked(_ target: BarItem) {
    withFreshScan { [weak self] list in
      guard let i = matchItem(target, in: list.map(\.item)) else { return }
      self?.onOpenedTucked(list[i].item)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { TuckedScanner.press(list[i]) }
    }
  }

  /// Opens the tucked icon a per-icon shortcut names (`BarItem.key`).
  func openTucked(key: String) {
    guard canScan else { return }
    withFreshScan { [weak self] list in
      guard let i = matchKey(key, in: list.map(\.item)) else { return }
      self?.onOpenedTucked(list[i].item)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { TuckedScanner.press(list[i]) }
    }
  }

  // MARK: - new icons

  /// macOS puts a new app's icon at the far left of the status area: behind
  /// the divider while tucked away, never seen. So while tucked, a launch of
  /// a menu bar app Tuck hasn't checked before makes it peek: if the app
  /// added a tucked icon, Tuck stays open with it marked new; if not, it
  /// tucks away again. Event-driven, and only while tucked.
  func watchLaunches(_ on: Bool) {
    let want = on && settings.trackTucked && settings.revealNewIcons
    if want, launchObserver == nil {
      launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
      ) { [weak self] note in
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        let accessory = app?.activationPolicy == .accessory
        let bundleID = app?.bundleIdentifier
        MainActor.assumeIsolated { self?.appLaunched(bundleID: bundleID, accessory: accessory) }
      }
    } else if !want, let o = launchObserver {
      NSWorkspace.shared.notificationCenter.removeObserver(o)
      launchObserver = nil
    }
  }

  private var knownOwners: Set<String> {
    get { Set(UserDefaults.standard.stringArray(forKey: Self.knownOwnersKey) ?? []) }
    set { UserDefaults.standard.set(newValue.sorted(), forKey: Self.knownOwnersKey) }
  }

  private func rememberOwners(_ items: [BarItem]) {
    let ids = Set(items.compactMap(\.bundleID))
    if !ids.isSubset(of: knownOwners) { knownOwners.formUnion(ids) }
  }

  private func appLaunched(bundleID: String?, accessory: Bool) {
    guard canScan,
          TuckLogic.shouldRevealNewIcon(isAccessoryApp: accessory, bundleID: bundleID, known: knownOwners),
          let bundleID else { return }
    // Apps launched close together (at login, say) are checked in one peek,
    // a moment after the last, giving them time to create their icons.
    pendingIconChecks.insert(bundleID)
    iconCheck?.cancel()
    let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.checkNewIcons() } }
    iconCheck = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
  }

  private func checkNewIcons() {
    let ids = pendingIconChecks
    pendingIconChecks = []
    guard canScan, !ids.isEmpty else { return }
    // Checked once per app, icon or not, so a helper without one never
    // makes Tuck peek again.
    knownOwners.formUnion(ids)
    let wasCollapsed = !expanded
    if wasCollapsed {
      log.info("peeking for new icons from \(ids.sorted().joined(separator: ", "), privacy: .public)")
      // Open everything: an icon may have landed in the always-hidden section.
      hiddenDivider != nil ? setMode(.all) : expand()
      scanTimer?.invalidate(); scanTimer = nil
    }
    peeking = true
    whenSettled { [weak self] in
      self?.scan {
        guard let self else { return }
        self.peeking = false
        let new = self.tucked.filter { $0.item.bundleID.map(ids.contains) ?? false }.map(\.item.key)
        if new.isEmpty {
          if wasCollapsed, self.expanded { self.collapse() }
        } else {
          self.newIconKeys.formUnion(new)
          self.holdOpenUntil = Date().addingTimeInterval(TimeInterval(max(self.settings.autoHideSeconds, 5)))
          self.restartAutoHide()
          self.onStateChange()
        }
      }
    }
  }
}
