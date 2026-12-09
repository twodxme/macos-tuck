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
