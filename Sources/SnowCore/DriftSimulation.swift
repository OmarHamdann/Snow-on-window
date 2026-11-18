import CoreGraphics
import Foundation

/// What is drifting down: how many, how big, how it moves, and how it settles.
public struct DriftStyle: Equatable, Sendable {
    /// Items in the air per square point of screen.
    public var density: CGFloat
    public var size: ClosedRange<CGFloat>
    public var fallSpeed: ClosedRange<CGFloat>
    /// Side-to-side sway, as a peak speed in points per second.
    public var swayAmplitude: ClosedRange<CGFloat>
    public var swayRate: ClosedRange<CGFloat>
    /// How strongly the wind carries it; 1 moves at the wind's own speed.
    public var windFactor: ClosedRange<CGFloat>
    /// Chance of settling on a window top as it passes one; otherwise it falls in front of the window.
    public var windowLandingChance: Double
    /// Room each settled item takes along an edge, in points. Sets how many can lie on a surface.
    public var restSpacing: CGFloat
    /// How long a settled item lies there before it fades away, in seconds.
    public var restDuration: ClosedRange<CGFloat>
    /// How many different pictures there are to choose from.
    public var variants: Int

    public init(
        density: CGFloat,
        size: ClosedRange<CGFloat>,
        fallSpeed: ClosedRange<CGFloat>,
        swayAmplitude: ClosedRange<CGFloat>,
        swayRate: ClosedRange<CGFloat>,
        windFactor: ClosedRange<CGFloat>,
        windowLandingChance: Double,
        restSpacing: CGFloat,
        restDuration: ClosedRange<CGFloat>,
        variants: Int
    ) {
        self.density = density
        self.size = size
        self.fallSpeed = fallSpeed
        self.swayAmplitude = swayAmplitude
        self.swayRate = swayRate
        self.windFactor = windFactor
        self.windowLandingChance = windowLandingChance
        self.restSpacing = restSpacing
        self.restDuration = restDuration
        self.variants = variants
    }

    /// Autumn leaves: few, large, tumbling widely, lying around for a minute or two.
    public static let leaves = DriftStyle(
        density: 1.0 / 26000, size: 16...26, fallSpeed: 45...85,
        swayAmplitude: 25...60, swayRate: 0.6...1.3, windFactor: 0.9...1.5,
        windowLandingChance: 0.55, restSpacing: 13, restDuration: 60...120, variants: 8
    )

    /// Cherry blossom: many small petals, falling slowly, resting a short while.
    public static let sakura = DriftStyle(
        density: 1.0 / 9000, size: 7...12, fallSpeed: 30...58,
        swayAmplitude: 18...45, swayRate: 0.8...1.8, windFactor: 0.9...1.4,
        windowLandingChance: 0.45, restSpacing: 5, restDuration: 25...50, variants: 3
    )
}

/// One leaf or petal.
public struct DriftItem: Sendable {
    public enum State: Equatable, Sendable {
        case falling
        /// Lying on a surface, `offset` points along it from the surface's left end.
        case resting(owner: Surface.Owner, offset: CGFloat)
    }

    public var isAlive = false
    /// Bumped whenever the item starts a new fall, so a renderer knows to give it a new path.
    public var generation: UInt32 = 0
    public var state: State = .falling
    public var position: CGPoint = .zero
    public var origin: CGPoint = .zero
    public var birthTime: CGFloat = 0
    public var fallSpeed: CGFloat = 0
    public var windFactor: CGFloat = 1
    public var swayPhase: CGFloat = 0
    public var swayRate: CGFloat = 0
    public var swayAmplitude: CGFloat = 0
    public var size: CGFloat = 0
    /// Which picture it uses.
    public var variant = 0
    /// A number from 0 to 1 that is this item's alone; a renderer uses it to vary how it tumbles.
    public var character: CGFloat = 0
    /// The angle it lies at once settled, in radians.
    public var restAngle: CGFloat = 0
    /// When a settled item fades away.
    public var restUntil: CGFloat = 0
    /// The surface it last fell from; it does not settle straight back on it.
    public var ignoredOwner: Surface.Owner?
}

