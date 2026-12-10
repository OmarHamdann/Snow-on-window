import CoreGraphics
import Foundation

/// A snowball rolled by hand: how big it has grown and how far it has turned.
public struct RolledSnowball: Equatable, Sendable {
    public static let startRadius: CGFloat = 8
    public static let maxRadius: CGFloat = 30
    /// Share of the snow it rolls over that ends up packed into it.
    public static let packing: CGFloat = 0.6
    /// What it gains per point rolled even where no snow has settled, in square points:
    /// there is always a dusting, so rolling is never for nothing.
    public static let dusting: CGFloat = 1.2

    public private(set) var radius: CGFloat
    /// Radians. Rolling to the right turns it clockwise (negative).
    public private(set) var angle: CGFloat = 0

    public init(radius: CGFloat = RolledSnowball.startRadius) {
        self.radius = min(max(radius, 1), Self.maxRadius)
    }

    public var isFullSize: Bool { radius >= Self.maxRadius - 0.01 }

    /// Rolls it along an edge.
    /// - Parameters:
    ///   - distance: Points travelled; negative is to the left.
    ///   - snow: Settled snow it passed over on the way, in square points.
    public mutating func roll(by distance: CGFloat, gathering snow: CGFloat) {
        // Rolling without slipping: it turns by the distance over its radius.
        angle -= distance / max(radius, 1)
        guard !isFullSize else { return }
        // Seen from the side it is a disc; what it picks up is added to the disc's area.
        let area = .pi * radius * radius + Self.packing * max(snow, 0) + Self.dusting * abs(distance)
        radius = min((area / .pi).squareRoot(), Self.maxRadius)
    }

    /// Turns it as if it had travelled `distance` points, without it gathering anything: a ball in the air.
    public mutating func turn(by distance: CGFloat) {
        angle -= distance / max(radius, 1)
    }

    /// The stretch of an edge it has just rolled over, going from `from` to `to`: where it picks snow up.
    public func track(from: CGFloat, to: CGFloat) -> ClosedRange<CGFloat> {
        (min(from, to) - radius * 0.7)...(max(from, to) + radius * 0.7)
    }
}

/// The rules for stacking snowballs into a snowman.
public enum SnowballStack {
    /// The bottom ball of a snowman of the standard size.
    public static let standardBase: CGFloat = 25
    /// How many balls make a snowman.
    public static let complete = 3

    /// Whether a ball may sit on another: it must not be noticeably bigger than what it sits on.
    public static func canRest(_ upper: CGFloat, on lower: CGFloat) -> Bool {
        upper <= lower * 1.08
    }

    /// How high each ball's centre is above the bottom of the stack, bottom ball first.
    /// Each sinks a little into the one below, as packed snow does.
    public static func centerHeights(for radii: [CGFloat]) -> [CGFloat] {
        var heights: [CGFloat] = []
        for (index, radius) in radii.enumerated() {
            if index == 0 {
                heights.append(radius)
            } else {
                heights.append(heights[index - 1] + (radii[index - 1] + radius) * 0.74)
            }
        }
        return heights
    }

    /// The height of the top of the stack above its bottom.
    public static func height(of radii: [CGFloat]) -> CGFloat {
        guard let top = centerHeights(for: radii).last, let radius = radii.last else { return 0 }
        return top + radius
    }

    /// Whether a ball let go at `center` comes down on a stack.
    ///
    /// - Parameters:
    ///   - top: The middle of the top of the stack.
    ///   - topRadius: The radius of the stack's top ball.
    public static func lands(
        ballAt center: CGPoint, radius: CGFloat, onStackWithTop top: CGPoint, topRadius: CGFloat
    ) -> Bool {
        // Over it, give or take, and not let go from below its top.
        let over = abs(center.x - top.x) <= topRadius * 0.85 + radius * 0.25
        let above = center.y - radius >= top.y - max(12, topRadius * 0.7)
        return over && above
    }

