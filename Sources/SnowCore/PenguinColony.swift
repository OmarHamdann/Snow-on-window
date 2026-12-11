import CoreGraphics
import Foundation

/// A jump from one edge to another: off the end of a window onto the next one, or down to the
/// Dock or the bottom of the screen.
public struct PenguinHop: Equatable, Sendable {
    /// Where it leaves from, on the edge it stands on.
    public var takeoff: CGPoint
    /// Where it comes down, on the other edge.
    public var landing: CGPoint
    /// How it sets off, in points per second with y pointing up.
    public var velocity: CGVector
    /// What it lands on.
    public var onto: Surface.Owner
    public var duration: CGFloat
    /// How fast it is going down as it lands. Fast enough, and it lands on its belly.
    public var impactSpeed: CGFloat
}

/// Works out where a penguin can jump to from where it is.
public enum PenguinHopPlanner {
    public struct Reach: Equatable, Sendable {
        /// The furthest it jumps sideways, and the nearest: nearer than that is not worth a jump.
        public var farthest: CGFloat = 170
        public var nearest: CGFloat = 30
        /// How far up it can jump, and how far down it is willing to.
        public var rise: CGFloat = 60
        public var drop: CGFloat = 420
        /// How far above the higher of the two edges the top of the jump is.
        public var clearance: CGFloat = 24
        /// It lands at least this far in from the end of what it lands on.
        public var footing: CGFloat = 20
        /// How far out it aims when it can choose, as when there is ground all the way along below.
        public var stride: CGFloat = 58

        public init() {}
    }

    /// The speed that takes something from `start` to `end` in one jump whose top is `clearance`
    /// above the higher of the two, and how long the jump takes.
    public static func launch(
        from start: CGPoint, to end: CGPoint, gravity: CGFloat, clearance: CGFloat
    ) -> (velocity: CGVector, duration: CGFloat) {
        let gravity = max(gravity, 1)
        let top = max(start.y, end.y) + max(clearance, 1)
        let up = (2 * gravity * (top - start.y)).squareRoot()
        let down = (2 * gravity * (top - end.y)).squareRoot()
        let duration = (up + down) / gravity
        return (CGVector(dx: (end.x - start.x) / duration, dy: up), duration)
    }

    /// The jump from `start` to `landing` on the edge `target`, if it really ends there: nothing
    /// else catches it first, and it does not come down again on what it left.
    public static func hop(
        from start: CGPoint, to landing: CGFloat, on target: Surface, surfaces: [Surface],
        floor: CGFloat, gravity: CGFloat = 2600, reach: Reach = Reach()
    ) -> PenguinHop? {
        let end = CGPoint(x: landing, y: target.y)
        let thrown = launch(from: start, to: end, gravity: gravity, clearance: reach.clearance)
        let flight = PenguinFall(from: start, velocity: thrown.velocity, gravity: gravity, surfaces: surfaces, floor: floor)
        guard flight.onto == target.owner, abs(flight.landing.x - landing) < 2, abs(flight.landing.y - target.y) < 1 else {
            return nil
        }
        return PenguinHop(
            takeoff: start, landing: flight.landing, velocity: thrown.velocity, onto: target.owner,
            duration: flight.duration, impactSpeed: flight.impactSpeed
        )
    }

    /// Every jump a penguin could make from the ends of the stretch it can walk.
    ///
    /// - Parameters:
    ///   - surface: The edge it stands on.
    ///   - range: The stretch of that edge it can walk: it jumps from one end of it or the other.
    ///   - surfaces: Everything there is to land on, the edge it stands on included.
    ///   - floor: The height below which nothing falls.
    public static func hops(
        from surface: Surface, within range: ClosedRange<CGFloat>, surfaces: [Surface],
        floor: CGFloat, gravity: CGFloat = 2600, reach: Reach = Reach()
    ) -> [PenguinHop] {
        var found: [PenguinHop] = []
        for direction: CGFloat in [-1, 1] {
            let start = CGPoint(x: direction < 0 ? range.lowerBound : range.upperBound, y: surface.y)
            for target in surfaces where target.owner != surface.owner {
                let height = target.y - surface.y
                guard height <= reach.rise, height >= -reach.drop else { continue }
                for stretch in target.exposed where stretch.upperBound - stretch.lowerBound >= reach.footing * 2 {
                    // As near as it can land with both feet on, and no nearer than a stride out
                    // where there is a choice.
                    let wanted = start.x + direction * reach.stride
                    let landing = min(max(wanted, stretch.lowerBound + reach.footing), stretch.upperBound - reach.footing)
                    let across = (landing - start.x) * direction
                    guard across >= reach.nearest, across <= reach.farthest else { continue }
                    if let hop = hop(
                        from: start, to: landing, on: target, surfaces: surfaces,
                        floor: floor, gravity: gravity, reach: reach
                    ) {
                        found.append(hop)
                    }
                }
            }
        }
        return found
    }
}