/// Things that drift down and lie where they land for a while: leaves, petals.
///
/// Like `SnowSimulation` this is pure logic in scene coordinates (origin bottom-left, y up), and
/// every falling item's position is an exact function of time. Unlike snow, what lands stays a
/// separate thing: it lies on its surface, rides along if the window is nudged, tumbles off if
/// the window is dragged or closed, and fades after a while.
public struct DriftSimulation {
    public let style: DriftStyle
    public private(set) var size: CGSize
    /// Fixed-size pool. An item keeps its slot for its whole life.
    public private(set) var items: [DriftItem]
    public private(set) var surfaces: [Surface] = []
    public private(set) var time: CGFloat = 0
    public private(set) var fallingCount = 0
    public private(set) var restingCount = 0
    public private(set) var wind = Wind()

    /// Scales how many items are in the air (1 is normal).
    public var intensity: CGFloat = 1
    /// Most items that may be in the air on this screen.
    public var itemLimit = 400

    private var freeSlots: [Int]
    private var rng: SeededGenerator
    private var spawnBudget: CGFloat = 0

    private static let sideMargin: CGFloat = 80
    private static let poolSize = 900

    public init(size: CGSize, style: DriftStyle, seed: UInt64 = UInt64.random(in: 1...UInt64.max)) {
        self.size = size
        self.style = style
        items = Array(repeating: DriftItem(), count: Self.poolSize)
        freeSlots = Array((0..<Self.poolSize).reversed())
        rng = SeededGenerator(seed: seed)
    }

    // MARK: - Queries

    /// How many items should be in the air at the screen's current size.
    public var targetCount: Int {
        let wanted = Int(size.width * size.height * style.density * max(intensity, 0))
        return max(0, min(wanted, itemLimit, Self.poolSize / 2))
    }

    public var liveCount: Int { fallingCount + restingCount }

    private var meanFallSpeed: CGFloat { (style.fallSpeed.lowerBound + style.fallSpeed.upperBound) / 2 }
    private var meanWindFactor: CGFloat { (style.windFactor.lowerBound + style.windFactor.upperBound) / 2 }

    /// Where the item in `slot` is at `time` if it keeps falling.
    public func position(ofSlot slot: Int, at time: CGFloat) -> CGPoint {
        position(of: items[slot], at: time)
    }

    private func position(of item: DriftItem, at time: CGFloat) -> CGPoint {
        let age = max(time - item.birthTime, 0)
        let blown = item.windFactor * (wind.travel(at: time) - wind.travel(at: item.birthTime))
        let swayed = item.swayRate > 0
            ? item.swayAmplitude / item.swayRate * (cos(item.swayPhase) - cos(item.swayPhase + item.swayRate * age))
            : 0
        return CGPoint(x: item.origin.x + blown + swayed, y: item.origin.y - item.fallSpeed * age)
    }

    /// Where a falling item will be from now on, sampled every `interval` seconds until it leaves
    /// the screen, assuming nothing stops it. Empty for an item that is not falling.
    public func futurePath(ofSlot slot: Int, interval: CGFloat, maxSamples: Int = 600) -> [CGPoint] {
        let item = items[slot]
        guard item.isAlive, item.state == .falling, interval > 0 else { return [] }
        var path: [CGPoint] = []
        for index in 0..<maxSamples {
            let point = position(of: item, at: time + CGFloat(index) * interval)
            path.append(point)
            if point.y < -item.size || point.x < -Self.sideMargin || point.x > size.width + Self.sideMargin { break }
        }
        return path
    }

    // MARK: - Lifecycle

    public mutating func resize(to newSize: CGSize) {
        size = newSize
    }

    public mutating func reset() {
        for index in items.indices { items[index].isAlive = false }
        freeSlots = Array((0..<items.count).reversed())
        fallingCount = 0
        restingCount = 0
        spawnBudget = 0
    }

    /// Fills the air at once, so the effect does not start from an empty sky.
    public mutating func prewarm() {
        let wanted = targetCount * 7 / 10
        while fallingCount < wanted, !freeSlots.isEmpty { spawn(scattered: true) }
    }

