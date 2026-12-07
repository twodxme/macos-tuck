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


// MARK: - settings window

enum SettingsPane: String, CaseIterable, Identifiable {
  case general, hiding, tucked, appearance, about
  var id: String { rawValue }

  var title: String {
    switch self {
    case .general: return L("General")
    case .hiding: return L("Hiding")
    case .tucked: return L("Tucked Icons")
    case .appearance: return L("Appearance")
    case .about: return L("About")
    }
  }

  var symbol: String {
    switch self {
    case .general: return "gearshape"
    case .hiding: return "eye.slash"
    case .tucked: return "list.bullet"
    case .appearance: return "paintbrush"
    case .about: return "info.circle"
    }
  }
}

struct SettingsView: View {
  @ObservedObject var model: SettingsModel

  var body: some View {
    HStack(spacing: 0) {
      Sidebar(pane: $model.pane)
        .frame(width: 184)
      Divider()
      Group {
        switch model.pane {
        case .general: GeneralPane(model: model)
        case .hiding: HidingPane(model: model)
        case .tucked: TuckedPane(model: model)
        case .appearance: AppearancePane(model: model)
        case .about: AboutPane(model: model)
        }
      }
      .formStyle(.grouped)
      .padding(.top, 22) // clear of the transparent title bar
      .frame(width: 660 - 185, alignment: .top)
      .frame(maxHeight: .infinity, alignment: .top)
      .background(Color(nsColor: .windowBackgroundColor))
    }
    .frame(width: 660, height: 500)
    .ignoresSafeArea()
  }
}

// MARK: sidebar

private struct Sidebar: View {
  @Binding var pane: SettingsPane

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 10) {
        TuckLogo(size: 30)
        VStack(alignment: .leading, spacing: 1) {
          Text(L("Tuck")).font(.system(size: 14, weight: .semibold))
          Text(L("Version %@", appVersion)).font(.system(size: 11)).foregroundStyle(.secondary)
        }
      }
      .padding(.horizontal, 10)
      .padding(.top, 46)
      .padding(.bottom, 14)

      ForEach(SettingsPane.allCases) { p in
        SidebarRow(pane: p, selected: pane == p) { pane = p }
      }
      Spacer()
    }
    .padding(.horizontal, 10)
    .frame(maxHeight: .infinity)
    .background(VisualEffect(material: .sidebar, state: .followsWindowActiveState))
  }
}

private struct SidebarRow: View {
  let pane: SettingsPane
  let selected: Bool
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 9) {
        Image(systemName: pane.symbol)
          .font(.system(size: 12, weight: .medium))
          .foregroundStyle(selected ? Color.white : Color.accentColor)
          .frame(width: 22, height: 22)
          .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(selected ? Color.accentColor : Color.accentColor.opacity(0.14)))
        Text(pane.title).font(.system(size: 13))
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 6)
      .frame(height: 32)
      .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
        .fill(Color.primary.opacity(selected ? 0.1 : hovering ? 0.05 : 0)))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    // The selection highlight already shows where you are; a focus ring on
    // top of it just looks like a glitch.
    .focusable(false)
    .onHover { hovering = $0 }
    .accessibilityAddTraits(selected ? [.isSelected] : [])
  }
}

// MARK: panes

private struct GeneralPane: View {
  @ObservedObject var model: SettingsModel

  var body: some View {
    Form {
      Section {
        Picker(L("Open on"), selection: $model.s.openOn) {
          ForEach(OpenOn.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 260, alignment: .trailing)
        Picker(L("Shortcut"), selection: $model.s.hotKey) {
          ForEach(HotKeyPreset.allCases) { Text($0.label).tag($0) }
        }
        .disabled(model.s.customHotKey != nil)
        if model.s.customHotKey != nil {
          HStack {
            Text(L("Using the custom shortcut set with defaults write (customHotKey)."))
              .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button(L("Use a Preset")) { model.useHotKeyPresets() }
              .controlSize(.small)
          }
        }
        if model.hotKeyStatus == .system {
          Text(L("macOS uses this shortcut itself (Keyboard Shortcuts in System Settings), so it won't reach Tuck. Pick another."))
            .font(.caption).foregroundStyle(.red)
        } else if model.hotKeyStatus == .taken {
          Text(L("Another of Tuck's shortcuts uses this combination. Pick another."))
            .font(.caption).foregroundStyle(.red)
        }
      } header: {
        SectionTitle(L("Opening"))
      } footer: {
        Caption(L("Tap the shortcut to show or hide. Hold it to peek: icons tuck away again when you let go."))
      }

      UpdatesSection(model: model, updater: model.updater)

      Section {
        Toggle(L("Start open"), isOn: $model.s.startOpen)
        Toggle(L("Launch at login"), isOn: Binding(
          get: { model.launchAtLogin },
          set: { model.setLaunchAtLogin($0) }
        ))
        if let err = model.loginError {
          Text(err).font(.caption).foregroundStyle(.red)
        }
      } header: {
        SectionTitle(L("Startup"))
      }
    }
  }
}

private struct HidingPane: View {
  @ObservedObject var model: SettingsModel
  private var hover: Bool { model.s.openOn == .hover }

