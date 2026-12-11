import CoreGraphics
import Foundation

/// A paper boat on a puddle. It lies wherever the wind has blown it, and in still air it drifts.
///
/// A boat does not move by itself from moment to moment: it is sent on one leg at a time, from
/// where it is to somewhere else on its puddle, and is left to get there.
public enum PaperBoat {
    /// From stem to stern, in points.
    public static let length: CGFloat = 22
    /// Water narrower than this, from its middle to its edge, will not float one.
    public static let leastWater: CGFloat = 19
    /// The pointer moves the water this far around itself.
    public static let reach: CGFloat = 40

    /// How far from the middle of its puddle a boat can go, on water that is `half` wide from
    /// its middle to its edge. Nil when there is too little water to float it: it is aground.
    public static func room(onWaterOfHalfWidth half: CGFloat) -> CGFloat? {
        half >= leastWater ? max(half - length / 2 - 2, 0) : nil
    }

    /// One stretch of sailing: where to, measured from the middle of the puddle, and how long it takes.
    public struct Leg: Equatable, Sendable {
        public var to: CGFloat
        public var duration: Double

        public init(to: CGFloat, duration: Double) {
            self.to = to
            self.duration = duration
        }
    }

    /// Where a boat goes next. In a wind it is blown to the bank the wind blows towards, the
    /// faster the harder it blows, and lies there; in still air it drifts about its puddle.
    /// - Parameters:
    ///   - x: Where it is, from the middle of the puddle.
    ///   - room: How far from the middle it can go.
    ///   - wind: From -1 to 1, blowing to the right when positive.
    /// - Returns: Nil when it is already where the wind wants it, or has no room to go anywhere.
    public static func leg<G: RandomNumberGenerator>(
        from x: CGFloat, room: CGFloat, wind: Double, using generator: inout G
    ) -> Leg? {
        if abs(wind) >= 0.05 {
            let bank = (wind > 0 ? 1 : -1) * room
            let distance = abs(bank - x)
            guard distance > 1.5 else { return nil }
            let speed = 5 + 34 * min(abs(wind), 1.5)
            return Leg(to: bank, duration: max(Double(distance) / speed, 0.8))
        }
        guard room > 2 else { return nil }
        var to = CGFloat.random(in: -room...room, using: &generator)
        // Somewhere else, not where it already is.
        if abs(to - x) < room * 0.3 {
            to = (x < 0 ? 1 : -1) * room * .random(in: 0.3...1, using: &generator)
        }
        let speed = Double.random(in: 2.5...5, using: &generator)
        return Leg(to: to, duration: max(Double(abs(to - x)) / speed, 2))
    }

    /// The pointer has come down to the water beside a boat, and pushes the water away from
    /// itself, and the boat with it.
    /// - Parameter pointer: Where the pointer is, from the middle of the puddle.
    /// - Returns: Nil when the pointer is too far off to move it, or it has nowhere to go.
    public static func nudge(from x: CGFloat, pointerAt pointer: CGFloat, room: CGFloat) -> Leg? {
        let offset = x - pointer
        guard abs(offset) < reach else { return nil }
        let away: CGFloat = offset >= 0 ? 1 : -1
        let to = min(max(x + away * (reach - abs(offset) + 12), -room), room)
        guard abs(to - x) > 1.5 else { return nil }
        return Leg(to: to, duration: 0.7)
    }
}

/// A kite on a string, held at one end.
///
/// The kite is one small weight that the air pushes on and the string holds back. The air
/// pushes it two ways at once: along with itself, and across itself and upwards, which is what
/// keeps a kite in the sky. Both grow with the square of how fast the air is passing, and what
/// counts is the air passing the kite, not the ground: so a kite climbs when its string is
/// pulled into the wind, and sinks when the hand runs with the wind and takes the air away.
public struct KiteFlight: Equatable, Sendable {
    public struct Configuration: Equatable, Sendable {
        /// How much string there is, in points.
        public var stringLength: CGFloat = 170
        /// How fast string is let out as a kite goes up, in points per second.
        public var payOut: CGFloat = 150
        public var gravity: CGFloat = 300
        /// The air aloft is never quite still: with the wind setting at calm it still moves
        /// this fast, in points per second, which is enough to hold a kite up.
        public var breeze: CGFloat = 120
        /// What a full wind setting adds to that.
        public var fullWind: CGFloat = 380
        /// The push of air passing at one point per second, for each unit of the kite's weight.
        /// The breeze alone pushes with a little over twice the kite's weight.
        public var grip: CGFloat = 0.0458
        /// How much the air lifts for each part that it drags.
        public var liftToDrag: CGFloat = 1.9
        /// Air passing faster than this pushes no harder.
        public var fastestAir: CGFloat = 900

        public init() {}
    }

    public var configuration: Configuration
    /// Where the string is held.
    public private(set) var hand: CGPoint
    /// Where the kite is: the point on it the string is tied to.
    public private(set) var kite: CGPoint
    public private(set) var velocity: CGVector = .zero
    /// How much string is out so far.
    public private(set) var line: CGFloat
    /// Whether the string is pulled straight.
    public private(set) var isTaut = false
    /// Whether the kite is lying on the ground.
    public private(set) var isDown = false
    /// How far the hand moved in the last step, in points per second.
    public private(set) var handSpeed: CGFloat = 0

    /// A kite just let go of, a little above the hand, with hardly any string out.
    public init(hand: CGPoint, configuration: Configuration = Configuration()) {
        self.configuration = configuration
        self.hand = hand
        line = 26
        kite = CGPoint(x: hand.x, y: hand.y + 14)
    }

