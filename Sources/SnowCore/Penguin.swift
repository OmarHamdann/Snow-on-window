import CoreGraphics
import Foundation

/// What a penguin does next, left to itself: mostly it stands about, and every so often it
/// waddles somewhere else along the edge it is on.
public enum PenguinMind {
    public enum Act: Equatable, Sendable {
        /// Stands where it is for a while.
        case stand(seconds: CGFloat)
        /// Waddles to another spot along its edge, at `pace` points per second.
        case walk(to: CGFloat, pace: CGFloat)
        /// Flaps its flippers.
        case flap(seconds: CGFloat)
        /// Turns to face the other way.
        case turn
    }

    public struct Habits: Equatable, Sendable {
        /// How fast it waddles, in points per second.
        public var pace: ClosedRange<CGFloat> = 26...40
        /// How long it stands between one thing and the next, in seconds.
        public var pause: ClosedRange<CGFloat> = 2...7
        /// After a walk it always stops for at least a moment.
        public var breather: ClosedRange<CGFloat> = 1...3
        /// It does not set off for anywhere nearer than this, in points, or further than `longestWalk`.
        public var shortestWalk: CGFloat = 36
        public var longestWalk: CGFloat = 320
        public var flap: ClosedRange<CGFloat> = 0.8...1.4
        /// How often, out of all the things it does, it walks, flaps and turns. The rest is standing.
        public var walkChance: Double = 0.55
        public var flapChance: Double = 0.15
        public var turnChance: Double = 0.1

        public init() {}
    }

    /// Chooses what to do next.
    ///
    /// - Parameters:
    ///   - x: Where it stands along the edge.
    ///   - range: The stretch of the edge it can walk. Nil if it has nowhere to go.
    ///   - last: What it did last. It never does the same thing twice running, and rests after a walk.
    public static func next<Generator: RandomNumberGenerator>(
        at x: CGFloat,
        within range: ClosedRange<CGFloat>?,
        after last: Act?,
        habits: Habits = Habits(),
        using generator: inout Generator
    ) -> Act {
        if case .walk = last {
            return .stand(seconds: .random(in: habits.breather, using: &generator))
        }
        let roll = Double.random(in: 0..<1, using: &generator)
        if roll < habits.walkChance {
            if let range, let goal = destination(from: x, within: range, habits: habits, using: &generator) {
                return .walk(to: goal, pace: .random(in: habits.pace, using: &generator))
            }
        } else if roll < habits.walkChance + habits.flapChance {
            if case .flap = last {} else {
                return .flap(seconds: .random(in: habits.flap, using: &generator))
            }
        } else if roll < habits.walkChance + habits.flapChance + habits.turnChance {
            if last != .turn { return .turn }
        }
        return .stand(seconds: .random(in: habits.pause, using: &generator))
    }

    /// Somewhere to walk to: far enough to be worth the trip, and more often towards the side
    /// with more room. Nil if there is no room either way.
    static func destination<Generator: RandomNumberGenerator>(
        from x: CGFloat,
        within range: ClosedRange<CGFloat>,
        habits: Habits,
        using generator: inout Generator
    ) -> CGFloat? {
        let left = min(max(x - range.lowerBound, 0), habits.longestWalk)
        let right = min(max(range.upperBound - x, 0), habits.longestWalk)
        let leftRoom = left >= habits.shortestWalk ? left : 0
        let rightRoom = right >= habits.shortestWalk ? right : 0
        guard leftRoom + rightRoom > 0 else { return nil }
        let goesRight = CGFloat.random(in: 0..<(leftRoom + rightRoom), using: &generator) < rightRoom
        let room = goesRight ? rightRoom : leftRoom
        let distance = CGFloat.random(in: habits.shortestWalk...room, using: &generator)
        return goesRight ? x + distance : x - distance
    }
}

