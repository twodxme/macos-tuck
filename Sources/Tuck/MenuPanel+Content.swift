import AppKit

/// What the panel's card holds: the header with the main button, the
/// tucked list and its tips, layouts, options and the footer.
extension MenuPanel {
  /// The card as the panel would show it now, outside any window: for
  /// tests that lay it out and draw it.
  func previewCard() -> NSView { PanelCard(content: content()) }

  func content() -> [NSView] {
    var cards = [header()]
    if model.whatsNew != nil { cards.append(whatsNewCard()) }
    if settings.s.trackTucked { cards.append(tuckedCard()) }
    if !model.layouts.isEmpty { cards.append(layoutsCard()) }
    cards.append(optionsCard())
    cards.append(footer())
    return cards
  }

  private var statusText: String {
    Self.statusText(showingAll: model.showingAll, expanded: model.expanded,
                    tracking: settings.s.trackTucked, tucked: model.tucked.count)
  }

  /// The header's state: how many are tucked, when Tuck keeps a list.
  static func statusText(showingAll: Bool, expanded: Bool, tracking: Bool, tucked n: Int) -> String {
    if showingAll { return L("All shown") }
    if expanded { return L("Showing") }
    return tracking && n > 0 ? L("%d tucked", n) : L("Tucked")
  }

  /// The tucked icons listed by name; the rest are counted, with a way to
  /// Settings, so the panel stays short.
  static let listLimit = 10
  static func listing(_ count: Int, asIcons: Bool = false) -> (listed: Int, more: Int) {
    let limit = asIcons ? gridColumns * 4 : listLimit
    return (min(count, limit), max(0, count - limit))
  }

  /// Icons per row in the grid: 32-point tiles, 4 apart, inside the card.
  static let gridColumns = 7

  /// The window's left edge (`width` wide, shadow margins included):
  /// centered under the arrow's drawn part (`inset` is blank space on its
  /// left), kept 6 points inside the screen, shadow margins aside.
  static func originX(under anchor: CGRect, inset: CGFloat, width: CGFloat, screen: CGRect) -> CGFloat {
    let inset = min(max(inset, 0), anchor.width)
    let x = anchor.minX + inset + (anchor.width - inset) / 2 - width / 2
    return min(max(x, screen.minX + 6 - margin), screen.maxX - 6 - width + margin)
  }

