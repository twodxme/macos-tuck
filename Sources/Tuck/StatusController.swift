import AppKit
import os

private let log = Logger(subsystem: AppVariant.bundleID, category: "status")

/// Tuck's status items, right to left:
///
///   [ hidden icons ] [ hidden divider ⋮ ] [ tucked icons ] [ divider | ] [ arrow ‹ ] [ visible icons ]
///
/// macOS gives apps no way to hide another app's menu bar item, so Tuck
/// stretches a divider (about half the screen; see `collapsedDividerLength`)
/// and everything left of it is pushed off screen. ⌘-dragging an icon across
/// a divider moves it between sections. Same trick as Hidden Bar, Dozer, Ice.
///
/// The hidden divider exists only while the always-hidden section is on.
///
/// Resource rule: nothing polls while tucked away. Timers exist only while
/// open (auto-hide, hover watch); listeners are notification- or
/// event-driven and installed only in the state that needs them.
@MainActor
final class StatusController: NSObject {
  typealias Mode = Tuck.Mode

  // Not constants: "Reset layout" removes and recreates them.
  var arrow: NSStatusItem
  var divider: NSStatusItem
  var hiddenDivider: NSStatusItem?

  var autoHideTimer: Timer?
  /// Auto-hide's last check waited for the pointer or a menu.
  var autoHideWaited = false
  var hoverOpenTimer: Timer?
  var hoverWatch: Timer?
  var scanTimer: Timer?
  var trackingArea: NSTrackingArea?
  var lastPointerInBar = Date()
  var appSwitchObserver: NSObjectProtocol?
  var dragMonitor: Any?
  var launchObserver: NSObjectProtocol?
  private var arrowScreenObserver: NSObjectProtocol?
  /// While tucked away on a display without a notch (see
  /// StatusController+Fill): blank space on the arrow's left and the
  /// divider's length, sized to the front app's menu, and the last ones
  /// worked out, put back straight away on the next collapse.
  var arrowPad: CGFloat = 0
  var lastArrowPad: CGFloat = 0
  var dividerFill: CGFloat?
  var lastDividerFill: CGFloat?
  var fillWork: DispatchWorkItem?
  var fillObserver: NSObjectProtocol?
  /// Re-measures left since the last state change (a stale layout can
  /// make macOS drop the divider; the next measure corrects it).
  var fillChecks = 0
  /// What the last readings of the bar showed (see FillLogic).
  var fillMemory = FillMemory()
  /// Each running app's menu edge, read at the last measure, so a layout
  /// can be made the moment one of them comes forward.
  var menuEdges: [pid_t: CGFloat] = [:]
  /// When the other apps' menus were last read: again only after a while,
  /// or when an app Tuck hasn't read comes forward (just launched, say).
  var menuEdgesReadAt: Date?
  /// The always-hidden divider while open, stretched: sized to the front
  /// app's menu the same way, from its right edge (which stays put), with
  /// the menu edge it was made for and extra room after a drop.
  var hiddenStretched = false
  var hiddenFill: CGFloat?
  var hiddenRight: CGFloat?
  var hiddenMenuMaxX: CGFloat?
  var hiddenSlack: CGFloat = 0
  /// Watching for changes no app switch announces: the arrow moving (icons
  /// right of it came or went) and the front app's windows (its menu may
  /// change with them).
  var arrowMoveObservers: [NSObjectProtocol] = []
  /// The arrow window `arrowMoveObservers` watch.
  weak var arrowObservedWindow: NSWindow?
  /// When the fill last changed the layout itself (its own arrow moves).
  var fillAppliedAt: Date?
  /// macOS 27's visibility restriction (StatusController+Restriction):
  /// whether it hides the current mode, the apps kept for each mode as last
  /// scanned, apps with icons on both sides, and what watches for it.
  let restriction = MenuBarRestriction()
  let captureWatch = CaptureWatch()
  var concealed = false
  /// The clean bar: tucked away with every app's icons off the bar, not
  /// just the tucked ones (macOS 27). Ends when Tuck opens.
  var cleanBar = false
  /// Mirroring was seen (and dealt with) since it began, and whether Tuck
  /// turned the clean bar on for it, so it turns it off again after.
  var mirroring = false
  var cleanBarForMirroring = false
  /// Apps brought out for a while (bundle ID → until when), shown on top
  /// while tucked away with the restriction.
  var shownForAWhile: [String: Date] = [:]
  var shownForAWhileTimer: Timer?
  /// The front app, for `showFrontAppIcons`, and what watches for it.
  var frontApp: String?
  var frontAppObserver: NSObjectProtocol?
  /// macOS's own items to keep while tucked away (`Concealment.systemKeep`),
  /// learned from scans made with no restriction held.
  var systemKeep: Set<String> = []
  /// macOS refused the restriction (see `restrictionFailed`).
  var restrictionRefused = false
  /// Tries to scan shown apps while the arrow wasn't on screen yet.
  var shownScanRetries = 0
  var shownApps: Set<String>?
  var openShownApps: Set<String>?
  var splitApps: Set<String> = []
  /// How far the arrow's right edge was from its display's when `shownApps`
  /// was scanned: the same icons are right of it tucked away, so it stays
  /// put unless macOS hid one of them. From the edge, not as a position:
  /// the menu bar moves between displays, and icons line up on the right.
  var shownArrowInset: CGFloat?
  /// The last scan with no restriction held (what checks compare with),
  /// where the arrow was then, and the apps named when the restriction
  /// couldn't keep shown icons.
  var shownScan: [BarItem] = []
  var arrowScanMaxX: CGFloat?
  var blockedNames: [String] = []
  var restrictionScan: DispatchWorkItem?
  var agentWatch: NSKeyValueObservation?
  var menuBarAgentPID: pid_t?
  var menuObserver: AXObserver?
  var menuObservedPid: pid_t?
  var menuCheck: DispatchWorkItem?
  var peek: (wasCollapsed: Bool, at: Date)?
  /// Apps launched since the last new-icon check, checked together.
  var pendingIconChecks: Set<String> = []
  var iconCheck: DispatchWorkItem?
  /// A new-icon peek is under way: nothing tucks away by itself meanwhile.
  var peeking = false
  /// Found a new icon: hover mode stays open until then, so it's seen.
  var holdOpenUntil: Date?

