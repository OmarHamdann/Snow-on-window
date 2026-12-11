import CoreGraphics
import Foundation

/// One raindrop's lane: where it comes in, how fast it falls, and where it ends.
///
/// A drop falls the same straight line over and over. That is what lets the system animate rain
/// with no work from the app: the lane only has to be worked out again when a window moves.
public struct RainDrop: Equatable, Sendable {
    /// Where across the top the drop enters, from 0 (far upwind) to 1 (far downwind).
    public var lane: CGFloat
    /// The top of the lane.
    public var start: CGPoint
    /// Where the lane ends: on a surface, or where it leaves the screen.
    public var end: CGPoint
    /// Whether it ends on a surface, and so makes a splash.
    public var splashes: Bool
    /// The edge it ends on, if it ends on one: that is where its water goes.
    public var landsOn: Surface.Owner?
    /// Downward speed in points per second.
    public var speed: CGFloat
    public var length: CGFloat
    /// Half of all drops land on window tops; the rest fall in front of windows to the ground.
    public var landsOnWindows: Bool
    /// Seconds to wait after landing before falling again, so drops do not march in step.
    public var pause: CGFloat
    /// Where in its cycle the drop starts, from 0 to 1.
    public var phase: CGFloat
    /// Changes whenever the lane changes, so a renderer knows to restart the drop.
    public var revision: Int

    /// Seconds from the top of the lane to its end.
    public var fallDuration: CGFloat {
        max((start.y - end.y) / max(speed, 1), 0.01)
    }
}

/// Rain for one screen: a fixed set of lanes, each ending on the first surface in its way.
///
/// Pure logic in scene coordinates (origin bottom-left, y up).
public struct RainField {
    public struct Configuration: Equatable, Sendable {
        /// Drops per square point of screen.
        public var density: CGFloat = 1.0 / 4000
        public var speed: ClosedRange<CGFloat> = 780...1080
        public var length: ClosedRange<CGFloat> = 12...22
        public var windowLandingChance: Double = 0.5
        public var pause: ClosedRange<CGFloat> = 0...0.45

        public init() {}
    }

    public let configuration: Configuration
    public private(set) var size: CGSize
    public private(set) var drops: [RainDrop] = []
    public private(set) var surfaces: [Surface] = []
    /// Sideways speed the wind gives every drop, in points per second.
    public private(set) var slant: CGFloat = 0

    /// Scales how many drops there are (1 is normal).
    public var intensity: CGFloat = 1 { didSet { resizePopulation() } }
    /// Most drops this screen may have.
    public var dropLimit = 500 { didSet { resizePopulation() } }

    private var rng: SeededGenerator
    private static let margin: CGFloat = 24

    public init(size: CGSize, configuration: Configuration = Configuration(), seed: UInt64 = UInt64.random(in: 1...UInt64.max)) {
        self.size = size
        self.configuration = configuration
        rng = SeededGenerator(seed: seed)
        resizePopulation()
    }

    public var targetCount: Int {
        let wanted = Int(size.width * size.height * configuration.density * max(intensity, 0))
        return max(0, min(wanted, dropLimit))
    }

    public mutating func resize(to newSize: CGSize) {
        size = newSize
        resizePopulation()
        for index in drops.indices { route(index) }
    }

    /// Changes how far the wind pushes the rain sideways. Every lane is laid out again.
    public mutating func setSlant(_ newSlant: CGFloat) {
        guard newSlant != slant else { return }
        slant = newSlant
        for index in drops.indices { route(index) }
    }

    /// Replaces the surfaces rain can land on. Only lanes whose end actually changes are touched.
    public mutating func setSurfaces(_ newSurfaces: [Surface]) {
        surfaces = newSurfaces
        for index in drops.indices { route(index) }
    }

    /// Gives `count` drops a new lane, so the rain never settles into a fixed pattern.
    public mutating func reseed(_ count: Int) {
        guard !drops.isEmpty else { return }
        for _ in 0..<max(count, 0) {
            let index = Int.random(in: drops.indices, using: &rng)
            drops[index] = makeDrop(revision: drops[index].revision + 1)
            route(index, force: true)
        }
    }

