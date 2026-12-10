import CoreGraphics
import Foundation

/// One hailstone's flight: where it comes in, where it lands, and how it bounces after that.
///
/// The whole flight is known the moment a stone sets off, so the system can animate it with no
/// work from the app. It only has to be worked out again if something it would land on moves.
public struct Hailstone: Equatable, Sendable {
    /// One stretch of a flight. Sideways a stone moves at a steady speed for the whole of a leg.
    /// Up and down it either falls steadily, or rises to a stop, or falls from a stop.
    public struct Leg: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            /// The fall from the sky, at the stone's own steady speed.
            case descent
            /// The first half of a bounce: up off a surface, slowing to a stop.
            case rise
            /// The second half: down from the top of the bounce, gathering speed.
            case drop
        }

        public var kind: Kind
        /// Where the leg ends.
        public var end: CGPoint
        /// How long it takes, in seconds.
        public var duration: CGFloat

        public init(kind: Kind, end: CGPoint, duration: CGFloat) {
            self.kind = kind
            self.end = end
            self.duration = duration
        }
    }

    /// Where across the top the stone enters, from 0 (far upwind) to 1 (far downwind).
    public var lane: CGFloat
    /// The top of the lane.
    public var start: CGPoint
    /// The fall from the sky, then a rise and a drop for each bounce.
    public var legs: [Leg]
    /// Whether the flight ends with the stone lying on something. Otherwise it left the screen.
    public var comesToRest: Bool
    /// Downward speed from the sky, in points per second.
    public var speed: CGFloat
    public var diameter: CGFloat
    /// Some stones land on window tops; the rest fall in front of windows to the Dock or the ground.
    public var landsOnWindows: Bool
    /// How much of its speed the stone keeps, upward, when it first hits something.
    public var spring: CGFloat
    /// Sideways speed its first bounce gives it, in points per second. Negative is to the left.
    public var skid: CGFloat
    /// Seconds it lies where it stopped, melting, before it is gone.
    public var rest: CGFloat
    /// Seconds before the next stone sets off in its place.
    public var pause: CGFloat
    /// Changes whenever the flight changes, so a renderer knows to start it again.
    public var revision: Int

    /// Seconds from the top of the lane to the end of the last bounce.
    public var flightDuration: CGFloat {
        legs.reduce(0) { $0 + $1.duration }
    }

    /// Seconds until there is nothing left of the stone to see.
    public var lifetime: CGFloat {
        flightDuration + (comesToRest ? rest : 0)
    }

    /// How many times it bounces.
    public var bounces: Int {
        legs.reduce(0) { $0 + ($1.kind == .rise ? 1 : 0) }
    }

    /// Whether the fall from the sky ends on something, rather than off the bottom of the screen.
    public var hitsSomething: Bool {
        comesToRest || legs.count > 1
    }
}

/// Hail for one screen: stones that fall straight, and bounce off whatever is in their way.
///
/// Pure logic in scene coordinates (origin bottom-left, y up).
public struct HailField {
    public struct Configuration: Equatable, Sendable {
        /// Stones per square point of screen.
        public var density: CGFloat = 1.0 / 9000
        public var speed: ClosedRange<CGFloat> = 640...900
        public var diameter: ClosedRange<CGFloat> = 3...5.5
        public var windowLandingChance: Double = 0.55
        /// The pull on a bouncing stone, in points per second per second.
        public var gravity: CGFloat = 2600
        /// How much of its speed a stone keeps, upward, the first time it hits something.
        public var spring: ClosedRange<CGFloat> = 0.26...0.5
        /// How much of its upward speed it keeps at each bounce after that.
        public var laterSpring: CGFloat = 0.5
        /// The sideways speed a first bounce gives a stone, either way, in points per second.
        public var skid: ClosedRange<CGFloat> = 20...150
        /// How much of the wind's sideways push a stone still has once it has hit something.
        public var windCarry: CGFloat = 0.35
        /// How much of its sideways speed it keeps at each later bounce.
        public var roll: CGFloat = 0.6
        public var maxBounces = 3
        /// A bounce slower than this, upward, is too small to see: the stone stays down.
        public var minimumBounceSpeed: CGFloat = 90
        public var rest: ClosedRange<CGFloat> = 0.25...0.7
        public var pause: ClosedRange<CGFloat> = 0...0.5

