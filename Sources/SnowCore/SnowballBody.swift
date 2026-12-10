import CoreGraphics
import Foundation

/// The snow a snowball is made of, and what becomes of it when the ball breaks.
///
/// A ball is packed out of settled snow, and when it breaks the snow is still snow: it flies out
/// in lumps, falls, and settles on whatever is below like any other. Nothing is lost but the packing.
public enum SnowballBurst {
    /// The snow in a ball of this radius, in square points: as much as the ball shows from the side.
    public static func snow(inBallOfRadius radius: CGFloat) -> CGFloat {
        .pi * radius * radius
    }

    /// One lump of a broken ball.
    public struct Piece: Equatable, Sendable {
        /// Where it starts out from, relative to the middle of the ball.
        public var offset: CGPoint
        public var velocity: CGVector
        /// Its share of the ball's snow. The shares of all the pieces add up to one.
        public var share: CGFloat
    }

    /// The fastest any lump leaves, in points per second. A broken ball showers what is round it,
    /// not the far side of the screen.
    public static let fastest: CGFloat = 640

    /// How many lumps a ball of this size breaks into.
    public static func pieceCount(forRadius radius: CGFloat) -> Int {
        min(max(Int((snow(inBallOfRadius: radius) / 55).rounded()), 8), 34)
    }

    /// The lumps a ball breaks into.
    ///
    /// - Parameters:
    ///   - velocity: What the ball was doing when it broke, with y pointing up.
    ///   - onAnEdge: It broke by coming down on something flat. Nothing can go on downwards, so
    ///     the snow sprays up and out, most of it the way the ball was going. Otherwise it broke
    ///     in the air against something standing there, and the snow bursts out round the spot.
    public static func pieces<Generator: RandomNumberGenerator>(
        radius: CGFloat, velocity: CGVector, onAnEdge: Bool, using generator: inout Generator
    ) -> [Piece] {
        let count = pieceCount(forRadius: radius)
        let impact = hypot(velocity.dx, velocity.dy)
        let down = abs(min(velocity.dy, 0))

        var pieces: [Piece] = []
        var weights: [CGFloat] = []
        for _ in 0..<count {
            let angle = CGFloat.random(in: 0..<(2 * .pi), using: &generator)
            let reach = radius * 0.8 * CGFloat.random(in: 0...1, using: &generator).squareRoot()
            var offset = CGPoint(x: cos(angle) * reach, y: sin(angle) * reach)
            var flung: CGVector
            if onAnEdge {
                // Nothing starts out below the edge it broke on.
                offset.y = abs(offset.y) * 0.7 + 1
                // It skids on the way it was going, and the blow of landing throws it up and to both sides.
                let skid = velocity.dx * .random(in: 0.25...0.7, using: &generator)
                let spread = (down * 0.3 + 40) * .random(in: -1...1, using: &generator)
                let up = down * .random(in: 0.06...0.36, using: &generator) + .random(in: 30...110, using: &generator)
                flung = CGVector(dx: skid + spread, dy: up)
            } else {
                // Most of its speed is spent on what it hit.
                let carried = CGFloat.random(in: -0.12...0.3, using: &generator)
                let burst = (impact * 0.22 + 60) * .random(in: 0.3...1, using: &generator)
                flung = CGVector(
                    dx: velocity.dx * carried + cos(angle) * burst,
                    dy: velocity.dy * carried + sin(angle) * burst + 40
                )
            }
            let speed = hypot(flung.dx, flung.dy)
            if speed > fastest {
                flung.dx *= fastest / speed
                flung.dy *= fastest / speed
            }
            pieces.append(Piece(offset: offset, velocity: flung, share: 0))
            weights.append(.random(in: 0.7...1.3, using: &generator))
        }
        let total = weights.reduce(0, +)
        for index in pieces.indices { pieces[index].share = weights[index] / total }
        return pieces
    }
}