  private func header() -> NSView {
    let s = settings.s
    var rows: [NSView] = [sectionTitle(L("Tuck"), value: statusText)]
    let hotKey = s.hotKeyLabel.map { label($0, size: 11, weight: .medium, color: .secondaryLabelColor) }
    rows.append(HoverButton(
      style: .primary, height: 30, inset: 10,
      views: [s.arrowEmoji.isEmpty
                ? symbol(s.iconStyle.symbol(open: model.expanded), size: 11, weight: .bold, width: 14)
                : emojiLabel(s.arrowEmoji, width: 14, alpha: s.emojiAlpha(open: model.expanded)),
              label(model.expanded ? L("Tuck Away") : L("Show Tucked Icons"), size: 13, weight: .medium)],
      trailing: hotKey,
      help: model.expanded ? L("Tuck the icons left of the divider away") : L("Show the icons tucked left of the divider")
    ) { [weak self] in self?.model.toggle(); self?.close() })
    // The shortcut shown on its right, for VoiceOver too.
    if let shortcut = s.hotKeyLabel { rows.last?.setAccessibilityHelp(L("Shortcut: %@", shortcut)) }
    if model.hasHiddenSection {
      rows.append(HoverButton(
        style: .plain, height: 24, inset: 10,
        views: [symbol(model.showingAll ? "eye.slash" : "eye", size: 12, weight: .regular, width: 16),
                label(model.showingAll ? L("Hide Always-Hidden Icons") : L("Show Always-Hidden Icons Too"), size: 12)],
        help: L("Same as ⌥-clicking the arrow")
      ) { [weak self] in self?.model.toggleAll(); self?.close() })
    }
    if model.cleanBarAvailable || model.cleanBar {
      rows.append(HoverButton(
        style: .plain, height: 24, inset: 10,
        views: [symbol(model.cleanBar ? "menubar.arrow.down.rectangle" : "sparkles", size: 12, weight: .regular, width: 16),
                label(model.cleanBar ? L("Bring Icons Back") : L("Clean Bar"), size: 12)],
        help: model.cleanBar ? L("Show every icon again") : L("Hide every app's icon, for presenting or sharing your screen. macOS's own stay.")
      ) { [weak self] in self?.close(); self?.model.toggleCleanBar() })
    }
    if let version = model.update {
      rows.append(HoverButton(
        style: .plain, height: 24, inset: 10,
        views: [symbol("arrow.down.circle", size: 12, weight: .regular, width: 16),
                label(L("Update to Tuck %@", version), size: 12)],
        help: Updater.canInstallInPlace ? L("Install it and restart Tuck")
          : Updater.installedWithHomebrew ? L("Copy the brew upgrade command") : L("Download it in your browser")
      ) { [weak self] in self?.close(); self?.model.installUpdate() })
    }
    if model.pausedForCall {
      let note = label(L("A camera or microphone is on, so macOS may show its « button for now. It goes again when they're off."),
                       size: 11, color: .secondaryLabelColor)
      note.lineBreakMode = .byWordWrapping
      note.maximumNumberOfLines = 3
      let icon = symbol("video.fill", size: 10, weight: .regular, width: 16)
      let row = NSStackView(views: [icon, note])
      row.alignment = .top
      row.spacing = 4
      row.setAccessibilityElement(true)
      row.setAccessibilityLabel(note.stringValue)
      rows.append(row)
    }
    if model.misplaced {
      let note = label(L("Tuck's divider is right of its arrow, so nothing can be tucked away."),
                       size: 11, color: .secondaryLabelColor)
      note.lineBreakMode = .byWordWrapping
      note.maximumNumberOfLines = 3
      rows.append(note)
      rows.append(HoverButton(
        style: .plain, height: 24, inset: 10,
        views: [symbol("arrow.uturn.backward", size: 12, weight: .regular, width: 16), label(L("Reset Arrow and Divider"), size: 12)],
        help: L("Put the arrow and divider back in order")
      ) { [weak self] in self?.close(); self?.model.resetLayout() })
    }
    return CardView(rows: rows)
  }

