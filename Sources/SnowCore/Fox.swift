import CoreGraphics
import Foundation

/// How the fox that comes out in the snow makes up its mind.
public enum FoxMind {
    /// A pointer nearer than this wakes a sleeping fox.
    public static let wakeDistance: CGFloat = 120
    /// Nearer than this and it moves off, the other way.
    public static let shyDistance: CGFloat = 74
    /// Snow has to lie at least this deep, in points, to be worth diving into.
    public static let pounceDepth: CGFloat = 8
    /// How fast it trots, in points per second, and how fast it makes off.
    public static let trotSpeed: CGFloat = 46
    public static let fleeSpeed: CGFloat = 86
    /// How far it lies from a fire it has come to.
    public static let fireside: CGFloat = 44
    /// The shortest stretch it will come out onto.
    public static let room: CGFloat = 150

    /// What a fox that has just stopped does next.
    public enum Move: Equatable, Sendable {
        /// Trots to a spot along its edge.
        case trot(to: CGFloat)
        /// Stands still with its ears up and its head on one side.
        case listen
        /// Leaps, and dives head-first into the snow at a spot along its edge.
        case pounce(at: CGFloat)
        /// Sits and looks about.
        case sit
        /// Curls up with its tail over its nose.
        case sleep
    }

    /// Chooses what a fox standing at `x` does next.
    ///
    /// - Parameters:
    ///   - stretch: The part of its edge it has to move about on.
    ///   - facing: Which way it is looking: 1 right, -1 left.
    ///   - depth: How deep the snow lies at a spot along the edge.
    ///   - hasListened: It has just been listening, which is what it does before it dives.
    ///   - tiredness: From 0, just out, to 1 and over, ready to sleep.
    ///   - fire: Where along the edge a fire is burning, if one is.
    public static func next<G: RandomNumberGenerator>(
        at x: CGFloat, within stretch: ClosedRange<CGFloat>, facing: CGFloat,
        depth: (CGFloat) -> CGFloat, hasListened: Bool, tiredness: Double, fire: CGFloat?,
        using generator: inout G
    ) -> Move {
        // A fire is the best place there is: it goes to it and lies down beside it.
        if let fire, stretch.contains(fire) {
            let side: CGFloat = x <= fire ? -1 : 1
            var spot = fire + side * fireside
            if !stretch.contains(spot) { spot = fire - side * fireside }
            if stretch.contains(spot) {
                return abs(x - spot) <= 6 ? .sleep : .trot(to: spot)
            }
        }
        if tiredness >= 1 { return .sleep }
        if hasListened {
            // What it heard was under the snow just in front of its nose.
            let spot = x + facing * 26
            if stretch.contains(spot), depth(spot) >= pounceDepth, Double.random(in: 0..<1, using: &generator) < 0.7 {
                return .pounce(at: spot)
            }
        } else {
            let chance = Double.random(in: 0..<1, using: &generator)
            if chance < 0.34 { return .listen }
            if chance < 0.46 { return .sit }
        }
        // Otherwise on it goes: a good way along, the way there is more room.
        let left = x - stretch.lowerBound
        let right = stretch.upperBound - x
        var goesRight = facing >= 0
        if (goesRight ? right : left) < 60 { goesRight.toggle() }
        if Double.random(in: 0..<1, using: &generator) < 0.22 { goesRight.toggle() }
        let room = goesRight ? right : left
        guard room >= 20 else { return .sit }
        let distance = min(CGFloat.random(in: 70...240, using: &generator), room)
        return .trot(to: x + (goesRight ? distance : -distance))
    }

    /// Where a fox makes off to when something has come too close: the far end of its stretch,
    /// the other way.
    /// - Returns: Nil if it is cornered, with hardly any room left on that side.
    public static func flight(from x: CGFloat, within stretch: ClosedRange<CGFloat>, awayFrom danger: CGFloat) -> CGFloat? {
        let goesRight = danger <= x
        let room = goesRight ? stretch.upperBound - x : x - stretch.lowerBound
        guard room >= 50 else { return nil }
        let distance = min(room, 260)
        return x + (goesRight ? distance : -distance)
    }
}

/// The leap a fox makes to dive into the snow: up, over, and down on its nose.
public struct FoxPounce: Equatable, Sendable {
    /// How far along it comes down: negative is to the left.
    public var distance: CGFloat
    public var height: CGFloat
    public var duration: CGFloat

    public init(distance: CGFloat) {
        self.distance = distance
        height = 30 + abs(distance) * 0.2
        duration = 0.5 + abs(distance) / 260
    }

    /// How far along and how high it is at `time` seconds into the leap.
    public func position(at time: CGFloat) -> CGPoint {
        let share = min(max(time / duration, 0), 1)
        return CGPoint(x: distance * share, y: 4 * height * share * (1 - share))
    }

    /// How far its nose is tipped up at `time` seconds in, in radians: up as it leaves the
    /// ground and straight down as it lands.
    public func pitch(at time: CGFloat) -> CGFloat {
        let share = min(max(time / duration, 0), 1)
        return 0.75 - share * 2.2
    }
}

/// Where a trotting fox puts its feet.
public enum FoxTracks {
    /// How far apart the prints are, in points.
    public static let stride: CGFloat = 9

    /// The spots along its way, between two places on an edge, where a print is left: one
    /// every stride, counted from the edge's own left end so that going over the same ground
    /// twice in pieces leaves the same prints as going over it once.
    public static func prints(from: CGFloat, to: CGFloat) -> [CGFloat] {
        let lower = min(from, to)
        let upper = max(from, to)
        guard upper > lower else { return [] }
        let first = Int((lower / stride).rounded(.up))
        let last = Int((upper / stride).rounded(.down))
        guard last >= first else { return [] }
        return (first...last).map { CGFloat($0) * stride }.filter { $0 > lower && $0 <= upper }
    }
}
