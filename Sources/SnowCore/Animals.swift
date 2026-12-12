import CoreGraphics
import Foundation

/// The animal that comes out in each kind of weather.
public enum Animal: String, CaseIterable, Sendable {
    case frog, hedgehog, butterflies, owl, fox

    /// The animal for a kind of weather, if it has one. Small birds come down in most kinds
    /// besides: see `Birds`.
    public static func of(_ kind: EffectKind) -> Animal? {
        switch kind {
        case .snow: return .fox
        case .rain: return .frog
        case .leaves: return .hedgehog
        case .sakura: return .butterflies
        case .meteors: return .owl
        default: return nil
        }
    }

    /// How many of them there are in weather of this strength: 1 is ordinary.
    public func count(intensity: Double) -> Int {
        switch self {
        case .frog: return intensity >= 1.4 ? 3 : (intensity >= 0.7 ? 2 : 1)
        case .hedgehog, .owl, .fox: return 1
        case .butterflies: return min(max(Int((2 + intensity * 2).rounded()), 2), 6)
        }
    }
}

/// A place for an animal to stand: a spot on one of the edges of a screen.
public struct AnimalPerch: Equatable, Sendable {
    public var owner: Surface.Owner
    /// Where along the screen, and how high the edge is there.
    public var x: CGFloat
    public var y: CGFloat
    /// The stretch it has to move about on, already kept clear of the ends.
    public var stretch: ClosedRange<CGFloat>

    public init(owner: Surface.Owner, x: CGFloat, y: CGFloat, stretch: ClosedRange<CGFloat>) {
        self.owner = owner
        self.x = x
        self.y = y
        self.stretch = stretch
    }
}

public enum AnimalPerches {
    /// The stretches an animal could stand on: every part of an edge that can be seen and
    /// carries weight, kept `margin` clear of its ends and of the sides of the screen, and at
    /// least `width` long after that.
    ///
    /// - Parameters:
    ///   - sides: The left and right of the screen, in the surfaces' coordinates.
    ///   - top: Edges higher than this are left out: there would be no room to stand under the menu bar.
    public static func stretches(
        on surfaces: [Surface], atLeast width: CGFloat, margin: CGFloat,
        sides: ClosedRange<CGFloat>, below top: CGFloat = .infinity
    ) -> [AnimalPerch] {
        var found: [AnimalPerch] = []
        for surface in surfaces where surface.y <= top {
            let support = surface.support
            for shown in surface.exposed {
                let lower = max(shown.lowerBound, support.lowerBound, sides.lowerBound) + margin
                let upper = min(shown.upperBound, support.upperBound, sides.upperBound) - margin
                guard upper - lower >= width else { continue }
                found.append(AnimalPerch(owner: surface.owner, x: (lower + upper) / 2, y: surface.y, stretch: lower...upper))
            }
        }
        return found
    }

    /// The stretch an animal standing at `x` on an edge has to move about on. Nil if it is not
    /// on a part of the edge that can be seen: something has covered it, or the edge has shrunk.
    public static func stretch(
        at x: CGFloat, on surface: Surface, margin: CGFloat, sides: ClosedRange<CGFloat>
    ) -> ClosedRange<CGFloat>? {
        let support = surface.support
        for shown in surface.exposed where x >= shown.lowerBound - 1 && x <= shown.upperBound + 1 {
            let lower = max(shown.lowerBound, support.lowerBound, sides.lowerBound) + margin
            let upper = min(shown.upperBound, support.upperBound, sides.upperBound) - margin
            guard upper > lower, x >= lower - margin, x <= upper + margin else { return nil }
            return lower...upper
        }
        return nil
    }

    /// Picks a place to stand: a stretch, each as likely as it is long, and a spot on it.
    ///
    /// - Parameter prefers: Stretches this says yes to are taken if there are any; the rest only if not.
    public static func choose<G: RandomNumberGenerator>(
        from perches: [AnimalPerch], prefers: (AnimalPerch) -> Bool = { _ in true }, using generator: inout G
    ) -> AnimalPerch? {
        let liked = perches.filter(prefers)
        let pool = liked.isEmpty ? perches : liked
        let total = pool.reduce(CGFloat(0)) { $0 + ($1.stretch.upperBound - $1.stretch.lowerBound) }
        guard total > 0 else { return pool.first }
        var pick = CGFloat.random(in: 0..<total, using: &generator)
        for perch in pool {
            let length = perch.stretch.upperBound - perch.stretch.lowerBound
            if pick < length {
                var chosen = perch
                chosen.x = perch.stretch.lowerBound + pick
                return chosen
            }
            pick -= length
        }
        return pool.last
    }
}

/// One hop of a frog along its edge.
public struct FrogHop: Equatable, Sendable {
    /// How far it goes: negative is to the left.
    public var distance: CGFloat
    /// How high the top of the hop is above the edge.
    public var height: CGFloat
    public var duration: CGFloat

    public init(distance: CGFloat) {
        self.distance = distance
        height = 9 + abs(distance) * 0.34
        duration = 0.26 + abs(distance) / 240
    }

    /// How far along and how high it is at `time` seconds into the hop.
    public func position(at time: CGFloat) -> CGPoint {
        let share = min(max(time / duration, 0), 1)
        return CGPoint(x: distance * share, y: 4 * height * share * (1 - share))
    }
}

