import CoreGraphics
import Foundation

/// A share between 0 and 1 that moves steadily towards one end or the other, or holds still.
///
/// It can say what the share is at any moment without being stepped along, so whatever draws it
/// can hand the whole change to the system as one animation and do nothing in between.
public struct Ramp: Equatable, Sendable {
    /// The share when it last set off, and where it is heading.
    public private(set) var start: CGFloat
    public private(set) var target: CGFloat
    /// When it set off, and when it gets there. The same moment if it is holding still.
    public private(set) var since: CGFloat
    public private(set) var arrival: CGFloat

    public init(_ value: CGFloat = 0) {
        start = min(max(value, 0), 1)
        target = start
        since = 0
        arrival = 0
    }

    /// The share at a moment.
    public func value(at time: CGFloat) -> CGFloat {
        guard arrival > since, time < arrival else { return target }
        guard time > since else { return start }
        return start + (target - start) * (time - since) / (arrival - since)
    }

    public func isMoving(at time: CGFloat) -> Bool {
        time < arrival && target != start
    }

    /// Seconds until it is where it is going; nothing if it is there already.
    public func timeLeft(at time: CGFloat) -> CGFloat {
        isMoving(at: time) ? arrival - time : 0
    }

    /// Sets off from wherever it is now towards `target`.
    /// - Parameter fullTime: Seconds it would take to go the whole way from one end to the other.
    ///   The nearer it already is, the sooner it arrives.
    public mutating func head(to target: CGFloat, fullTime: CGFloat, at time: CGFloat) {
        let now = value(at: time)
        let goal = min(max(target, 0), 1)
        start = now
        self.target = goal
        since = time
        arrival = time + max(fullTime, 0) * abs(goal - now)
    }

    /// Stops where it is.
    public mutating func hold(at time: CGFloat) {
        set(value(at: time), at: time)
    }

    public mutating func set(_ value: CGFloat, at time: CGFloat) {
        start = min(max(value, 0), 1)
        target = start
        since = time
        arrival = time
    }
}

/// How a snowman looks as it melts: from 0, whole, to 1, a heap of slush with its hat lying on top.
public enum SnowmanMelt {
    /// How tall the last of it stands, as a share of its full height, just before it is all slush.
    public static let leastHeight: CGFloat = 0.105
    /// Past this it is slush: a snowball no longer runs into it, and there is nothing to pick up.
    public static let slushFrom: CGFloat = 0.6
    /// Seconds for one that melted right down to stand whole again, once it is cold enough.
    public static let regrowTime: CGFloat = 18
    /// Seconds for the snow on its hat to go, which is the first of it to melt.
    public static let capMeltTime: CGFloat = 5

    /// How tall it stands, as a share of its full height. It sinks steadily.
    public static func height(_ melted: CGFloat) -> CGFloat {
        1 - (1 - leastHeight) * share(melted)
    }

    /// How wide it is, next to its full width: it spreads as it sinks.
    public static func width(_ melted: CGFloat) -> CGFloat {
        1 + 0.22 * share(melted)
    }

    /// How solid the snowman itself is drawn. It stays solid while it sinks, and goes only at the
    /// very last, when it stands little taller than the slush that takes its place.
    public static func bodyOpacity(_ melted: CGFloat) -> CGFloat {
        1 - smooth(from: 0.84, to: 1, share(melted))
    }

    /// How solid the slush it leaves is drawn.
    public static func slushOpacity(_ melted: CGFloat) -> CGFloat {
        smooth(from: 0.3, to: 0.8, share(melted))
    }

    /// How far its hat has come down with its head, in points.
    /// - Parameter headHeight: How far above its feet the hat sat to begin with.
    public static func hatDrop(_ melted: CGFloat, headHeight: CGFloat) -> CGFloat {
        headHeight * (1 - height(melted))
    }

    /// How far the hat has tipped over as it came down, in radians.
    public static func hatTilt(_ melted: CGFloat) -> CGFloat {
        0.3 * smooth(from: 0.55, to: 1, share(melted))
    }

    /// How solid the hat and the slush are drawn as the puddle dries up: from 0, just melted, to 1, gone.
    public static func remainsOpacity(dried: CGFloat) -> CGFloat {
        1 - smooth(from: 0.55, to: 1, share(dried))
    }

    private static func share(_ value: CGFloat) -> CGFloat {
        min(max(value, 0), 1)
    }

    /// Eases from 0 to 1 as `value` goes from one bound to the other.
    private static func smooth(from lower: CGFloat, to upper: CGFloat, _ value: CGFloat) -> CGFloat {
        let along = min(max((value - lower) / (upper - lower), 0), 1)
        return along * along * (3 - 2 * along)
    }
}

/// The snow that settles on top of whatever stands out in it: a snowman's hat, a penguin's head.
public enum SnowCap {
    /// Seconds for a full cap to gather in snow of intensity 1.
    public static let snowmanTime: CGFloat = 75
    public static let penguinTime: CGFloat = 32
    /// Less than this share of a full cap is too little to be seen falling off.
    public static let leastToFall: CGFloat = 0.12
    /// From this share up, it comes off in a puff of powder.
    public static let puffFrom: CGFloat = 0.45

    /// Seconds for a full cap to gather in snow of this intensity. Nil if none is falling.
    /// - Parameter base: Seconds at an intensity of 1.
    public static func fullTime(atIntensity intensity: CGFloat, base: CGFloat) -> CGFloat? {
        guard intensity > 0.02 else { return nil }
        return base / min(max(intensity, 0.35), 2.5)
    }

    /// How tall and how wide a cap of this share is drawn, next to a full one, and how solid.
    public static func height(_ share: CGFloat) -> CGFloat {
        min(max(share, 0), 1)
    }

    public static func width(_ share: CGFloat) -> CGFloat {
        0.6 + 0.4 * min(max(share, 0), 1)
    }

    public static func opacity(_ share: CGFloat) -> CGFloat {
        min(max(share * 7, 0), 1)
    }
}