  private(set) var mode: Mode = .open
  /// The divider sits right of the arrow, so Tuck can't collapse; the
  /// arrow's tooltip says how to fix it. Kept until a collapse works.
  var misplaced = false
  var isMisplaced: Bool { misplaced }
  /// macOS hasn't put Tuck's items on screen (`LayoutCheck.offScreen`);
  /// waiting for them with `offScreenObserver`.
  var offScreen = false
  var offScreenObserver: NSObjectProtocol?
  var expanded: Bool { mode.expanded }

  /// Tucked icons from the last scan (only when `trackTucked` is on).
  var tucked: [TuckedScanner.Found] = []
  /// Every icon the last scan found, tucked or not (for layouts).
  var lastFound: [TuckedScanner.Found] = []
  /// A layout is being applied; whether Tuck was tucked away before it.
  var layoutRun: LayoutRun?
  struct LayoutRun { var wasCollapsed: Bool; var started = Date() }
  /// Icons the last scan found under the notch, where macOS draws nothing.
  var hiddenByNotch: [BarItem] = []
  /// Keys of tucked icons that turned up after their app launched (see
  /// `revealNewIcons`); marked as new until Tuck tucks away.
  var newIconKeys: Set<String> = []
  var onTuckedChange: ([BarItem]) -> Void = { _ in }
  /// A tucked icon was opened through Tuck (for the usage suggestions).
  var onOpenedTucked: (BarItem) -> Void = { _ in }
  /// A scan finished: every icon it found on screen (for the tidy-up tips).
  var onScanned: ([BarItem]) -> Void = { _ in }

