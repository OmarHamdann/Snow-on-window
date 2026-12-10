import CoreGraphics
import Foundation

/// One shooting star: a straight streak across the sky that either burns out in the air or
/// strikes an edge and bursts into sparks.
public struct Meteor: Equatable, Sendable {
    public struct Spark: Equatable, Sendable {
        public var velocity: CGVector
        /// Seconds it glows for.
        public var life: CGFloat
        public var size: CGFloat

        public init(velocity: CGVector, life: CGFloat, size: CGFloat) {
            self.velocity = velocity
            self.life = life
            self.size = size
        }
    }

    public var id: Int
    public var start: CGPoint
    public var end: CGPoint
    public var startTime: CGFloat
    /// Points per second.
    public var speed: CGFloat
    /// Length of the glowing trail, in points.
    public var length: CGFloat
    /// From 0 to 1; brighter ones are also thicker.
    public var brightness: CGFloat
    /// The edge it strikes, if it does not burn out first.
    public var struck: Surface.Owner?
    public var sparks: [Spark]

    public init(
        id: Int, start: CGPoint, end: CGPoint, startTime: CGFloat, speed: CGFloat, length: CGFloat,
        brightness: CGFloat, struck: Surface.Owner?, sparks: [Spark]
    ) {
        self.id = id
        self.start = start
        self.end = end
        self.startTime = startTime
        self.speed = speed
        self.length = length
        self.brightness = brightness
        self.struck = struck
        self.sparks = sparks
    }

    public var duration: CGFloat { hypot(end.x - start.x, end.y - start.y) / max(speed, 1) }
    public var endTime: CGFloat { startTime + duration }
    /// The direction it travels, as an angle in radians (0 is to the right, negative is downward).
    public var heading: CGFloat { atan2(end.y - start.y, end.x - start.x) }

    public func position(at time: CGFloat) -> CGPoint {
        let progress = min(max((time - startTime) / max(duration, 0.001), 0), 1)
        return CGPoint(x: start.x + (end.x - start.x) * progress, y: start.y + (end.y - start.y) * progress)
    }

    /// Where a spark is `age` seconds after the strike. Sparks fly out and fall.
    public static func sparkPosition(_ spark: Spark, from origin: CGPoint, age: CGFloat, gravity: CGFloat) -> CGPoint {
        CGPoint(
            x: origin.x + spark.velocity.dx * age,
            y: origin.y + spark.velocity.dy * age - 0.5 * gravity * age * age
        )
    }
}

/// A sky of shooting stars. Pure logic in scene coordinates (origin bottom-left, y up).
///
/// Each star is decided in full the moment it appears: where it starts, where it ends, and what
/// it does there. Nothing about it changes afterwards, so a renderer can hand its whole flight to
/// the system at once.
public struct MeteorShower {
    /// Seconds between stars on a laptop-sized screen at normal intensity.
    public static let meanInterval: CGFloat = 1.5
    public static let sparkGravity: CGFloat = 520
    /// The screen area `meanInterval` is quoted for, in square points.
    private static let referenceArea: CGFloat = 1470 * 956

    public private(set) var size: CGSize
    public private(set) var surfaces: [Surface] = []
    public private(set) var time: CGFloat = 0
    /// 1 is normal; higher means more stars.
    public var intensity: CGFloat = 1
    /// Most stars in the sky at once.
    public var limit = 12
    /// Chance that a star passing a window top strikes it; otherwise it passes in front.
    public var windowStrikeChance: Double = 0.75

    /// -1...1. Which way the stars travel, and how flat their paths are.
    public private(set) var drift: CGFloat = 0.1
    private var rng: SeededGenerator
    private var nextArrival: CGFloat = 0.4
    private var launched = 0
    private var flying: [CGFloat] = []

    public init(size: CGSize, seed: UInt64 = UInt64.random(in: 1...UInt64.max)) {
        self.size = size
        rng = SeededGenerator(seed: seed)
    }

    public mutating func resize(to newSize: CGSize) { size = newSize }
    public mutating func setSurfaces(_ newSurfaces: [Surface]) { surfaces = newSurfaces }
    public mutating func setDrift(_ newDrift: CGFloat) { drift = min(max(newDrift, -1), 1) }

    public mutating func reset() {
        time = 0
        nextArrival = 0.4
        flying.removeAll()
    }

    /// Seconds between stars for this screen at the current intensity.
    public var interval: CGFloat {
        let area = max(size.width * size.height, 1)
        // Bigger screens get more stars, but not in full proportion, so a large display is not a blizzard.
        let scale = (area / Self.referenceArea).squareRoot()
        return Self.meanInterval / max(intensity * scale, 0.05)
    }

