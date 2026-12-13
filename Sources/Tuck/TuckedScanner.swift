import AppKit
import ApplicationServices

/// Finds menu bar icons through Accessibility (opt-in, `trackTucked`).
///
/// macOS has no API listing other apps' status items; each app exposes its
/// own through the AXExtrasMenuBar attribute. Icons pushed off screen are
/// not reported, so scans only run while Tuck is open. Apps are asked in
/// parallel with a short timeout, so one frozen app can't stall a scan
/// (a full scan takes ~0.3 s, on a background queue).
///
/// (The window list is no help here: on macOS 28 status items are no longer
/// windows owned by their apps, so it can't count them without Accessibility.)
enum TuckedScanner {
  /// AXUIElement is a CF type that is safe to pass between threads.
  struct Found: @unchecked Sendable {
    var item: BarItem
    var element: AXUIElement
  }

  static var isTrusted: Bool { AXIsProcessTrusted() }

  /// Shows macOS's "allow Accessibility" prompt if Tuck isn't trusted yet.
  static func requestTrust() {
    // kAXTrustedCheckOptionPrompt's value; the global itself isn't
    // concurrency-safe to read under Swift 6.
    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
  }

  /// Forgets Tuck's Accessibility entry so macOS asks afresh. For when an
  /// update left a stale entry behind: switched on in System Settings, yet
  /// not trusted. Only touches Tuck's own entry; needs no admin rights.
  static func resetTrust(then: @escaping @MainActor () -> Void) {
    let id = AppVariant.bundleID
    DispatchQueue.global(qos: .userInitiated).async {
      let p = Process()
      p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
      p.arguments = ["reset", "Accessibility", id]
      try? p.run()
      p.waitUntilExit()
      DispatchQueue.main.async { MainActor.assumeIsolated { then() } }
    }
  }

  /// Every menu bar icon on screen except Tuck's own, in screen coordinates
  /// with a top-left origin (as Accessibility reports them).
  /// The scan just started, and who waits on it. A scan asked for within
  /// a moment of another shares its result (opening Tuck asks twice: for
  /// the tucked list and for the icons shown), so every app is asked once.
  /// Asked later, after a drag say, it gets a scan of its own: the shared
  /// one may predate the change.
  @MainActor private static var latest: (id: Int, started: Date)?
  /// Each scan under way's callers, by scan.
  @MainActor private static var callers: [Int: [@MainActor ([Found]) -> Void]] = [:]
  @MainActor private static var scans = 0
  static let shareWindow: TimeInterval = 0.15

