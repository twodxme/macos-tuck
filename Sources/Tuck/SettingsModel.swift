import AppKit
import ServiceManagement
import SwiftUI

/// Observable wrapper the settings window binds to; every change is saved
/// and pushed to the status controller at once.
@MainActor
final class SettingsModel: ObservableObject {
  @Published var s: TuckSettings {
    didSet {
      guard s != oldValue else { return }
      s.save(to: .standard)
      if s.spacing != oldValue.spacing { SettingsModel.applySpacing(s.spacing) }
      onChange(s)
    }
  }
  @Published var launchAtLogin: Bool
  @Published var loginError: String?
  @Published var tucked: [BarItem] = []
  @Published var trusted = TuckedScanner.isTrusted
  /// The menu bar is on a display with a notch, where the fill isn't needed.
  @Published var menuBarHasNotch = false
  /// Hiding with macOS 27's restriction: what it's doing.
  @Published var restriction: RestrictionStatus = .off
  @Published var pane: SettingsPane = .general
  @Published var hotKeyStatus: HotKeys.Status = .off
  @Published var quickOpenStatus: HotKeys.Status = .off
  @Published var iconShortcutStatus: [String: HotKeys.Status] = [:]
  @Published var layoutShortcutStatus: [String: HotKeys.Status] = [:]
  @Published var misplaced = false
  @Published var repairing = false
  var onChange: (TuckSettings) -> Void = { _ in }
  var untuck: (BarItem) -> Void = { _ in }
  var refreshTucked: () -> Void = {}
  var resetLayout: () -> Void = {}
  var retryRestriction: () -> Void = {}
  var forgetUsage: () -> Void = {}
  var showGuide: () -> Void = {}
  @Published var layouts = IconLayouts()
  var saveLayout: (String) -> Void = { _ in }
  var deleteLayout: (String) -> Void = { _ in }
  var applyLayout: (String) -> Void = { _ in }
  var copyDiagnostics: () -> Void = {}
  /// Tucks these icons away (by `BarItem.key`), leaving the rest.
  var tuckKeys: (Set<String>) -> Void = { _ in }
  @Published var backupMessage: String?
  @Published var switchState = SwitchState.idle

  let updater: Updater

  init(settings: TuckSettings, updater: Updater) {
    self.updater = updater
    s = settings
    launchAtLogin = SMAppService.mainApp.status == .enabled
  }

  func setLaunchAtLogin(_ on: Bool) {
    do {
      if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
      loginError = nil
    } catch {
      loginError = L("Couldn't change it: %@. Move Tuck to /Applications and try again.", error.localizedDescription)
    }
    launchAtLogin = SMAppService.mainApp.status == .enabled
  }

  /// Writes (or removes) the macOS-wide spacing preferences for this Mac.
  /// Apps read them at launch, so they apply as apps relaunch.
  static func applySpacing(_ spacing: IconSpacing) {
    let app = kCFPreferencesAnyApplication, user = kCFPreferencesCurrentUser, host = kCFPreferencesCurrentHost
    let values = spacing.values
    CFPreferencesSetValue("NSStatusItemSpacing" as CFString, values.map { $0.spacing as CFNumber }, app, user, host)
    CFPreferencesSetValue("NSStatusItemSelectionPadding" as CFString, values.map { $0.padding as CFNumber }, app, user, host)
    CFPreferencesSynchronize(app, user, host)
  }

  /// Gives a layout the ⌃⌥⇧n shortcut (nil: none), taking it from
  /// whichever layout had it.
  func setLayoutShortcut(_ n: Int?, for name: String) {
    var map = s.layoutShortcuts.filter { $0.key != name && $0.value != n }
    if let n { map[name] = n }
    s.layoutShortcuts = map
  }

  /// Gives a tucked icon the ⌃⌥n shortcut (nil: none), taking it from
  /// whichever icon had it.
  func setShortcut(_ n: Int?, for item: BarItem) {
    var map = s.iconShortcuts.filter { $0.key != item.key && $0.value != n }
    if let n { map[item.key] = n }
    s.iconShortcuts = map
  }

  /// After an update, an ad-hoc signed Tuck no longer matches its old
  /// Accessibility entry, which stays switched on but does nothing. Forget
  /// the entry and ask again.
  func repairTrust() {
    repairing = true
    TuckedScanner.resetTrust { [weak self] in
      self?.repairing = false
      TuckedScanner.requestTrust()
    }
  }