/// A snowball let loose: in the air, rolling along an edge, or lying still on one.
///
/// It has weight, so it keeps going. Let go in the air it falls in an arc; coming down gently it
/// lands whole and rolls on with what is left of its speed; coming down hard it breaks. Rolling,
/// it gathers the snow it passes over, grows, and slows, the faster for the snow it has to set
/// moving. At the end of an edge it rolls off into the air. Lying on a window that is jerked
/// sideways it is left behind, and rolls back along the window top.
///
/// Scene or screen coordinates, as long as y points up.
public struct SnowballBody: Equatable, Sendable {
    public struct Rules: Equatable, Sendable {
        public var gravity: CGFloat = ThrownSnowball.gravity
        /// Meeting an edge faster than this on the way down, in points per second, a ball breaks.
        /// It is the speed of a fall of about 95 points: off the Dock onto the bottom of the
        /// screen a ball survives, off the top of a window it does not.
        public var breakingSpeed: CGFloat = 600
        /// The share of its sideways speed a ball that lands whole rolls on with.
        public var keptOnLanding: CGFloat = 0.6
        /// What slows a rolling ball: a steady drag in points per second squared, and one that
        /// grows with its speed, per second.
        public var rollingDrag: CGFloat = 240
        public var speedDrag: CGFloat = 2.6
        /// Rolling slower than this, a ball has stopped.
        public var stoppingSpeed: CGFloat = 16
        /// How much of a change in its ledge's speed a rolling ball is left behind by. A solid
        /// ball that rolls without slipping takes up two sevenths of the change and is left
        /// behind by the other five.
        public var inertia: CGFloat = 5.0 / 7.0
        /// The hardest sideways pull, in points per second squared, that a ball lying still in
        /// the snow follows without starting to roll. Like the grip of settled snow this is far
        /// more than true scale would give, because windows are moved far harder than real
        /// ledges; it is less than the snow's, because a ball lets go sooner than a slab. It is
        /// measured against the speed of the ledge as `CarriedLedge` steadies it: an everyday
        /// drag stays well under it, and a flick goes over it every time.
        public var holding: CGFloat = 13000
        /// How much of the speed two balls meet at is left in the bump. Snow is soft.
        public var bounce: CGFloat = 0.25

        public init() {}
    }

    public enum Phase: Equatable, Sendable {
        case airborne
        case rolling(on: Surface.Owner)
        case resting(on: Surface.Owner)
    }

    public enum Event: Equatable, Sendable {
        /// It came down whole on an edge, meeting it at `speed`, and is rolling on or at rest there.
        case landed(on: Surface.Owner, at: CGPoint, speed: CGFloat)
        /// It came down too hard, or was too fragile to come down at all. `point` is where on the
        /// edge, and `velocity` what it was doing. The ball is finished.
        case broke(on: Surface.Owner, at: CGPoint, velocity: CGVector)
        /// It rolled off the end of an edge and is in the air.
        case rolledOff(Surface.Owner)
        case cameToRest(on: Surface.Owner)
    }

    public var center: CGPoint
    /// In the air: its velocity. On an edge: how fast it is rolling along the edge, not counting
    /// any movement of the edge itself.
    public var velocity: CGVector
    /// How big it is and how far it has turned.
    public var roll: RolledSnowball
    public var phase: Phase
    /// Let go by a hand in mid-air. It breaks wherever it comes down, however gently.
    public var isFragile: Bool
    public var rules: Rules

    public init(
        center: CGPoint,
        velocity: CGVector = .zero,
        roll: RolledSnowball,
        phase: Phase = .airborne,
        isFragile: Bool = false,
        rules: Rules = Rules()
    ) {
        self.center = center
        self.velocity = velocity
        self.roll = roll
        self.phase = phase
        self.isFragile = isFragile
        self.rules = rules
    }

    public var radius: CGFloat { roll.radius }

    public var isAirborne: Bool { phase == .airborne }