    /// Changes the steady wind. Items in the air carry on from where they are, on a new course.
    public mutating func setWind(_ base: CGFloat) {
        guard base != wind.base else { return }
        for slot in items.indices where items[slot].isAlive && items[slot].state == .falling {
            let age = time - items[slot].birthTime
            items[slot].swayPhase += items[slot].swayRate * age
            items[slot].origin = items[slot].position
            items[slot].birthTime = time
            items[slot].generation &+= 1
        }
        wind.base = base
    }

    // MARK: - Surfaces

    /// Replaces the surfaces items can settle on. Items lying on a surface that is gone, or on a
    /// stretch now covered, start falling again; on a surface that moved, some are shaken off
    /// (more the faster it moved) and the rest ride along.
    public mutating func setSurfaces(_ newSurfaces: [Surface], velocities: [Surface.Owner: CGVector] = [:]) {
        var incoming: [Surface.Owner: Surface] = [:]
        for surface in newSurfaces { incoming[surface.owner] = surface }
        var previous: [Surface.Owner: Surface] = [:]
        for surface in surfaces { previous[surface.owner] = surface }

        for slot in items.indices where items[slot].isAlive {
            guard case let .resting(owner, offset) = items[slot].state else { continue }
            guard let surface = incoming[owner] else {
                startFalling(slot, from: owner)
                continue
            }

            let x = surface.originX + offset
            let stillExposed = surface.exposed.contains { $0.contains(x) }
            var shaken = false
            if let old = previous[owner],
               abs(surface.originX - old.originX) > 0.5 || abs(surface.y - old.y) > 0.5 {
                let velocity = velocities[owner] ?? .zero
                let chance = min(1, 0.3 + hypot(velocity.dx, velocity.dy) / 900)
                shaken = CGFloat.random(in: 0..<1, using: &rng) < chance
            }

            if !stillExposed || shaken {
                startFalling(slot, from: owner)
            } else {
                items[slot].position = CGPoint(x: x, y: surface.y + Self.lift(for: items[slot]))
            }
        }

        surfaces = newSurfaces
    }

    // MARK: - Stepping

    public mutating func step(deltaTime: CGFloat) {
        let dt = min(max(deltaTime, 0), 1.0 / 20.0)
        guard dt > 0 else { return }
        time += dt
        spawnArrivals(dt)

        for slot in items.indices where items[slot].isAlive {
            switch items[slot].state {
            case .resting:
                if time >= items[slot].restUntil { kill(slot) }
            case .falling:
                let previousY = items[slot].position.y
                let position = position(of: items[slot], at: time)
                items[slot].position = position

                if position.y < previousY, settle(slot, previousY: previousY) { continue }
                if position.y < -items[slot].size
                    || position.x < -Self.sideMargin
                    || position.x > size.width + Self.sideMargin {
                    kill(slot)
                }
            }
        }
    }

    // MARK: - Arrivals

    private mutating func spawnArrivals(_ dt: CGFloat) {
        let target = targetCount
        guard target > 0, size.height > 0 else { return }
        let sideShare = Wind.sideEntryShare(drift: wind.base * meanWindFactor, fallSpeed: meanFallSpeed, size: size)
        spawnBudget += CGFloat(target) / (size.height / meanFallSpeed) * (1.25 + 1.5 * sideShare) * dt
        spawnBudget = min(spawnBudget, 20)
        while spawnBudget >= 1 {
            spawnBudget -= 1
            if fallingCount < target { spawn(scattered: false) }
        }
    }

