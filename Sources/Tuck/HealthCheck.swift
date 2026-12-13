import AppKit

/// Check for Problems (Settings → About): looks over what Tuck already
/// knows for the usual reasons it misbehaves, and says each in plain words
/// with a one-click fix where there is one. Reads state; changes nothing.
enum HealthCheck {
  /// What the checks look at, gathered when the button is pressed.
  struct Snapshot: Equatable {
    var restriction: RestrictionStatus = .off
    var hideUnkeepable = false
    var misplaced = false
    var trusted = true
    /// A setting that needs Accessibility is on.
    var needsTrust = false
    /// Another menu bar hider that's running, by name.
    var otherHider: String?
    /// The other Tuck (Tuck Dev, or the installed one) is running.
    var otherTuckRunning = false
    /// The main shortcut is taken by macOS or another of Tuck's.
    var shortcutClash = false
    /// A newer Tuck, by version.
    var update: String?
  }

  enum Fix: Equatable {
    case hideUnkeepable, resetLayout, openAccessibility, retryRestriction, update
    case open(SettingsPane)
  }

  struct Finding: Equatable, Identifiable {
    var id: String
    var text: String
    var fix: Fix?
    var fixLabel: String?
  }

  static func findings(_ s: Snapshot) -> [Finding] {
    var out: [Finding] = []
    func add(_ id: String, _ text: String, _ fix: Fix? = nil, _ label: String? = nil) {
      out.append(Finding(id: id, text: text, fix: fix, fixLabel: label))
    }
    if s.misplaced {
      add("misplaced", L("Tuck's divider is right of its arrow, so nothing can be tucked away."),
          .resetLayout, L("Reset Arrow and Divider"))
    }
    if s.needsTrust && !s.trusted {
      add("access", L("Tuck doesn't have Accessibility permission, so it can't see or hide other apps' icons."),
          .openAccessibility, L("Open System Settings…"))
    }
    switch s.restriction {
    case .blocked(let names) where !s.hideUnkeepable:
      let who = names.isEmpty ? L("An app") : ListFormatter.localizedString(byJoining: names)
      add("blocked", L("%@ can't stay on the menu bar while macOS hides the rest, so the « button can show.", who),
          .hideUnkeepable, L("Hide Those Too"))
    case .refused:
      add("refused", L("macOS turned down hiding tucked icons the macOS 27 way, so Tuck uses its divider for now."),
          .retryRestriction, L("Try Again"))
    case .paused:
      add("paused", L("A camera or microphone is on, so macOS may show its « button for now. It goes again when they're off."))
    default: break
    }
    if let hider = s.otherHider {
      add("hider", L("%@ is running too. Two menu bar hiders move each other's icons around.", hider),
          .open(.general), L("Switch to Tuck…"))
    }
    if s.otherTuckRunning {
      add("twoTucks", L("Tuck and Tuck Dev are both running. Quit one, or open it first, before the other."))
    }
    if s.shortcutClash {
      add("shortcut", L("Tuck's shortcut is taken by macOS or another of Tuck's shortcuts, so it won't work."),
          .open(.general), L("Change Shortcut…"))
    }
    if let version = s.update {
      add("update", L("Tuck %@ is out. Problems may already be fixed there.", version), .update, L("Update"))
    }
    return out
  }
}
