import AppKit
import SwiftUI

struct AppearancePane: View {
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
          Toggle(isOn: $model.s.fadeEmojiWhenOpen) {
            Subtitled(L("Fade the emoji while open"),
                      L("An emoji doesn't turn around like the arrow, so fading it shows whether Tuck is open."))
          }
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
