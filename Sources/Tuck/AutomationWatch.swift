import AppKit
import ApplicationServices
import IOKit.ps
import os

private let log = Logger(subsystem: AppVariant.bundleID, category: "automation")

/// For the tidy-up tips: notes which menu bar icon a click lands on. A
/// mouse-press monitor (no permission of its own) sees the click; which
/// icon it hit is asked through Accessibility, off the main thread. Only
/// clicks in the menu bar are looked at, and only the icon's key is kept.
@MainActor
final class ClickWatch {
  private var monitor: Any?
  var onClick: (String) -> Void = { _ in }

  func watch(_ on: Bool) {
    if on, monitor == nil {
      monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
        let at = NSEvent.mouseLocation
        MainActor.assumeIsolated { self?.clicked(at: at) }
      }
    } else if !on, let m = monitor {
      NSEvent.removeMonitor(m)
      monitor = nil
    }
  }

  private func clicked(at p: NSPoint) {
    guard let screen = NSScreen.screens.first(where: { $0.frame.contains(p) }),
          p.y >= screen.frame.maxY - StatusController.barHeight(screen),
          let top = NSScreen.screens.first?.frame.maxY else { return }
    // Accessibility uses a top-left origin.
    let point = CGPoint(x: p.x, y: top - p.y)
    let me = ProcessInfo.processInfo.processIdentifier
    DispatchQueue.global(qos: .utility).async {
      guard let key = Self.iconKey(at: point, skipping: me) else { return }
      DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in self?.onClick(key) } }
    }
  }

  /// The `BarItem.key` of the menu bar icon at `point`, if one is there.
  nonisolated static func iconKey(at point: CGPoint, skipping own: pid_t) -> String? {
    let system = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(system, 0.25)
    var hit: AXUIElement?
    var pid: pid_t = 0
    guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
          let hit, AXUIElementGetPid(hit, &pid) == .success, pid != own,
          let app = NSRunningApplication(processIdentifier: pid) else { return nil }
    let items = AXReader.items(pid: pid, bar: AXReader.extras).map { el, frame -> BarItem in
      let desc: String = AXReader.attribute(el, kAXDescriptionAttribute) ?? ""
      let title: String = AXReader.attribute(el, kAXTitleAttribute) ?? ""
      return BarItem(app: app.localizedName ?? "App", label: desc.isEmpty ? title : desc,
                     frame: frame, pid: pid, bundleID: app.bundleIdentifier)
    }
    return numberSiblings(items).first { $0.frame.insetBy(dx: -1, dy: -1).contains(point) }?.key
  }
}

/// "Change by itself": applies the layout the rules pick whenever what they
/// look at changes: displays, apps launching or quitting, a rule's time
/// coming round, plugging in or unplugging, waking from sleep. Notifications
/// and one timer to the next time boundary; nothing polls.
@MainActor
final class LayoutAutomation {
  var rules: [LayoutRule] = []
  var otherwise = ""
  /// Tidy on schedule: this layout again every `tidyEvery`, when no rule holds.
  var tidy = ""
  static let tidyEvery: TimeInterval = 7 * 24 * 3600
  static let lastTidyKey = "lastTidy"
  /// Applies a saved layout by name.
  var apply: (String) -> Void = { _ in }
  /// Icons are being moved, or a mouse button is down: try again shortly.
  var busy: () -> Bool = { false }
  /// The layout last applied by a rule, so each is applied once per change.
  private(set) var applied: String?
  private var observers: [(NotificationCenter, NSObjectProtocol)] = []
  private var timer: Timer?
  private var retry: DispatchWorkItem?
  /// Tells of plugging in or unplugging, for battery rules.
  private var power: CFRunLoopSource?

  var isOn: Bool { !observers.isEmpty }