    /// Moves time on and returns the stars that appeared.
    public mutating func step(deltaTime: CGFloat) -> [Meteor] {
        guard deltaTime > 0 else { return [] }
        time += deltaTime
        flying.removeAll { $0 <= time }

        var appeared: [Meteor] = []
        while nextArrival <= time {
            let startTime = nextArrival
            // Random gaps with the right average: sometimes a pause, sometimes two close together.
            nextArrival += -log(max(CGFloat.random(in: 0..<1, using: &rng), 0.0001)) * interval
            guard intensity > 0, flying.count < limit else { continue }
            let meteor = makeMeteor(startingAt: startTime)
            flying.append(meteor.endTime)
            appeared.append(meteor)
        }
        return appeared
    }

    private mutating func makeMeteor(startingAt startTime: CGFloat) -> Meteor {
        launched += 1
        // They all come from the same quarter of the sky, as real showers do. A calm setting sends
        // them down steeply; a strong one sends them flat across.
        let side: CGFloat = drift < 0 ? -1 : 1
        let steepness = 52 - 26 * abs(drift) + CGFloat.random(in: -7...7, using: &rng)
        let angle = steepness * .pi / 180
        let direction = CGVector(dx: side * cos(angle), dy: -sin(angle))

        let brightness = CGFloat.random(in: 0.45...1, using: &rng)
        let reach = CGFloat.random(in: 380...880, using: &rng) * (0.7 + 0.5 * brightness)
        // Start somewhere over the upper part of the screen, shifted back the way they come from.
        let start = CGPoint(
            x: CGFloat.random(in: -0.25...0.95, using: &rng) * size.width + (side < 0 ? 0.3 * size.width : 0),
            y: CGFloat.random(in: 0.5...1.08, using: &rng) * size.height
        )

        let chance = windowStrikeChance
        let strike = Self.firstStrike(
            from: start, direction: direction, reach: reach, surfaces: surfaces
        ) { [chance] owner in
            if case .window = owner { return Double.random(in: 0..<1, using: &rng) < chance }
            return true
        }
        let end = strike?.point ?? CGPoint(x: start.x + direction.dx * reach, y: start.y + direction.dy * reach)

        var sparks: [Meteor.Spark] = []
        if strike != nil {
            let count = Int(5 + 6 * brightness)
            for _ in 0..<count {
                // Thrown up off the edge, mostly onward in the direction the star was going.
                let lift = CGFloat.random(in: 0.15...0.95, using: &rng) * .pi / 2
                let onward: CGFloat = Double.random(in: 0..<1, using: &rng) < 0.72 ? side : -side
                let pace = CGFloat.random(in: 90...270, using: &rng)
                sparks.append(Meteor.Spark(
                    velocity: CGVector(dx: onward * cos(lift) * pace, dy: sin(lift) * pace),
                    life: .random(in: 0.35...0.85, using: &rng),
                    size: .random(in: 3...6.5, using: &rng) * (0.7 + 0.5 * brightness)
                ))
            }
        }

        return Meteor(
            id: launched, start: start, end: end, startTime: startTime,
            speed: .random(in: 620...1050, using: &rng),
            length: .random(in: 90...190, using: &rng) * (0.6 + 0.6 * brightness),
            brightness: brightness, struck: strike?.owner, sparks: sparks
        )
    }

    /// The first edge a star reaches, going `reach` points from `start` along `direction`.
    ///
    /// - Parameter strikes: Asked for each edge it reaches, nearest first; returning false lets the
    ///   star pass in front of that edge and carry on.
    public static func firstStrike(
        from start: CGPoint,
        direction: CGVector,
        reach: CGFloat,
        surfaces: [Surface],
        strikes: (Surface.Owner) -> Bool
    ) -> (point: CGPoint, owner: Surface.Owner)? {
        // Only a star that is coming down can land on the top of something.
        guard direction.dy < -0.001 else { return nil }
        let crossings = surfaces.compactMap { surface -> (distance: CGFloat, point: CGPoint, owner: Surface.Owner)? in
            let distance = (surface.y - start.y) / direction.dy
            guard distance > 0, distance <= reach else { return nil }
            let x = start.x + direction.dx * distance
            guard surface.exposed.contains(where: { $0.contains(x) }) else { return nil }
            return (distance, CGPoint(x: x, y: surface.y), surface.owner)
        }
        for crossing in crossings.sorted(by: { $0.distance < $1.distance }) where strikes(crossing.owner) {
            return (crossing.point, crossing.owner)
        }
        return nil
    }
}