  var settings: TuckSettings { didSet { apply(old: oldValue) } }
  var onOpenSettings: (SettingsPane?) -> Void = { _ in }
  /// Tuck's menu panel: shown/hidden under the arrow, and whether it's up.
  var onToggleMenu: (NSStatusBarButton) -> Void = { _ in }
  var isMenuShown: () -> Bool = { false }
  /// Mode or tucked list changed (the panel mirrors both).
  var onStateChange: () -> Void = {}
  var hasHiddenSection: Bool { hiddenDivider != nil }
  /// The arrow's images, built once per style and state rather than every
  /// toggle (StatusController+Arrow).
  var imageCache: [String: NSImage] = [:]

  static let layoutOKKey = "layoutOK"
  /// Bundle IDs Tuck has already checked for an icon (see `revealNewIcons`).
  static let knownOwnersKey = "knownIconOwners"
  static var autosaveNames: [String] { ["Arrow", "Divider", "HiddenDivider"].map(itemName) }

  /// Bumped by Reset Arrow and Divider. macOS 27 keeps items' positions in
  /// a store of its own (the com.apple.MenuBar group container), by item
  /// name, out of Tuck's reach; so a reset names the items afresh, and
  /// macOS places them as it does new ones.
  static let itemGenerationKey = "itemGeneration"

  /// An item's autosave name ("Arrow", "Divider"…) as of the current reset.
  static func itemName(_ base: String) -> String {
    itemName(base, generation: UserDefaults.standard.integer(forKey: itemGenerationKey))
  }

  static func itemName(_ base: String, generation: Int) -> String {
    AppVariant.itemPrefix + base + (generation > 0 ? "\(generation)" : "")
  }

  /// The first-run guide is up: Tuck stays open, so the divider it points
  /// at stays visible.
  var guiding: Bool

