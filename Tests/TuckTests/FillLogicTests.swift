import CoreGraphics
import Testing
@testable import Tuck

/// Readings as measured on a 1920-point external display (x from -1920),
/// arrow ending at -503, stretch 920: Ghostty's menu ends at -1555,
/// Chrome's at -1297.
@Suite struct FillLogicTests {
  let stretch: CGFloat = 920, screen: CGFloat = 1920
  let plainDivider: ClosedRange<CGFloat> = -1459 ... -537
  let plainArrow: ClosedRange<CGFloat> = -531 ... -503

  func decide(_ m: inout FillMemory, menu: CGFloat?, own: [ClosedRange<CGFloat>],
              divider: CGFloat = 920, pad: CGFloat = 0, canRetry: Bool = true) -> FillDecision {
    m.decide(FillReading(menuMaxX: menu, own: own, arrowMaxX: -503), divider: divider, pad: pad,
             stretch: stretch, screenWidth: screen, canRetry: canRetry)
  }

  @Test func shortMenuGetsPaddingThatHolds() {
    var m = FillMemory()
    #expect(decide(&m, menu: -1555, own: [plainDivider, plainArrow]) == .layout(divider: 920, pad: 54))
    // The bar hasn't caught up: the arrow is still plain. Read again.
    #expect(decide(&m, menu: -1555, own: [plainDivider, plainArrow], pad: 54) == .retry)
    // Caught up: divider moved left by the padding, arrow 54 wider. Same answer, so it's stable.
    #expect(decide(&m, menu: -1555, own: [-1513 ... -591, -585 ... -503], pad: 54) == .layout(divider: 920, pad: 54))
  }

  @Test func longMenuShrinksTheDividerAtOnce() {
    var m = FillMemory()
    _ = decide(&m, menu: -1555, own: [plainDivider, plainArrow])
    // Chrome comes forward: a layout straight from memory, no reading.
    let l = m.layout(menuMaxX: -1297, stretch: stretch, screenWidth: screen)
    #expect(l?.divider == 716 && l?.pad == 0)
    // And measuring confirms it, with the divider as macOS laid it out.
    #expect(decide(&m, menu: -1297, own: [-1255 ... -537, plainArrow], divider: 716) == .layout(divider: 716, pad: 0))
  }

  /// 1.4.4: the arrow kept reading plain however padded (its accessibility
  /// frame left the padding out), so every reading undid the last change.
  @Test func readingThatUndoesTheLastChangeIsHeld() {
    var m = FillMemory()
    #expect(decide(&m, menu: -1555, own: [plainDivider, plainArrow]) == .layout(divider: 920, pad: 54))
    m.applied(replacing: (920, 0), now: 0)
    // Divider moved over for the padding; arrow still reads plain: a gap.
    let r = FillReading(menuMaxX: -1555, own: [-1513 ... -591, plainArrow], arrowMaxX: -503)
    #expect(m.decide(r, divider: 920, pad: 54, stretch: stretch, screenWidth: screen, canRetry: false, now: 1) == .flip)
    // Long after, or for another menu, it's a real change.
    var later = m
    #expect(later.decide(r, divider: 920, pad: 54, stretch: stretch, screenWidth: screen, canRetry: false, now: 60)
      == .layout(divider: 920, pad: 0))
  }

  @Test func noLayoutFromMemoryBeforeAReading() {
    #expect(FillMemory().layout(menuMaxX: -1297, stretch: stretch, screenWidth: screen) == nil)
  }

  @Test func droppedDividerForTheSameMenuLeavesMoreRoom() {
    var m = FillMemory()
    _ = decide(&m, menu: -1555, own: [plainDivider, plainArrow])
    _ = decide(&m, menu: -1555, own: [-1513 ... -591, -585 ... -503], pad: 54)
    // macOS dropped the divider anyway: only the arrow is left.
    #expect(decide(&m, menu: -1555, own: [-585 ... -503], pad: 54) == .layout(divider: 920, pad: 30))
    #expect(m.slack == 24)
  }

  @Test func droppedForAnotherMenuIsNoReasonForSlack() {
    var m = FillMemory()
    _ = decide(&m, menu: -1555, own: [plainDivider, plainArrow])
    // Chrome came forward before Tuck could react: dropped, but for a new menu.
    #expect(decide(&m, menu: -1297, own: [plainArrow]) == .layout(divider: 716, pad: 0))
    #expect(m.slack == 0)
  }

  @Test func iconBetweenDividerAndArrowMeansNoPadding() {
    var m = FillMemory()
    // An icon (-559…-537) sits between them; the divider's right edge is 22 further left.
    #expect(decide(&m, menu: -1555, own: [-1481 ... -559, -559 ... -537, plainArrow]) == .layout(divider: 920, pad: 0))
  }

  @Test func unreadableBarKeepsOrFallsBack() {
    var m = FillMemory()
    // Arrow not where its window is: try again, then leave it.
    #expect(decide(&m, menu: -1555, own: [plainDivider]) == .retry)
    #expect(decide(&m, menu: -1555, own: [plainDivider], canRetry: false) == .keep)
    // App menu unreadable: a plain stretched divider.
    #expect(decide(&m, menu: nil, own: [plainDivider, plainArrow]) == .layout(divider: 920, pad: 0))
  }

  @Test func arrowThatChangedOnItsOwnIsTakenAsIs() {
    var m = FillMemory()
    _ = decide(&m, menu: -1555, own: [plainDivider, plainArrow])
    // Out of re-reads and the arrow still doesn't match (its count grew,
    // say): take its width as plain-plus-padding and carry on.
    #expect(decide(&m, menu: -1555, own: [-1459 ... -537, -531 ... -495], pad: 54, canRetry: false) != .retry)
  }

  @Test func alwaysHiddenDividerFitsTheMenuToo() {
    // Open, tucked icons shown from -900: the hidden divider ends there.
    // Ghostty's short menu: as long as allowed.
    #expect(hiddenDividerLength(right: -900, menuMaxX: -1555, stretch: stretch, screenWidth: screen) == 611)
    // Chrome's long menu: shorter, so macOS doesn't drop it.
    #expect(hiddenDividerLength(right: -900, menuMaxX: -1297, stretch: stretch, screenWidth: screen) == 353)
    // A wide gap: capped at the ceiling.
    #expect(hiddenDividerLength(right: -100, menuMaxX: -1555, stretch: stretch, screenWidth: screen) == 920)
    // After a drop: more room left.
    #expect(hiddenDividerLength(right: -900, menuMaxX: -1555, stretch: stretch, screenWidth: screen, slack: 24) == 587)
  }
}
