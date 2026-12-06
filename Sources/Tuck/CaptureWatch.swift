import CoreAudio
import CoreMediaIO
import Foundation

/// Whether any app is using a microphone or camera, told the moment it
/// changes (CoreAudio and CoreMediaIO property listeners: nothing polls).
///
/// macOS 27's visibility restriction (`MenuBarRestriction`) also takes
/// macOS's own camera and microphone indicator off the menu bar. That
/// indicator is a privacy promise, so Tuck lets go of the restriction while
/// either is in use, and tucks icons away with the divider meanwhile.
@MainActor
final class CaptureWatch {
  private(set) var inUse = false
  /// `inUse` changed.
  var onChange: (Bool) -> Void = { _ in }

  /// Audio process objects (one per process using audio), each watched
  /// for recording: a device's own "running" state is also true while it
  /// only plays (a headset, an audio interface), which isn't capture.
  private var audioProcesses: [AudioObjectID] = []
  private var cameras: [CMIOObjectID] = []
  private let queue = DispatchQueue.main
  private var started = false

  /// What the listener blocks hold instead of `self`: they're called on the
  /// main queue, but typed as callable from anywhere, so they mustn't
  /// capture a main-actor object directly.
  private final class Target: @unchecked Sendable {
    weak var watch: CaptureWatch?
  }
  private let target = Target()

  // Listener blocks are kept so the very same ones can be removed.
  private let audioListener: AudioObjectPropertyListenerBlock
  private let audioListListener: AudioObjectPropertyListenerBlock
  private let cameraListener: CMIOObjectPropertyListenerBlock
  private let cameraListListener: CMIOObjectPropertyListenerBlock

  init() {
    let t = target
    audioListener = { _, _ in MainActor.assumeIsolated { t.watch?.update() } }
    audioListListener = { _, _ in MainActor.assumeIsolated { t.watch?.watchAudioDevices(); t.watch?.update() } }
    cameraListener = { _, _ in MainActor.assumeIsolated { t.watch?.update() } }
    cameraListListener = { _, _ in MainActor.assumeIsolated { t.watch?.watchCameras(); t.watch?.update() } }
    target.watch = self
  }

  func start() {
    guard !started else { return }
    started = true
    var processes = Self.address(kAudioHardwarePropertyProcessObjectList)
    AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &processes, queue, audioListListener)
    var cams = Self.cmioAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
    CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &cams, queue, cameraListListener)
    watchAudioDevices()
    watchCameras()
    // Read now, without telling: start runs inside a mode change, which
    // reads `inUse` itself.
    inUse = audioProcesses.contains { Self.audioRecording($0) } || cameras.contains { Self.cameraRunning($0) }
  }

  func stop() {
    guard started else { return }
    started = false
    var processes = Self.address(kAudioHardwarePropertyProcessObjectList)
    AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &processes, queue, audioListListener)
    var cams = Self.cmioAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
    CMIOObjectRemovePropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &cams, queue, cameraListListener)
    unwatchAudioDevices()
    unwatchCameras()
    inUse = false
  }

  private func update() {
    guard started else { return }
    let now = audioProcesses.contains { Self.audioRecording($0) } || cameras.contains { Self.cameraRunning($0) }
    guard now != inUse else { return }
    inUse = now
    onChange(now)
  }

  // MARK: microphones

  private func watchAudioDevices() {
    unwatchAudioDevices()
    audioProcesses = Self.list(kAudioHardwarePropertyProcessObjectList)
    for p in audioProcesses {
      var a = Self.address(kAudioProcessPropertyIsRunningInput)
      AudioObjectAddPropertyListenerBlock(p, &a, queue, audioListener)
    }
  }

  private func unwatchAudioDevices() {
    for p in audioProcesses {
      var a = Self.address(kAudioProcessPropertyIsRunningInput)
      AudioObjectRemovePropertyListenerBlock(p, &a, queue, audioListener)
    }
    audioProcesses = []
  }

  private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
  }

  private static func list(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
    var a = address(selector)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size) == noErr, size > 0 else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids) == noErr else { return [] }
    return ids
  }

  /// This process is recording from some input.
  private static func audioRecording(_ id: AudioObjectID) -> Bool {
    var a = address(kAudioProcessPropertyIsRunningInput)
    var running: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &running) == noErr && running != 0
  }

  // MARK: cameras

  private func watchCameras() {
    unwatchCameras()
    cameras = Self.cameraDevices()
    for c in cameras {
      var a = Self.cmioAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
      CMIOObjectAddPropertyListenerBlock(c, &a, queue, cameraListener)
    }
  }

  private func unwatchCameras() {
    for c in cameras {
      var a = Self.cmioAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
      CMIOObjectRemovePropertyListenerBlock(c, &a, queue, cameraListener)
    }
    cameras = []
  }

  private static func cmioAddress(_ selector: CMIOObjectPropertySelector) -> CMIOObjectPropertyAddress {
    CMIOObjectPropertyAddress(mSelector: selector,
                              mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                              mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
  }

  private static func cameraDevices() -> [CMIOObjectID] {
    var a = cmioAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
    var size: UInt32 = 0
    guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &a, 0, nil, &size) == noErr else { return [] }
    var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
    var used: UInt32 = 0
    guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &a, 0, nil, size, &used, &ids) == noErr else { return [] }
    return ids
  }

  private static func cameraRunning(_ id: CMIOObjectID) -> Bool {
    var a = cmioAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
    var running: UInt32 = 0
    var used: UInt32 = 0
    return CMIOObjectGetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &running) == noErr && running != 0
  }
}
