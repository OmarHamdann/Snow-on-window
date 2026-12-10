import CoreGraphics
import Foundation

/// The wind every drifting thing shares: a steady sideways push with two slow gusts on top, and,
/// when asked for, a squall every so often that blows much harder for a few seconds.
///
/// Speed at time `t` is `base + gustiness · (10·sin(0.13t) + 5·sin(0.31t + 1.7))` points per second,
/// plus the squall of the moment. It is written as a formula rather than stepped, so how far the
/// wind has carried something can be worked out for any moment, past or future.
public struct Wind: Equatable, Sendable {
    /// Steady sideways speed in points per second. Negative blows to the left.
    public var base: CGFloat
    /// Scales the gusts; 0 gives a perfectly steady wind.
    public var gustiness: CGFloat
    /// How hard a squall blows at its peak, in points per second on top of everything else.
    /// 0 is a wind without squalls.
    public var squall: CGFloat

    public init(base: CGFloat = 0, gustiness: CGFloat = 1, squall: CGFloat = 0) {
        self.base = base
        self.gustiness = gustiness
        self.squall = squall
    }

    public func speed(at time: CGFloat) -> CGFloat {
        base + gustiness * (10 * sin(0.13 * time) + 5 * sin(0.31 * time + 1.7)) + squallSpeed(at: time)
    }

    /// How far the wind has carried a fully exposed object since time zero.
    public func travel(at time: CGFloat) -> CGFloat {
        base * time - gustiness * (10 / 0.13 * cos(0.13 * time) + 5 / 0.31 * cos(0.31 * time + 1.7))
            + squallTravel(at: time)
    }

    // MARK: - Squalls

    /// Squalls come in two lines that keep different time, so that they never fall into a beat:
    /// now and then the two arrive together and it blows harder still.
    struct SquallLine: Equatable, Sendable {
        /// Seconds from the start of one squall to the start of the next.
        var period: CGFloat
        /// Seconds a squall lasts: it swells, peaks in the middle and dies away.
        var length: CGFloat
        /// When the first one starts.
        var first: CGFloat
        /// How hard it blows next to the full strength.
        var share: CGFloat
    }

    static let squallLines = [
        SquallLine(period: 47, length: 8, first: 19, share: 1),
        SquallLine(period: 71, length: 11, first: 52, share: 0.7),
    ]

    /// A steady wind slower than this, in points per second, counts as calm.
    private static let calm: CGFloat = 0.5

    /// Which way a line's squalls blow: with the steady wind, or one line each way when it is calm.
    private func direction(ofLine index: Int) -> CGFloat {
        if base > Self.calm { return 1 }
        if base < -Self.calm { return -1 }
        return index % 2 == 0 ? 1 : -1
    }

    /// The speed the squalls add at `time`, in points per second: 0 between squalls.
    public func squallSpeed(at time: CGFloat) -> CGFloat {
        guard squall != 0 else { return 0 }
        var speed: CGFloat = 0
        for (index, line) in Self.squallLines.enumerated() where time >= line.first {
            let into = (time - line.first).truncatingRemainder(dividingBy: line.period)
            guard into < line.length else { continue }
            speed += direction(ofLine: index) * squall * line.share * (1 - cos(2 * .pi * into / line.length)) / 2
        }
        return speed
    }

    /// How far the squalls alone have carried a fully exposed object since time zero.
    public func squallTravel(at time: CGFloat) -> CGFloat {
        guard squall != 0 else { return 0 }
        var travel: CGFloat = 0
        for (index, line) in Self.squallLines.enumerated() where time >= line.first {
            let since = time - line.first
            let finished = (since / line.period).rounded(.down)
            let into = since - finished * line.period
            let peak = direction(ofLine: index) * squall * line.share
            // A whole squall carries things half its length at its peak speed.
            travel += peak * line.length / 2 * finished
            travel += into < line.length
                ? peak * (into / 2 - line.length / (4 * .pi) * sin(2 * .pi * into / line.length))
                : peak * line.length / 2
        }
        return travel
    }

    /// How hard it is squalling at `time`, next to a single squall at its peak: 0 between
    /// squalls, 1 at the height of one, more when two arrive together.
    public func squallStrength(at time: CGFloat) -> CGFloat {
        guard squall != 0 else { return 0 }
        return abs(squallSpeed(at: time) / squall)
    }

    /// The squall's push at `time`, rounded to one of `steps` even strengths each way. For things
    /// that have to be laid out afresh whenever the wind changes, and so follow it in steps.
    public func steppedSquallSpeed(at time: CGFloat, steps: Int = 4) -> CGFloat {
        guard squall > 0, steps > 0 else { return 0 }
        let step = squall / CGFloat(steps)
        return (squallSpeed(at: time) / step).rounded() * step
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