/// Where on an edge a penguin can go.
public enum PenguinGround {
    /// The stretch of an edge a penguin standing at `x` can walk: the visible part it is on, kept
    /// clear of the ends and of whatever else is standing there.
    ///
    /// - Parameters:
    ///   - halfWidth: Half the penguin's width. Its middle stays that far from each end.
    ///   - obstacles: The stretch each other thing on the edge takes up.
    /// - Returns: Nil if the penguin is not on a visible part of the edge, or is hemmed in.
    public static func range(
        at x: CGFloat,
        on surface: Surface,
        halfWidth: CGFloat,
        obstacles: [ClosedRange<CGFloat>] = []
    ) -> ClosedRange<CGFloat>? {
        guard let stretch = surface.exposed.first(where: { x >= $0.lowerBound - 1 && x <= $0.upperBound + 1 }) else {
            return nil
        }
        let support = surface.support
        var lower = max(stretch.lowerBound, support.lowerBound) + halfWidth
        var upper = min(stretch.upperBound, support.upperBound) - halfWidth
        for obstacle in obstacles {
            if obstacle.upperBound <= x {
                lower = max(lower, obstacle.upperBound + halfWidth)
            } else if obstacle.lowerBound >= x {
                upper = min(upper, obstacle.lowerBound - halfWidth)
            }
            // One it is standing right inside is no use as a fence on either side.
        }
        guard upper > lower else { return nil }
        return lower...upper
    }
}

/// A penguin on its belly, sliding along an edge and slowing as it goes.
///
/// Its speed falls away steadily, so it either stops on the edge or reaches the end of it still
/// moving, and goes over.
public struct PenguinSlide: Equatable, Sendable {
    public var from: CGFloat
    /// The speed it sets off at, in points per second. Negative is to the left.
    public var velocity: CGFloat
    /// How quickly it slows, in points per second per second.
    public var friction: CGFloat
    /// Where the slide ends: where it stops, or the end of the edge.
    public var to: CGFloat
    /// How long the slide lasts, in seconds.
    public var duration: CGFloat
    /// The speed it still has as it goes over the end of the edge. Nothing if it stops on it.
    public var leavingSpeed: CGFloat

    /// - Parameter limits: How far along the edge its middle can go either way before it is over the end.
    public init(from x: CGFloat, velocity: CGFloat, friction: CGFloat = 420, within limits: ClosedRange<CGFloat>) {
        let friction = max(friction, 1)
        let speed = abs(velocity)
        let direction: CGFloat = velocity < 0 ? -1 : 1
        let stopping = speed * speed / (2 * friction)
        let room = max(direction > 0 ? limits.upperBound - x : x - limits.lowerBound, 0)

        from = x
        self.velocity = velocity
        self.friction = friction
        if stopping <= room {
            to = x + direction * stopping
            duration = speed / friction
            leavingSpeed = 0
        } else {
            let left = (speed * speed - 2 * friction * room).squareRoot()
            to = x + direction * room
            duration = (speed - left) / friction
            leavingSpeed = direction * left
        }
    }

    /// Whether it goes over the end of the edge.
    public var goesOver: Bool { leavingSpeed != 0 }

    public func position(at time: CGFloat) -> CGFloat {
        let time = min(max(time, 0), duration)
        let direction: CGFloat = velocity < 0 ? -1 : 1
        return from + velocity * time - direction * friction * time * time / 2
    }

    /// How fast it sets off next to its average speed over the whole slide: 2 for one that slows
    /// to a stop, nearer 1 for one that is cut short. This is all a renderer needs to play the
    /// slide exactly as one smooth curve.
    public var startRatio: CGFloat {
        let distance = abs(to - from)
        guard distance > 0.001, duration > 0 else { return 1 }
        return abs(velocity) * duration / distance
    }
}

/// A penguin in the air: let go, thrown, or gone over the end of what it was sliding on.
public struct PenguinFall: Equatable, Sendable {
    public var start: CGPoint
    public var velocity: CGVector
    public var gravity: CGFloat
    /// Where it comes down, and how long that takes.
    public var landing: CGPoint
    public var duration: CGFloat
    /// What it comes down on. Nil if there is nothing under it, and it is simply stopped at `floor`.
    public var onto: Surface.Owner?

    /// - Parameters:
    ///   - velocity: What it was doing when let go, in points per second, y up.
    ///   - floor: The height below which nothing falls, if no edge catches it first.
    public init(
        from start: CGPoint,
        velocity: CGVector = .zero,
        gravity: CGFloat = 2600,
        surfaces: [Surface],
        floor: CGFloat
    ) {
        let gravity = max(gravity, 1)
        self.start = start
        self.velocity = velocity
        self.gravity = gravity

        var best: (time: CGFloat, surface: Surface)?
        for surface in surfaces {
            // The moment it comes down through this height, if it ever gets that high.
            let reach = velocity.dy * velocity.dy + 2 * gravity * (start.y - surface.y)
            guard reach >= 0 else { continue }
            let time = (velocity.dy + reach.squareRoot()) / gravity
            // An edge at the very height it starts from is the one it has just left.
            guard time > 0.0005 else { continue }
            let x = start.x + velocity.dx * time
            guard Perching.isExposed(x, on: surface) else { continue }
            if best == nil || time < best!.time { best = (time, surface) }
        }

        if let best {
            duration = best.time
            landing = CGPoint(x: start.x + velocity.dx * best.time, y: best.surface.y)
            onto = best.surface.owner
        } else {
            let reach = max(velocity.dy * velocity.dy + 2 * gravity * (start.y - floor), 0)
            duration = max((velocity.dy + reach.squareRoot()) / gravity, 0)
            landing = CGPoint(x: start.x + velocity.dx * duration, y: min(floor, start.y))
            onto = nil
        }
    }