    /// The edge it is on, rolling or at rest.
    public var owner: Surface.Owner? {
        switch phase {
        case .airborne: return nil
        case .rolling(let owner), .resting(let owner): return owner
        }
    }

    /// Moves the ball on by `interval` seconds.
    ///
    /// - Parameters:
    ///   - ledgeVelocity: How fast an edge is itself moving, for edges that are windows being
    ///     dragged. How hard a ball lands is a matter of how fast it meets the edge.
    ///   - gather: Takes the snow off a stretch of an edge the ball has just rolled over, and
    ///     answers how much there was, in square points.
    public mutating func step(
        _ interval: CGFloat,
        surfaces: [Surface],
        ledgeVelocity: (Surface.Owner) -> CGVector = { _ in .zero },
        gather: (Surface.Owner, ClosedRange<CGFloat>) -> CGFloat = { _, _ in 0 }
    ) -> [Event] {
        guard interval > 0 else { return [] }
        switch phase {
        case .airborne:
            return fly(interval, surfaces: surfaces, ledgeVelocity: ledgeVelocity)
        case .rolling(let owner):
            return rollAlong(owner, interval, surfaces: surfaces, gather: gather)
        case .resting:
            return []
        }
    }

    private mutating func fly(
        _ interval: CGFloat, surfaces: [Surface], ledgeVelocity: (Surface.Owner) -> CGVector
    ) -> [Event] {
        var flying = ThrownSnowball(center: center, velocity: velocity, radius: radius)
        let before = center
        let outcome = flying.step(interval, surfaces: surfaces)
        center = flying.center
        velocity = flying.velocity
        // It spins as it goes.
        roll.turn(by: center.x - before.x)
        guard case .landed(let owner, let point, _) = outcome else { return [] }

        let edge = ledgeVelocity(owner)
        let meeting = CGVector(dx: velocity.dx - edge.dx, dy: velocity.dy - edge.dy)
        let speed = hypot(meeting.dx, meeting.dy)
        // Straight down is what breaks it. Skimming in very fast does too.
        if isFragile || abs(meeting.dy) > rules.breakingSpeed || speed > rules.breakingSpeed * 2 {
            return [.broke(on: owner, at: point, velocity: velocity)]
        }
        let onward = meeting.dx * rules.keptOnLanding
        if abs(onward) >= rules.stoppingSpeed {
            velocity = CGVector(dx: onward, dy: 0)
            phase = .rolling(on: owner)
        } else {
            velocity = .zero
            phase = .resting(on: owner)
        }
        return [.landed(on: owner, at: point, speed: speed)]
    }

    /// How far above or below a ball's underside an edge of the same owner may be and still be the
    /// one it is rolling on. A window has one top, but there is a bottom to every screen.
    private static let levelSlack: CGFloat = 3