    /// How fast the air moves for a wind setting, in points per second: to the right when positive.
    /// - Parameters:
    ///   - wind: From -1 to 1. Squalls may take it a little beyond.
    ///   - facing: Which way the breeze blows when the setting is calm: 1 to the right, -1 to the left.
    public static func air(wind: Double, facing: CGFloat, configuration: Configuration = Configuration()) -> CGFloat {
        let way: CGFloat = abs(wind) >= 0.05 ? (wind > 0 ? 1 : -1) : (facing < 0 ? -1 : 1)
        return way * (configuration.breeze + configuration.fullWind * CGFloat(min(abs(wind), 1.5)))
    }

    /// How fast the kite is going, in points per second.
    public var speed: CGFloat { hypot(velocity.dx, velocity.dy) }

    /// Whether it has stopped moving, with the hand still.
    public var isAtRest: Bool { speed < 2 && handSpeed < 1 && line >= configuration.stringLength - 0.5 }

    /// How far above the horizon the kite stands as seen from the hand, in radians: a quarter
    /// turn when it is straight overhead, less than nothing when it hangs below the hand.
    public var elevation: CGFloat {
        atan2(kite.y - hand.y, abs(kite.x - hand.x))
    }

    /// How far the kite leans over, in radians: 0 upright, positive leaning to the right. A
    /// kite leans the way its string does, but not as far, and one hanging under the hand
    /// does not turn over.
    public var lean: CGFloat {
        let along = atan2(kite.x - hand.x, max(kite.y - hand.y, 0) + 30)
        return min(max(along * 0.62, -1.1), 1.1)
    }

    /// How far the middle of the string hangs below the straight line from hand to kite, in
    /// points. A string pulled straight still bows a little; one with slack in it hangs.
    public var sag: CGFloat {
        let distance = hypot(kite.x - hand.x, kite.y - hand.y)
        let slack = max(line - distance, 0)
        // A shallow hanging curve of this length between two points this far apart.
        let hanging = (3 * distance * slack / 8).squareRoot()
        return min(max(hanging, distance * 0.035), line * 0.5)
    }

    /// Moves everything on by `dt` seconds.
    /// - Parameters:
    ///   - newHand: Where the string is held by the end of it.
    ///   - air: How fast the air is moving, in points per second: to the right when positive.
    ///   - floor: The height of the ground, which the kite cannot go below.
    public mutating func step(_ dt: CGFloat, hand newHand: CGPoint, air: CGFloat, floor: CGFloat) {
        guard dt > 0 else { return }
        let span = min(dt, 0.25)
        // Short steps: in a hard wind the air pushes many times harder than the kite weighs.
        let steps = max(1, Int((span * 120).rounded(.up)))
        let h = span / CGFloat(steps)
        let from = hand
        let handVelocity = CGVector(dx: (newHand.x - from.x) / span, dy: (newHand.y - from.y) / span)
        handSpeed = hypot(handVelocity.dx, handVelocity.dy)
        let c = configuration
        let dragShare = 1 / (1 + c.liftToDrag * c.liftToDrag).squareRoot()

        for index in 1...steps {
            let share = CGFloat(index) / CGFloat(steps)
            hand = CGPoint(x: from.x + (newHand.x - from.x) * share, y: from.y + (newHand.y - from.y) * share)
            line = min(line + c.payOut * h, c.stringLength)

            // The air as the kite meets it.
            var ax = air - velocity.dx
            var ay = -velocity.dy
            var passing = hypot(ax, ay)
            if passing > c.fastestAir {
                ax *= c.fastestAir / passing
                ay *= c.fastestAir / passing
                passing = c.fastestAir
            }
            var fx: CGFloat = 0
            var fy: CGFloat = -c.gravity
            if passing > 0.001 {
                let ux = ax / passing
                let uy = ay / passing
                // Across the air, on whichever side is upwards.
                var nx = -uy
                var ny = ux
                if ny < 0 {
                    nx = -nx
                    ny = -ny
                }
                let push = c.grip * passing * passing
                let drag = push * dragShare
                let lift = drag * c.liftToDrag
                fx += ux * drag + nx * lift
                fy += uy * drag + ny * lift
            }
            velocity.dx += fx * h
            velocity.dy += fy * h
            kite.x += velocity.dx * h
            kite.y += velocity.dy * h

            // The string gives it so much room and no more.
            let dx = kite.x - hand.x
            let dy = kite.y - hand.y
            let distance = hypot(dx, dy)
            if distance > line, distance > 0 {
                let rx = dx / distance
                let ry = dy / distance
                kite = CGPoint(x: hand.x + rx * line, y: hand.y + ry * line)
                // It cannot go on moving away from the hand: what the hand does along the
                // string, the kite does too.
                let outward = (velocity.dx - handVelocity.dx) * rx + (velocity.dy - handVelocity.dy) * ry
                if outward > 0 {
                    velocity.dx -= rx * outward
                    velocity.dy -= ry * outward
                }
                isTaut = true
            } else {
                isTaut = distance > line * 0.985
            }

            // And the ground stops it.
            if kite.y <= floor {
                kite.y = floor
                if velocity.dy < 0 { velocity.dy = 0 }
                velocity.dx *= max(0, 1 - 8 * h)
                isDown = true
            } else {
                isDown = false
            }
        }
        hand = newHand
    }
}