  /// What hiding with macOS's restriction is up to, so a fallback to the
  /// divider (and its « button) doesn't pass unexplained.
  @ViewBuilder private var restrictionStatusRow: some View {
    let (color, text): (Color, String) = switch model.restriction {
    case .off: (.secondary, "")
    case .unavailable: (.secondary, L("Needs macOS 27: Tuck uses its divider"))
    case .needsAccess: (.orange, L("Needs Accessibility permission"))
    case .paused: (.secondary, L("Paused while a camera or microphone is on, so its indicator stays"))
    case .learning: (.secondary, L("Learning which icons are shown…"))
    case .ready, .hiding: (.green, L("macOS takes tucked icons off the menu bar"))
    case .blocked(let names): (.orange, names.isEmpty
      ? L("An app right of the arrow can't stay on the menu bar while macOS hides the others, so Tuck uses its divider. Updating it usually fixes this.")
      : L("%@ can't stay on the menu bar while macOS hides the others, so Tuck uses its divider. Updating it usually fixes this.",
          ListFormatter.localizedString(byJoining: names)))
    case .hidingAnyway(let names): (.green, names.isEmpty
      ? L("macOS takes tucked icons off the menu bar, and an app it can't keep too while tucked away")
      : L("macOS takes tucked icons off the menu bar, and %@ too while tucked away",
          ListFormatter.localizedString(byJoining: names)))
    }
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Circle().fill(color).frame(width: 8, height: 8)
      Text(text).font(.caption).fixedSize(horizontal: false, vertical: true)
      Spacer()
      if model.restriction == .needsAccess {
        Button(L("Open Settings…")) {
          TuckedScanner.requestTrust()
          SettingsModel.openSystemSettings("com.apple.preference.security?Privacy_Accessibility")
        }
        .controlSize(.small)
      } else if case .blocked = model.restriction {
        Button(L("Try Again")) { model.retryRestriction() }
          .controlSize(.small)
      }
    }
    .accessibilityElement(children: .combine)
  }

  /// macOS's restriction hides tucked icons (or is ready to): the fill then
  /// only matters open, for the always-hidden section.
  private var macOSHides: Bool {
    switch model.restriction {
    case .ready, .hiding, .hidingAnyway: true
    default: false
    }
  }

  /// The fill's switch, with what it's doing. When it has nothing to do,
  /// that's said under its name, in one row, rather than in a row of its own.
  @ViewBuilder private var fillRows: some View {
    let idle: String? = !model.s.fillWithoutNotch ? nil
      : macOSHides && !model.s.alwaysHidden ? L("Not needed: macOS takes tucked icons off the menu bar")
      : model.trusted && model.menuBarHasNotch ? L("Not needed here: this display has a notch")
      : nil
    Toggle(isOn: $model.s.fillWithoutNotch) {
      VStack(alignment: .leading, spacing: 2) {
        Text(L("Fill the menu bar on displays without a notch"))
        if let idle { Text(idle).font(.caption).foregroundStyle(.secondary) }
      }
    }
    .help(L("Keeps tucked icons from showing at the far left of a wide display. Needs Accessibility, to measure the app menu."))
    if model.s.fillWithoutNotch, idle == nil {
      // What it's doing, so a missing permission doesn't pass for the
      // old far-left icons coming back.
      HStack(spacing: 8) {
        Circle()
          .fill(model.trusted ? Color.green : Color.orange)
          .frame(width: 8, height: 8)
        Text(model.trusted ? L("Sizing the divider to the front app's menu") : L("Needs Accessibility permission"))
          .font(.caption)
        Spacer()
        if !model.trusted {
          Button(L("Open Settings…")) {
            TuckedScanner.requestTrust()
            SettingsModel.openSystemSettings("com.apple.preference.security?Privacy_Accessibility")
          }
          .controlSize(.small)
        }
      }
      .accessibilityElement(children: .combine)
    }
  }