  func start() {
    guard observers.isEmpty else { check(); return }
    let ws = NSWorkspace.shared.notificationCenter
    for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                 NSWorkspace.didWakeNotification] {
      observers.append((ws, ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.soon() }
      }))
    }
    let nc = NotificationCenter.default
    observers.append((nc, nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.soon() }
    }))
    let me = Unmanaged.passUnretained(self).toOpaque()
    if let source = IOPSNotificationCreateRunLoopSource({ context in
      guard let context else { return }
      let automation = Unmanaged<LayoutAutomation>.fromOpaque(context).takeUnretainedValue()
      MainActor.assumeIsolated { automation.soon() }
    }, me)?.takeRetainedValue() {
      CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
      power = source
    }
    soon()
  }

  func stop() {
    for (center, o) in observers { center.removeObserver(o) }
    observers = []
    if let power { CFRunLoopRemoveSource(CFRunLoopGetMain(), power, .commonModes) }
    power = nil
    timer?.invalidate(); timer = nil
    retry?.cancel(); retry = nil
    applied = nil
  }

  /// Rules changed: apply afresh, even a layout applied before.
  func rulesChanged() {
    applied = nil
    if isOn { soon() }
  }

  /// After a moment: launches come in bursts, and a new display takes a
  /// moment to settle.
  private func soon(after delay: TimeInterval = 1.5) {
    retry?.cancel()
    let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.check() } }
    retry = work
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
  }

  static func context(now: Date = Date()) -> LayoutRule.Context {
    let c = Calendar.current.dateComponents([.hour, .minute], from: now)
    let external = NSScreen.screens.contains { screen in
      guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
      return CGDisplayIsBuiltin(id) == 0
    }
    return .init(externalDisplay: external,
                 running: Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)),
                 minute: (c.hour ?? 0) * 60 + (c.minute ?? 0), onBattery: onBattery)
  }

  /// The Mac draws on its battery now; false on a desktop Mac.
  static var onBattery: Bool {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
    return (type as String) == kIOPMBatteryPowerKey
  }

  /// When the last tidy-up was; set the first time tidying is on, so the
  /// first one comes a week later rather than straight away.
  private var lastTidy: Date {
    let d = UserDefaults.standard
    if d.object(forKey: Self.lastTidyKey) == nil { d.set(Date().timeIntervalSince1970, forKey: Self.lastTidyKey) }
    return Date(timeIntervalSince1970: d.double(forKey: Self.lastTidyKey))
  }

  func check() {
    scheduleTimer()
    let c = Self.context()
    let ruleHolds = rules.contains { $0.holds(in: c) }
    let tidyDue = !tidy.isEmpty && !ruleHolds && Date().timeIntervalSince(lastTidy) >= Self.tidyEvery
    let want = LayoutRule.chosen(rules, otherwise: otherwise, in: c)
    guard tidyDue || (want != nil && want != applied) else { return }
    // Icons move with the pointer: never under someone's drag or click.
    if busy() || NSEvent.pressedMouseButtons != 0 { soon(after: 2); return }
    if tidyDue {
      log.info("tidying up")
      UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastTidyKey)
      applied = tidy
      apply(tidy)
    } else if let want {
      log.info("rules: applying a layout")
      applied = want
      apply(want)
    }
  }

  private func scheduleTimer() {
    timer?.invalidate(); timer = nil
    let c = Calendar.current.dateComponents([.hour, .minute, .second], from: Date())
    var waits: [TimeInterval] = []
    if let w = LayoutRule.secondsToNextBoundary(rules, minute: (c.hour ?? 0) * 60 + (c.minute ?? 0), second: c.second ?? 0) { waits.append(w) }
    if !tidy.isEmpty { waits.append(max(60, lastTidy.addingTimeInterval(Self.tidyEvery).timeIntervalSinceNow)) }
    guard let wait = waits.min() else { return }
    let t = Timer(timeInterval: wait + 1, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
    t.tolerance = 30
    RunLoop.main.add(t, forMode: .common)
    timer = t
  }
}