    public func position(at time: CGFloat) -> CGPoint {
        let time = min(max(time, 0), duration)
        return CGPoint(
            x: start.x + velocity.dx * time,
            y: start.y + velocity.dy * time - gravity * time * time / 2
        )
    }

    /// How long it rises before it starts to come down. Nothing unless it was thrown upward.
    public var riseTime: CGFloat {
        min(max(velocity.dy / gravity, 0), duration)
    }

    /// The top of its flight.
    public var top: CGPoint { position(at: riseTime) }

    /// How far it comes down from the top of its flight, in points.
    public var drop: CGFloat { max(top.y - landing.y, 0) }

    /// How fast it is going down as it lands, in points per second.
    public var impactSpeed: CGFloat { max(gravity * duration - velocity.dy, 0) }

    /// The sideways speed that keeps something thrown from `start` between `walls` all the way
    /// down to `floor`: the speed it was thrown at, or as much of it as there is room for.
    public static func confined(
        _ velocity: CGVector,
        from start: CGPoint,
        within walls: ClosedRange<CGFloat>,
        floor: CGFloat,
        gravity: CGFloat = 2600
    ) -> CGVector {
        let gravity = max(gravity, 1)
        let reach = max(velocity.dy * velocity.dy + 2 * gravity * (start.y - floor), 0)
        let time = (velocity.dy + reach.squareRoot()) / gravity
        guard time > 0.001 else { return CGVector(dx: 0, dy: velocity.dy) }
        let slowest = min((walls.lowerBound - start.x) / time, 0)
        let fastest = max((walls.upperBound - start.x) / time, 0)
        return CGVector(dx: min(max(velocity.dx, slowest), fastest), dy: velocity.dy)
    }
}

/// What a snowball does to a penguin it runs into.
public enum PenguinKnock {
    /// A penguin is taken to be two round parts, a belly and a head above it.
    public static let belly: (height: CGFloat, radius: CGFloat) = (19, 16)
    public static let head: (height: CGFloat, radius: CGFloat) = (42, 11)
    /// A snowball slower than this, in points per second, only makes it step aside.
    public static let bowlingSpeed: CGFloat = 140
    /// The size of snowball the speeds below are worked out for.
    public static let usualRadius: CGFloat = 13

    /// Whether a snowball at `center` is touching a penguin standing with its feet at `feet`.
    /// - Parameter scale: How big the penguin is next to a grown one: a chick is smaller.
    public static func touches(feet: CGPoint, ball center: CGPoint, radius: CGFloat, scale: CGFloat = 1) -> Bool {
        for part in [belly, head] {
            let distance = hypot(center.x - feet.x, center.y - (feet.y + part.height * scale))
            if distance <= radius + part.radius * scale { return true }
        }
        return false
    }

    /// How fast a penguin is sent sliding by a snowball that hits it, in points per second
    /// (negative is to the left): faster for a faster or bigger ball. Nil if the ball is too slow
    /// to bowl it over, which leaves it on its feet.
    public static func slideSpeed(feet: CGPoint, ball center: CGPoint, radius: CGFloat, velocity: CGVector) -> CGFloat? {
        let speed = hypot(velocity.dx, velocity.dy)
        guard speed >= bowlingSpeed else { return nil }
        let heft = min(max((radius / usualRadius) * (radius / usualRadius), 0.5), 2)
        let pace = min(max(speed * 0.45 * heft, 110), 560)
        // It goes the way the ball was going; one dropped straight on it sends it away from the ball.
        let direction: CGFloat
        if abs(velocity.dx) > 30 {
            direction = velocity.dx > 0 ? 1 : -1
        } else {
            direction = feet.x >= center.x ? 1 : -1
        }
        return direction * pace
    }
}
