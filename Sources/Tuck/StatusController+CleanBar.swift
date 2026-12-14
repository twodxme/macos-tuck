import AppKit
import os

private let log = Logger(subsystem: AppVariant.bundleID, category: "status")

/// What macOS's restriction shows on top of the tucked-away bar, or takes
/// off besides: the clean bar (by hand, or while mirroring), the front
/// app's icons, and icons brought out for a while.
extension StatusController {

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
    tuckAgain(item.key, after: until.timeIntervalSinceNow)
  }

  /// Tucks an icon shown for a while away again; if icons are moving just
  /// then (a layout), tries again shortly rather than leaving it out.
  private func tuckAgain(_ key: String, after delay: TimeInterval) {
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
      guard let self else { return }
      if self.movingIcons { self.tuckAgain(key, after: 2) } else { self.tuck([key]) }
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
}
