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
///
/// The deciding is here; reading the hardware is `CaptureDevices`' job, so
/// tests can stand in for it.
@MainActor
final class CaptureWatch {
  private(set) var inUse = false
  /// `inUse` changed.
  var onChange: (Bool) -> Void = { _ in }

  private let devices: CaptureDevices
  private var started = false

  /// `devices` nil: the real ones.
  init(devices: CaptureDevices? = nil) {
    self.devices = devices ?? SystemCaptureDevices()
  }

  func start() {
    guard !started else { return }
    started = true
    devices.watch { [weak self] in self?.update() }
    // Read now, without telling: start runs inside a mode change, which
    // reads `inUse` itself.
    inUse = devices.anyInUse
  }

  func stop() {
    guard started else { return }
    started = false
    devices.unwatch()
    inUse = false
  }

  private func update() {
    guard started else { return }
    let now = devices.anyInUse
    guard now != inUse else { return }
    inUse = now
    onChange(now)
  }
}

/// Microphones and cameras, as `CaptureWatch` needs them.
@MainActor
protocol CaptureDevices: AnyObject {
  /// Whether any app is recording from a microphone or using a camera.
  var anyInUse: Bool { get }
  /// Calls `changed` on the main queue whenever `anyInUse` may have changed.
  func watch(_ changed: @escaping @MainActor () -> Void)
  func unwatch()
}

/// The real ones, through CoreAudio and CoreMediaIO.
@MainActor
final class SystemCaptureDevices: CaptureDevices {
  /// Audio process objects (one per process using audio), each watched
  /// for recording: a device's own "running" state is also true while it
  /// only plays (a headset, an audio interface), which isn't capture.
  private var audioProcesses: [AudioObjectID] = []
  private var cameras: [CMIOObjectID] = []
  private var watching = false
  private var changed: @MainActor () -> Void = {}

  /// What the listeners reach `self` through: they're called on CoreAudio's
  /// and CoreMediaIO's own threads, so they hop to the main queue and
  /// mustn't hold a main-actor object directly. Retained once, for good, so
  /// a late callback never finds it gone.
  private final class Target: @unchecked Sendable {
    weak var devices: SystemCaptureDevices?

    func onMain(_ body: @escaping @Sendable @MainActor (SystemCaptureDevices) -> Void) {
      DispatchQueue.main.async { MainActor.assumeIsolated { if let d = self.devices { body(d) } } }
    }

    static func from(_ context: UnsafeMutableRawPointer?) -> Target? {
      context.map { Unmanaged<Target>.fromOpaque($0).takeUnretainedValue() }
    }
  }
  private let target = Target()
  private let context: UnsafeMutableRawPointer

  // C-function listeners, not blocks: CoreAudio keeps a copy of every
  // listener block ever added, even once removed, and the process list is
  // watched again on every change (tens of thousands of blocks in two
  // weeks). The function versions free what they add.
  nonisolated private static let audioProc: AudioObjectPropertyListenerProc = { _, _, _, context in
    Target.from(context)?.onMain { $0.changed() }
    return noErr
  }
  nonisolated private static let audioListProc: AudioObjectPropertyListenerProc = { _, _, _, context in
    Target.from(context)?.onMain { $0.watchAudioProcesses(); $0.changed() }
    return noErr
  }
  nonisolated private static let cameraProc: CMIOObjectPropertyListenerProc = { _, _, _, context in
    Target.from(context)?.onMain { $0.changed() }
    return noErr
  }
  nonisolated private static let cameraListProc: CMIOObjectPropertyListenerProc = { _, _, _, context in
    Target.from(context)?.onMain { $0.watchCameras(); $0.changed() }
    return noErr
  }

  init() {
    context = Unmanaged.passRetained(target).toOpaque()
    target.devices = self
  }

  var anyInUse: Bool {
    audioProcesses.contains { Self.audioRecording($0) } || cameras.contains { Self.cameraRunning($0) }
  }

  func watch(_ changed: @escaping @MainActor () -> Void) {
    self.changed = changed
    guard !watching else { return }
    watching = true
    var processes = Self.address(kAudioHardwarePropertyProcessObjectList)
    AudioObjectAddPropertyListener(AudioObjectID(kAudioObjectSystemObject), &processes, Self.audioListProc, context)
    var cams = Self.cmioAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
    CMIOObjectAddPropertyListener(CMIOObjectID(kCMIOObjectSystemObject), &cams, Self.cameraListProc, context)
    watchAudioProcesses()
    watchCameras()
  }

  func unwatch() {
    changed = {}
    guard watching else { return }
    watching = false
    var processes = Self.address(kAudioHardwarePropertyProcessObjectList)
    AudioObjectRemovePropertyListener(AudioObjectID(kAudioObjectSystemObject), &processes, Self.audioListProc, context)
    var cams = Self.cmioAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
    CMIOObjectRemovePropertyListener(CMIOObjectID(kCMIOObjectSystemObject), &cams, Self.cameraListProc, context)
    unwatchAudioProcesses()
    unwatchCameras()
  }

  // MARK: microphones

  private func watchAudioProcesses() {
    unwatchAudioProcesses()
    audioProcesses = Self.list(kAudioHardwarePropertyProcessObjectList)
    for p in audioProcesses {
      var a = Self.address(kAudioProcessPropertyIsRunningInput)
      AudioObjectAddPropertyListener(p, &a, Self.audioProc, context)
    }
  }

  private func unwatchAudioProcesses() {
    for p in audioProcesses {
      var a = Self.address(kAudioProcessPropertyIsRunningInput)
      AudioObjectRemovePropertyListener(p, &a, Self.audioProc, context)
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
      CMIOObjectAddPropertyListener(c, &a, Self.cameraProc, context)
    }
  }

  private func unwatchCameras() {
    for c in cameras {
      var a = Self.cmioAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
      CMIOObjectRemovePropertyListener(c, &a, Self.cameraProc, context)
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