    /// How big the snowman made from a stack is, relative to the standard one. Its bottom ball decides.
    public static func snowmanScale(for radii: [CGFloat]) -> CGFloat {
        guard let base = radii.first else { return 1 }
        return min(max(base / standardBase, 0.55), 1.25)
    }
}

extension Perching {
    /// The edge a ball being dragged rolls along, if it is close enough to one to be on it.
    ///
    /// Dragging does not have to follow an edge exactly: a ball held a little above or below one
    /// stays on it and rolls. Pull it clear and it comes away.
    ///
    /// - Parameters:
    ///   - center: Where the drag would put the ball's centre.
    ///   - lift: How far above the edge the ball's underside may be held and still be rolling on it.
    ///   - sink: How far below.
    public static func rollingSurface(
        under center: CGPoint, radius: CGFloat, in surfaces: [Surface], lift: CGFloat = 46, sink: CGFloat = 14
    ) -> Surface? {
        surfaces
            .filter { surface in
                let gap = center.y - radius - surface.y
                return gap >= -sink && gap <= lift && isExposed(center.x, on: surface)
            }
            .min { abs(center.y - radius - $0.y) < abs(center.y - radius - $1.y) }
    }
}

/// What a pointer moving through settled snow does: it rolls the snow up into a ball in front of
/// it, and pushes along any ball it runs into. No clicking is involved.
public enum SnowSweep {
    /// The size of a snowball when the pointer first gathers one up.
    public static let startRadius: CGFloat = 5
    /// Snow shallower than this, in points, is too thin to start a sweep in.
    public static let minimumDepth: CGFloat = 1
    /// The least snow a sweep must have gathered for a ball to form, in square points.
    public static let snowToForm: CGFloat = 24
    /// Slower than this sideways, in points per second, and the pointer is not sweeping.
    public static let sweepingSpeed: CGFloat = 90
    /// How far the pointer must sweep through the snow before a ball forms, in points. Shorter
    /// than this is just the pointer crossing an edge on its way somewhere else.
    public static let sweepToForm: CGFloat = 36
    /// A ball smaller than this that is left lying is taken for a leftover and melts soon.
    public static let keepingRadius: CGFloat = 9

    /// Whether the pointer is down where the snow lies on an edge: over a visible stretch of the
    /// edge, and no higher above it than the snow is deep. Settled snow is uneven, and a sweep
    /// should not be broken by a thin patch, so a little height is allowed even where it is shallow.
    public static func isInSnow(_ pointer: CGPoint, on surface: Surface, depth: CGFloat) -> Bool {
        Perching.isExposed(pointer.x, on: surface)
            && pointer.y >= surface.y - 4
            && pointer.y <= surface.y + max(depth, 8) + 6
    }

    /// Whether there is enough snow at a spot for a sweep to begin there.
    public static func canStartSweep(depth: CGFloat) -> Bool {
        depth >= minimumDepth
    }

    /// Whether the pointer, in moving from `previous` to `pointer`, is pushing a ball that sits on an edge.
    ///
    /// The pointer is only looked at now and then, and between two looks it can travel further than
    /// a small ball is wide. So this goes by where it came from as well as where it is: the ball
    /// must have been ahead of it, and it must now have reached the ball's near side or gone past.
    ///
    /// - Parameter center: The middle of the ball.
    public static func pushes(from previous: CGPoint, to pointer: CGPoint, ballAt center: CGPoint, radius: CGFloat) -> Bool {
        let travel = pointer.x - previous.x
        guard abs(travel) > 0.3 else { return false }
        let direction: CGFloat = travel > 0 ? 1 : -1
        let level = pointer.y >= center.y - radius - 6 && pointer.y <= center.y + radius + 8
        let aheadBefore = (center.x - previous.x) * direction
        let aheadNow = (center.x - pointer.x) * direction
        return level && aheadBefore >= -radius * 0.6 && aheadNow <= radius + 6
    }

