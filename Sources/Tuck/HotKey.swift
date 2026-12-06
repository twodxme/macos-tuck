import Carbon.HIToolbox

/// System-wide shortcuts through Carbon's RegisterEventHotKey: no
/// Accessibility or Input Monitoring permission needed, unlike event taps.
/// Each slot reports both press and release, so a shortcut can be tapped
/// or held (hold-to-peek).
@MainActor
final class HotKeys {
  enum Slot: Hashable {
    case toggle, quickOpen
    /// ⌃⌥n, opening one tucked icon.
    case icon(Int)
    /// ⌃⌥⇧n, applying a saved layout.
    case layout(Int)

    var id: UInt32 {
      switch self {
      case .toggle: return 1
      case .quickOpen: return 2
      case .icon(let n): return 100 + UInt32(n)
      case .layout(let n): return 200 + UInt32(n)
      }
    }
  }

  /// What came of registering a shortcut. Carbon refuses a combination
  /// only when this process holds it already; another app's ordinary hot
  /// keys can't be seen at all. macOS's own shortcuts can be, and win.
  enum Status: Equatable {
    case off, active
    /// One of Tuck's own shortcuts holds this combination already.
    case taken
    /// macOS uses it (System Settings → Keyboard → Keyboard Shortcuts), so
    /// it never reaches Tuck while that shortcut is on.
    case system
  }

  struct Handlers {
    var pressed: () -> Void
    var released: () -> Void = {}
  }

  private var refs: [Slot: EventHotKeyRef] = [:]
  private static var handlers: [UInt32: Handlers] = [:]
  private static var handlerInstalled = false

  @discardableResult
  func register(_ slot: Slot, _ combo: HotKeyCombo?, _ handlers: Handlers) -> Status {
    unregister(slot)
    guard let combo else { return .off }
    HotKeys.installHandlerOnce()
    let id = EventHotKeyID(signature: OSType(0x5455_434B), id: slot.id) // 'TUCK'
    var ref: EventHotKeyRef?
    let err = RegisterEventHotKey(combo.keyCode, combo.modifiers, id, GetApplicationEventTarget(), 0, &ref)
    guard err == noErr, let ref else { return .taken }
    refs[slot] = ref
    HotKeys.handlers[slot.id] = handlers
    return HotKeys.systemUses(combo) ? .system : .active
  }

  /// Is this one of macOS's own enabled shortcuts (Spotlight, screenshots,
  /// Mission Control and the rest)?
  static func systemUses(_ combo: HotKeyCombo) -> Bool {
    var out: Unmanaged<CFArray>?
    guard CopySymbolicHotKeys(&out) == noErr, let list = out?.takeRetainedValue() as? [[String: Any]] else { return false }
    let mask = HotKeyCombo.cmd | HotKeyCombo.shift | HotKeyCombo.opt | HotKeyCombo.ctrl
    return list.contains { d in
      (d["kHISymbolicHotKeyEnabled"] as? Bool ?? false)
        && (d["kHISymbolicHotKeyCode"] as? Int).map(UInt32.init) == combo.keyCode
        && (d["kHISymbolicHotKeyModifiers"] as? Int).map { UInt32($0) & mask } == combo.modifiers
    }
  }

  func unregister(_ slot: Slot) {
    if let ref = refs.removeValue(forKey: slot) { UnregisterEventHotKey(ref) }
    HotKeys.handlers[slot.id] = nil
  }

  /// Every icon and layout slot, before registering the current set afresh.
  func unregisterIcons() {
    for slot in refs.keys {
      switch slot {
      case .icon, .layout: unregister(slot)
      default: break
      }
    }
  }

  private static func installHandlerOnce() {
    guard !handlerInstalled else { return }
    handlerInstalled = true
    var specs = [
      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
    ]
    InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
      guard let event else { return noErr }
      var id = EventHotKeyID()
      GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                        nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
      guard id.signature == OSType(0x5455_434B) else { return OSStatus(eventNotHandledErr) }
      let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
      let slot = id.id
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard let h = HotKeys.handlers[slot] else { return }
          pressed ? h.pressed() : h.released()
        }
      }
      return noErr
    }, specs.count, &specs, nil, nil)
  }
}