    private mutating func rollAlong(
        _ owner: Surface.Owner,
        _ interval: CGFloat,
        surfaces: [Surface],
        gather: (Surface.Owner, ClosedRange<CGFloat>) -> CGFloat
    ) -> [Event] {
        let underside = center.y - radius
        func edge(under x: CGFloat) -> Surface? {
            surfaces
                .filter { $0.owner == owner && abs($0.y - underside) <= Self.levelSlack && Perching.isExposed(x, on: $0) }
                .min { abs($0.y - underside) < abs($1.y - underside) }
        }
        guard edge(under: center.x) != nil else {
            // The edge has gone from under it.
            velocity.dy = 0
            phase = .airborne
            return [.rolledOff(owner)]
        }

        let before = velocity.dx
        let slowed = max(abs(before) * exp(-rules.speedDrag * interval) - rules.rollingDrag * interval, 0)
        let after = (before >= 0 ? 1 : -1) * slowed
        let distance = (before + after) / 2 * interval
        let target = center.x + distance

        guard let surface = edge(under: target) else {
            // The bottom of the screen ends at the side of the screen, or where a neighbouring
            // screen's floor is higher. There is nowhere to roll on to, so it comes back off it.
            let lowerFloor = surfaces.contains {
                $0.owner == .ground && $0.y < underside - Self.levelSlack && Perching.isExposed(target, on: $0)
            }
            if owner == .ground, !lowerFloor {
                let back = -after * rules.bounce
                if abs(back) >= rules.stoppingSpeed {
                    velocity = CGVector(dx: back, dy: 0)
                    return []
                }
                velocity = .zero
                phase = .resting(on: owner)
                return [.cameToRest(on: owner)]
            }
            // The end of the edge: it rolls off into the air with the speed it has.
            center.x = target
            roll.turn(by: distance)
            velocity = CGVector(dx: after, dy: 0)
            phase = .airborne
            return [.rolledOff(owner)]
        }

        velocity = CGVector(dx: after, dy: 0)
        let from = center.x
        center.x = target
        if abs(distance) > 0.0001 {
            let had = SnowballBurst.snow(inBallOfRadius: radius)
            let snow = roll.isFullSize ? 0 : gather(owner, roll.track(from: from, to: target))
            roll.roll(by: distance, gathering: snow)
            // The snow it picks up was lying still and has to be set moving, which slows the ball.
            let has = SnowballBurst.snow(inBallOfRadius: radius)
            if has > had { velocity.dx *= had / has }
        }
        center.y = surface.y + radius

        if abs(velocity.dx) < rules.stoppingSpeed {
            velocity = .zero
            phase = .resting(on: owner)
            return [.cameToRest(on: owner)]
        }
        return []
    }

    /// The edge the ball is on changed its sideways speed by `change` points per second over the
    /// last `interval` seconds.
    ///
    /// A ball lying still sits in the dent it has made in the snow, and goes along with a gentle
    /// change. A sharper one jolts it out: it is left behind, rolling along the edge the other
    /// way. Once it is rolling, every change in the edge's speed tells on it, since nothing but
    /// its own slow turning holds a rolling ball to what it rolls on.
    public mutating func ledgeChangedSpeed(by change: CGFloat, over interval: CGFloat) {
        guard change != 0, interval > 0 else { return }
        switch phase {
        case .airborne:
            return
        case .resting(let owner):
            guard abs(change) > rules.holding * interval else { return }
            velocity = CGVector(dx: -change * rules.inertia, dy: 0)
            phase = .rolling(on: owner)
        case .rolling:
            velocity.dx -= change * rules.inertia
        }
    }

    /// Sets a ball that is lying on an edge rolling along it at `speed`, as a shove does.
    public mutating func shove(at speed: CGFloat) {
        guard let owner else { return }
        if abs(speed) >= rules.stoppingSpeed {
            velocity = CGVector(dx: speed, dy: 0)
            phase = .rolling(on: owner)
        } else {
            velocity = .zero
            phase = .resting(on: owner)
        }
    }

    /// How fast two balls rolling along the same edge are going after they bump.
    ///
    /// What they have between them is shared out by weight, and only a little of the speed they
    /// met at is left to part them again.
    ///
    /// - Parameters:
    ///   - first: The speed of each along the edge before the bump.
    ///   - weights: How heavy each is, in any unit.
    public static func afterBump(
        _ first: CGFloat, _ second: CGFloat, weights: (CGFloat, CGFloat), bounce: CGFloat = Rules().bounce
    ) -> (CGFloat, CGFloat) {
        let total = weights.0 + weights.1
        guard total > 0 else { return (first, second) }
        let shared = (weights.0 * first + weights.1 * second) / total
        let closing = first - second
        return (
            shared - weights.1 * bounce * closing / total,
            shared + weights.0 * bounce * closing / total
        )
    }
}

