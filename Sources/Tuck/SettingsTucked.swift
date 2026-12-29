import SwiftUI

struct TuckedPane: View {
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
              Button(L("Open System Settings…")) {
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

      if !model.s.trackTucked {
        Section {
          Label(L("A count of tucked icons on the arrow"), systemImage: "number")
          Label(L("A list of tucked icons, each with an Untuck button"), systemImage: "list.bullet")
          Label(L("Shortcuts that open a tucked icon's menu"), systemImage: "keyboard")
          Label(L("Saved layouts of which icons are tucked"), systemImage: "square.stack")
        } header: {
          SectionTitle(L("What you get"))
        }
        .foregroundStyle(.secondary)
      }

      if model.s.trackTucked && model.trusted {
        Section {
          Toggle(L("Show count on the arrow"), isOn: $model.s.showCount)
          Toggle(isOn: $model.s.revealNewIcons) {
            Subtitled(L("Show new icons when apps add them"),
                      L("macOS puts a new app's icon behind the divider; Tuck peeks so you see it."))
          }
          Toggle(isOn: $model.s.warnAboutNotch) {
            Subtitled(L("Warn about icons hidden behind the notch"),
                      L("Tuck's menu names them, with a button to tuck them away."))
          }
          Toggle(isOn: $model.s.tuckedAsIcons) {
            Subtitled(L("Show tucked icons as a grid in Tuck's menu"),
                      L("App icons instead of names, to fit more. Point at one for its name; click to open it."))
          }
          Toggle(L("Suggest untucking icons I open often"), isOn: $model.s.suggestUntuck)
          Toggle(isOn: $model.s.suggestTucking) {
            Subtitled(L("Suggest tucking icons I never click"),
                      L("Notes which menu bar icon each click lands on, and offers to tuck away ones not clicked in a month. Nothing leaves your Mac."))
          }
          HStack {
            Text(L("Open and click counts"))
            Spacer()
            Button(L("Forget")) { model.forgetUsage() }
              .controlSize(.small)
              .accessibilityLabel(L("Forget open and click counts"))
              .help(L("Clear the open and click counts, and the suggestions you turned down"))
          }
          Stepper(value: $model.s.showForMinutes, in: TuckSettings.minutesRange, step: 5) {
            HStack {
              Subtitled(L("Show for a while"),
                        L("The timer button beside a tucked icon, in Tuck's menu, brings it out this long, then tucks it away again."))
              Spacer()
              Text(L("%d min", model.s.showForMinutes))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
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
              NicknameField(model: model, item: item).id(item.key)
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
        } footer: {
          Caption(L("Click a name to give the icon a nickname; clear it to go back. A shortcut opens that icon's menu without untucking it."))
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

      }
    }
  }
}

/// Settings → Layouts: saved layouts, and the rules that switch between them.
struct LayoutsPane: View {
  @ObservedObject var model: SettingsModel

  var body: some View {
    Form {
      if model.s.trackTucked && model.trusted {
        LayoutsSection(model: model)
        if !model.layouts.names.isEmpty {
          RulesSection(model: model)
        }
      } else {
        Section {
          Text(L("A layout saves which icons are tucked under a name, like Work or Home, to switch back to by hand, with a shortcut, or by itself. Layouts need “Count and list tucked icons” and Accessibility to see and move icons."))
            .fixedSize(horizontal: false, vertical: true)
          HStack {
            Spacer()
            Button(L("Open Tucked Icons")) { model.pane = .tucked }
          }
        } header: {
          SectionTitle(L("Layouts"))
        }
      }
    }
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
      if !model.layouts.names.isEmpty {
        Toggle(L("Show layouts in Tuck's menu"), isOn: $model.s.layoutsInMenu)
      }
      HStack {
        TextField(L("New layout"), text: $newName, prompt: Text(L("Name, like Work")))
          .textFieldStyle(.roundedBorder)
          .onSubmit(save)
        Button(L("Save Current")) { save() }
          .controlSize(.small)
          .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
          .help(L("Saves which icons are tucked right now under this name"))
      }
    } header: {
      SectionTitle(L("Saved layouts"))
    } footer: {
      Caption(L("Save Current keeps which icons are tucked right now under that name. Apply moves icons across the divider for you, as does a layout's shortcut. To switch with a Focus, make a Shortcuts automation that opens tuck://layout/Work."))
    }
  }

  private func save() {
    let name = newName.trimmingCharacters(in: .whitespaces)
    guard !name.isEmpty else { return }
    model.saveLayout(name)
    newName = ""
  }
}

/// An icon's name in the Tucked list, editable in place: typing gives it a
/// nickname, shown everywhere Tuck lists it; clearing it goes back.
/// Saved as you type, so clicking away keeps it.
private struct NicknameField: View {
  @ObservedObject var model: SettingsModel
  let item: BarItem
  @State private var text = ""

  var body: some View {
    TextField(L("Nickname"), text: $text, prompt: Text(item.ownName))
      .textFieldStyle(.plain)
      .lineLimit(1)
      .help(L("Click to give this icon a nickname"))
      .accessibilityLabel(L("Nickname for %@", item.ownName))
      .onAppear { text = model.s.iconNicknames[item.key] ?? "" }
      .onChange(of: text) { new in
        if new.count > TuckSettings.nicknameLimit { text = String(new.prefix(TuckSettings.nicknameLimit)); return }
        let nick = TuckSettings.nickname(new)
        if model.s.iconNicknames[item.key] != nick { model.s.iconNicknames[item.key] = nick }
      }
      .onSubmit { text = TuckSettings.nickname(text) ?? "" }
  }
}
