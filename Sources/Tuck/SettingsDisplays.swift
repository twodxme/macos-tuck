import SwiftUI

/// What Tuck does on displays without a notch, where tucked icons would
/// otherwise show at the far left or behind macOS 27's « button.
struct DisplaysPane: View {
  @ObservedObject var model: SettingsModel

  /// One request for Accessibility, for every option here that needs it.
  private var needsAccess: Bool {
    !model.trusted && (model.s.hideWithMacOS || model.s.fillWithoutNotch)
  }

  /// What hiding with macOS's restriction is up to, so a fallback to the
  /// divider (and its « button) doesn't pass unexplained. Missing
  /// permission is the banner's job.
  @ViewBuilder private var restrictionStatusRow: some View {
    let (color, text): (Color, String?) = switch model.restriction {
    case .off, .needsAccess: (.secondary, nil)
    case .unavailable: (.secondary, L("Needs macOS 27: Tuck uses its divider."))
    case .paused: (.secondary, L("Paused while a camera or microphone is on, so its indicator stays."))
    case .learning: (.secondary, L("Learning which icons are shown…"))
    case .refused: (.orange, L("macOS turned this down just now, so Tuck uses its divider."))
    case .ready, .hiding: (.green, L("macOS takes tucked icons off the menu bar."))
    case .blocked(let names): (.orange, names.isEmpty
      ? L("An app right of the arrow can't stay on the menu bar while macOS hides the others, so Tuck uses its divider. Updating it usually fixes this.")
      : L("%@ can't stay on the menu bar while macOS hides the others, so Tuck uses its divider. Updating it usually fixes this.",
          ListFormatter.localizedString(byJoining: names)))
    case .hidingAnyway(let names): (.green, names.isEmpty
      ? L("macOS takes tucked icons off the menu bar. While tucked away, Tuck also hides an app macOS can't keep.")
      : L("macOS takes tucked icons off the menu bar. While tucked away, Tuck also hides %@.",
          ListFormatter.localizedString(byJoining: names)))
    }
    if let text {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Circle().fill(color).frame(width: 8, height: 8)
        Text(text).font(.caption).fixedSize(horizontal: false, vertical: true)
        Spacer()
        if case .blocked = model.restriction {
          Button(L("Learn More")) { Help.open(.cantStay) }
            .controlSize(.small)
        }
        if model.restriction.offersRetry {
          Button(L("Try Again")) { model.retryRestriction() }
            .controlSize(.small)
        }
      }
      .accessibilityElement(children: .combine)
    }
  }

  /// macOS's restriction hides tucked icons (or is ready to): the fill then
  /// only matters open, for the always-hidden section.
  private var macOSHides: Bool {
    switch model.restriction {
    case .ready, .hiding, .hidingAnyway: true
    default: false
    }
  }

  var body: some View {
    Form {
      if needsAccess {
        Section {
          HStack(spacing: 10) {
            Image(systemName: "lock.fill").foregroundStyle(.orange)
            Text(L("Tuck needs Accessibility permission for the options below."))
              .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(L("Open System Settings…")) {
              TuckedScanner.requestTrust()
              SettingsModel.openSystemSettings("com.apple.preference.security?Privacy_Accessibility")
            }
          }
          .accessibilityElement(children: .combine)
        }
      }

      // Every display: macOS's restriction doesn't depend on a notch.
      Section {
        Toggle(isOn: $model.s.hideWithMacOS) {
          Subtitled(L("Take tucked icons off the menu bar"),
                    L("On macOS 27, macOS itself hides tucked icons, so it shows no « button for them at the left of the menu bar. Needs Accessibility to see which icons are shown."))
        }
        if model.s.hideWithMacOS {
          restrictionStatusRow
          switch model.restriction {
          case .blocked, .hidingAnyway:
            Toggle(isOn: $model.s.hideUnkeepable) {
              Subtitled(L("Hide those icons too while tucked away"),
                        L("Avoids the « button at the left of the menu bar. When Tuck is open, the app's icons show as usual."))
            }
          default: EmptyView()
          }
          if MenuBarRestriction.isAvailable {
            Toggle(isOn: $model.s.hideTuckedSystemItems) {
              Subtitled(L("Hide macOS's own icons left of the divider too"),
                        L("Wi-Fi, battery, the clock and the like, if you ⌘-drag them left of the divider. Otherwise macOS keeps them on the bar."))
            }
            Toggle(isOn: $model.s.showFrontAppIcons) {
              Subtitled(L("Show the front app's icons while tucked away"),
                        L("The app you're using shows its own tucked icons, and they go again when you switch away."))
            }
            Toggle(isOn: $model.s.cleanBarWhenMirroring) {
              Subtitled(L("Clean Bar while mirroring your screen"),
                        L("When you mirror to a projector or TV, every app's icon leaves the bar, and comes back when you stop."))
            }
            Toggle(isOn: $model.s.explainCallPause) {
              Subtitled(L("Explain the « during calls"),
                        L("While a camera or microphone is on, macOS needs its indicator on the bar, so Tuck lets the « back. Tuck's menu says so."))
            }
          }
        }
      } header: {
        SectionTitle(L("All displays"))
      }

      Section {
        Toggle(L("Stay open on displays without a notch"), isOn: $model.s.keepOpenWithoutNotch)
        fillRows
      } header: {
        SectionTitle(L("Displays without a notch"))
      }
    }
  }

  /// The fill's switch, with what it's doing under its name: idle, or
  /// what it's for.
  @ViewBuilder private var fillRows: some View {
    let idle: String? = !model.s.fillWithoutNotch ? nil
      : macOSHides && !model.s.alwaysHidden ? L("Not needed: macOS takes tucked icons off the menu bar")
      : model.trusted && model.menuBarHasNotch ? L("Not needed here: this display has a notch")
      : nil
    Toggle(isOn: $model.s.fillWithoutNotch) {
      Subtitled(L("Fill the menu bar on displays without a notch"),
                idle ?? L("Keeps tucked icons from showing at the far left of a wide display. Needs Accessibility to measure the app menu."))
    }
    if model.s.fillWithoutNotch, idle == nil, model.trusted {
      HStack(spacing: 8) {
        Circle().fill(Color.green).frame(width: 8, height: 8)
        Text(L("Sizing the divider to the front app's menu")).font(.caption)
        Spacer()
      }
      .accessibilityElement(children: .combine)
    }
  }
}