    private mutating func spawn(scattered: Bool) {
        guard let slot = freeSlots.popLast() else { return }

        var item = DriftItem()
        item.isAlive = true
        item.generation = items[slot].generation &+ 1
        item.state = .falling
        item.size = .random(in: style.size, using: &rng)
        item.fallSpeed = .random(in: style.fallSpeed, using: &rng)
        item.windFactor = .random(in: style.windFactor, using: &rng)
        item.swayPhase = .random(in: 0...(2 * .pi), using: &rng)
        item.swayRate = .random(in: style.swayRate, using: &rng)
        item.swayAmplitude = .random(in: style.swayAmplitude, using: &rng)
        item.variant = Int.random(in: 0..<max(style.variants, 1), using: &rng)
        item.character = .random(in: 0...1, using: &rng)
        item.restAngle = .random(in: -0.5...0.5, using: &rng)

        let sideShare = Wind.sideEntryShare(drift: wind.base * meanWindFactor, fallSpeed: meanFallSpeed, size: size)
        if !scattered, CGFloat.random(in: 0..<1, using: &rng) < sideShare {
            item.position = CGPoint(
                x: wind.base > 0 ? -item.size : size.width + item.size,
                y: .random(in: 0...max(size.height, 1), using: &rng)
            )
        } else {
            item.position = CGPoint(
                x: .random(in: -Self.sideMargin...(size.width + Self.sideMargin), using: &rng),
                y: scattered ? .random(in: 0...max(size.height, 1), using: &rng) : size.height + item.size
            )
        }
        item.origin = item.position
        item.birthTime = time

        items[slot] = item
        fallingCount += 1
    }

    private mutating func kill(_ slot: Int) {
        if items[slot].state == .falling {
            fallingCount -= 1
        } else {
            restingCount -= 1
        }
        items[slot].isAlive = false
        freeSlots.append(slot)
    }

    // MARK: - Settling

    /// How far above the edge a settled item's centre sits, so it looks laid on the edge, not sunk into it.
    private static func lift(for item: DriftItem) -> CGFloat {
        item.size * 0.18
    }

    /// Lays the item down on a surface it crossed this step, if it lands on one.
    private mutating func settle(_ slot: Int, previousY: CGFloat) -> Bool {
        let item = items[slot]
        let x = item.position.x
        let y = item.position.y

        // Highest first: the one it reaches first.
        let crossed = surfaces
            .filter { previousY >= $0.y && y <= $0.y }
            .sorted { $0.y > $1.y }

        for surface in crossed {
            if let ignored = item.ignoredOwner, ignored == surface.owner { continue }
            guard let stretch = surface.exposed.first(where: { $0.contains(x) }) else { continue }
            if case .window = surface.owner,
               Double.random(in: 0..<1, using: &rng) >= style.windowLandingChance {
                continue // Falls in front of this window.
            }

            makeRoom(on: surface.owner, stretch: stretch)
            items[slot].state = .resting(owner: surface.owner, offset: x - surface.originX)
            items[slot].position = CGPoint(x: x, y: surface.y + Self.lift(for: item))
            items[slot].restUntil = time + .random(in: style.restDuration, using: &rng)
            fallingCount -= 1
            restingCount += 1
            return true
        }
        return false
    }

    /// A surface holds only so many items. When it is full, the one that has lain longest goes.
    private mutating func makeRoom(on owner: Surface.Owner, stretch: ClosedRange<CGFloat>) {
        guard let surface = surfaces.first(where: { $0.owner == owner }) else { return }
        let width = surface.exposed.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) }
        let capacity = max(1, Int(width / max(style.restSpacing, 1)))

        var count = 0
        var oldest: (slot: Int, until: CGFloat)?
        for slot in items.indices where items[slot].isAlive {
            guard case let .resting(itemOwner, _) = items[slot].state, itemOwner == owner else { continue }
            count += 1
            if oldest == nil || items[slot].restUntil < oldest!.until {
                oldest = (slot, items[slot].restUntil)
            }
        }
        if count >= capacity, let oldest { kill(oldest.slot) }
    }

    /// Sends a settled item tumbling again from where it lies.
    private mutating func startFalling(_ slot: Int, from owner: Surface.Owner) {
        items[slot].state = .falling
        items[slot].origin = items[slot].position
        items[slot].birthTime = time
        items[slot].swayPhase = .random(in: 0...(2 * .pi), using: &rng)
        items[slot].ignoredOwner = owner
        items[slot].generation &+= 1
        restingCount -= 1
        fallingCount += 1
    }
}
