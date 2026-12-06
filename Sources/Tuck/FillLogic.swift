import CoreGraphics

/// The decisions behind filling the menu bar on a display without a notch
/// (StatusController+Fill), apart from AppKit so they can be tested: what
/// one reading of the bar means, and what to remember between readings.
struct FillReading {
  /// The front app's menu's right edge, or nil if it couldn't be read.
  var menuMaxX: CGFloat?
  /// Tuck's own items, left to right, from Accessibility.
  var own: [ClosedRange<CGFloat>]
  /// The arrow's window's right edge, which Tuck knows without asking.
  var arrowMaxX: CGFloat
}

enum FillDecision: Equatable {
  /// Lay out like this.
  case layout(divider: CGFloat, pad: CGFloat)
  /// The bar hasn't caught up with the last layout yet: read it again.
  case retry
  /// Leave things as they are.
  case keep
  /// Leave things as they are: the layout called for is the one just
  /// replaced, for the same menu. Going back would start a loop.
  case flip
}

/// What's remembered from one reading to the next.
struct FillMemory: Equatable {
  /// The arrow's width with no padding, last time it had none.
  var arrowPlainWidth: CGFloat?
  /// Where the arrow's right edge was at the last settled reading.
  var arrowRightEdge: CGFloat?
  /// The menu edge the current layout was worked out for.
  var menuMaxX: CGFloat?
  /// Extra room left by the menu after macOS dropped the divider with a
  /// layout made for that very menu.
  var slack: CGFloat = 0
  /// From the last settled reading: where the divider's right edge sits
  /// with no padding, the plain arrow's width, and whether padding is
  /// allowed. Everything a layout needs but the menu, so one can be made
  /// the moment another app comes forward, before measuring again.
  var base: (dividerRight: CGFloat, arrowWidth: CGFloat, padAllowed: Bool)?
  /// The layout the last change replaced, for which menu, and when: a
  /// reading that calls for it again soon after, for the same menu, is
  /// one that changes with the layout itself (it would flip back and forth).
  var replaced: (divider: CGFloat, pad: CGFloat, menuMaxX: CGFloat?, at: Double)?
  static let flipWindow: Double = 5

  static func == (a: FillMemory, b: FillMemory) -> Bool {
    a.arrowPlainWidth == b.arrowPlainWidth && a.arrowRightEdge == b.arrowRightEdge
      && a.menuMaxX == b.menuMaxX && a.slack == b.slack
      && a.base?.dividerRight == b.base?.dividerRight && a.base?.arrowWidth == b.base?.arrowWidth
      && a.base?.padAllowed == b.base?.padAllowed
      && a.replaced?.divider == b.replaced?.divider && a.replaced?.pad == b.replaced?.pad
      && a.replaced?.menuMaxX == b.replaced?.menuMaxX && a.replaced?.at == b.replaced?.at
  }

  /// A layout was set, replacing `old`, made for `menuMaxX` as last read.
  mutating func applied(replacing old: (divider: CGFloat, pad: CGFloat), now: Double) {
    replaced = (old.divider, old.pad, menuMaxX, now)
  }

  /// A layout for `menuMaxX` from the last settled reading, without
  /// measuring. Nil before the first one.
  func layout(menuMaxX: CGFloat, stretch: CGFloat, screenWidth: CGFloat) -> (divider: CGFloat, pad: CGFloat)? {
    guard let base else { return nil }
    return fillLayout(room: base.dividerRight - menuMaxX, stretch: stretch, screenWidth: screenWidth,
                      arrowWidth: base.arrowWidth, padAllowed: base.padAllowed, slack: slack)
  }

  /// What a reading of the bar calls for, given the layout last set
  /// (`divider`, `pad`). `canRetry`: re-reads are left. `now`: seconds,
  /// any fixed origin.
  mutating func decide(_ r: FillReading, divider: CGFloat, pad: CGFloat, stretch: CGFloat,
                       screenWidth: CGFloat, canRetry: Bool, now: Double = 0) -> FillDecision {
    guard let a = r.own.first(where: { abs($0.upperBound - r.arrowMaxX) < 3 }) else {
      // Mid-move: the arrow isn't where its window says yet.
      return canRetry ? .retry : .keep
    }
    guard let menuMaxX = r.menuMaxX else { return .layout(divider: stretch, pad: 0) }
    // The bar lags what Tuck last set, and moves in steps (the arrow can
    // grow before it moves over): measure only once the arrow shows the
    // padding last set, its right edge where it was. Otherwise the padding
    // gets counted twice. A few tries; after that the arrow itself changed
    // (its count, icons right of it), so take it as it is.
    let width = a.upperBound - a.lowerBound
    if pad == 0, arrowPlainWidth == nil { arrowPlainWidth = width }
    var shown = width - (arrowPlainWidth ?? width - pad)
    let edgeHeld = arrowRightEdge.map { abs($0 - a.upperBound) <= 3 } ?? true
    if abs(shown - pad) > 3 || !edgeHeld {
      if canRetry { return .retry }
      arrowPlainWidth = width - pad
      shown = pad
    }
    arrowRightEdge = a.upperBound
    if pad == 0 { arrowPlainWidth = width }
    let plain = width - shown
    // The divider: left of the arrow, as long as last set or (the bar
    // still catching up) the widest item there; tucked icons have gone to «.
    let left = r.own.filter { $0.upperBound <= a.lowerBound + 1 }
    let d = left.last(where: { abs(($0.upperBound - $0.lowerBound) - divider) < 5 })
      ?? left.filter { $0.upperBound - $0.lowerBound >= 100 }
        .max { ($0.upperBound - $0.lowerBound) < ($1.upperBound - $1.lowerBound) }
    if d == nil, let made = self.menuMaxX, abs(made - menuMaxX) < 2 {
      // macOS dropped it with a layout made for this very menu: leave
      // more room than worked out.
      slack = min(slack + 24, 192)
    }
    self.menuMaxX = menuMaxX
    // Padding only with nothing between divider and arrow: blank space
    // with an icon in the middle of it would look broken. Without the
    // padding the divider would end 6 points left of the plain arrow.
    let adjacent = d.map { abs(a.lowerBound - $0.upperBound) < 12 } ?? true
    let dividerRight = d.map { $0.upperBound + shown } ?? (a.upperBound - plain - 6)
    base = (dividerRight, plain, adjacent)
    let l = fillLayout(room: dividerRight - menuMaxX, stretch: stretch, screenWidth: screenWidth,
                       arrowWidth: plain, padAllowed: adjacent, slack: slack)
    let changes = abs(l.divider - divider) >= 1 || abs(l.pad - pad) >= 1
    if changes, let old = replaced, now - old.at < Self.flipWindow,
       abs(l.divider - old.divider) < 1, abs(l.pad - old.pad) < 1,
       let made = old.menuMaxX, abs(made - menuMaxX) < 2 {
      return .flip
    }
    return .layout(divider: l.divider, pad: l.pad)
  }
}

/// The always-hidden divider's length while Tuck is open on a display
/// without a notch: it reaches from the leftmost shown icon (`right`, its
/// right edge, which stays put) to the front app's menu, under the same
/// ceiling and margin as the tucked-away divider. No padding: tucked icons
/// sit between it and the arrow.
func hiddenDividerLength(right: CGFloat, menuMaxX: CGFloat, stretch: CGFloat, screenWidth: CGFloat,
                         slack: CGFloat = 0) -> CGFloat {
  fillLayout(room: right - menuMaxX, stretch: stretch, screenWidth: screenWidth, arrowWidth: 0,
             padAllowed: false, slack: slack).divider
}