  /// For an app macOS can't keep: hide it too while tucked away, rather
  /// than fall back to the divider and its « button.
  private var hideUnkeepableToggle: some View {
    Toggle(L("Hide those icons too while tucked away"), isOn: $model.s.hideUnkeepable)
      .help(L("Avoids the « button at the left of the menu bar. When Tuck is open, the app's icons show as usual."))
  }

  var body: some View {
    Form {
      Section {
        BarDiagram(alwaysHidden: model.s.alwaysHidden)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 4)
      } header: {
        SectionTitle(L("How it works"))
      } footer: {
        HStack {
          Caption(L("Hold ⌘ and drag a menu bar icon left of Tuck's divider ( | ) to tuck it, right of the arrow to bring it back."))
          Spacer()
          Button(L("Show Me")) { model.showGuide() }
            .controlSize(.small)
            .help(L("Point out the divider in the menu bar"))
        }
      }

      Section {
        Toggle(L("Tuck away automatically"), isOn: $model.s.autoHide)
          .disabled(hover)
        if model.s.autoHide && !hover {
          Stepper(value: $model.s.autoHideSeconds, in: TuckSettings.secondsRange) {
            HStack {
              Text(L("After"))
              Spacer()
              Text(model.s.autoHideSeconds == 1 ? L("1 second") : L("%d seconds", model.s.autoHideSeconds))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
          }
        }
        Toggle(L("Tuck away when I switch apps"), isOn: $model.s.collapseOnAppSwitch)
          .disabled(hover)
        Toggle(L("Open while ⌘-dragging menu bar icons"), isOn: $model.s.openWhileDragging)
      } header: {
        SectionTitle(L("Tucking away"))
      } footer: {
        Caption(hover
                ? L("In hover mode Tuck closes once the pointer leaves the menu bar.")
                : L("Tuck never closes under the pointer or while a menu is open."))
      }

      Section {
        Toggle(L("Stay open on displays without a notch"), isOn: $model.s.keepOpenWithoutNotch)
        Toggle(L("Take tucked icons off the menu bar"), isOn: $model.s.hideWithMacOS)
          .help(L("On macOS 27, macOS itself hides tucked icons, so it shows no « button for them at the left of the menu bar. Needs Accessibility, to see which icons are shown."))
        if model.s.hideWithMacOS, model.restriction != .off {
          restrictionStatusRow
          if case .blocked = model.restriction { hideUnkeepableToggle }
          if case .hidingAnyway = model.restriction { hideUnkeepableToggle }
        }
        fillRows
      } header: {
        SectionTitle(L("Displays without a notch"))
      }

      Section {
        Toggle(L("Add an always-hidden section"), isOn: $model.s.alwaysHidden)
      } header: {
        SectionTitle(L("Always hidden"))
      } footer: {
        Caption(L("Icons left of the dashed divider stay hidden even when Tuck is open. ⌥-click the arrow to show them."))
      }

      Section {
        HStack {
          Text(model.misplaced ? L("The divider is right of the arrow") : L("Arrow and divider"))
            .foregroundStyle(model.misplaced ? Color.orange : Color.primary)
          Spacer()
          Button(L("Reset Layout")) { model.resetLayout() }
        }
      } header: {
        SectionTitle(L("Layout"))
      } footer: {
        Caption(L("Puts Tuck's arrow and divider back in order, divider on the left. Your other icons stay where they are."))
      }
    }
  }
}

private struct TuckedPane: View {
  @ObservedObject var model: SettingsModel

