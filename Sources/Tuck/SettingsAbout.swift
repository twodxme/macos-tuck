import AppKit
import SwiftUI

struct AboutPane: View {
  @ObservedObject var model: SettingsModel
  @State private var copied = false

  var body: some View {
    // Scrolls, like the other panes: the link list outgrows the window.
    ScrollView {
      content
        .padding(.bottom, 24)
    }
  }

  private var content: some View {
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
      HealthCard(model: model)
        .padding(.top, 8)
      // Two rows, so longer translations fit the pane.
      VStack(spacing: 8) {
        HStack(spacing: 10) {
          Button(L("Troubleshooting")) { Help.open() }
          Button(L("Report an Issue")) { open("https://github.com/twodxme/macos-tuck/issues") }
        }
        HStack(spacing: 10) {
          Button(L("GitHub")) { open("https://github.com/twodxme/macos-tuck") }
          Button(copied ? L("Copied") : L("Copy Diagnostics")) {
            model.copyDiagnostics()
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
          }
        }
      }
      .padding(.top, 8)
      Caption(L("Copy Diagnostics copies versions, display setup, changed settings and Tuck's recent log, for a bug report. No icon or app names; nothing is sent."))
        .multilineTextAlignment(.center)
        .frame(maxWidth: 380)

      VStack(alignment: .leading, spacing: 6) {
        SectionTitle(L("Scripting"))
        Caption(L("Open these links from Terminal, Shortcuts or a script, like this:"))
        Text(verbatim: "open \"tuck://toggle\"")
          .font(.system(size: 11, design: .monospaced))
          .textSelection(.enabled)
          .padding(.bottom, 2)
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
          ForEach(Self.links, id: \.0) { link, what in
            GridRow {
              Text(verbatim: "tuck://\(link)")
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
              Text(what).font(.system(size: 11)).foregroundStyle(.secondary)
              Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("open \"tuck://\(link)\"", forType: .string)
              } label: {
                Image(systemName: "doc.on.doc").font(.system(size: 10))
              }
              .buttonStyle(.borderless)
              .help(L("Copy the command"))
              .accessibilityLabel(L("Copy the command for %@", "tuck://\(link)"))
            }
          }
        }
      }
      .padding(12)
      .frame(maxWidth: 420, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
      .padding(.top, 14)
    }
    .frame(maxWidth: .infinity)
  }

  private func open(_ s: String) {
    if let url = URL(string: s) { NSWorkspace.shared.open(url) }
  }

  /// tuck:// links, as main.swift handles them.
  private static let links: [(String, String)] = [
    ("toggle", L("Show or hide tucked icons")),
    ("expand", L("Show Tucked Icons")),
    ("collapse", L("Tuck icons away")),
    ("all", L("Show Always-Hidden Icons Too")),
    ("quickopen", L("Pick a tucked icon to open")),
    ("menu", L("Open Tuck's menu")),
    ("settings", L("Settings…")),
    ("diagnostics", L("Copy Diagnostics")),
    ("reset-layout", L("Reset Arrow and Divider")),
    ("guide", L("Point out the divider in the menu bar")),
    ("help", L("Troubleshooting")),
    ("clean", L("Clean Bar")),
    ("layout/Work", L("Apply a saved layout")),
  ]
}

/// Check for Problems: a button, then what it found, each with its fix.
private struct HealthCard: View {
  @ObservedObject var model: SettingsModel

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Button(L("Check for Problems")) { model.checkHealth() }
        Spacer()
      }
      if let found = model.health {
        if found.isEmpty {
          Label(L("No problems found."), systemImage: "checkmark.circle.fill")
            .foregroundStyle(.green)
            .font(.system(size: 12))
        }
        ForEach(found) { f in
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: f.fix == nil ? "info.circle" : "exclamationmark.triangle.fill")
              .foregroundStyle(f.fix == nil ? Color.secondary : Color.orange)
              .accessibilityHidden(true)
            Text(f.text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let fix = f.fix, let label = f.fixLabel {
              Button(label) { model.fix(fix) }.controlSize(.small)
            }
          }
          .accessibilityElement(children: .combine)
        }
      }
    }
    .padding(12)
    .frame(maxWidth: 420, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
  }
}
