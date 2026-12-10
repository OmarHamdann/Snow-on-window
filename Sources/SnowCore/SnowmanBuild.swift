import CoreGraphics
import Foundation

/// How a snowman is put together: three snowballs roll in along the ground, growing as they
/// gather snow, and the second and third hop up onto the one before.
///
/// Like the weather, every ball's position is an exact function of time, so the picture on screen
/// and this description of it cannot drift apart. Scene coordinates: origin bottom-left, y up.
public struct SnowmanBuild: Equatable, Sendable {
    /// The finished snowman's three balls, bottom to top: how big, and how high each centre sits above the ground.
    public struct Shape: Equatable, Sendable {
        public var radii: [CGFloat] = [25, 18.5, 13.5]
        public var heights: [CGFloat] = [25, 56, 81]
        public init() {}
    }

    public struct Ball: Equatable, Sendable {
        /// Radius when it first appears, and when it has finished rolling.
        public var startRadius: CGFloat
        public var finalRadius: CGFloat
        /// Where along the ground it starts rolling and where it stops.
        public var startX: CGFloat
        public var stopX: CGFloat
        public var rollStart: CGFloat
        public var rollDuration: CGFloat
        /// Seconds spent hopping up into place; zero for the bottom ball, which stays where it stops.
        public var hopDuration: CGFloat
        /// Where its centre ends up.
        public var restingCenter: CGPoint

        public var rollEnd: CGFloat { rollStart + rollDuration }
        public var settledAt: CGFloat { rollEnd + hopDuration }
    }

    public struct BallState: Equatable, Sendable {
        public var center: CGPoint
        public var radius: CGFloat
        /// How far it has turned, in radians. Rolling to the right turns it clockwise (negative).
        public var angle: CGFloat
        /// False before the ball has appeared.
        public var isOut: Bool
        /// True while it is rolling along the ground, gathering snow.
        public var isRolling: Bool
    }

    /// The middle of the snowman, on the ground.
    public let site: CGPoint
    public let startTime: CGFloat
    public let shape: Shape
    public let balls: [Ball]

    /// When the last ball has settled and the snowman can be finished off.
    public var finishTime: CGFloat { (balls.map(\.settledAt).max() ?? startTime) + 0.2 }

    /// - Parameters:
    ///   - site: Where the snowman will stand: its middle, at ground level.
    ///   - bounds: The stretch of ground the balls may roll along.
    ///   - startsFromLeft: Which side the first ball comes from; the others alternate.
    public init(
        site: CGPoint,
        startTime: CGFloat,
        within bounds: ClosedRange<CGFloat>,
        startsFromLeft: Bool = true,
        shape: Shape = Shape()
    ) {
        self.site = site
        self.startTime = startTime
        self.shape = shape

        let travel: [CGFloat] = [210, 185, 150]
        let starts: [CGFloat] = [0, 1.15, 2.45]
        let rolls: [CGFloat] = [1.5, 1.35, 1.15]
        let hops: [CGFloat] = [0, 0.42, 0.48]

        var made: [Ball] = []
        for index in 0..<min(shape.radii.count, 3) {
            let radius = shape.radii[index]
            // Sides alternate, so the balls do not roll through one another.
            var side: CGFloat = (index % 2 == 0) == startsFromLeft ? -1 : 1
            // A ball that would start beyond the edge of the ground comes from the other side instead.
            let wanted = site.x + side * travel[index]
            if !bounds.contains(wanted), bounds.contains(site.x - side * travel[index]) { side = -side }
            let startX = min(max(site.x + side * travel[index], bounds.lowerBound), bounds.upperBound)
            // The bottom ball stops on the site; the others stop beside it, touching.
            let gap = index == 0 ? 0 : shape.radii[0] + radius - 5
            let stopX = site.x + side * gap

            made.append(Ball(
                startRadius: max(4, radius * 0.22),
                finalRadius: radius,
                startX: startX,
                stopX: stopX,
                rollStart: startTime + starts[index],
                rollDuration: rolls[index],
                hopDuration: hops[index],
                restingCenter: CGPoint(x: site.x, y: site.y + shape.heights[index])
            ))
        }
        balls = made
    }