  private func tuckedCard() -> NSView {
    var rows: [NSView] = [sectionTitle(L("Tucked"), value: model.tucked.isEmpty ? nil : "\(model.tucked.count)")]
    if !TuckedScanner.isTrusted {
      rows.append(HoverButton(
        style: .plain, height: 24, inset: 6,
        views: [symbol("lock", size: 12, weight: .regular, width: 16), label(L("Allow Accessibility to list icons"), size: 12)]
      ) { [weak self] in TuckedScanner.requestTrust(); self?.close() })
    } else if model.tucked.isEmpty {
      let note = label(L("No tucked icons yet. Open Tuck once to list them."), size: 11, color: .secondaryLabelColor)
      note.lineBreakMode = .byWordWrapping
      note.maximumNumberOfLines = 2
      rows.append(note)
    } else if model.tuckedAsIcons {
      rows.append(contentsOf: iconGrid(Array(model.tucked.prefix(Self.listing(model.tucked.count, asIcons: true).listed))))
    } else {
      for item in model.tucked.prefix(Self.listing(model.tucked.count).listed) {
        let name = label(item.displayName, size: 12)
        name.lineBreakMode = .byTruncatingTail
        let isNew = model.newIconKeys.contains(item.key)
        let badge = isNew ? label(L("New"), size: 10, weight: .semibold, color: .controlAccentColor) : nil
        let row = HoverButton(style: .plain, height: 24, inset: 6, views: [itemIcon(item), name], trailing: badge,
                              help: L("Open %@", item.displayName)) { [weak self] in
          self?.close()
          self?.model.openTucked(item)
        }
        // VoiceOver: what it is, that it's new, and what pressing does.
        row.setAccessibilityLabel(isNew ? L("%@, new", item.displayName) : item.displayName)
        row.setAccessibilityHelp(L("Opens its menu"))
        if model.showForMinutes > 0 {
          let minutes = model.showForMinutes
          let later = HoverButton(style: .plain, height: 24, inset: 0, views: [symbol("timer", size: 11, weight: .regular, width: nil)],
                                  centered: true, help: minutes == 1 ? L("Show it for 1 minute, then tuck it away again")
                                                       : L("Show it for %d minutes, then tuck it away again", minutes)) { [weak self] in
            self?.close()
            self?.model.showForAWhile(item)
          }
          later.setAccessibilityLabel(minutes == 1 ? L("Show %@ for 1 minute", item.displayName)
                                                  : L("Show %@ for %d minutes", item.displayName, minutes))
          pin(later, width: 24)
          let line = NSStackView(views: [row, later])
          line.spacing = 2
          rows.append(line)
        } else {
          rows.append(row)
        }
      }
    }
    if case let more = Self.listing(model.tucked.count, asIcons: model.tuckedAsIcons).more, more > 0 {
      rows.append(HoverButton(style: .plain, height: 22, inset: 6,
                              views: [label(L("and %d more…", more), size: 11, color: .secondaryLabelColor)],
                              help: L("See them all in Settings")) { [weak self] in
        self?.close(); self?.model.openTuckedSettings()
      })
    }
    if let item = model.suggestion {
      rows.append(suggestionRow(item))
    }
    if !model.hiddenByNotch.isEmpty {
      let items = model.hiddenByNotch
      rows.append(contentsOf: tip(
        items.count == 1 ? L("%@ is hidden behind the notch.", items[0].displayName)
                         : L("%d icons are hidden behind the notch: %@.", items.count, Self.names(items)),
        help: items.count == 1 ? L("Move it left of the divider, out of the way")
                               : L("Move them left of the divider, out of the way"),
        act: { [weak self] in self?.close(); self?.model.tuckAway(items) }))
    }
    if !model.unused.isEmpty {
      let items = model.unused
      rows.append(contentsOf: tip(
        items.count == 1 ? L("You haven't clicked %@ in a month.", items[0].displayName)
                         : L("You haven't clicked %d icons in a month: %@.", items.count, Self.names(items)),
        help: items.count == 1 ? L("Move it left of the divider, out of the way")
                               : L("Move them left of the divider, out of the way"),
        act: { [weak self] in self?.close(); self?.model.tuckAway(items) },
        dismiss: { [weak self] in self?.model.dismissUnused(items) }))
    }
    return CardView(rows: rows)
  }

  /// Up to three names, then how many more.
  /// The call note shows while tucked away, when the restriction is
  /// paused for a camera or microphone, and the note is wanted.
  static func showsCallNote(_ status: RestrictionStatus, expanded: Bool, wanted: Bool) -> Bool {
    guard wanted, !expanded, case .paused = status else { return false }
    return true
  }

  static func names(_ items: [BarItem]) -> String {
    let shown = items.prefix(3).map(\.displayName)
    let list = ListFormatter.localizedString(byJoining: shown)
    return items.count > 3 ? L("%@ and %d more", list, items.count - 3) : list
  }

