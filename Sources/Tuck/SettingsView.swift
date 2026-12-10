import AppKit
import ServiceManagement
import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
  case general, hiding, displays, tucked, layouts, appearance, about
  var id: String { rawValue }

  var title: String {
    switch self {
    case .general: return L("General")
    case .hiding: return L("Hiding")
    case .displays: return L("Displays")
    case .tucked: return L("Tucked Icons")
    case .layouts: return L("Layouts")
    case .appearance: return L("Appearance")
    case .about: return L("About")
    }
  }

  var symbol: String {
    switch self {
    case .general: return "gearshape"
    case .hiding: return "eye.slash"
    case .displays: return "display"
    case .tucked: return "list.bullet"
    case .layouts: return "square.stack"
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
        case .displays: DisplaysPane(model: model)
        case .tucked: TuckedPane(model: model)
        case .layouts: LayoutsPane(model: model)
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

      // ⌘1–⌘7 switch panes from the keyboard, as in macOS's own settings
      // windows (the rows themselves take no focus; see SidebarRow).
      ForEach(Array(SettingsPane.allCases.enumerated()), id: \.element) { i, p in
        SidebarRow(pane: p, selected: pane == p) { pane = p }
          .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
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
        if let n = SettingsPane.allCases.firstIndex(of: pane) {
          Text("⌘\(n + 1)").font(.system(size: 11)).foregroundStyle(.tertiary)
            .opacity(hovering || selected ? 1 : 0)
            .accessibilityHidden(true)
        }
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
