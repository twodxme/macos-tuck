import AppKit
import os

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
    /// Tuck's own memory use, in MB.
    var memoryMB: Int?
  }

  /// Well past Tuck's usual 25 MB or so: something is holding on to memory.
  static let memoryLimitMB = 100

  enum Fix: Equatable {
    case hideUnkeepable, resetLayout, openAccessibility, retryRestriction, update, restart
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
      add("blocked", L("%@ can't stay on the menu bar while macOS hides the others, so the « button can show.", who),
          .hideUnkeepable, L("Hide Those Too"))
    case .refused:
      add("refused", L("macOS turned down “Take tucked icons off the menu bar”, so Tuck uses its divider for now."),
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
      add("twoTucks", L("Tuck and Tuck Dev are both running. Quit one, or start it before the other."))
    }
    if s.shortcutClash {
      add("shortcut", L("Tuck's shortcut is taken by macOS or another of Tuck's shortcuts, so it won't work."),
          .open(.general), L("Change Shortcut…"))
    }
    if let mb = s.memoryMB, mb > memoryLimitMB {
      add("memory", L("Tuck is using %d MB of memory, far more than its usual 25 or so. Restarting it frees the memory; if it grows again, please report it.", mb),
          .restart, L("Restart Tuck"))
    }
    if let version = s.update {
      add("update", L("Tuck %@ is out. Problems may already be fixed there.", version), .update, L("Update"))
    }
    return out
  }

  /// This process's memory as Activity Monitor counts it (its footprint).
  static func footprintMB() -> Int? {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : nil
  }
}

/// Opens Tuck again once this copy has quit (one Tuck at a time): after an
/// update, or Check for Problems' Restart Tuck. False, with Tuck still
/// running, if the helper couldn't start: quitting then would leave nothing
/// to open it again.
@MainActor
func relaunchTuck() -> Bool {
  let pid = ProcessInfo.processInfo.processIdentifier
  let p = Process()
  p.executableURL = URL(fileURLWithPath: "/bin/sh")
  p.arguments = ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"",
                 Bundle.main.bundlePath]
  do { try p.run() } catch {
    Logger(subsystem: AppVariant.bundleID, category: "update").error("relaunch failed: \(error.localizedDescription, privacy: .public)")
    return false
  }
  NSApp.terminate(nil)
  return true
}