    /// Where ball `index` is at `time`, how big, and how far it has turned.
    public func state(of index: Int, at time: CGFloat) -> BallState {
        let ball = balls[index]
        guard time >= ball.rollStart else {
            return BallState(
                center: CGPoint(x: ball.startX, y: site.y + ball.startRadius),
                radius: ball.startRadius, angle: 0, isOut: false, isRolling: false
            )
        }

        // Rolling: quick at first, slowing as the ball gets heavy.
        let rolled = min((time - ball.rollStart) / max(ball.rollDuration, 0.01), 1)
        let progress = 1 - (1 - rolled) * (1 - rolled)
        let radius = ball.startRadius + (ball.finalRadius - ball.startRadius) * progress
        let x = ball.startX + (ball.stopX - ball.startX) * progress
        // Rolling without slipping: it turns by distance over radius. With the radius growing
        // steadily over the distance, that adds up to a logarithm.
        let distance = ball.stopX - ball.startX
        let growth = ball.finalRadius - ball.startRadius
        let turned = growth > 0.01
            ? distance / growth * log(radius / ball.startRadius)
            : distance * progress / max(radius, 1)
        var state = BallState(
            center: CGPoint(x: x, y: site.y + radius),
            radius: radius, angle: -turned, isOut: true, isRolling: rolled < 1
        )
        guard rolled >= 1, ball.hopDuration > 0 else { return state }

        // The hop: up and over in an arc, onto the ball below.
        let hopped = min((time - ball.rollEnd) / ball.hopDuration, 1)
        let eased = hopped * hopped * (3 - 2 * hopped)
        let from = CGPoint(x: ball.stopX, y: site.y + ball.finalRadius)
        let arc = 26 * 4 * hopped * (1 - hopped)
        state.center = CGPoint(
            x: from.x + (ball.restingCenter.x - from.x) * eased,
            y: from.y + (ball.restingCenter.y - from.y) * eased + arc
        )
        // It keeps turning a little as it goes over.
        state.angle -= (distance > 0 ? 1 : -1) * eased * 0.9
        return state
    }

    /// The stretches of ground under balls that are rolling at `time`, where they gather up the snow.
    public func rollingStretches(at time: CGFloat) -> [ClosedRange<CGFloat>] {
        balls.indices.compactMap { index in
            let state = state(of: index, at: time)
            guard state.isRolling else { return nil }
            return (state.center.x - state.radius * 0.8)...(state.center.x + state.radius * 0.8)
        }
    }
}

/// Where something standing on the desktop comes to rest, and whether its spot can be seen.
///
/// Works on the same surfaces the weather lands on, in any coordinates where y points up.
public enum Perching {
    /// The edge something let go at `feet` lands on: the highest one at or below its feet with a
    /// visible stretch under them.
    ///
    /// - Parameter reach: How far above the feet an edge may be and still count. A snowman let go
    ///   with its feet just inside the top of a window stands on that window, not the one below.
    public static func landing(below feet: CGPoint, in surfaces: [Surface], reach: CGFloat = 24) -> Surface? {
        surfaces
            .filter { $0.y <= feet.y + reach && isExposed(feet.x, on: $0) }
            .max { $0.y < $1.y }
    }

    /// Whether the spot at `x` on a surface is on screen and not covered by a window in front.
    public static func isExposed(_ x: CGFloat, on surface: Surface, margin: CGFloat = 0) -> Bool {
        surface.exposed.contains { x >= $0.lowerBound + margin && x <= $0.upperBound - margin }
    }

    /// The same edges, with each Dock made into a solid block for things that stand and roll.
    ///
    /// Just where a Dock ends is not known. It is at least as wide as its own edge here, and at
    /// most as wide as the stretch of the screen's bottom that is kept clear for it; snow is kept
    /// off the doubtful part in between. A snowball has to be somewhere, though, and must never
    /// find nothing under it. So for these the Dock ends halfway between the two: its top
    /// carries that far, and the bottom of the screen begins right there.
    public static func withSolidDock(_ surfaces: [Surface]) -> [Surface] {
        var result = surfaces
        for index in result.indices where result[index].owner == .dock {
            let dock = result[index]
            guard let shown = dock.exposed.first, let last = dock.exposed.last else { continue }
            let middle = (shown.lowerBound + last.upperBound) / 2
            // The bottom of the same screen: the one this Dock is over, and the nearest if there are several.
            let floors = result.indices.filter {
                result[$0].owner == .ground && middle >= result[$0].originX
                    && middle <= result[$0].originX + result[$0].width
            }
            guard let floor = floors.min(by: { abs(result[$0].y - dock.y) < abs(result[$1].y - dock.y) }) else { continue }
            let ground = result[floor]
            // The stretch kept clear for the Dock is the gap in the floor that it sits over.
            let clearFrom = ground.exposed.map(\.upperBound).filter { $0 <= middle }.max() ?? ground.originX
            let clearTo = ground.exposed.map(\.lowerBound).filter { $0 >= middle }.min() ?? ground.originX + ground.width
            let from = (min(shown.lowerBound, clearFrom) + shown.lowerBound) / 2
            let to = (max(last.upperBound, clearTo) + last.upperBound) / 2
            guard to > from else { continue }

            result[index].exposed = [from...to]
            var floorShown = ground.exposed.filter { $0.upperBound <= clearFrom || $0.lowerBound >= clearTo }
            if from > clearFrom { floorShown.append(clearFrom...from) }
            if clearTo > to { floorShown.append(to...clearTo) }
            result[floor].exposed = merged(floorShown)
        }
        return result
    }

    /// Stretches in ascending order, with any that touch or overlap joined into one.
    private static func merged(_ stretches: [ClosedRange<CGFloat>]) -> [ClosedRange<CGFloat>] {
        var joined: [ClosedRange<CGFloat>] = []
        for stretch in stretches.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = joined.last, stretch.lowerBound <= last.upperBound + 0.001 {
                joined[joined.count - 1] = last.lowerBound...max(last.upperBound, stretch.upperBound)
            } else {
                joined.append(stretch)
            }
        }
        return joined
    }
}
