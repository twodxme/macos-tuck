import AppKit

/// Global shortcut presets. A free-form recorder would need a lot of UI for
/// little gain; these cover the common picks and avoid system shortcuts.
enum HotKeyPreset: String, CaseIterable, Identifiable {
  case none, optCmdBackslash, ctrlOptCmdT, shiftCmdBackslash, ctrlOptBackslash, optCmdSlash, ctrlOptCmdO
  var id: String { rawValue }

  var label: String {
    switch self {
    case .none: return L("None")
    case .optCmdBackslash: return "⌥⌘\\"
    case .ctrlOptCmdT: return "⌃⌥⌘T"
    case .shiftCmdBackslash: return "⇧⌘\\"
    case .ctrlOptBackslash: return "⌃⌥\\"
    case .optCmdSlash: return "⌥⌘/"
    case .ctrlOptCmdO: return "⌃⌥⌘O"
    }
  }

  var combo: HotKeyCombo? {
    let cmd = HotKeyCombo.cmd, shift = HotKeyCombo.shift, opt = HotKeyCombo.opt, ctrl = HotKeyCombo.ctrl
    let backslash: UInt32 = 0x2A, t: UInt32 = 0x11, slash: UInt32 = 0x2C, o: UInt32 = 0x1F
    switch self {
    case .none: return nil
    case .optCmdBackslash: return HotKeyCombo(keyCode: backslash, modifiers: opt | cmd)
    case .ctrlOptCmdT: return HotKeyCombo(keyCode: t, modifiers: ctrl | opt | cmd)
    case .shiftCmdBackslash: return HotKeyCombo(keyCode: backslash, modifiers: shift | cmd)
    case .ctrlOptBackslash: return HotKeyCombo(keyCode: backslash, modifiers: ctrl | opt)
    case .optCmdSlash: return HotKeyCombo(keyCode: slash, modifiers: opt | cmd)
    case .ctrlOptCmdO: return HotKeyCombo(keyCode: o, modifiers: ctrl | opt | cmd)
    }
  }
}

/// A key and Carbon modifier mask: a global shortcut.
struct HotKeyCombo: Equatable, Sendable {
  var keyCode: UInt32
  var modifiers: UInt32

  static let cmd: UInt32 = 1 << 8, shift: UInt32 = 1 << 9, opt: UInt32 = 1 << 11, ctrl: UInt32 = 1 << 12

  /// Virtual key codes (ANSI layout) for the names a custom shortcut may use.
  static let keyCodes: [String: UInt32] = {
    var k: [String: UInt32] = [
      "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07, "c": 0x08, "v": 0x09,
      "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "y": 0x10, "t": 0x11, "o": 0x1F, "u": 0x20, "i": 0x22,
      "p": 0x23, "l": 0x25, "j": 0x26, "k": 0x28, "n": 0x2D, "m": 0x2E,
      "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "5": 0x17, "6": 0x16, "7": 0x1A, "8": 0x1C, "9": 0x19, "0": 0x1D,
      "-": 0x1B, "=": 0x18, "[": 0x21, "]": 0x1E, "'": 0x27, ";": 0x29, "\\": 0x2A, ",": 0x2B, "/": 0x2C, ".": 0x2F, "`": 0x32,
      "space": 0x31, "return": 0x24, "tab": 0x30, "escape": 0x35, "delete": 0x33,
      "left": 0x7B, "right": 0x7C, "down": 0x7D, "up": 0x7E,
    ]
    let f: [UInt32] = [0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F]
    for (i, code) in f.enumerated() { k["f\(i + 1)"] = code }
    k["backslash"] = 0x2A; k["slash"] = 0x2C; k["comma"] = 0x2B; k["period"] = 0x2F
    return k
  }()

  /// Parses "ctrl+opt+space" style text (also cmd/command, opt/option/alt,
  /// ctrl/control, shift). Needs at least one of ⌘, ⌥ or ⌃: a bare key or
  /// ⇧-key would swallow ordinary typing system-wide.
  init?(parsing text: String) {
    let parts = text.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
    guard let keyName = parts.last, let code = HotKeyCombo.keyCodes[keyName] else { return nil }
    var mods: UInt32 = 0
    for m in parts.dropLast() {
      switch m {
      case "cmd", "command": mods |= HotKeyCombo.cmd
      case "opt", "option", "alt": mods |= HotKeyCombo.opt
      case "ctrl", "control": mods |= HotKeyCombo.ctrl
      case "shift": mods |= HotKeyCombo.shift
      default: return nil
      }
    }
    guard mods & (HotKeyCombo.cmd | HotKeyCombo.opt | HotKeyCombo.ctrl) != 0 else { return nil }
    self.init(keyCode: code, modifiers: mods)
  }

  init(keyCode: UInt32, modifiers: UInt32) {
    self.keyCode = keyCode
    self.modifiers = modifiers
  }

  /// ⌃⌥1 … ⌃⌥9: the shortcuts that open a single tucked icon.
  static func iconSlot(_ n: Int) -> HotKeyCombo? {
    guard TuckSettings.iconSlots.contains(n), let code = keyCodes[String(n)] else { return nil }
    return HotKeyCombo(keyCode: code, modifiers: ctrl | opt)
  }

  /// ⌃⌥⇧n, applying a saved layout.
  static func layoutSlot(_ n: Int) -> HotKeyCombo? {
    guard TuckSettings.iconSlots.contains(n), let code = keyCodes[String(n)] else { return nil }
    return HotKeyCombo(keyCode: code, modifiers: ctrl | opt | shift)
  }
}
