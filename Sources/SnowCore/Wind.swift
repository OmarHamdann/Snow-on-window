import CoreGraphics
import Foundation

/// The wind every drifting thing shares: a steady sideways push with two slow gusts on top.
///
/// Speed at time `t` is `base + gustiness · (10·sin(0.13t) + 5·sin(0.31t + 1.7))` points per second.
/// It is written as a formula rather than stepped, so how far the wind has carried something
/// can be worked out for any moment, past or future.
public struct Wind: Equatable, Sendable {
    /// Steady sideways speed in points per second. Negative blows to the left.
    public var base: CGFloat
    /// Scales the gusts; 0 gives a perfectly steady wind.
    public var gustiness: CGFloat

    public init(base: CGFloat = 0, gustiness: CGFloat = 1) {
        self.base = base
        self.gustiness = gustiness
    }

    public func speed(at time: CGFloat) -> CGFloat {
        base + gustiness * (10 * sin(0.13 * time) + 5 * sin(0.31 * time + 1.7))
    }

    /// How far the wind has carried a fully exposed object since time zero.
    public func travel(at time: CGFloat) -> CGFloat {
        base * time - gustiness * (10 / 0.13 * cos(0.13 * time) + 5 / 0.31 * cos(0.31 * time + 1.7))
    }

    /// The share of new arrivals that should come in from the upwind side of the screen rather
    /// than the top, so a strong wind does not leave an empty wedge on that side.
    public static func sideEntryShare(drift: CGFloat, fallSpeed: CGFloat, size: CGSize) -> CGFloat {
        let fromSide = abs(drift) * size.height
        let fromTop = max(fallSpeed, 1) * size.width
        guard fromSide + fromTop > 0 else { return 0 }
        return fromSide / (fromSide + fromTop)
    }
}