  /// Drops the `customHotKey` expert key, back to the presets.
  func useHotKeyPresets() {
    UserDefaults.standard.removeObject(forKey: TuckSettings.Key.customHotKey)
    s.customHotKey = nil
  }

  static func openSystemSettings(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
  }

  // MARK: check for problems

  /// What Check for Problems found, or nil before it's been pressed.
  @Published var health: [HealthCheck.Finding]?

  func checkHealth() {
    trusted = TuckedScanner.isTrusted
    let other = AppVariant.isDev ? "com.twodxme.tuck" : "com.twodxme.tuck.dev"
    health = HealthCheck.findings(.init(
      restriction: restriction, hideUnkeepable: s.hideUnkeepable, misplaced: misplaced, trusted: trusted,
      needsTrust: s.trackTucked || s.hideWithMacOS,
      otherHider: HiderImport.running()?.0.name,
      otherTuckRunning: !NSRunningApplication.runningApplications(withBundleIdentifier: other).isEmpty,
      shortcutClash: hotKeyStatus == .system || hotKeyStatus == .taken,
      update: updater.available?.version,
      memoryMB: HealthCheck.footprintMB()))
  }

  func fix(_ fix: HealthCheck.Fix) {
    switch fix {
    case .hideUnkeepable: s.hideUnkeepable = true
    case .resetLayout: resetLayout()
    case .openAccessibility:
      TuckedScanner.requestTrust()
      Self.openSystemSettings("com.apple.preference.security?Privacy_Accessibility")
    case .retryRestriction: retryRestriction()
    case .update: if let r = updater.available { updater.install(r) }
    case .restart: _ = relaunchTuck()
    case .open(let p): pane = p
    }
    // Look again once the fix has had a moment to take.
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
      if self?.health != nil { self?.checkHealth() }
    }
  }
}

// MARK: - backup, and switching from another hider

extension SettingsModel {
  /// Saves Tuck's settings and layouts to a file the person picks.
  func backUpSettings() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = L("Tuck Settings") + ".plist"
    panel.allowedContentTypes = [.propertyList]
    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try SettingsBackup.export(from: .standard).write(to: url, options: .atomic)
      backupMessage = L("Saved.")
    } catch {
      backupMessage = error.localizedDescription
    }
  }

  /// Replaces Tuck's settings and layouts with a backup's.
  func restoreSettings() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.propertyList]
    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try SettingsBackup.restore(Data(contentsOf: url), into: .standard)
      s = TuckSettings.load(from: .standard)
      layouts = IconLayouts.load(from: .standard)
      backupMessage = L("Loaded. Layouts name icons by app, so ones from apps this Mac doesn't have are left alone.")
    } catch {
      backupMessage = error.localizedDescription
    }
  }

  /// Looks for the icons another hider hides (it must be showing them).
  func lookForHiddenIcons() {
    guard let (hider, app) = HiderImport.running() else { switchState = .idle; return }
    guard s.trackTucked, TuckedScanner.isTrusted else { switchState = .needsTracking; return }
    switchState = .looking
    TuckedScanner.scan { [weak self] found in
      let hidden = HiderImport.hidden(in: found.map(\.item), hiderPID: app.processIdentifier)
      self?.switchState = hidden.isEmpty ? .noneShown(hider.name) : .found(hider.name, hidden)
    }
  }

  /// Quits the other hider, takes over its settings Tuck shares, then
  /// tucks away the icons it hid.
  func switchFromOtherHider(_ items: [BarItem]) {
    guard let (hider, app) = HiderImport.running() else { switchState = .idle; return }
    switchState = .switching
    HiderImport.quit(app) { [weak self] quit in
      guard let self else { return }
      guard quit else { self.switchState = .failed(hider.name); return }
      var copy = self.s
      HiderImport.copySettings(from: hider, into: &copy)
      self.s = copy
      // Give the bar a moment to close the gap its divider left.
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
        self?.tuckKeys(Set(items.map(\.key)))
        self?.switchState = .done(hider.name, items.count)
      }
    }
  }
}

/// Where switching from another hider has got to (Settings → General).
enum SwitchState: Equatable {
  case idle, needsTracking, looking, switching
  case noneShown(String)
  case found(String, [BarItem])
  case done(String, Int)
  case failed(String)
}