  var body: some View {
    Form {
      Section {
        Toggle(L("Count and list tucked icons"), isOn: $model.s.trackTucked)
        if model.s.trackTucked {
          HStack(spacing: 8) {
            Circle()
              .fill(model.trusted ? Color.green : Color.orange)
              .frame(width: 8, height: 8)
            Text(model.trusted ? L("Accessibility allowed") : L("Needs Accessibility permission"))
            Spacer()
            if !model.trusted {
              Button(L("Open Settings…")) {
                TuckedScanner.requestTrust()
                SettingsModel.openSystemSettings("com.apple.preference.security?Privacy_Accessibility")
              }
              .controlSize(.small)
            }
          }
          .accessibilityElement(children: .combine)
          if !model.trusted {
            HStack {
              Text(L("Already switched on, but still not working?"))
                .font(.caption).foregroundStyle(.secondary)
              Spacer()
              Button(model.repairing ? L("Repairing…") : L("Repair Permission")) { model.repairTrust() }
                .controlSize(.small)
                .disabled(model.repairing)
                .help(L("Removes Tuck's old Accessibility entry, left behind by an update, and asks again"))
            }
          }
        }
      } header: {
        SectionTitle(L("Tracking"))
      } footer: {
        Caption(L("Accessibility lets Tuck see which icons are tucked and move them for you. Nothing leaves your Mac."))
      }

      if model.s.trackTucked && model.trusted {
        Section {
          Toggle(L("Show count on the arrow"), isOn: $model.s.showCount)
          Toggle(L("Show new icons when apps add them"), isOn: $model.s.revealNewIcons)
            .help(L("macOS puts a new app's icon behind the divider; Tuck peeks so you see it"))
          Toggle(L("Warn about icons hidden behind the notch"), isOn: $model.s.warnAboutNotch)
          HStack {
            Toggle(L("Suggest untucking icons I open often"), isOn: $model.s.suggestUntuck)
            Spacer()
            Button(L("Forget")) { model.forgetUsage() }
              .controlSize(.small)
              .accessibilityLabel(L("Forget open counts"))
              .help(L("Clear the open counts and the suggestions you turned down"))
          }
          Picker(L("Quick open shortcut"), selection: $model.s.quickOpenHotKey) {
            ForEach(HotKeyPreset.allCases) { Text($0.label).tag($0) }
          }
          if model.s.quickOpenHotKey != .none && model.s.effectiveQuickOpenHotKey == .none {
            Text(L("Same as the main shortcut, so it's off.")).font(.caption).foregroundStyle(.red)
          } else if model.quickOpenStatus == .system {
            Text(L("macOS uses this shortcut itself, so it won't reach Tuck.")).font(.caption).foregroundStyle(.red)
          } else if model.quickOpenStatus == .taken {
            Text(L("Another of Tuck's shortcuts uses this combination.")).font(.caption).foregroundStyle(.red)
          }
        } header: {
          SectionTitle(L("Options"))
        }

        Section {
          if model.tucked.isEmpty {
            Text(L("Nothing tucked, or Tuck hasn't looked yet."))
              .foregroundStyle(.secondary)
          }
          ForEach(Array(model.tucked.enumerated()), id: \.offset) { _, item in
            HStack(spacing: 8) {
              BarItemIcon(item: item)
              Text(item.displayName).lineLimit(1).truncationMode(.tail)
              Spacer()
              if let st = model.iconShortcutStatus[item.key], st == .taken || st == .system {
                Image(systemName: "exclamationmark.triangle.fill")
                  .foregroundStyle(.orange)
                  .help(st == .system ? L("macOS uses this shortcut itself") : L("Another of Tuck's shortcuts uses this combination"))
                  .accessibilityLabel(st == .system ? L("Shortcut used by macOS") : L("Shortcut clashes with another of Tuck's"))
              }
              Picker(L("Shortcut"), selection: Binding(
                get: { model.s.iconShortcuts[item.key] ?? 0 },
                set: { model.setShortcut($0 == 0 ? nil : $0, for: item) }
              )) {
                Text(L("No shortcut")).tag(0)
                ForEach(Array(TuckSettings.iconSlots), id: \.self) { n in Text("⌃⌥\(n)").tag(n) }
              }
              .labelsHidden()
              .controlSize(.small)
              .frame(width: 112)
              .accessibilityLabel(L("Shortcut for %@", item.displayName))
              .help(L("A shortcut that opens this icon's menu without untucking it"))
              Button(L("Untuck")) { model.untuck(item) }
                .controlSize(.small)
                .accessibilityLabel(L("Untuck %@", item.displayName))
            }
          }
        } header: {
          HStack {
            SectionTitle(L("Tucked now"))
            Spacer()
            Button {
              model.refreshTucked()
            } label: {
              Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help(L("Refresh the list"))
            .accessibilityLabel(L("Refresh the list"))
          }
        }

        if !model.s.iconShortcuts.isEmpty {
          Section {
            ForEach(model.s.iconShortcuts.sorted { $0.value < $1.value }, id: \.key) { key, n in
              HStack {
                Text("⌃⌥\(n)").monospacedDigit().frame(width: 40, alignment: .leading)
                Text(model.tucked.first { $0.key == key }?.displayName ?? displayName(forKey: key))
                  .lineLimit(1).truncationMode(.tail)
                if !model.tucked.contains(where: { $0.key == key }) {
                  Text(L("not tucked now")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L("Remove")) { model.s.iconShortcuts[key] = nil }
                  .controlSize(.small)
                  .accessibilityLabel(L("Remove shortcut %@", "⌃⌥\(n)"))
              }
            }
          } header: {
            SectionTitle(L("Icon shortcuts"))
          } footer: {
            Caption(L("Each opens its icon's menu, tucked or not. Set them in the list above."))
          }
        }

        LayoutsSection(model: model)
      }
    }
  }
}

private struct AppearancePane: View {
  @ObservedObject var model: SettingsModel
  /// The emoji tile is picked: its field shows even while emptied for a
  /// new one (the arrow comes back only when another tile is picked).
  @State private var emojiPicked = false
  @FocusState private var emojiFocused: Bool

  private var emoji: Binding<String> {
    Binding(get: { model.s.arrowEmoji }, set: { model.s.arrowEmoji = TuckSettings.arrowEmoji(from: $0) })
  }

  var body: some View {
    Form {
      Section {
        ArrowPreview(s: model.s)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 2)
        HStack(spacing: 8) {
          ForEach(IconStyle.allCases) { style in
            ArrowTile(label: style == .double ? L("Double") : style.label, accessibility: style.label,
                      selected: !emojiPicked && model.s.iconStyle == style) {
              emojiPicked = false
              model.s.arrowEmoji = ""
              model.s.iconStyle = style
            } glyph: {
              Image(systemName: style.symbols.left).font(.system(size: 15, weight: .semibold))
            }
          }
          ArrowTile(label: L("Emoji"), accessibility: L("Emoji"), selected: emojiPicked) {
            emojiPicked = true
            if model.s.arrowEmoji.isEmpty { model.s.arrowEmoji = "🙂" }
            emojiFocused = true
          } glyph: {
            Text(verbatim: model.s.arrowEmoji.isEmpty ? "🙂" : model.s.arrowEmoji).font(.system(size: 17))
          }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 2)
        if emojiPicked {
          HStack {
            Text(L("Emoji"))
            Spacer()
            TextField(L("Emoji"), text: emoji)
              .labelsHidden()
              .textFieldStyle(.roundedBorder)
              .multilineTextAlignment(.center)
              .frame(width: 44)
              .focused($emojiFocused)
            Button(L("Choose…")) {
              emojiFocused = true
              DispatchQueue.main.async { NSApp.orderFrontCharacterPalette(nil) }
            }
            .controlSize(.small)
          }
          .help(L("Type or choose an emoji (or any character) to show in place of the arrow."))
          Toggle(L("Fade it while open"), isOn: $model.s.fadeEmojiWhenOpen)
            .help(L("An emoji doesn't turn around like the arrow, so fading it shows whether Tuck is open."))
        }
      } header: {
        SectionTitle(L("Arrow"))
      }

      Section {
        Toggle(L("Show divider while open"), isOn: $model.s.showDivider)
        Toggle(L("Show tooltip on the arrow"), isOn: $model.s.showTooltip)
      } header: {
        SectionTitle(L("Menu bar"))
      }

      Section {
        Picker(L("Icon spacing"), selection: $model.s.spacing) {
          ForEach(IconSpacing.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: .infinity)
      } header: {
        SectionTitle(L("Spacing"))
      } footer: {
        Caption(L("Changes spacing for every app's icon, so more fit beside the notch. Apps pick it up when they relaunch; log out to apply it everywhere."))
      }
    }
    .onAppear { emojiPicked = !model.s.arrowEmoji.isEmpty }
  }
}

private struct AboutPane: View {
  @ObservedObject var model: SettingsModel
  @State private var copied = false

  var body: some View {
    VStack(spacing: 10) {
      TuckLogo(size: 64)
        .padding(.top, 36)
      Text(L("Tuck")).font(.system(size: 22, weight: .semibold))
      Text(L("Version %@", appVersion)).foregroundStyle(.secondary)
      Text(L("Tucks menu bar icons away behind an arrow.\nFree and open source, MIT License."))
        .multilineTextAlignment(.center)
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .padding(.top, 4)
      HStack(spacing: 10) {
        Button(L("GitHub")) { open("https://github.com/twodxme/macos-tuck") }
        Button(L("Report an Issue")) { open("https://github.com/twodxme/macos-tuck/issues") }
        Button(copied ? L("Copied") : L("Copy Diagnostics")) {
          model.copyDiagnostics()
          copied = true
          DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
        }
        .help(L("Copies versions, display setup, changed settings and Tuck's recent log, for a bug report. No icon or app names; nothing is sent."))
      }
      .padding(.top, 8)

      VStack(alignment: .leading, spacing: 4) {
        SectionTitle(L("Scripting"))
        Text(verbatim: "open \"tuck://toggle\"\nexpand · collapse · all · menu · quickopen · settings · diagnostics")
          .font(.system(size: 11, design: .monospaced))
          .foregroundStyle(.secondary)
          .lineSpacing(3)
          .fixedSize(horizontal: false, vertical: true)
          .textSelection(.enabled)
      }
      .padding(12)
      .frame(maxWidth: 400, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
      .padding(.top, 18)
    }
    .frame(maxWidth: .infinity)
  }

  private func open(_ s: String) {
    if let url = URL(string: s) { NSWorkspace.shared.open(url) }
  }
}

/// Saved layouts: which icons are tucked, by name, applied on demand or by
/// tuck://layout/<name> (from a Shortcuts automation, say, on a Focus).
private struct LayoutsSection: View {
  @ObservedObject var model: SettingsModel
  @State private var newName = ""

  var body: some View {
    Section {
      ForEach(model.layouts.names, id: \.self) { name in
        HStack {
          Text(name)
          Text(L("%d tucked", model.layouts.layouts[name]?.count ?? 0)).font(.caption).foregroundStyle(.secondary)
          Spacer()
          if let st = model.layoutShortcutStatus[name], st == .taken || st == .system {
            Image(systemName: "exclamationmark.triangle.fill")
              .foregroundStyle(.orange)
              .help(st == .system ? L("macOS uses this shortcut itself") : L("Another of Tuck's shortcuts uses this combination"))
              .accessibilityLabel(st == .system ? L("Shortcut used by macOS") : L("Shortcut clashes with another of Tuck's"))
          }
          Picker(L("Shortcut"), selection: Binding(
            get: { model.s.layoutShortcuts[name] ?? 0 },
            set: { model.setLayoutShortcut($0 == 0 ? nil : $0, for: name) }
          )) {
            Text(L("No shortcut")).tag(0)
            ForEach(Array(TuckSettings.iconSlots), id: \.self) { n in Text("⌃⌥⇧\(n)").tag(n) }
          }
          .labelsHidden()
          .controlSize(.small)
          .frame(width: 112)
          .accessibilityLabel(L("Shortcut for %@", name))
          .help(L("A shortcut that applies this layout"))
          Button(L("Apply")) { model.applyLayout(name) }
            .controlSize(.small)
            .accessibilityLabel(L("Apply %@", name))
          Button(L("Delete")) { model.deleteLayout(name) }
            .controlSize(.small)
            .accessibilityLabel(L("Delete %@", name))
        }
      }
      HStack {
        TextField(L("Name, like Work"), text: $newName)
          .textFieldStyle(.roundedBorder)
          .onSubmit(save)
        Button(L("Save Current")) { save() }
          .controlSize(.small)
          .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
          .help(L("Saves which icons are tucked right now under this name"))
      }
    } header: {
      SectionTitle(L("Layouts (experimental)"))
    } footer: {
      Caption(L("Apply moves icons across the divider for you, as does a layout's shortcut. To switch with a Focus or the time of day, make a Shortcuts automation that opens tuck://layout/Work."))
    }
  }

  private func save() {
    let name = newName.trimmingCharacters(in: .whitespaces)
    guard !name.isEmpty else { return }
    model.saveLayout(name)
    newName = ""
  }
}

/// Check for Updates, and the two opt-in switches.
private struct UpdatesSection: View {
  @ObservedObject var model: SettingsModel
  @ObservedObject var updater: Updater

  var body: some View {
    Section {
      HStack {
        status
        Spacer()
        if let r = updater.available, !isInstalling, updater.state != .checking {
          Button(L("Release Notes")) { NSWorkspace.shared.open(r.pageURL) }
            .controlSize(.small)
            .accessibilityLabel(L("Release notes for Tuck %@", r.version))
          Button(Updater.canInstallInPlace ? L("Install and Restart")
                 : Updater.installedWithHomebrew ? L("Copy brew Command") : L("Download")) { updater.install(r) }
            .controlSize(.small)
        } else {
          Button(L("Check Now")) { Task { await updater.check() } }
            .controlSize(.small)
            .disabled(updater.state == .checking || isInstalling)
        }
      }
      Toggle(L("Check for updates automatically"), isOn: $model.s.autoCheckUpdates)
      Toggle(L("Install updates automatically"), isOn: $model.s.autoInstallUpdates)
        .disabled(!model.s.autoCheckUpdates || !Updater.canInstallInPlace)
        .help(L("Only updates Tuck can verify install by themselves"))
    } header: {
      SectionTitle(L("Updates"))
    } footer: {
      Caption(Updater.canInstallInPlace
        ? L("Tuck asks GitHub for the latest release only when you click Check Now or turn on automatic checks, once a day. An update installs only if it's signed with Tuck's update key.")
        : L("Tuck asks GitHub for the latest release only when you click Check Now or turn on automatic checks, once a day. This copy can't replace itself (it isn't running from an app in a folder it can write to). ") + (Updater.installedWithHomebrew ? L("Update it with Homebrew: %@.", Updater.brewCommand) : L("Download opens it in your browser.")))
    }
  }

  private var isInstalling: Bool {
    if case .installing = updater.state { return true }
    return false
  }

  @ViewBuilder private var status: some View {
    switch updater.state {
    case .idle:
      Text(L("Version %@", Updater.currentVersion))
    case .checking:
      HStack(spacing: 6) { ProgressView().controlSize(.small); Text(L("Checking…")) }
    case .upToDate(let date):
      Text(L("Up to date, checked %@", date.formatted(date: .omitted, time: .shortened)))
    case .available(let r):
      Text(L("Tuck %@ is available", r.version)).foregroundStyle(Color.accentColor)
    case .installing(let r):
      HStack(spacing: 6) { ProgressView().controlSize(.small); Text(L("Installing %@…", r.version)) }
    case .failed(let message):
      Text(message).foregroundStyle(.red).lineLimit(2)
    case .note(let message):
      Text(message).foregroundStyle(.secondary).lineLimit(2)
    }
  }
}

// MARK: building blocks

private var appVersion: String {
  Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
}

private struct Caption: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View {
    Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
  }
}

private struct TuckLogo: View {
  let size: CGFloat
  var body: some View {
    // macOS hands back the icon already masked, with the icon grid's ~10%
    // transparent margin on each side, so draw it larger to fill `size`.
    Image(nsImage: NSApp.applicationIconImage)
      .resizable()
      .interpolation(.high)
      .frame(width: size * 1.24, height: size * 1.24)
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}

/// The arrow as it'll look in the menu bar, tucked away and open, beside
/// stand-in icons: picking a style or an emoji shows its effect here.
private struct ArrowPreview: View {
  let s: TuckSettings

  var body: some View {
    HStack(spacing: 18) {
      bar(open: false, caption: L("Tucked away"))
      bar(open: true, caption: L("Open"))
    }
    .accessibilityHidden(true)
  }

  private func bar(open: Bool, caption: String) -> some View {
    VStack(spacing: 5) {
      HStack(spacing: 7) {
        if open {
          dots(2)
          RoundedRectangle(cornerRadius: 1).fill(Color.primary.opacity(0.7)).frame(width: 2, height: 13)
        }
        glyph(open: open)
        dots(3)
      }
      .padding(.horizontal, 10)
      .frame(height: 24)
      .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.06)))
      Text(caption).font(.system(size: 10)).foregroundStyle(.secondary)
    }
  }