    /// Where a pushed ball's centre goes: it is kept just ahead of the pointer, the way it is travelling.
    public static func pushedCenterX(from previous: CGPoint, to pointer: CGPoint, radius: CGFloat) -> CGFloat {
        pointer.x + (pointer.x >= previous.x ? 1 : -1) * (radius + 2)
    }
}

/// What becomes of a snowball that a hand lets go of in the air.
///
/// Snow does not survive a fall: a ball dropped from any height breaks where it lands. Only one
/// set down, let go a finger's width above what it will rest on, stays whole.
///
/// This is the rule for balls let go by hand. One that falls without a hand in it, off the end of
/// a window or because the window under it went away, follows `SnowballBody.Rules.breakingSpeed`
/// instead: a short drop it survives, a long one breaks it. Either way what it was made of lands
/// as snow, so nothing is lost.
public enum SnowballDrop {
    /// Let go no higher than this above what is below, a snowball is being put down, not dropped.
    public static let settingDownHeight: CGFloat = 20

    /// Whether a snowball let go `height` points above what is below it breaks when it lands.
    public static func breaks(fallingFrom height: CGFloat) -> Bool {
        height > settingDownHeight
    }
}

/// A snowball in the air after being thrown.
public struct ThrownSnowball: Equatable, Sendable {
    public static let gravity: CGFloat = 1900
    /// Let go slower than this, in points per second, and a ball is put down, not thrown.
    public static let throwingSpeed: CGFloat = 480
    /// A thrown ball always breaks where it comes down. Only one that meets a stack of snowballs
    /// more slowly than this, on its way down, settles on top instead.
    public static let burstingSpeed: CGFloat = 760

    public var center: CGPoint
    public var velocity: CGVector
    public var radius: CGFloat

    public init(center: CGPoint, velocity: CGVector, radius: CGFloat) {
        self.center = center
        self.velocity = velocity
        self.radius = radius
    }

    public var speed: CGFloat { hypot(velocity.dx, velocity.dy) }

    /// What happened to the ball during a step.
    public enum Outcome: Equatable, Sendable {
        case flying
        /// It came down on an edge at `point` (the middle of its underside), going at `speed`.
        case landed(on: Surface.Owner, at: CGPoint, speed: CGFloat)
    }

    /// Moves the ball on by `interval` seconds under gravity. It lands on the first edge its
    /// underside passes down through. Going up, it passes edges freely.
    public mutating func step(_ interval: CGFloat, surfaces: [Surface]) -> Outcome {
        let before = center
        velocity.dy -= Self.gravity * interval
        center.x += velocity.dx * interval
        center.y += velocity.dy * interval
        guard velocity.dy < 0 else { return .flying }

        let wasAt = before.y - radius
        let nowAt = center.y - radius
        let crossed = surfaces
            .filter { $0.y <= wasAt + 0.001 && $0.y >= nowAt }
            .sorted { $0.y > $1.y }
        for surface in crossed {
            // Where along its path it was when its underside met this edge.
            let share = wasAt - nowAt > 0.0001 ? (wasAt - surface.y) / (wasAt - nowAt) : 1
            let x = before.x + (center.x - before.x) * share
            guard Perching.isExposed(x, on: surface) else { continue }
            let impact = speed
            center = CGPoint(x: x, y: surface.y + radius)
            return .landed(on: surface.owner, at: CGPoint(x: x, y: surface.y), speed: impact)
        }
        return .flying
    }

    /// How fast the pointer was going when it let go, from where it was over the last moments.
    /// - Parameter samples: Pointer positions with their times, oldest first.
    public static func releaseVelocity(from samples: [(time: Double, point: CGPoint)], window: Double = 0.09) -> CGVector {
        guard let last = samples.last else { return .zero }
        // The earliest reading that is still recent: a hand that paused before letting go has stopped.
        guard let first = samples.first(where: { last.time - $0.time <= window }), last.time - first.time > 0.008 else {
            return .zero
        }
        let elapsed = CGFloat(last.time - first.time)
        return CGVector(dx: (last.point.x - first.point.x) / elapsed, dy: (last.point.y - first.point.y) / elapsed)
    }
}
