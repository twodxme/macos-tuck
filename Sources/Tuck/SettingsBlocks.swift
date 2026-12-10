import AppKit
import SwiftUI

var appVersion: String {
  Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
}

struct Caption: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View {
    Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
  }
}

/// A switch's name with a line of explanation under it, visible rather
/// than left to a tooltip.
struct Subtitled: View {
  let title: String
  let subtitle: String
  init(_ title: String, _ subtitle: String) { self.title = title; self.subtitle = subtitle }
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title)
      Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct TuckLogo: View {
  let size: CGFloat
  var body: some View {
    // The icon comes with the icon grid's ~10% transparent margin on each
    // side, so it's drawn larger to fill `size`. Masked by macOS or not
    // (that depends on how the app was opened), it's clipped to the same
    // rounded square, so the corners always match.
    Image(nsImage: NSApp.applicationIconImage)
      .resizable()
      .interpolation(.high)
      .frame(width: size * 1.24, height: size * 1.24)
      .frame(width: size, height: size)
      .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
      .accessibilityHidden(true)
  }
}

/// A sketch of the menu bar sections, so the divider trick explains itself.
struct BarDiagram: View {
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