  @ViewBuilder private func glyph(open: Bool) -> some View {
    if s.arrowEmoji.isEmpty {
      Image(systemName: s.iconStyle.symbol(open: open)).font(.system(size: 11, weight: .bold))
    } else {
      Text(verbatim: s.arrowEmoji).font(.system(size: 13)).opacity(s.emojiAlpha(open: open))
    }
  }

  private func dots(_ n: Int) -> some View {
    ForEach(0..<n, id: \.self) { _ in
      RoundedRectangle(cornerRadius: 2).fill(Color.primary.opacity(0.3)).frame(width: 9, height: 9)
    }
  }
}

private struct ArrowTile<Glyph: View>: View {
  let label: String
  let accessibility: String
  let selected: Bool
  let action: () -> Void
  @ViewBuilder let glyph: () -> Glyph
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      VStack(spacing: 6) {
        glyph()
          .frame(height: 22)
        Text(label)
          .font(.system(size: 10))
          .lineLimit(1)
          .minimumScaleFactor(0.8)
          .foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity)
      .frame(height: 58)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(hovering ? 0.07 : 0.04)))
      .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
        .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: selected ? 1.5 : 0.5))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .accessibilityLabel(accessibility)
    .accessibilityAddTraits(selected ? [.isSelected] : [])
  }
}

