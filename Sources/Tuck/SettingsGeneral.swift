import AppKit
import SwiftUI

struct GeneralPane: View {
  @ObservedObject var model: SettingsModel

  var body: some View {
    Form {
      Section {
        Picker(L("Open on"), selection: $model.s.openOn) {
          ForEach(OpenOn.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        .fixedSize()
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
        Toggle(L("Show tucked icons at launch"), isOn: $model.s.startOpen)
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

      SwitchingSection(model: model)

      Section {
        HStack {
          Text(L("Settings file"))
          Spacer()
          Button(L("Back Up Settings…")) { model.backUpSettings() }
          Button(L("Load Settings…")) { model.restoreSettings() }
        }
        if let message = model.backupMessage {
          Text(message).font(.caption).foregroundStyle(.secondary)
        }
      } header: {
        SectionTitle(L("Backup"))
      } footer: {
        Caption(L("One file with your settings, shortcuts, layouts and rules, to keep or to load on another Mac. Open counts and click times stay on this Mac."))
      }
    }
  }
}

/// Switching from Hidden Bar, Ice or Dozer: shown while one of them runs.
private struct SwitchingSection: View {
  @ObservedObject var model: SettingsModel
  @State private var hider: HiderImport.Hider?

  var body: some View {
    Group {
      if let hider {
        Section {
          content(hider.name)
        } header: {
          SectionTitle(L("Switching from %@", hider.name))
        }
      }
    }
    .onAppear { hider = HiderImport.running()?.0 }
  }

  @ViewBuilder private func content(_ name: String) -> some View {
    switch model.switchState {
    case .idle, .noneShown, .needsTracking:
      Text(L("%@ is running too. Show its hidden icons, then Tuck can tuck the same ones away and quit %@ for you.", name, name))
        .fixedSize(horizontal: false, vertical: true)
      if case .noneShown = model.switchState {
        Text(L("No icons found left of %@'s divider. Show its hidden icons first, then look again.", name))
          .font(.caption).foregroundStyle(.orange)
      }
      if case .needsTracking = model.switchState {
        HStack {
          Text(L("Tuck needs “Count and list tucked icons” and Accessibility to see and move icons."))
            .font(.caption).foregroundStyle(.orange)
          Spacer()
          Button(L("Turn On")) { model.s.trackTucked = true }.controlSize(.small)
        }
      }
      Button(L("Find %@'s Hidden Icons", name)) { model.lookForHiddenIcons() }
    case .looking:
      ProgressView().controlSize(.small)
    case .found(_, let items):
      Text(items.count == 1 ? L("%@ hides 1 icon: %@.", name, MenuPanel.names(items))
                           : L("%@ hides %d icons: %@.", name, items.count, MenuPanel.names(items)))
        .fixedSize(horizontal: false, vertical: true)
      HStack {
        Button(L("Quit %@ and Tuck Them", name)) { model.switchFromOtherHider(items) }
        Button(L("Look Again")) { model.lookForHiddenIcons() }
      }
    case .switching:
      ProgressView().controlSize(.small)
    case .done(_, let n):
      Text(n == 1 ? L("Done: %@ quit and Tuck tucked 1 icon away. Remove %@ from your login items so it doesn't start again.", name, name)
                  : L("Done: %@ quit and Tuck tucked %d icons away. Remove %@ from your login items so it doesn't start again.", name, n, name))
        .fixedSize(horizontal: false, vertical: true)
    case .failed:
      Text(L("%@ didn't quit. Quit it yourself, then try again.", name))
        .foregroundStyle(.orange)
    }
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
      Toggle(L("Show what's new after an update"), isOn: $model.s.showWhatsNew)
      Toggle(isOn: $model.s.autoInstallUpdates) {
        // Why it's off, when it is, written where it can be read.
        Subtitled(L("Install updates automatically"),
                  !Updater.canInstallInPlace ? L("Move Tuck to your Applications folder to install updates from here.")
                  : !model.s.autoCheckUpdates ? L("Turn on automatic checks first.")
                  : L("Only updates signed with Tuck's update key install by themselves."))
      }
      .disabled(!model.s.autoCheckUpdates || !Updater.canInstallInPlace)
    } header: {
      SectionTitle(L("Updates"))
    } footer: {
      Caption(Updater.canInstallInPlace
        ? L("Tuck asks GitHub for the latest release only when you click Check Now or turn on automatic checks, once a day. An update installs only if it's signed with Tuck's update key.")
        : Updater.installedWithHomebrew
          ? L("Tuck asks GitHub for the latest release only when you click Check Now or turn on automatic checks, once a day. Homebrew installed this copy: update it with %@.", Updater.brewCommand)
          : L("Tuck asks GitHub for the latest release only when you click Check Now or turn on automatic checks, once a day. To install updates from here, move Tuck to your Applications folder. Until then, Download opens the release in your browser."))
    }
  }

  private var isInstalling: Bool {
    if case .installing = updater.state { return true }
    return false
  }

  @ViewBuilder private var status: some View {
    switch updater.state {
    case .idle:
      if let last = Updater.lastChecked {
        Text(L("Last checked %@", last.formatted(.relative(presentation: .named))))
      } else {
        Text(L("Not checked yet")).foregroundStyle(.secondary)
      }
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