        public init() {}
    }

    public let configuration: Configuration
    public private(set) var size: CGSize
    public private(set) var stones: [Hailstone] = []
    public private(set) var surfaces: [Surface] = []
    /// Sideways speed the wind gives every falling stone, in points per second.
    public private(set) var slant: CGFloat = 0

    /// Scales how many stones there are (1 is normal).
    public var intensity: CGFloat = 1 { didSet { resizePopulation() } }
    /// Most stones this screen may have.
    public var stoneLimit = 320 { didSet { resizePopulation() } }

    private var rng: SeededGenerator
    private static let margin: CGFloat = 24
    /// How far below the bottom of the screen a stone is followed before it is let go.
    private static let below: CGFloat = 30

    public init(size: CGSize, configuration: Configuration = Configuration(), seed: UInt64 = UInt64.random(in: 1...UInt64.max)) {
        self.size = size
        self.configuration = configuration
        rng = SeededGenerator(seed: seed)
        resizePopulation()
    }

    public var targetCount: Int {
        let wanted = Int(size.width * size.height * configuration.density * max(intensity, 0))
        return max(0, min(wanted, stoneLimit))
    }

    public mutating func resize(to newSize: CGSize) {
        size = newSize
        resizePopulation()
        for index in stones.indices { route(index) }
    }

    /// Changes how far the wind pushes the hail sideways. Every flight is worked out again.
    public mutating func setSlant(_ newSlant: CGFloat) {
        guard newSlant != slant else { return }
        slant = newSlant
        for index in stones.indices { route(index) }
    }

    /// Replaces the surfaces hail can land on. Only flights that actually change are touched.
    public mutating func setSurfaces(_ newSurfaces: [Surface]) {
        surfaces = newSurfaces
        for index in stones.indices { route(index) }
    }

    /// Sends a new stone down a new lane in place of the one at `index`, which has had its day.
    public mutating func recast(_ index: Int) {
        guard stones.indices.contains(index) else { return }
        stones[index] = makeStone(revision: stones[index].revision + 1)
        route(index, force: true)
    }

    // MARK: - Flights

    private mutating func resizePopulation() {
        let target = targetCount
        if stones.count > target {
            stones.removeLast(stones.count - target)
        }
        while stones.count < target {
            stones.append(makeStone(revision: 0))
            route(stones.count - 1, force: true)
        }
    }

    private mutating func makeStone(revision: Int) -> Hailstone {
        let skid = CGFloat.random(in: configuration.skid, using: &rng)
        return Hailstone(
            lane: .random(in: 0...1, using: &rng),
            start: .zero,
            legs: [],
            comesToRest: false,
            speed: .random(in: configuration.speed, using: &rng),
            diameter: .random(in: configuration.diameter, using: &rng),
            landsOnWindows: Double.random(in: 0..<1, using: &rng) < configuration.windowLandingChance,
            spring: .random(in: configuration.spring, using: &rng),
            skid: Bool.random(using: &rng) ? skid : -skid,
            rest: .random(in: configuration.rest, using: &rng),
            pause: .random(in: configuration.pause, using: &rng),
            revision: revision
        )
    }

    /// Works out the stone's flight from the top of its lane, and notes whether that changed.
    private mutating func route(_ index: Int, force: Bool = false) {
        var stone = stones[index]
        let top = size.height + stone.diameter * 4

        // Slanted hail that lands on screen started further upwind, so the lanes spread that way.
        let reach = abs(slant) * top / configuration.speed.lowerBound
        let lower = -Self.margin - (slant > 0 ? reach : 0)
        let upper = size.width + Self.margin + (slant < 0 ? reach : 0)
        let start = CGPoint(x: lower + (upper - lower) * stone.lane, y: top)

        let flight = Self.flight(
            from: start, slant: slant, speed: stone.speed, spring: stone.spring, skid: stone.skid,
            surfaces: surfaces, size: size, landsOnWindows: stone.landsOnWindows, configuration: configuration
        )
        if force || start != stone.start || flight.legs != stone.legs || flight.comesToRest != stone.comesToRest {
            stone.start = start
            stone.legs = flight.legs
            stone.comesToRest = flight.comesToRest
            if !force { stone.revision += 1 }
            stones[index] = stone
        }
    }

