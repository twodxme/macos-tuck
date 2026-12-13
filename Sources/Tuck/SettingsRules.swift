import AppKit
import SwiftUI

/// "Change by itself" (Settings → Tucked Icons, under Layouts): rules that
/// apply a saved layout when a display is connected, an app is open, or
/// at a time of day. The first rule that holds wins.
struct RulesSection: View {
  @ObservedObject var model: SettingsModel

  var body: some View {
    Section {
      ForEach(model.s.layoutRules.indices, id: \.self) { i in
        RuleRow(model: model, index: i)
      }
      Picker(selection: $model.s.tidyLayout) {
        Text(L("Off")).tag("")
        ForEach(model.layouts.names, id: \.self) { Text($0).tag($0) }
      } label: {
        Subtitled(L("Tidy up once a week"),
                  L("Applies this layout again every seven days, when no rule matches, so icons dragged across since go back."))
      }
      HStack {
        Picker(L("When nothing matches"), selection: $model.s.layoutOtherwise) {
          Text(L("Leave as they are")).tag("")
          ForEach(model.layouts.names, id: \.self) { Text($0).tag($0) }
        }
      }
      HStack {
        Button(L("Add Rule")) {
          model.s.layoutRules.append(.init(when: .externalDisplay, layout: model.layouts.names.first ?? ""))
        }
        .controlSize(.small)
        Spacer()
        Button(L("Switch with a Focus…")) { Help.open(.focus) }
          .controlSize(.small)
          .help(L("How to make a Focus switch layouts, with the Shortcuts app"))
      }
    } header: {
      SectionTitle(L("Change by itself"))
    } footer: {
      Caption(L("Tuck applies the first rule that matches when you connect a display, open or quit an app, a time comes round, or you plug in or unplug, and waits while you hold the mouse button. Moving icons takes a moment and borrows the pointer."))
    }
  }
}

private struct RuleRow: View {
  @ObservedObject var model: SettingsModel
  let index: Int

  private enum Kind: Hashable { case display, app, time, battery }

  private var rule: LayoutRule {
    get { model.s.layoutRules.indices.contains(index) ? model.s.layoutRules[index] : .init(when: .externalDisplay, layout: "") }
    nonmutating set { if model.s.layoutRules.indices.contains(index) { model.s.layoutRules[index] = newValue } }
  }

  private var kind: Binding<Kind> {
    Binding(get: {
      switch rule.when {
      case .externalDisplay: .display
      case .appRunning: .app
      case .time: .time
      case .onBattery: .battery
      }
    }, set: { k in
      switch k {
      case .display: rule.when = .externalDisplay
      case .app: rule.when = .appRunning(RuleRow.apps().first?.id ?? "")
      case .time: rule.when = .time(start: 9 * 60, end: 17 * 60)
      case .battery: rule.when = .onBattery
      }
    })
  }

  var body: some View {
    HStack(spacing: 6) {
      Picker(L("When"), selection: kind) {
        Text(L("A display is connected")).tag(Kind.display)
        Text(L("An app is open")).tag(Kind.app)
        Text(L("Between")).tag(Kind.time)
        Text(L("On battery power")).tag(Kind.battery)
      }
      .labelsHidden()
      .fixedSize()
      .accessibilityLabel(L("When"))
      detail
      Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
      Picker(L("Layout"), selection: Binding(get: { rule.layout }, set: { rule.layout = $0 })) {
        ForEach(model.layouts.names, id: \.self) { Text($0).tag($0) }
        if !model.layouts.names.contains(rule.layout) { Text(rule.layout).tag(rule.layout) }
      }
      .labelsHidden()
      .fixedSize()
      .accessibilityLabel(L("Layout"))
      Spacer()
      Button {
        if model.s.layoutRules.indices.contains(index) { model.s.layoutRules.remove(at: index) }
      } label: {
        Image(systemName: "minus.circle")
      }
      .buttonStyle(.borderless)
      .help(L("Remove this rule"))
      .accessibilityLabel(L("Remove this rule"))
    }
  }

  @ViewBuilder private var detail: some View {
    switch rule.when {
    case .externalDisplay, .onBattery:
      EmptyView()
    case .appRunning(let id):
      Picker(L("App"), selection: Binding(get: { id }, set: { rule.when = .appRunning($0) })) {
        ForEach(RuleRow.apps(including: id)) { Text($0.name).tag($0.id) }
      }
      .labelsHidden()
      .frame(maxWidth: 150)
      .accessibilityLabel(L("App"))
    case .time(let start, let end):
      TimeField(minute: start) { rule.when = .time(start: $0, end: end) }
        .accessibilityLabel(L("From"))
      Text(L("and"))
      TimeField(minute: end) { rule.when = .time(start: start, end: $0) }
        .accessibilityLabel(L("To"))
    }
  }

  struct AppChoice: Identifiable { var id: String; var name: String }

  /// Apps to choose from: those running now (with a window or a menu bar
  /// icon), and the one already chosen even if it isn't.
  static func apps(including chosen: String? = nil) -> [AppChoice] {
    var seen = Set<String>()
    var list = NSWorkspace.shared.runningApplications
      .filter { $0.activationPolicy != .prohibited }
      .compactMap { app -> AppChoice? in
        guard let id = app.bundleIdentifier, !id.hasPrefix("com.twodxme.tuck"), seen.insert(id).inserted else { return nil }
        return AppChoice(id: id, name: app.localizedName ?? id)
      }
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    if let chosen, !chosen.isEmpty, !seen.contains(chosen) {
      let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: chosen)
        .map { FileManager.default.displayName(atPath: $0.path) } ?? chosen
      list.insert(AppChoice(id: chosen, name: name), at: 0)
    }
    return list
  }
}

/// A time of day, as minutes after midnight.
private struct TimeField: View {
  let minute: Int
  let set: (Int) -> Void

  var body: some View {
    DatePicker("", selection: Binding(get: {
      Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
    }, set: { d in
      let c = Calendar.current.dateComponents([.hour, .minute], from: d)
      set((c.hour ?? 0) * 60 + (c.minute ?? 0))
    }), displayedComponents: .hourAndMinute)
    .labelsHidden()
    .fixedSize()
  }
}