  /// A note with a Tuck Away button (and a way to say no for good).
  private func tip(_ text: String, help: String, act: @escaping () -> Void, dismiss: (() -> Void)? = nil) -> [NSView] {
    let note = label(text, size: 11, color: .secondaryLabelColor)
    note.lineBreakMode = .byWordWrapping
    note.maximumNumberOfLines = 3
    let button = HoverButton(style: .primary, height: 22, inset: 8, views: [label(L("Tuck Away"), size: 11, weight: .medium)],
                             centered: true, help: help, action: act)
    button.setAccessibilityLabel(L("Tuck Away"))
    var views: [NSView] = [NSView(), button]
    if let dismiss {
      let no = HoverButton(style: .plain, height: 22, inset: 0, views: [symbol("xmark", size: 9, weight: .semibold, width: nil)],
                           centered: true, help: L("Don't suggest these again"), action: dismiss)
      no.setAccessibilityLabel(L("Don't suggest these again"))
      pin(no, width: 22)
      views.append(no)
    }
    let row = NSStackView(views: views)
    row.spacing = 4
    return [note, row]
  }

  /// After an update, once: what's new, with the full notes a click away.
  private func whatsNewCard() -> NSView {
    guard let news = model.whatsNew else { return CardView(rows: []) }
    let dismiss = HoverButton(style: .plain, height: 22, inset: 0, views: [symbol("xmark", size: 9, weight: .semibold, width: nil)],
                              centered: true, help: L("Dismiss")) { [model] in model.dismissWhatsNew() }
    dismiss.setAccessibilityLabel(L("Dismiss"))
    pin(dismiss, width: 22)
    let title = NSStackView(views: [sectionTitle(L("New in Tuck %@", news.version)), dismiss])
    title.spacing = 4
    var rows: [NSView] = [title]
    for item in news.items {
      let line = label("• " + item, size: 11, color: .secondaryLabelColor)
      line.lineBreakMode = .byWordWrapping
      line.maximumNumberOfLines = 2
      rows.append(line)
    }
    rows.append(HoverButton(
      style: .plain, height: 24, inset: 10,
      views: [symbol("sparkles", size: 12, weight: .regular, width: 16), label(L("See What's New"), size: 12)],
      help: L("Open the release notes in your browser")
    ) { [weak self, model] in self?.close(); model.seeWhatsNew() })
    return CardView(rows: rows)
  }

  /// Saved layouts, one click each.
  private func layoutsCard() -> NSView {
    var rows: [NSView] = [sectionTitle(L("Layouts"))]
    for name in model.layouts {
      let row = HoverButton(style: .plain, height: 24, inset: 6,
                            views: [symbol("square.stack", size: 12, weight: .regular, width: 16), label(name, size: 12)],
                            help: L("Apply %@", name)) { [weak self] in
        self?.close()
        self?.model.applyLayout(name)
      }
      row.setAccessibilityLabel(L("Apply %@", name))
      rows.append(row)
    }
    return CardView(rows: rows)
  }