/// A sketch of the menu bar sections, so the divider trick explains itself.
private struct BarDiagram: View {
  let alwaysHidden: Bool

  var body: some View {
    HStack(spacing: 6) {
      if alwaysHidden {
        Zone(label: L("Always hidden"), dots: 2, faded: true)
        Glyph("⋮")
      }
      Zone(label: L("Tucked"), dots: 3, faded: false)
      Glyph("|")
      Image(systemName: "chevron.left")
        .font(.system(size: 11, weight: .bold))
        .foregroundStyle(Color.accentColor)
        .frame(width: 22, height: 22)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(0.15)))
      Zone(label: L("Always shown"), dots: 3, faded: false)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(alwaysHidden
      ? L("Menu bar, left to right: always-hidden icons, dashed divider, tucked icons, divider, Tuck's arrow, always-shown icons.")
      : L("Menu bar, left to right: tucked icons, divider, Tuck's arrow, always-shown icons."))
  }

  private struct Zone: View {
    let label: String
    let dots: Int
    let faded: Bool
    var body: some View {
      VStack(spacing: 5) {
        HStack(spacing: 5) {
          ForEach(0..<dots, id: \.self) { _ in
            RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(faded ? 0.22 : 0.5)).frame(width: 12, height: 12)
          }
        }
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.06)))
        Text(label).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
      }
    }
  }

  private struct Glyph: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
      Text(text).font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary)
        .frame(height: 22)
        .padding(.bottom, 15)
    }
  }
}