/// How fast a ledge is moving, steadied for the things that stand on it.
///
/// `LedgeMotion` already smooths the readings of a dragged window. A snowman or a snowball is a
/// single thing the eye follows, and what is left of the unevenness of those readings would make
/// it rattle, so the speed is smoothed once more. A real jerk still comes through, a tenth of a
/// second late.
public struct CarriedLedge: Equatable, Sendable {
    /// How quickly the steadied speed follows `LedgeMotion`'s, in seconds.
    public static let smoothing: CGFloat = 0.08

    private var motion: LedgeMotion
    /// The ledge's speed now, in points per second.
    public private(set) var velocity: CGVector = .zero

    /// - Parameter time: Now, on whatever clock `advance(by:to:)` will be given.
    public init(at time: CGFloat) {
        motion = LedgeMotion(at: time)
    }

    /// A new reading: since the one before, the ledge moved at `measured` points per second.
    public mutating func read(_ measured: CGVector, at time: CGFloat) {
        motion.read(measured, at: time)
    }

    /// Moves the clock on by `dt` seconds, to `time`.
    /// - Returns: How much the ledge's speed changed in that time.
    @discardableResult
    public mutating func advance(by dt: CGFloat, to time: CGFloat) -> CGVector {
        motion.advance(by: dt, to: time)
        let before = velocity
        let weight = 1 - exp(-max(dt, 0) / Self.smoothing)
        velocity.dx += (motion.velocity.dx - velocity.dx) * weight
        velocity.dy += (motion.velocity.dy - velocity.dy) * weight
        if motion.isAtRest, abs(velocity.dx) < 0.5, abs(velocity.dy) < 0.5 { velocity = .zero }
        return CGVector(dx: velocity.dx - before.dx, dy: velocity.dy - before.dy)
    }

    /// Whether the ledge has stopped and the steadied speed has died away with it.
    public var isAtRest: Bool { motion.isAtRest && velocity == .zero }
}

/// How a snowman, or a stack of snowballs, stands: upright, rocking, or going over.
///
/// It is heavy and stands on a round base, so it rocks on that base and comes back upright by
/// itself. Whatever it stands on being jerked sideways sets it rocking the other way, and so does
/// being hit by a snowball. Rocked further than it can recover from, it goes over and comes apart
/// into the snowballs it was made of.
public struct SnowmanBalance: Equatable, Sendable {
    public struct Rules: Equatable, Sendable {
        /// How quickly it rocks, in radians per second: about two swings a second.
        public var stiffness: CGFloat = 12
        /// How soon the rocking dies away: 0 never, 1 without a single swing back.
        public var damping: CGFloat = 0.22
        /// How fast it starts to lean when its ledge changes speed, in radians per second for
        /// each point per second of the change. Far less than true scale would give, for the
        /// same reason as the snow's grip: windows are moved much harder than real ledges.
        public var sway: CGFloat = 0.003
        /// Leaning further than this, in radians, it does not come back.
        public var tippingAngle: CGFloat = 0.5
        /// How fast it starts to lean when hit, in radians per second for each point per second
        /// of a ball as heavy as itself that hits it at the top.
        public var knock: CGFloat = 0.01

        public init() {}
    }

    /// How far it leans, in radians. Positive is towards +x.
    public private(set) var tilt: CGFloat = 0
    /// How fast the lean is changing, in radians per second.
    public private(set) var spin: CGFloat = 0
    public private(set) var hasToppled = false
    public var rules: Rules

    public init(rules: Rules = Rules()) {
        self.rules = rules
    }

    /// Whether it is standing upright and still.
    public var isStill: Bool { !hasToppled && tilt == 0 && spin == 0 }

    /// What it stands on changed its sideways speed by `change` points per second. Its base goes
    /// with the ledge and the rest of it lags, so it leans the other way.
    public mutating func ledgeChangedSpeed(by change: CGFloat) {
        guard !hasToppled else { return }
        spin -= rules.sway * change
    }