    /// Follows a stone down from `start`, and on through every bounce.
    ///
    /// It falls straight until the first surface in its way. There it springs back up with part
    /// of the speed it came down with, and is knocked a little to one side; each bounce after
    /// that is lower and shorter, until one is too small to see. A bounce can carry a stone over
    /// the end of a window top, and then it falls to whatever is below.
    ///
    /// - Returns: The legs of the flight in order, and whether it ends lying on a surface.
    public static func flight(
        from start: CGPoint,
        slant: CGFloat,
        speed: CGFloat,
        spring: CGFloat,
        skid: CGFloat,
        surfaces: [Surface],
        size: CGSize,
        landsOnWindows: Bool,
        configuration: Configuration = Configuration()
    ) -> (legs: [Hailstone.Leg], comesToRest: Bool) {
        let speed = max(speed, 1)
        let gravity = max(configuration.gravity, 1)
        let landing = RainField.landing(
            from: start, slant: slant, speed: speed, surfaces: surfaces, size: size, landsOnWindows: landsOnWindows
        )
        var legs = [Hailstone.Leg(kind: .descent, end: landing.point, duration: max((start.y - landing.point.y) / speed, 0.01))]
        guard landing.splashes else { return (legs, false) }

        var position = landing.point
        var velocity = CGVector(dx: slant * configuration.windCarry + skid, dy: speed * spring)
        for _ in 0..<max(configuration.maxBounces, 0) {
            guard velocity.dy >= configuration.minimumBounceSpeed else { break }
            let riseTime = velocity.dy / gravity
            let top = CGPoint(
                x: position.x + velocity.dx * riseTime,
                y: position.y + velocity.dy * velocity.dy / (2 * gravity)
            )
            let fall = drop(
                from: top, drift: velocity.dx, gravity: gravity,
                surfaces: surfaces, landsOnWindows: landsOnWindows
            )
            legs.append(Hailstone.Leg(kind: .rise, end: top, duration: riseTime))
            legs.append(Hailstone.Leg(kind: .drop, end: fall.point, duration: fall.duration))
            guard fall.lands else { return (legs, false) }

            // It comes down as fast as the height it fell from makes it, and keeps part of that.
            let impact = gravity * fall.duration
            position = fall.point
            velocity = CGVector(dx: velocity.dx * configuration.roll, dy: impact * configuration.laterSpring)
        }
        return (legs, true)
    }

    /// Where a stone comes down that is at the top of a bounce at `top`, moving sideways at `drift`.
    ///
    /// - Returns: The first exposed surface under its curve, or the point where it leaves the
    ///   bottom of the screen, and how long it takes to get there.
    static func drop(
        from top: CGPoint,
        drift: CGFloat,
        gravity: CGFloat,
        surfaces: [Surface],
        landsOnWindows: Bool
    ) -> (point: CGPoint, duration: CGFloat, lands: Bool) {
        var best: (point: CGPoint, duration: CGFloat)?
        for surface in surfaces where surface.y <= top.y {
            if case .window = surface.owner, !landsOnWindows { continue }
            let time = (2 * (top.y - surface.y) / gravity).squareRoot()
            let x = top.x + drift * time
            guard surface.exposed.contains(where: { $0.contains(x) }) else { continue }
            // The highest surface under the curve is the one it reaches first.
            if best == nil || surface.y > best!.point.y {
                best = (CGPoint(x: x, y: surface.y), time)
            }
        }
        if let best { return (best.point, best.duration, true) }

        let time = (2 * (top.y + below) / gravity).squareRoot()
        return (CGPoint(x: top.x + drift * time, y: -below), time, false)
    }
}