    // MARK: - Lanes

    private mutating func resizePopulation() {
        let target = targetCount
        if drops.count > target {
            drops.removeLast(drops.count - target)
        }
        while drops.count < target {
            drops.append(makeDrop(revision: 0))
            route(drops.count - 1, force: true)
        }
    }

    private mutating func makeDrop(revision: Int) -> RainDrop {
        RainDrop(
            lane: .random(in: 0...1, using: &rng),
            start: .zero,
            end: .zero,
            splashes: false,
            landsOn: nil,
            speed: .random(in: configuration.speed, using: &rng),
            length: .random(in: configuration.length, using: &rng),
            landsOnWindows: Double.random(in: 0..<1, using: &rng) < configuration.windowLandingChance,
            pause: .random(in: configuration.pause, using: &rng),
            phase: .random(in: 0..<1, using: &rng),
            revision: revision
        )
    }

    /// Works out where the drop's lane starts and ends, and notes whether that changed.
    private mutating func route(_ index: Int, force: Bool = false) {
        var drop = drops[index]
        let top = size.height + drop.length

        // Slanted rain that lands on screen started further upwind, so the lanes spread that way.
        let reach = abs(slant) * top / configuration.speed.lowerBound
        let lower = -Self.margin - (slant > 0 ? reach : 0)
        let upper = size.width + Self.margin + (slant < 0 ? reach : 0)
        let start = CGPoint(x: lower + (upper - lower) * drop.lane, y: top)

        let landing = Self.landingEdge(
            from: start, slant: slant, speed: drop.speed,
            surfaces: surfaces, size: size, landsOnWindows: drop.landsOnWindows
        )
        let splashes = landing.owner != nil
        if force || landing.point != drop.end || start != drop.start || splashes != drop.splashes {
            drop.start = start
            drop.end = landing.point
            drop.splashes = splashes
            drop.landsOn = landing.owner
            if !force { drop.revision += 1 }
            drops[index] = drop
        } else if drop.landsOn != landing.owner {
            // The same spot, on a different edge: nothing to draw again, but its water goes elsewhere.
            drops[index].landsOn = landing.owner
        }
    }

    /// Follows a straight lane down from `start` and finds where it ends.
    ///
    /// - Returns: The first exposed surface in the lane's way, or the point where it leaves the screen.
    public static func landing(
        from start: CGPoint,
        slant: CGFloat,
        speed: CGFloat,
        surfaces: [Surface],
        size: CGSize,
        landsOnWindows: Bool
    ) -> (point: CGPoint, splashes: Bool) {
        let landing = landingEdge(
            from: start, slant: slant, speed: speed, surfaces: surfaces, size: size, landsOnWindows: landsOnWindows
        )
        return (landing.point, landing.owner != nil)
    }

    /// As `landing`, and says which edge the lane ends on: nil where it leaves the screen.
    public static func landingEdge(
        from start: CGPoint,
        slant: CGFloat,
        speed: CGFloat,
        surfaces: [Surface],
        size: CGSize,
        landsOnWindows: Bool
    ) -> (point: CGPoint, owner: Surface.Owner?) {
        let drift = slant / max(speed, 1) // Sideways travel per point fallen.

        var best: (point: CGPoint, owner: Surface.Owner)?
        for surface in surfaces where surface.y < start.y {
            if case .window = surface.owner, !landsOnWindows { continue }
            let x = start.x + drift * (start.y - surface.y)
            guard surface.exposed.contains(where: { $0.contains(x) }) else { continue }
            if best == nil || surface.y > best!.point.y {
                best = (CGPoint(x: x, y: surface.y), surface.owner)
            }
        }
        if let best { return (best.point, best.owner) }

        // Nothing in the way: carry on until it is below the screen.
        let bottom: CGFloat = -30
        return (CGPoint(x: start.x + drift * (start.y - bottom), y: bottom), nil)
    }
}