@MainActor
final class SettingsWindow {
  private var window: NSWindow?
  private var observers: [NSObjectProtocol] = []
  private let model: SettingsModel

  init(model: SettingsModel) { self.model = model }

  /// Settings is built on demand and torn down on close: a closed window
  /// would otherwise keep its whole SwiftUI view graph (~7 MB) alive.
  func show(pane: SettingsPane? = nil) {
    if let pane { model.pane = pane }
    if window == nil {
      let host = NSHostingController(rootView: SettingsView(model: model))
      // Fixed size: left to itself the hosting controller adds the title
      // bar's height under the full-size content view.
      host.sizingOptions = []
      let w = SettingsNSWindow(contentViewController: host)
      w.title = L("Tuck Settings")
      // The sidebar runs up under the traffic lights.
      w.styleMask = [.titled, .closable, .fullSizeContentView]
      w.titlebarAppearsTransparent = true
      w.titleVisibility = .hidden
      w.isMovableByWindowBackground = true
      w.isReleasedWhenClosed = false
      w.setContentSize(NSSize(width: 660, height: 500))
      w.center()
      window = w
      let nc = NotificationCenter.default
      // Coming back from System Settings after granting Accessibility.
      observers.append(nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: w, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated {
          guard let self, self.model.trusted != TuckedScanner.isTrusted else { return }
          self.model.trusted = TuckedScanner.isTrusted
          if self.model.trusted && self.model.s.trackTucked { self.model.refreshTucked() }
        }
      })
      observers.append(nc.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.tearDown() }
      })
    }
    model.launchAtLogin = SMAppService.mainApp.status == .enabled
    model.trusted = TuckedScanner.isTrusted
    // The tucked list shows what the last scan found; a fresh one would
    // have to un-tuck the bar, so only the Refresh button asks for that.
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }

  private func tearDown() {
    observers.forEach(NotificationCenter.default.removeObserver)
    observers = []
    // Let the close finish before dropping the last reference.
    let w = window
    window = nil
    DispatchQueue.main.async { w?.contentViewController = nil }
  }
}

/// Tuck has no app menu (it lives in the menu bar), so nothing maps ⌘W to
/// Close; the window handles it itself.
private final class SettingsNSWindow: NSWindow {
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
       event.charactersIgnoringModifiers == "w" {
      performClose(nil)
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
}