/// What penguins do because there are several of them, and because of the hour and the weather.
public enum PenguinColony {
    /// How hard it has to be snowing, as the Intensity setting has it, for them to huddle.
    public static let blizzard: CGFloat = 1.5
    /// How far apart they stand in a huddle, in points: shoulder to shoulder.
    public static let huddleSpacing: CGFloat = 30
    /// A chick is this size next to a grown penguin.
    public static let chickScale: CGFloat = 0.62
    /// Most grown penguins, and most chicks, at once.
    public static let adultLimit = 6
    public static let chickLimit = 3

    public static func isBlizzard(snowfall: CGFloat) -> Bool {
        snowfall >= blizzard
    }

    /// Whether penguins are asleep at this hour of the day, 0 to 23: from nine at night to six
    /// in the morning.
    public static func isBedtime(hour: Int) -> Bool {
        hour >= 21 || hour < 6
    }

    /// Where each penguin on one edge stands when they huddle: in a row about the middle of
    /// where they were, in the order they were in, kept on the stretch they can stand on.
    ///
    /// - Parameters:
    ///   - spots: Where each one is along the edge.
    ///   - middle: Where the middle of the row is to be. Nil for the middle of where they are
    ///     now. A huddle that is given the same middle each time it is asked stays where it
    ///     formed, however its members shuffle about on their way to their places.
    ///   - range: The stretch they can stand on. Nil for no limit.
    /// - Returns: A place for each, in the same order as `spots`.
    public static func huddle(
        _ spots: [CGFloat], about middle: CGFloat? = nil, within range: ClosedRange<CGFloat>?,
        spacing: CGFloat = huddleSpacing
    ) -> [CGFloat] {
        guard spots.count > 1 else { return spots }
        let count = CGFloat(spots.count)
        var gap = spacing
        if let range {
            // A stretch too short for all of them packs them closer.
            gap = min(spacing, max((range.upperBound - range.lowerBound) / (count - 1), 0))
        }
        let length = gap * (count - 1)
        var first = (middle ?? spots.reduce(0, +) / count) - length / 2
        if let range {
            first = min(max(first, range.lowerBound), range.upperBound - length)
        }
        // The one furthest left takes the place furthest left, so that nobody has to cross anybody.
        let order = spots.indices.sorted { spots[$0] < spots[$1] }
        var places = spots
        for (place, index) in order.enumerated() {
            places[index] = first + gap * CGFloat(place)
        }
        return places
    }

    /// How fast a penguin sets off on a belly slide taken for the fun of it, so that it stops
    /// short of the end of its edge. Nil if there is not room enough to make it worth it.
    ///
    /// - Parameters:
    ///   - room: How far it has ahead of it, in points.
    ///   - friction: How quickly a slide slows, in points per second per second.
    public static func slideSpeed(room: CGFloat, friction: CGFloat, fastest: CGFloat = 340) -> CGFloat? {
        guard room >= 90 else { return nil }
        // It stops after speed² / (2 × friction), and that is to be well inside the room there is.
        return min(fastest, (2 * friction * room * 0.8).squareRoot())
    }

    /// Where the marks of its feet fall along a walk from `start` to `end`: one every `stride`,
    /// at spots that are the same whichever way and however often it walks there.
    public static func footprints(from start: CGFloat, to end: CGFloat, stride: CGFloat = 9) -> [CGFloat] {
        guard stride > 0 else { return [] }
        let low = min(start, end), high = max(start, end)
        guard high - low >= stride / 2 else { return [] }
        var marks: [CGFloat] = []
        var step = (low / stride).rounded(.up)
        while step * stride <= high {
            marks.append(step * stride)
            step += 1
        }
        return marks
    }

    /// Where a chick wants to be when the grown penguin it follows is on the same edge: a little
    /// way behind it. Nil if it is near enough already.
    ///
    /// - Parameters:
    ///   - facing: Which way the grown one faces: 1 right, -1 left.
    ///   - range: The stretch of the edge the chick can walk.
    public static func chickGoal(
        chick: CGFloat, parent: CGFloat, facing: CGFloat, within range: ClosedRange<CGFloat>?,
        gap: CGFloat = 30, slack: CGFloat = 26
    ) -> CGFloat? {
        var goal = parent - (facing < 0 ? -gap : gap)
        if let range {
            goal = min(max(goal, range.lowerBound), range.upperBound)
            // No room behind it: in front will do.
            if abs(goal - parent) < gap * 0.5 {
                let front = min(max(parent + (facing < 0 ? -gap : gap), range.lowerBound), range.upperBound)
                if abs(front - parent) > abs(goal - parent) { goal = front }
            }
        }
        // Anywhere close by is near enough: it does not shuffle about after every step.
        if abs(chick - parent) <= gap + slack, abs(chick - goal) <= gap + slack { return nil }
        return goal
    }
}