  @MainActor static func scan(completion: @escaping @MainActor ([Found]) -> Void) {
    if let l = latest, callers[l.id] != nil, Date().timeIntervalSince(l.started) < shareWindow {
      callers[l.id]?.append(completion)
      return
    }
    scans += 1
    let id = scans
    latest = (id, Date())
    callers[id] = [completion]
    let me = ProcessInfo.processInfo.processIdentifier
    let apps = NSWorkspace.shared.runningApplications
      // Background-only processes can't own menu bar icons; skipping them
      // roughly halves the apps to ask.
      // Not Tuck itself, nor another copy of it (release next to Tuck Dev).
      .filter { $0.processIdentifier != me && !($0.bundleIdentifier ?? "").hasPrefix("com.twodxme.tuck") }
      .filter { $0.activationPolicy != .prohibited || $0.localizedName == "MenuBarAgent" }
      .map { AppRef(pid: $0.processIdentifier, name: $0.localizedName ?? "App", bundleID: $0.bundleIdentifier) }
    DispatchQueue.global(qos: .utility).async {
      let results = Results(count: apps.count)
      DispatchQueue.concurrentPerform(iterations: apps.count) { i in
        results.set(i, items(apps[i]))
      }
      let all = numbered(results.all)
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          let waiting = callers.removeValue(forKey: id) ?? []
          waiting.forEach { $0(all) }
        }
      }
    }
  }

  private struct AppRef: Sendable {
    var pid: pid_t
    var name: String
    var bundleID: String?
  }

  /// Per-app results, filled in from several threads at once.
  private final class Results: @unchecked Sendable {
    private var slots: [[Found]]
    private let lock = NSLock()
    init(count: Int) { slots = Array(repeating: [], count: count) }
    func set(_ i: Int, _ found: [Found]) { lock.lock(); slots[i] = found; lock.unlock() }
    var all: [Found] { lock.lock(); defer { lock.unlock() }; return slots.flatMap { $0 } }
  }

  /// Gives each icon its place among same-named siblings (see `BarItem.ordinal`).
  private static func numbered(_ found: [Found]) -> [Found] {
    let items = numberSiblings(found.map(\.item))
    return zip(found, items).map { f, item in Found(item: item, element: f.element) }
  }

  private static func items(_ app: AppRef) -> [Found] {
    AXReader.items(pid: app.pid, bar: AXReader.extras, timeout: 0.3).map { k, frame in
      let desc: String = AXReader.attribute(k, kAXDescriptionAttribute) ?? ""
      let title: String = AXReader.attribute(k, kAXTitleAttribute) ?? ""
      let label = desc.isEmpty ? title : desc
      var item = BarItem(app: app.name, label: label, frame: frame, pid: app.pid, bundleID: app.bundleID)
      // macOS's own items sit one level down, in a hosting group.
      if app.bundleID == Concealment.menuBarAgent, let kids: [AXUIElement] = AXReader.attribute(k, kAXChildrenAttribute),
         let first = kids.first {
        item.systemID = AXReader.attribute(first, kAXIdentifierAttribute)
      }
      return Found(item: item, element: k)
    }
  }

  /// Opens an icon's menu the way a click would.
  static func press(_ found: Found) {
    if AXUIElementPerformAction(found.element, kAXPressAction as CFString) != .success {
      click(at: CGPoint(x: found.item.frame.midX, y: found.item.frame.midY))
    }
  }

  private static func click(at p: CGPoint) {
    let src = CGEventSource(stateID: .hidSystemState)
    for type in [CGEventType.leftMouseDown, .leftMouseUp] {
      CGEvent(mouseEventSource: src, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    }
  }

  /// ⌘-drags an icon from one point to another, the same gesture a person
  /// uses to rearrange the menu bar. Runs off the main thread (it paces the
  /// drag with short sleeps) and puts the pointer back afterwards.
  ///
  /// The mouse events carry the ⌘ flag; a real ⌘ key-down is posted too,
  /// since the menu bar has been seen to check the keyboard state rather
  /// than the event. Its key-up is posted from a `defer`, so ⌘ is released
  /// on every way out of the drag and never left stuck system-wide.
  /// Drags run one after another on here: two at once would mix their
  /// mouse events and let go of ⌘ in the middle of the other.
  private static let dragQueue = DispatchQueue(label: "tuck.drag", qos: .userInitiated)
  /// A drag under way (callers skip starting another).
  @MainActor static private(set) var isDragging = false

  /// How a ⌘-drag is paced: microseconds held before moving, steps, and
  /// microseconds before letting go. Tried on macOS 27: 150 ms, 12 steps
  /// and 100 ms never picked the icon up; these do. Don't shorten them
  /// without trying a layout on a real menu bar.
  nonisolated static let dragTiming = (hold: useconds_t(250_000), steps: 20, settle: useconds_t(150_000))

  @MainActor static func commandDrag(from: CGPoint, to: CGPoint, done: @escaping @MainActor () -> Void) {
    let back = CGEvent(source: nil)?.location ?? from
    isDragging = true
    dragQueue.async {
      let src = CGEventSource(stateID: .hidSystemState)
      func post(_ t: CGEventType, _ p: CGPoint) {
        let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left)
        e?.flags = .maskCommand
        e?.post(tap: .cghidEventTap)
        usleep(16_000)
      }
      let cmdDown = CGEvent(keyboardEventSource: src, virtualKey: 0x37, keyDown: true)
      cmdDown?.flags = .maskCommand
      cmdDown?.post(tap: .cghidEventTap)
      defer {
        CGEvent(keyboardEventSource: src, virtualKey: 0x37, keyDown: false)?.post(tap: .cghidEventTap)
        CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: back, mouseButton: .left)?.post(tap: .cghidEventTap)
        DispatchQueue.main.async { MainActor.assumeIsolated { isDragging = false; done() } }
      }
      post(.mouseMoved, from)
      post(.leftMouseDown, from)
      // Held long enough for the menu bar to pick the icon up, then moved in
      // steps (a jump straight there isn't seen as a drag), then a pause so
      // the drop lands where the pointer is.
      usleep(dragTiming.hold)
      for i in 1...dragTiming.steps {
        let t = CGFloat(i) / CGFloat(dragTiming.steps)
        post(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
      }
      usleep(dragTiming.settle)
      post(.leftMouseUp, to)
    }
  }
}
