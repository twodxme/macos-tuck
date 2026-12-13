import Testing
@testable import Tuck

/// A camera or microphone on means macOS's privacy indicator must stay on
/// the bar, so Tuck lets go of the restriction: `inUse` has to be right.
@MainActor
@Suite struct CaptureWatchTests {
  /// Stands in for the hardware: `inUse` is set by hand, `set(_:)` is a
  /// CoreAudio or CoreMediaIO listener firing.
  final class FakeDevices: CaptureDevices {
    var inUse = false
    var anyInUse: Bool { inUse }
    private(set) var watchCount = 0
    private(set) var unwatchCount = 0
    private var changed: (@MainActor () -> Void)?
    /// The last handler given, kept after unwatching.
    private(set) var lastHandler: (@MainActor () -> Void)?
    var watching: Bool { changed != nil }

    func watch(_ changed: @escaping @MainActor () -> Void) { watchCount += 1; self.changed = changed; lastHandler = changed }
    func unwatch() { unwatchCount += 1; changed = nil }
    func set(_ on: Bool) { inUse = on; changed?() }
  }

  func make() -> (CaptureWatch, FakeDevices, Box) {
    let devices = FakeDevices()
    let watch = CaptureWatch(devices: devices)
    let told = Box()
    watch.onChange = { told.values.append($0) }
    return (watch, devices, told)
  }

  final class Box { var values: [Bool] = [] }

  @Test func startingReadsTheStateWithoutTelling() {
    let (watch, devices, told) = make()
    devices.inUse = true
    watch.start()
    #expect(watch.inUse)
    #expect(told.values.isEmpty)
    #expect(devices.watching)
  }

  @Test func aCameraOrMicrophoneComingOnAndOffIsToldOnceEach() {
    let (watch, devices, told) = make()
    watch.start()
    devices.set(true)
    devices.set(true)  // another listener, nothing new
    devices.set(false)
    #expect(told.values == [true, false])
    #expect(!watch.inUse)
  }

  @Test func startingTwiceWatchesOnce() {
    let (watch, devices, _) = make()
    watch.start()
    watch.start()
    #expect(devices.watchCount == 1)
  }

  @Test func stoppingLetsGoAndForgets() {
    let (watch, devices, told) = make()
    watch.start()
    devices.set(true)
    watch.stop()
    #expect(!watch.inUse)
    #expect(!devices.watching)
    #expect(devices.unwatchCount == 1)
    watch.stop()
    #expect(devices.unwatchCount == 1)
    devices.inUse = false
    #expect(told.values == [true])
  }

  /// A listener already queued when Tuck stopped watching still runs.
  @Test func aLateListenerAfterStoppingChangesNothing() {
    let (watch, devices, told) = make()
    watch.start()
    let late = devices.lastHandler
    watch.stop()
    devices.inUse = true
    late?()
    #expect(!watch.inUse)
    #expect(told.values.isEmpty)
  }

  @Test func startingAgainPicksUpWhatChangedMeanwhile() {
    let (watch, devices, told) = make()
    watch.start()
    watch.stop()
    devices.inUse = true
    watch.start()
    #expect(watch.inUse)
    #expect(told.values.isEmpty)
    devices.set(false)
    #expect(told.values == [false])
  }

  // From the watcher to the bar: a call lets go of macOS's restriction.

  @Test func aCallStopsTheRestriction() {
    func may(_ capture: Bool) -> Bool {
      Concealment.mayConceal(hideWithMacOS: true, available: true, trusted: true, captureInUse: capture, refused: false)
    }
    #expect(may(false))
    #expect(!may(true))
  }

  @Test func aCallEndsTheCleanBarsHidingToo() {
    // Even the clean bar, which hides every app, lets go during a call.
    let keep = Concealment.keepSet(mayConceal: false, hides: true, scanned: true, shown: ["com.a"],
                                   collapsed: true, hideUnkeepable: true, isBlocked: { _ in false }, clean: true)
    #expect(keep == nil)
  }

  @Test func aCallPausesTheStatusWhateverElseHolds() {
    for blocked in [nil, ["iStat"]] as [[String]?] {
      for concealed in [false, true] {
        #expect(RestrictionStatus.from(hideWithMacOS: true, available: true, trusted: true, captureInUse: true,
                                       refused: true, blocked: blocked, hideUnkeepable: true,
                                       concealed: concealed, scanned: true) == .paused)
      }
    }
  }

  @MainActor @Test func theWatcherDrivesThePause() {
    let (watch, devices, _) = make()
    watch.start()
    func may() -> Bool {
      Concealment.mayConceal(hideWithMacOS: true, available: true, trusted: true, captureInUse: watch.inUse, refused: false)
    }
    #expect(may())
    devices.set(true)
    #expect(!may())
    devices.set(false)
    #expect(may())
  }
}