    /// A snowball hit it.
    ///
    /// - Parameters:
    ///   - radius: The ball's.
    ///   - velocity: What the ball was doing as it met it.
    ///   - height: How far up it was hit, from 0 at its feet to 1 at its top. A blow higher up
    ///     tips it more, but one at the bottom knocks the base from under the rest, which is
    ///     nearly as bad.
    ///   - weight: How heavy the thing hit is, in the unit of a snowball's radius squared: the
    ///     squares of the radii of the snowballs it is made of, added up.
    public mutating func knock(byBallOfRadius radius: CGFloat, velocity: CGVector, atHeight height: CGFloat, weight: CGFloat) {
        guard !hasToppled else { return }
        let heaviness = radius * radius / max(weight, 1)
        spin += rules.knock * heaviness * velocity.dx * (0.8 + 0.35 * min(max(height, 0), 1))
    }

    /// Sets it leaning at `rate` radians per second: a hard landing, a nudge.
    public mutating func nudge(by rate: CGFloat) {
        guard !hasToppled else { return }
        spin += rate
    }

    /// Moves time on by `interval` seconds.
    /// - Returns: True in the step in which it goes over.
    public mutating func step(_ interval: CGFloat) -> Bool {
        guard !hasToppled, interval > 0, tilt != 0 || spin != 0 else { return false }
        let count = max(1, Int((interval * 120).rounded(.up)))
        let part = interval / CGFloat(count)
        for _ in 0..<count {
            let pull = -rules.stiffness * rules.stiffness * tilt - 2 * rules.damping * rules.stiffness * spin
            spin += pull * part
            tilt += spin * part
            if abs(tilt) >= rules.tippingAngle {
                hasToppled = true
                return true
            }
        }
        // The tail of a dying rock would otherwise never quite reach nothing.
        if abs(tilt) < 0.0015, abs(spin) < 0.02 {
            tilt = 0
            spin = 0
        }
        return false
    }

    /// Where the middle of one of its snowballs is at this lean, relative to its feet when upright.
    ///
    /// It rocks the way anything with a round bottom does: the bottom ball rolls a little along
    /// what it stands on, and everything above turns with it. Nothing dips below the edge.
    ///
    /// - Parameters:
    ///   - height: How high the middle of the ball is above the feet when it stands upright.
    ///   - base: The radius of the bottom ball.
    public func offset(ofBallAtHeight height: CGFloat, base: CGFloat) -> CGPoint {
        CGPoint(x: base * tilt + (height - base) * sin(tilt), y: base + (height - base) * cos(tilt))
    }

    /// The snowballs it comes apart into as it goes over, bottom one first: where each is at this
    /// lean, and how it is moving.
    ///
    /// - Parameters:
    ///   - feet: The middle of its base when it stands upright.
    ///   - radii: The snowballs it is made of, bottom one first.
    ///   - heights: How high the middle of each is above the feet when it stands upright.
    ///   - owner: The edge it stands on. The bottom ball stays on it and rolls; the others are in the air.
    public func pieces(feet: CGPoint, radii: [CGFloat], heights: [CGFloat], on owner: Surface.Owner?) -> [SnowballBody] {
        guard let base = radii.first else { return [] }
        var balls: [SnowballBody] = []
        for index in 0..<min(radii.count, heights.count) {
            let place = offset(ofBallAtHeight: heights[index], base: base)
            let arm = heights[index] - base
            // Every part of it is moving the way the rocking carries it.
            var velocity = CGVector(dx: spin * (base + arm * cos(tilt)), dy: -spin * arm * sin(tilt))
            var phase = SnowballBody.Phase.airborne
            if index == 0 {
                velocity.dy = 0
                if let owner { phase = .rolling(on: owner) }
            }
            balls.append(SnowballBody(
                center: CGPoint(x: feet.x + place.x, y: feet.y + place.y),
                velocity: velocity, roll: RolledSnowball(radius: radii[index]), phase: phase
            ))
        }
        return balls
    }
}