  init(settings: TuckSettings, guiding: Bool = false) {
    self.settings = settings
    self.guiding = guiding
    (arrow, divider) = Self.makeItems()
    super.init()
    restriction.onFailure = { [weak self] in self?.restrictionFailed() }
    loadShownApps()
    captureWatch.onChange = { [weak self] inUse in self?.captureChanged(inUse) }
    configureItems()

    syncHiddenDivider()
    NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                           name: NSApplication.didChangeScreenParametersNotification, object: nil)
    apply(old: nil)
    startUp()
  }

  /// The arrow is created first, so it sits right of the divider. Autosave
  /// names keep wherever the user ⌘-drags them across launches.
  static func makeItems() -> (arrow: NSStatusItem, divider: NSStatusItem) {
    let arrow = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    arrow.autosaveName = itemName("Arrow")
    let divider = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    divider.autosaveName = itemName("Divider")
    return (arrow, divider)
  }

  func configureItems() {
    if let button = arrow.button {
      button.target = self
      button.action = #selector(arrowClicked(_:))
      // Toggle on press, like the system's own menu bar items. The menu
      // opens on release: opening it on press nested its tracking inside
      // the button's, which then waited forever for a mouse-up the menu had
      // already eaten, and Tuck stopped answering (tuck:// links included).
      button.sendAction(on: [.leftMouseDown, .leftMouseUp, .rightMouseUp])
      button.imagePosition = .imageLeading
      button.contentTintColor = AppVariant.arrowTint
      // A VoiceOver press toggles; this reaches Settings and Quit too (the
      // menu a right-click opens).
      button.setAccessibilityCustomActions([
        NSAccessibilityCustomAction(name: L("Show Tuck's Menu")) { [weak self] in self?.showMenu(); return true },
      ])
    }
    // Not disabled: macOS dims a disabled status button. With no action,
    // clicks on it simply do nothing.
    divider.button?.toolTip = L("Tuck divider: ⌘-drag icons to its left to tuck them")
    divider.button?.setAccessibilityLabel(L("Tuck divider"))
    watchArrowScreen()
  }

  /// Puts Tuck's items back in their first-launch order (arrow, then the
  /// divider just left of it), for when they've been dragged the wrong way
  /// round. Forgetting the saved positions (on macOS 27, naming the items
  /// afresh: see `itemGenerationKey`) and recreating the items does it
  /// without Accessibility: macOS places new items in creation order.
  func resetLayout() {
    log.info("reset layout")
    let hadHidden = hiddenDivider != nil
    if let h = hiddenDivider { NSStatusBar.system.removeStatusItem(h); hiddenDivider = nil }
    NSStatusBar.system.removeStatusItem(divider)
    NSStatusBar.system.removeStatusItem(arrow)
    let d = UserDefaults.standard
    for name in Self.autosaveNames {
      d.removeObject(forKey: "NSStatusItem Preferred Position \(name)")
      d.removeObject(forKey: "NSStatusItem Visible \(name)")
    }
    d.removeObject(forKey: Self.layoutOKKey)
    d.set(d.integer(forKey: Self.itemGenerationKey) + 1, forKey: Self.itemGenerationKey)
    stopWaitingForScreen()
    (arrow, divider) = Self.makeItems()
    configureItems()
    if hadHidden { syncHiddenDivider() }
    installHoverTracking()
    mode = .open
    misplaced = false
    setMode(.open)
    waitForLayout(tries: 50)
  }

  // MARK: - state

  /// A click, the shortcut or the menu: someone asked, so a restriction
  /// macOS refused earlier gets another try.
  func toggle() {
    restrictionRefused = false
    TuckLogic.toggled(mode) == .collapsed ? collapse() : expand()
  }

  /// ⌥-click: show the always-hidden icons too, or back to plain open.
  func toggleAll() {
    restrictionRefused = false
    let next = TuckLogic.toggledAll(mode, hasHiddenSection: hiddenDivider != nil)
    next == .collapsed ? collapse() : setMode(next)
  }

  func expand() { expand(misplaced: false) }

  func expand(misplaced: Bool) {
    setMode(TuckLogic.expanded(from: mode), misplaced: misplaced)
  }

  /// Tucks away for a reason other than a click or the shortcut (timer,
  /// app switch, hover), unless this display is one to stay open on.
  func autoCollapse() {
    // Not partway through a layout: it opens Tuck to move icons and tucks
    // away again itself when done.
    // Nor while off screen: the arrow coming on screen decides then.
    guard mayCollapseOnItsOwn, !peeking, layoutRun == nil, !offScreen else { return }
    collapse()
  }

  /// See `TuckSettings.keepOpenWithoutNotch`.
  var mayCollapseOnItsOwn: Bool {
    !guiding && TuckLogic.mayCollapseOnItsOwn(keepOpenWithoutNotch: settings.keepOpenWithoutNotch,
                                  screenHasNotch: menuBarScreen?.hasNotch ?? false)
  }

  /// The divider's button, for the first-run guide to point at.
  var dividerButton: NSStatusBarButton? { divider.button }

  /// Shows the guide's divider: open, and nothing tucks away meanwhile.
  func beginGuide() {
    guiding = true
    expand()
  }

  /// The guide is done: auto-hide and the rest carry on as usual.
  func endGuide() {
    guiding = false
    setMode(mode)
  }

  /// The display whose menu bar holds Tuck's items right now.
  var menuBarScreen: NSScreen? { arrow.button?.window?.screen ?? NSScreen.main }

  func collapse() {
    switch layoutCheck() {
    case .ok: break
    case .wrongWayRound:
      // Stretching the divider would push the arrow off screen too. Stay
      // open; the tooltip explains.
      expand(misplaced: true)
      log.info("collapse refused: divider not left of arrow")
      return
    case .offScreen:
      // Nothing to judge until macOS shows the items.
      waitUntilOnScreen()
      return
    }
    stopWaitingForScreen()
    setMode(.collapsed, misplaced: false)
  }

  /// `misplaced` nil keeps the current state (re-applying after a settings
  /// change shouldn't forget a known bad layout).
  func setMode(_ new: Mode, misplaced: Bool? = nil) {
    let old = mode
    mode = new
    if let misplaced { self.misplaced = misplaced }
    log.info("mode \(String(describing: new), privacy: .public)\(self.misplaced ? " (misplaced)" : "", privacy: .public)")
    // Content first, then lengths, so the bar lays out once.
    if !new.expanded { newIconKeys = []; holdOpenUntil = nil }
    if new.expanded { cleanBar = false }
    watchFrontAppIcons(new == .collapsed && settings.showFrontAppIcons && MenuBarRestriction.isAvailable)
    // macOS's restriction hides this mode where it can; the dividers then
    // don't stretch (nothing to push off, so macOS overflows nothing).
    concealed = applyConcealment(for: new, from: old, wasConcealed: concealed)
    let plan = ModePlan(new, from: old, concealed: concealed, fillWithoutNotch: settings.fillWithoutNotch,
                        hiddenSectionOK: new == .open && hiddenSectionLeftOfDivider,
                        hasHiddenDivider: hiddenDivider != nil)
    if plan.restoreFill {
      let before = arrowPad
      arrowPad = lastArrowPad
      dividerFill = lastDividerFill
      fillChecks = 3
      if arrowPad != before { installHoverTracking() }
    } else {
      clearFill()
    }
    refresh()
    hiddenStretched = plan.hiddenStretched
    func length(_ l: TuckLogic.Length) -> CGFloat { l == .stretch ? stretchLength() : NSStatusItem.variableLength }
    let dividerLength = new == .collapsed && plan.divider == .stretch ? (dividerFill ?? stretchLength()) : length(plan.divider)
    let hiddenLength = new == .open && plan.hidden == .stretch ? (hiddenFill ?? stretchLength()) : length(plan.hidden)
    if plan.hiddenFirst {
      hiddenDivider?.length = hiddenLength
      divider.length = dividerLength
    } else {
      divider.length = dividerLength
      hiddenDivider?.length = hiddenLength
    }

    if plan.measureFill {
      fillChecks = 3
      scheduleFill()
    }
    scheduleShownAppsScan()
    if expanded {
      restartAutoHide()
      startHoverWatch()
      watchAppSwitches(true)
      watchDrags(false)
      watchLaunches(false)
      if plan.scan { scheduleScan() }
    } else {
      autoHideTimer?.invalidate(); autoHideTimer = nil
      scanTimer?.invalidate(); scanTimer = nil
      stopHoverWatch()
      watchAppSwitches(false)
      watchDrags(true)
      watchLaunches(true)
    }
    onStateChange()
  }

  /// How far a divider stretches, for the screen the items are on.
  func stretchLength() -> CGFloat {
    guard let screen = menuBarScreen else { return 900 }
    return collapsedDividerLength(screenWidth: screen.frame.width,
                                  rightOfNotch: screen.auxiliaryTopRightArea?.width,
                                  override: settings.collapsedLengthOverride)
  }

  /// A new display or resolution changes the width that works.
  @objc private func screensChanged() {
    if mode == .collapsed, !concealed {
      dividerFill = nil; lastDividerFill = nil; lastArrowPad = 0; fillMemory = FillMemory(); menuEdges = [:]; menuEdgesReadAt = nil
      divider.length = stretchLength()
      fillChecks = 3
      scheduleFill()
    }
    hiddenFill = nil; hiddenRight = nil; hiddenMenuMaxX = nil; hiddenSlack = 0
    if mode == .open, !concealed, let h = hiddenDivider, hiddenSectionLeftOfDivider {
      h.length = stretchLength()
      if hiddenStretched { fillChecks = 3; scheduleFill() }
    }
    // Moved to a display to stay open on (no notch, if asked).
    if mode == .collapsed, !mayCollapseOnItsOwn { expand() }
    checkMirroring()
    onStateChange()   // Settings says whether this display needs the fill
  }

  /// The menu bar follows the active display, and Tuck's items move with
  /// it; the width that hides icons there may differ. Watched on the
  /// arrow's window, which is the one that moves.
  private func watchArrowScreen() {
    if let o = arrowScreenObserver { NotificationCenter.default.removeObserver(o) }
    arrowScreenObserver = NotificationCenter.default.addObserver(
      forName: NSWindow.didChangeScreenNotification, object: arrow.button?.window, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.screensChanged() }
    }
  }

  private func apply(old: TuckSettings?) {
    if old?.alwaysHidden != settings.alwaysHidden { syncHiddenDivider() }
    if old?.openOn != settings.openOn { installHoverTracking() }
    if old?.trackTucked != settings.trackTucked {
      if settings.trackTucked { TuckedScanner.requestTrust(); scheduleScan() } else { setTucked([]); hiddenByNotch = [] }
    }
    // Re-apply lengths, listeners and labels, but not for settings that
    // don't touch them (shortcuts, nicknames, menu tips, updates, layouts).
    if var unrelated = old {
      unrelated.hotKey = settings.hotKey
      unrelated.quickOpenHotKey = settings.quickOpenHotKey
      unrelated.spacing = settings.spacing
      unrelated.startOpen = settings.startOpen
      unrelated.iconShortcuts = settings.iconShortcuts
      unrelated.keepOpenWithoutNotch = settings.keepOpenWithoutNotch
      unrelated.layoutRules = settings.layoutRules
      unrelated.layoutOtherwise = settings.layoutOtherwise
      unrelated.layoutsInMenu = settings.layoutsInMenu
      unrelated.suggestTucking = settings.suggestTucking
      unrelated.tidyLayout = settings.tidyLayout
      unrelated.showForMinutes = settings.showForMinutes
      unrelated.autoHideGrace = settings.autoHideGrace
      unrelated.showWhatsNew = settings.showWhatsNew
      unrelated.explainCallPause = settings.explainCallPause
      unrelated.cleanBarWhenMirroring = settings.cleanBarWhenMirroring
      unrelated.layoutShortcuts = settings.layoutShortcuts
      unrelated.iconNicknames = settings.iconNicknames
      unrelated.autoCheckUpdates = settings.autoCheckUpdates
      unrelated.autoInstallUpdates = settings.autoInstallUpdates
      unrelated.suggestUntuck = settings.suggestUntuck
      unrelated.warnAboutNotch = settings.warnAboutNotch
      unrelated.tuckedAsIcons = settings.tuckedAsIcons
      if unrelated != settings { setMode(mode) }
    }
    // Just asked to stay open on this display: open now.
    if let old, old.keepOpenWithoutNotch != settings.keepOpenWithoutNotch, mode == .collapsed, !mayCollapseOnItsOwn {
      expand()
    }
  }

  // MARK: - always-hidden section

  private func syncHiddenDivider() {
    if settings.alwaysHidden, hiddenDivider == nil {
      // Created after the divider, so a fresh one lands just left of it.
      let h = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
      h.autosaveName = Self.itemName("HiddenDivider")
      hiddenDivider = h
    } else if !settings.alwaysHidden, let h = hiddenDivider {
      NSStatusBar.system.removeStatusItem(h)
      hiddenDivider = nil
      if mode == .all { mode = .open }
    }
    if let h = hiddenDivider {
      h.button?.toolTip = L("Tuck always-hidden divider: icons left of it stay hidden until you ⌥-click the arrow")
      h.button?.setAccessibilityLabel(L("Tuck always-hidden divider"))
    }
  }

  /// Stretching the hidden divider only makes sense left of the divider.
  var hiddenSectionLeftOfDivider: Bool {
    guard let h = hiddenDivider?.button?.window?.frame.minX else { return false }
    return canCollapse(dividerMinX: h, arrowMinX: divider.button?.window?.frame.minX)
  }
}