public enum FrogMind {
    /// How near something has to come before a frog hops away from it.
    public static let startleDistance: CGFloat = 78
    /// A frog with less room than this to hop away into is cornered.
    static let leastEscape: CGFloat = 22

    /// An ordinary hop: a little way along its edge, the way there is more room if it is near an end.
    public static func hop<G: RandomNumberGenerator>(
        from x: CGFloat, within stretch: ClosedRange<CGFloat>, using generator: inout G
    ) -> FrogHop? {
        let left = x - stretch.lowerBound
        let right = stretch.upperBound - x
        guard max(left, right) >= 12 else { return nil }
        var goesRight = Bool.random(using: &generator)
        // It does not hop at a wall: with little room one way it goes the other.
        if right < 26, left > right { goesRight = false }
        if left < 26, right > left { goesRight = true }
        let room = goesRight ? right : left
        let wanted = CGFloat.random(in: 26...62, using: &generator)
        let distance = min(wanted, room)
        return FrogHop(distance: goesRight ? distance : -distance)
    }

    /// A hop away from something that has come too close.
    /// - Returns: Nil if it is cornered: no room left on the side away from the danger.
    public static func escape<G: RandomNumberGenerator>(
        from x: CGFloat, within stretch: ClosedRange<CGFloat>, awayFrom danger: CGFloat, using generator: inout G
    ) -> FrogHop? {
        let goesRight = danger <= x
        let room = goesRight ? stretch.upperBound - x : x - stretch.lowerBound
        guard room >= leastEscape else { return nil }
        let distance = min(CGFloat.random(in: 64...110, using: &generator), room)
        return FrogHop(distance: goesRight ? distance : -distance)
    }
}

/// The way a butterfly gets from one place to another: never straight.
public enum ButterflyFlight {
    /// The points a butterfly passes through on its way: the two ends, and between them a
    /// string of others set to one side of the straight line and then the other.
    ///
    /// - Parameters:
    ///   - area: Where it may go. Every point is kept inside.
    ///   - sway: How far to the side it wanders, at most.
    public static func waypoints<G: RandomNumberGenerator>(
        from start: CGPoint, to end: CGPoint, in area: CGRect, sway: CGFloat = 26, using generator: inout G
    ) -> [CGPoint] {
        let length = hypot(end.x - start.x, end.y - start.y)
        guard length > 1 else { return [start, end] }
        let count = min(max(Int(length / 64), 1), 9)
        let along = CGVector(dx: (end.x - start.x) / length, dy: (end.y - start.y) / length)
        let across = CGVector(dx: -along.dy, dy: along.dx)
        var side: CGFloat = Bool.random(using: &generator) ? 1 : -1
        var points = [start]
        for step in 1...count {
            let share = CGFloat(step) / CGFloat(count + 1)
            // Less to the side near each end, so it leaves and arrives cleanly.
            let reach = sway * min(1, 2.4 * min(share, 1 - share) + 0.25)
            let offset = side * CGFloat.random(in: 0.45...1, using: &generator) * reach
            side = -side
            let point = CGPoint(
                x: start.x + along.dx * length * share + across.dx * offset,
                y: start.y + along.dy * length * share + across.dy * offset
            )
            points.append(CGPoint(
                x: min(max(point.x, area.minX), area.maxX), y: min(max(point.y, area.minY), area.maxY)
            ))
        }
        points.append(end)
        return points
    }

    /// How long the way through `points` is.
    public static func length(of points: [CGPoint]) -> CGFloat {
        zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }
}

/// Notices when the pointer has come to rest: when it has stayed in one place for a while.
public struct PointerRest: Equatable, Sendable {
    /// How long it has to stay put, and how far it may stir and still count as put.
    public var patience: TimeInterval
    public var slack: CGFloat
    private var spot: CGPoint?
    private var since: TimeInterval = 0

    public init(patience: TimeInterval = 2.5, slack: CGFloat = 5) {
        self.patience = patience
        self.slack = slack
    }

    /// Tells it where the pointer is now. Nil when it is not on this screen.
    /// - Returns: Where it is resting, once it has been there long enough.
    public mutating func update(_ pointer: CGPoint?, at now: TimeInterval) -> CGPoint? {
        guard let pointer else {
            spot = nil
            return nil
        }
        if let spot, hypot(pointer.x - spot.x, pointer.y - spot.y) <= slack {
            return now - since >= patience ? spot : nil
        }
        spot = pointer
        since = now
        return nil
    }

    /// Whether the pointer, at rest, has now moved off from where it was resting.
    public func hasLeft(_ pointer: CGPoint?) -> Bool {
        guard let pointer, let spot else { return true }
        return hypot(pointer.x - spot.x, pointer.y - spot.y) > slack
    }
}

/// Which way an owl's eyes turn to watch something.
public enum OwlGaze {
    /// How far its pupils move from the middle of its eyes to look at `target` from `eyes`.
    public static func offset(toward target: CGPoint, from eyes: CGPoint, limit: CGFloat = 1.5) -> CGVector {
        let dx = target.x - eyes.x
        let dy = target.y - eyes.y
        let distance = hypot(dx, dy)
        guard distance > 0.5 else { return .zero }
        // Something close is looked at less sharply than something far to one side.
        let reach = limit * min(1, distance / 60)
        return CGVector(dx: dx / distance * reach, dy: dy / distance * reach)
    }
}
