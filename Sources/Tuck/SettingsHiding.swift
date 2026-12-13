import SwiftUI

struct HidingPane: View {
  @ObservedObject var model: SettingsModel
  private var hover: Bool { model.s.openOn == .hover }

  var body: some View {
    Form {
      // The one state that stops Tuck working goes first, not below the fold.
      if model.misplaced {
        Section {
          HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(L("Tuck's divider is right of its arrow, so nothing can be tucked away."))
              .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(L("Learn More")) { Help.open(.wrongWayRound) }
            Button(L("Reset Arrow and Divider")) { model.resetLayout() }
          }
          .accessibilityElement(children: .combine)
        }
      }

      Section {
        BarDiagram(alwaysHidden: model.s.alwaysHidden)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 4)
      } header: {
        SectionTitle(L("How it works"))
      } footer: {
        HStack {
          Caption(L("Hold ⌘ and drag a menu bar icon left of Tuck's divider to tuck it, right of the arrow to bring it back."))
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
          Toggle(isOn: $model.s.autoHideGrace) {
            Subtitled(L("Wait a moment after you move away"),
                      L("Tuck waits while the pointer is on the menu bar or a menu is open, then two seconds more, so icons don't vanish the instant you leave."))
          }
        }
        Toggle(L("Tuck away on app switch"), isOn: $model.s.collapseOnAppSwitch)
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
        Toggle(L("Always-hidden section"), isOn: $model.s.alwaysHidden)
      } header: {
        SectionTitle(L("Always hidden"))
      } footer: {
        Caption(L("Icons left of the dashed divider stay hidden even when Tuck is open. ⌥-click the arrow to show them."))
      }

      if !model.misplaced {
        Section {
          HStack {
            Text(L("Put back in order"))
            Spacer()
            Button(L("Learn More")) { Help.open(.wrongWayRound) }
            Button(L("Reset Arrow and Divider")) { model.resetLayout() }
          }
        } header: {
          SectionTitle(L("Arrow and divider"))
        } footer: {
          Caption(L("Puts Tuck's arrow and divider back in order, divider on the left. Your other icons stay where they are."))
        }
      }
    }
  }
}
