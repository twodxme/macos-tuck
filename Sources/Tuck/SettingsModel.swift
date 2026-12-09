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
}
