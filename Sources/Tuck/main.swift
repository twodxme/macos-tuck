import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private var status: StatusController!
  private var settingsWindow: SettingsWindow!
  private var model: SettingsModel!
  private var panel: MenuPanel!
  private let panelModel = PanelModel()
  private let hotKeys = HotKeys()
  private let updater = Updater()
  private let guide = Guide()
  private var usage = UsageLog.load(from: .standard)
  private var clicks = ClickLog.load(from: .standard)
  private let clickWatch = ClickWatch()
  private let automation = LayoutAutomation()
  private var defaultsReload: DispatchWorkItem?
  /// A second copy, launched from another folder, asks this one to show
  /// Settings before it quits.
  private static let showSettingsNote = Notification.Name(AppVariant.bundleID + ".showSettings")

  func applicationDidFinishLaunching(_ notification: Notification) {
    // One Tuck at a time: a second copy (say, a build folder next to the one
    // in /Applications) would add a second arrow and divider and fight it.
    // Hand the running one a reason to show itself, then step aside.
    let me = NSRunningApplication.current
    if let id = Bundle.main.bundleIdentifier,
       NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != me }) {
      DistributedNotificationCenter.default().postNotificationName(Self.showSettingsNote, object: nil,
                                                                   userInfo: nil, deliverImmediately: true)
      NSApp.terminate(nil)
      return
    }
    let settings = TuckSettings.load(from: .standard)
    BarItem.setNicknames(settings.iconNicknames)
    Guide.markDoneIfAlreadyUsed()
    status = StatusController(settings: settings, guiding: !Guide.isDone)

    model = SettingsModel(settings: settings, updater: updater)
    model.onChange = { [weak self] new in
      guard let self else { return }
      let old = self.status.settings
      BarItem.setNicknames(new.iconNicknames)
      self.status.settings = new
      if new.autoCheckUpdates != old.autoCheckUpdates { self.scheduleUpdateChecks() }
      if new.toggleCombo != old.toggleCombo || new.quickOpenHotKey != old.quickOpenHotKey
        || new.iconShortcuts != old.iconShortcuts || new.layoutShortcuts != old.layoutShortcuts
        || new.trackTucked != old.trackTucked {
        self.registerHotKeys(new)
      }
      self.syncWatchers()
      self.syncPanel()
    }
    model.untuck = { [weak self] item in self?.status.untuck(item) }
    model.refreshTucked = { [weak self] in self?.status.withFreshScan { _ in } }
    model.resetLayout = { [weak self] in self?.status.resetLayout() }
    model.retryRestriction = { [weak self] in self?.status.retryRestriction() }
    model.forgetUsage = { [weak self] in self?.forgetUsage() }
    model.showGuide = { [weak self] in self?.showGuide() }
    model.layouts = IconLayouts.load(from: .standard)
    model.saveLayout = { [weak self] name in
      guard let self, !name.isEmpty else { return }
      // From a fresh scan with only the tucked section out, so the layout
      // is what's tucked now, not a stale list or the always-hidden icons.
      self.status.withPlainOpenScan { [weak self] list in
        guard let self else { return }
        self.model.layouts.layouts[name] = Set(list.map(\.item.key))
        self.model.layouts.save(to: .standard)
      }
    }
    model.deleteLayout = { [weak self] name in
      guard let self else { return }
      self.model.layouts.layouts[name] = nil
      self.model.layouts.save(to: .standard)
      self.model.s.layoutShortcuts[name] = nil
      // Rules can't apply a layout that's gone.
      self.model.s.layoutRules.removeAll { $0.layout == name }
      if self.model.s.layoutOtherwise == name { self.model.s.layoutOtherwise = "" }
      if self.model.s.tidyLayout == name { self.model.s.tidyLayout = "" }
    }
    model.applyLayout = { [weak self] name in self?.applyLayout(named: name) }
    model.tuckKeys = { [weak self] keys in self?.status.tuck(keys) }
    model.copyDiagnostics = { [weak self] in
      guard let self else { return }
      Diagnostics.copy(state: .init(mode: String(describing: self.status.mode), misplaced: self.status.isMisplaced, offScreen: self.status.offScreen,
                                    tuckedCount: self.status.tucked.count, hiddenByNotch: self.status.hiddenByNotch.count,
                                    fill: self.status.fillSummary, restriction: self.status.restrictionSummary))
    }
    guide.onFinish = { [weak self] in self?.status.endGuide() }
    status.onTuckedChange = { [weak self] items in self?.model.tucked = items }
    status.onOpenedTucked = { [weak self] item in self?.recordOpen(item) }
    status.onScanned = { [weak self] items in
      guard let self, self.status.settings.suggestTucking else { return }
      if self.clicks.saw(items.map(\.key)) { self.clicks.save(to: .standard) }
    }
    clickWatch.onClick = { [weak self] key in
      guard let self else { return }
      self.clicks.clicked(key)
      self.clicks.save(to: .standard)
    }
    automation.apply = { [weak self] name in self?.applyLayout(named: name) }
    automation.busy = { [weak self] in self?.status.movingIcons ?? true }
    settingsWindow = SettingsWindow(model: model)
    status.onOpenSettings = { [weak self] pane in self?.settingsWindow.show(pane: pane) }

    panel = MenuPanel(model: panelModel, settings: model)
    panel.anchorInset = { [weak self] in self?.status.arrowPad ?? 0 }
    panelModel.toggle = { [weak self] in self?.status.toggle() }
    panelModel.toggleAll = { [weak self] in self?.status.toggleAll() }
    panelModel.openTucked = { [weak self] item in self?.status.openTucked(item) }
    panelModel.untuck = { [weak self] item in self?.status.untuck(item) }
    panelModel.dismissSuggestion = { [weak self] item in self?.dismissSuggestion(item) }
    panelModel.resetLayout = { [weak self] in self?.status.resetLayout() }
    panelModel.tuckAway = { [weak self] items in self?.status.tuck(Set(items.map(\.key))) }
    panelModel.applyLayout = { [weak self] name in self?.applyLayout(named: name) }
    panelModel.toggleCleanBar = { [weak self] in self?.status.toggleCleanBar() }
    panelModel.showForAWhile = { [weak self] item in self?.status.showForAWhile(item) }
    panelModel.dismissUnused = { [weak self] items in
      guard let self else { return }
      self.clicks.dismissed.formUnion(items.map(\.key))
      self.clicks.save(to: .standard)
      self.syncPanel()
    }
    panelModel.installUpdate = { [weak self] in
      guard let self, let r = self.updater.available else { return }
      self.updater.install(r)
    }
    updater.onChange = { [weak self] in self?.syncPanel() }
    checkWhatsNew(settings)
    panelModel.seeWhatsNew = { [weak self] in
      guard let self, let v = self.panelModel.whatsNew?.version else { return }
      NSWorkspace.shared.open(WhatsNew.releaseURL(v))
      self.whatsNewSeen()
    }
    panelModel.dismissWhatsNew = { [weak self] in self?.whatsNewSeen() }
    panelModel.openSettings = { [weak self] in self?.settingsWindow.show() }
    panelModel.showHelp = { [weak self] in self?.settingsWindow.show(pane: .hiding) }
    panelModel.openTuckedSettings = { [weak self] in self?.settingsWindow.show(pane: .tucked) }
    status.onToggleMenu = { [weak self] button in
      guard let self else { return }
      self.syncPanel()
      self.panel.toggle(under: button)
    }
    status.isMenuShown = { [weak self] in self?.panel.isShown ?? false }
    status.onStateChange = { [weak self] in self?.syncPanel() }
    syncWatchers()
    syncPanel()
    registerHotKeys(settings)
    watchDefaults()
    scheduleUpdateChecks()
    // New here: once the items are laid out, show what the divider is for.
    if !Guide.isDone {
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.showGuide() }
    }
    DistributedNotificationCenter.default().addObserver(
      forName: Self.showSettingsNote, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.settingsWindow.show() }
    }

    // Scriptable like the Omarchy version: `open "tuck://toggle"` and friends.
    NSAppleEventManager.shared().setEventHandler(
      self, andSelector: #selector(handleURL(_:withReply:)),
      forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
  }

  /// Opening Tuck again (Finder, Spotlight, Raycast) while it runs shows
  /// Settings: the way back when the arrow is out of reach, say behind the
  /// notch or with no shortcut set.
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    settingsWindow?.show()
    return false
  }

  /// After an update, the new version's highlights in the menu, once.
  private func checkWhatsNew(_ s: TuckSettings) {
    let d = UserDefaults.standard
    let current = appVersion
    defer { if panelModel.whatsNew == nil { d.set(current, forKey: WhatsNew.seenKey) } }
    // Updating from before Tuck noted versions: someone who finished the
    // first-run guide isn't new, so they see the news too.
    let lastSeen = d.string(forKey: WhatsNew.seenKey) ?? (Guide.isDone ? "0" : nil)
    guard s.showWhatsNew, WhatsNew.shouldShow(lastSeen: lastSeen, current: current),
          let log = WhatsNew.bundledChangelog() else { return }
    if let items = WhatsNew.card(changelog: log, version: current, english: WhatsNew.english) {
      panelModel.whatsNew = (current, items)
    }
  }

  private func whatsNewSeen() {
    UserDefaults.standard.set(appVersion, forKey: WhatsNew.seenKey)
    panelModel.whatsNew = nil
    syncPanel()
  }

  private func syncPanel() {
    panelModel.expanded = status.expanded
    panelModel.showingAll = status.mode == .all
    panelModel.hasHiddenSection = status.hasHiddenSection
    panelModel.misplaced = status.isMisplaced
    model?.menuBarHasNotch = status.menuBarScreen?.hasNotch ?? false
    model?.restriction = status.restrictionStatus
    panelModel.tucked = status.tucked.map(\.item)
    panelModel.newIconKeys = status.newIconKeys
    panelModel.tuckedAsIcons = status.settings.tuckedAsIcons
    let s = status.settings
    panelModel.hiddenByNotch = s.warnAboutNotch ? status.hiddenByNotch : []
    // Turned off while the news shows: it goes, as seen.
    if !s.showWhatsNew, panelModel.whatsNew != nil {
      panelModel.whatsNew = nil
      UserDefaults.standard.set(appVersion, forKey: WhatsNew.seenKey)
    }
    panelModel.pausedForCall = MenuPanel.showsCallNote(status.restrictionStatus, expanded: status.expanded,
                                                       wanted: s.explainCallPause)
    panelModel.cleanBar = status.cleanBar
    panelModel.cleanBarAvailable = s.hideWithMacOS && MenuBarRestriction.isAvailable && status.cleanBarWorks
    panelModel.showForMinutes = status.canScan ? s.showForMinutes : 0
    panelModel.layouts = s.layoutsInMenu && status.canScan ? model?.layouts.names ?? [] : []
    let shown = status.shownItems
    panelModel.unused = s.suggestTucking && status.canScan
      ? clicks.unused(among: shown.map(\.key)).compactMap { key in shown.first { $0.key == key } } : []
    let tuckedKeys = panelModel.tucked.map(\.key)
    panelModel.suggestion = s.suggestUntuck ? usage.suggestion(among: tuckedKeys).flatMap { key in
      panelModel.tucked.first { $0.key == key }
    } : nil
    panelModel.update = updater.available?.version
    model?.misplaced = status.isMisplaced
    // Accessibility may have been allowed since: start what needs it.
    if model != nil { syncWatchers() }
    panel?.refresh()
  }

  /// The click watch and the layout rules run only while they're wanted
  /// and can work (tracking on, Accessibility allowed).
  private func syncWatchers() {
    let s = status.settings
    clickWatch.watch(s.suggestTucking && status.canScan)
    let rulesChanged = automation.rules != s.layoutRules || automation.otherwise != s.layoutOtherwise || automation.tidy != s.tidyLayout
    automation.rules = s.layoutRules
    automation.otherwise = s.layoutOtherwise
    automation.tidy = s.tidyLayout
    if status.canScan && (!s.layoutRules.isEmpty || !s.layoutOtherwise.isEmpty || !s.tidyLayout.isEmpty) {
      if automation.isOn { if rulesChanged { automation.rulesChanged() } } else { automation.start() }
    } else {
      automation.stop()
    }
  }

  private func registerHotKeys(_ s: TuckSettings) {
    // Icon shortcuts first, so the main one never clashes with a stale one.
    hotKeys.unregisterIcons()
    model.hotKeyStatus = hotKeys.register(.toggle, s.toggleCombo, .init(
      pressed: { [weak self] in self?.status.hotKeyPressed() },
      released: { [weak self] in self?.status.hotKeyReleased() }))
    model.quickOpenStatus = hotKeys.register(.quickOpen, s.effectiveQuickOpenHotKey.combo, .init(
      pressed: { [weak self] in self?.status.quickOpen() }))
    let taken = [s.toggleCombo, s.effectiveQuickOpenHotKey.combo]
    var iconStatus: [String: HotKeys.Status] = [:]
    // They open tucked icons found through Accessibility: nothing to do
    // without tracking, so not registered then.
    for (key, n) in s.iconShortcuts where s.trackTucked {
      let combo = HotKeyCombo.iconSlot(n)
      guard !taken.contains(combo) else { iconStatus[key] = .taken; continue }
      iconStatus[key] = hotKeys.register(.icon(n), combo, .init(
        pressed: { [weak self] in self?.status.openTucked(key: key) }))
    }
    model.iconShortcutStatus = iconStatus
    // Layouts move icons found through Accessibility too.
    var layoutStatus: [String: HotKeys.Status] = [:]
    for (name, n) in s.layoutShortcuts where s.trackTucked {
      let combo = HotKeyCombo.layoutSlot(n)
      guard !taken.contains(combo) else { layoutStatus[name] = .taken; continue }
      layoutStatus[name] = hotKeys.register(.layout(n), combo, .init(
        pressed: { [weak self] in self?.applyLayout(named: name) }))
    }
    model.layoutShortcutStatus = layoutStatus
  }

  /// Applies a saved layout by name (Settings, or tuck://layout/<name>).
  private func applyLayout(named name: String) {
    guard let want = IconLayouts.load(from: .standard).layouts[name] else { return }
    status.applyLayout(want)
  }

  private func showGuide() {
    status.beginGuide()
    // After the bar has relaid out with the divider showing.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
      guard let self else { return }
      // No divider to point at: don't leave Tuck held open for nothing.
      guard let button = self.status.dividerButton, self.guide.show(under: button) else {
        self.status.endGuide()
        return
      }
    }
  }

  // MARK: - updates (opt-in)

  private func scheduleUpdateChecks() {
    updater.scheduleChecks(status.settings.autoCheckUpdates) { [weak self] release in
      guard let self, self.status.settings.autoInstallUpdates, Updater.canInstallInPlace else { return }
      self.updater.install(release)
    }
  }

  // MARK: - usage suggestions

  private func recordOpen(_ item: BarItem) {
    // Off means off: nothing is counted, not just nothing suggested.
    guard status.settings.suggestUntuck else { return }
    usage.record(item.key)
    usage.save(to: .standard)
    syncPanel()
  }

  private func forgetUsage() {
    usage = UsageLog()
    usage.save(to: .standard)
    clicks = ClickLog()
    clicks.save(to: .standard)
    syncPanel()
  }

  private func dismissSuggestion(_ item: BarItem) {
    usage.dismissed.insert(item.key)
    usage.save(to: .standard)
    syncPanel()
  }

  // MARK: - live `defaults write`

  /// Settings written with `defaults write` apply at once, no restart.
  /// Key-value observing on UserDefaults reports changes made by other
  /// processes too; a burst of them reloads once.
  private func watchDefaults() {
    for key in TuckSettings.Key.all {
      UserDefaults.standard.addObserver(self, forKeyPath: key, options: [], context: nil)
    }
  }

  override nonisolated func observeValue(forKeyPath keyPath: String?, of object: Any?,
                                         change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
    DispatchQueue.main.async {
      MainActor.assumeIsolated { self.scheduleDefaultsReload() }
    }
  }

  private func scheduleDefaultsReload() {
    defaultsReload?.cancel()
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        guard let self, let model = self.model else { return }
        let fresh = TuckSettings.load(from: .standard)
        if fresh != model.s { model.s = fresh }
      }
    }
    defaultsReload = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
  }

  /// tuck://toggle, expand, collapse, all, quickopen, settings, menu,
  /// diagnostics, layout/<name>, reset-layout, guide, help, clean
  @objc private func handleURL(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
    guard let s = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
          let host = URL(string: s)?.host else { return }
    switch host {
    case "toggle": status.toggle()
    case "expand": status.expand()
    case "collapse": status.collapse()
    case "all": status.toggleAll()
    case "quickopen": status.quickOpen()
    case "settings": settingsWindow.show()
    case "menu": status.showMenu()
    case "diagnostics": model.copyDiagnostics()
    case "reset-layout": status.resetLayout()
    case "guide": showGuide()
    case "help": Help.open()
    case "clean": status.toggleCleanBar()
    case "layout": if let name = IconLayouts.name(fromLinkPath: URL(string: s)?.path ?? "") { applyLayout(named: name) }
    default: break
    }
  }

  // Quitting with icons pushed off screen would leave them hidden until the
  // divider is gone; it goes with the app, but expand first to be tidy.
  func applicationWillTerminate(_ notification: Notification) { status?.expand() }
}

// Top-level code runs on the main thread; say so to the compiler.
MainActor.assumeIsolated {
  let app = NSApplication.shared
  let delegate = AppDelegate()
  app.delegate = delegate
  app.setActivationPolicy(.accessory)
  app.run()
}