  /// Tucked icons as rows of app icons: the name on hover and to VoiceOver,
  /// a dot on new ones, a click opens its menu like a row in the list.
  private func iconGrid(_ items: [BarItem]) -> [NSView] {
    stride(from: 0, to: items.count, by: Self.gridColumns).map { start in
      let tiles = items[start..<min(start + Self.gridColumns, items.count)].map { item -> NSView in
        let isNew = model.newIconKeys.contains(item.key)
        let icon = NSImageView(image: item.icon ?? symbolImage("menubar.rectangle", size: 15, weight: .regular))
        icon.contentTintColor = .secondaryLabelColor
        icon.imageScaling = .scaleProportionallyUpOrDown
        pin(icon, width: 22, height: 22)
        let tile = HoverButton(style: .plain, height: 32, inset: 0, views: [icon], centered: true,
                               help: isNew ? L("%@, new", item.displayName) : item.displayName) { [weak self] in
          self?.close()
          self?.model.openTucked(item)
        }
        pin(tile, width: 32)
        tile.setAccessibilityLabel(isNew ? L("%@, new", item.displayName) : item.displayName)
        tile.setAccessibilityHelp(L("Opens its menu"))
        if isNew {
          let dot = NewDot()
          tile.addSubview(dot)
          dot.translatesAutoresizingMaskIntoConstraints = false
          NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: 6), dot.heightAnchor.constraint(equalToConstant: 6),
            dot.topAnchor.constraint(equalTo: tile.topAnchor, constant: 2),
            dot.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -2),
          ])
        }
        return tile
      }
      let row = NSStackView(views: tiles)
      row.spacing = 4
      row.alignment = .centerY
      let line = NSStackView(views: [row, NSView()])
      line.spacing = 0
      return line
    }
  }

  private func itemIcon(_ item: BarItem) -> NSImageView {
    let icon = NSImageView(image: item.icon ?? symbolImage("menubar.rectangle", size: 11, weight: .regular))
    icon.contentTintColor = .secondaryLabelColor
    icon.imageScaling = .scaleProportionallyUpOrDown
    pin(icon, width: 16, height: 16)
    return icon
  }

  /// "You open this a lot: untuck it?", with a way to say no for good.
  private func suggestionRow(_ item: BarItem) -> NSView {
    let text = label(L("You often open %@.", item.displayName), size: 11, color: .secondaryLabelColor)
    text.lineBreakMode = .byTruncatingTail
    let untuck = HoverButton(style: .primary, height: 22, inset: 8, views: [label(L("Untuck"), size: 11, weight: .medium)],
                             centered: true, help: L("Move it right of the arrow, always in view")) { [weak self] in
      self?.close()
      self?.model.untuck(item)
    }
    pin(untuck, width: 64)
    untuck.setAccessibilityLabel(L("Untuck %@", item.displayName))
    let dismiss = HoverButton(style: .plain, height: 22, inset: 0, views: [symbol("xmark", size: 9, weight: .semibold, width: nil)],
                              centered: true, help: L("Don't suggest this one again")) { [weak self] in
      self?.model.dismissSuggestion(item)
    }
    dismiss.setAccessibilityLabel(L("Don't suggest this one again"))
    pin(dismiss, width: 22)
    text.setAccessibilityLabel(L("Suggestion: you often open %@", item.displayName))
    let row = NSStackView(views: [text, NSView(), untuck, dismiss])
    row.spacing = 4
    row.edgeInsets = NSEdgeInsets(top: 0, left: 2, bottom: 0, right: 0)
    return row
  }

  private func optionsCard() -> NSView {
    let s = settings.s
    return CardView(rows: [
      sectionTitle(L("Options")),
      OptionRow(title: L("Tuck away automatically"), detail: s.autoHide ? L("after %ds", s.autoHideSeconds) : nil, isOn: s.autoHide) { [weak self] on in
        self?.settings.s.autoHide = on
      },
      OptionRow(title: L("Tuck away on app switch"), isOn: s.collapseOnAppSwitch) { [weak self] on in
        self?.settings.s.collapseOnAppSwitch = on
      },
      OptionRow(title: L("Always-hidden section"), isOn: s.alwaysHidden) { [weak self] on in
        self?.settings.s.alwaysHidden = on
      },
    ])
  }

  private func footer() -> NSView {
    let items: [(String, String, () -> Void)] = [
      ("gearshape", L("Settings…"), { [weak self] in self?.close(); self?.model.openSettings() }),
      ("questionmark.circle", L("How to Tuck Icons"), { [weak self] in self?.close(); self?.model.showHelp() }),
      ("lifepreserver", L("Troubleshooting"), { [weak self] in self?.close(); Help.open() }),
      ("power", L("Quit Tuck"), { NSApp.terminate(nil) }),
    ]
    let buttons = items.map { name, help, action -> NSView in
      let b = HoverButton(style: .plain, height: 28, inset: 0, radius: 7,
                          views: [symbol(name, size: 13, weight: .regular, width: nil)], centered: true, help: help, action: action)
      b.setAccessibilityLabel(help)
      return b
    }
    let row = NSStackView(views: buttons)
    row.distribution = .fillEqually
    row.spacing = 0
    row.edgeInsets = NSEdgeInsets(top: 2, left: 0, bottom: 0, right: 0)
    return row
  }
}
