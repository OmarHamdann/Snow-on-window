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
    /// How well a settled item holds on to a window that moves under it. Lighter and looser than
    /// snow, so it lets go a little sooner.
    public var grip = RestingLoad.Grip(holding: 13000, sliding: 9500, clinging: 10500)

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
    /// A settled item whose spot is hidden behind another window, or off the screen. It is still
    /// lying there, and is not to be drawn.
    public var isCovered = false
    /// The surface it last fell from; it does not settle straight back on it.
    public var ignoredOwner: Surface.Owner?
    /// A shove it was given as it started this fall, in points per second. It dies away quickly.
    public var kick: CGVector = .zero
}

/// Things that drift down and lie where they land for a while: leaves, petals.
///
/// Like `SnowSimulation` this is pure logic in scene coordinates (origin bottom-left, y up), and
/// every falling item's position is an exact function of time. Unlike snow, what lands stays a
/// separate thing: it lies on its surface, rides along when the window moves, slides and is
/// flicked off if the window is jerked, tumbles off if the window is closed, and fades after a while.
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
    /// When set, nothing that settles from now on lies beyond this moment of the simulation's
    /// time: the weather has changed, and what lies about is on its way out.
    public var restDeadline: CGFloat?

    private var freeSlots: [Int]
    private var rng: SeededGenerator
    private var spawnBudget: CGFloat = 0
    /// The window tops that are moving, or were a moment ago, with something lying on them.
    private var carriages: [Surface.Owner: Carriage] = [:]

    /// How one window top is moving, and how what lies on it is holding on.
    private struct Carriage {
        var motion: LedgeMotion
        var load: RestingLoad
    }

    private static let sideMargin: CGFloat = 80
    private static let poolSize = 900
    /// How quickly a shove dies away, per second.
    private static let kickDecay: CGFloat = 2.2
    /// Items slipping along their window top at this speed are all flicked into the air within a second.
    private static let looseSpeed: CGFloat = 1100
    /// The most that slipping flicks into the air, as a share of what is lying there per second.
    private static let maxLooseRate: CGFloat = 2
    /// Flicked off while slipping this fast, an item never comes back down on the same window.
    private static let clearingSpeed: CGFloat = 900
    /// How far a window top has to drop away, beyond what its load can follow, to leave about two
    /// thirds of it in the air.
    private static let liftDistance: CGFloat = 30
    /// How much of its speed an item keeps as it comes away from a window. The air takes the rest at once.
    private static let thrownCarry: CGFloat = 0.5
    private static let maxThrownSpeed: CGFloat = 450
    private static let maxTossSpeed: CGFloat = 260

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
        // A shove fades smoothly to nothing, so the distance it adds up to levels off.
        let shoved = (1 - exp(-Self.kickDecay * age)) / Self.kickDecay
        return CGPoint(
            x: item.origin.x + blown + swayed + item.kick.dx * shoved,
            y: item.origin.y - item.fallSpeed * age + item.kick.dy * shoved
        )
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

    /// Changes the steady wind, and how hard it blows in a squall. Items in the air carry on from
    /// where they are, on a new course.
    public mutating func setWind(_ base: CGFloat, squall: CGFloat? = nil) {
        let squall = max(squall ?? wind.squall, 0)
        guard base != wind.base || squall != wind.squall else { return }
        for slot in items.indices where items[slot].isAlive && items[slot].state == .falling {
            let age = time - items[slot].birthTime
            items[slot].swayPhase += items[slot].swayRate * age
            items[slot].origin = items[slot].position
            items[slot].birthTime = time
            items[slot].generation &+= 1
        }
        wind.base = base
        wind.squall = squall
    }

    /// The steady wind and the squall of the moment together, in points per second.
    private var driftNow: CGFloat {
        wind.base + wind.squallSpeed(at: time)
    }

    /// A squall weaker than this share of its peak leaves what is lying about where it is.
    private static let liftingSquall: CGFloat = 0.35
    /// The share of what lies on a window top that a squall at its peak picks up each second.
    private static let squallLiftRate: CGFloat = 0.45

    /// While a squall blows, it picks up some of what is lying on window tops and carries it off
    /// downwind. What lies on the ground and the Dock is in the lee, and stays.
    private mutating func blow(_ dt: CGFloat) {
        guard wind.squall > 0, restingCount > 0 else { return }
        let gust = wind.squallSpeed(at: time)
        let strength = abs(gust) / wind.squall
        guard strength > Self.liftingSquall else { return }
        let chance = Self.squallLiftRate * (strength - Self.liftingSquall) / (1 - Self.liftingSquall) * dt
        let downwind: CGFloat = gust > 0 ? 1 : -1

        for slot in items.indices where items[slot].isAlive && !items[slot].isCovered {
            guard case .resting(let owner, _) = items[slot].state, case .window = owner,
                  // One on a window that is being moved has other things happening to it.
                  carriages[owner] == nil,
                  CGFloat.random(in: 0..<1, using: &rng) < chance else { continue }
            let kick = CGVector(
                dx: downwind * (abs(gust) * .random(in: 0.5...1.1, using: &rng) + .random(in: 30...90, using: &rng)),
                dy: .random(in: 90...210, using: &rng)
            )
            // It may come down further along the same window, or go over the end of it.
            startFalling(slot, from: owner, kick: kick, mayReturn: true)
        }
    }

    // MARK: - Surfaces

    /// Replaces the surfaces items can settle on.
    ///
    /// What lies on a surface follows from what happened to it. On a window that moved it rides
    /// along, and comes off only if the window was jerked harder than it can hold on (see `carry`).
    /// On an edge that changed length it stays where it is while there is still edge under it. On a
    /// stretch another window now covers it waits, out of sight. Where the surface is gone, it
    /// tumbles down.
    ///
    /// - Parameter velocities: Speed of each moved surface in points per second, scene coordinates.
    public mutating func setSurfaces(_ newSurfaces: [Surface], velocities: [Surface.Owner: CGVector] = [:]) {
        var incoming: [Surface.Owner: Surface] = [:]
        for surface in newSurfaces { incoming[surface.owner] = surface }
        var previous: [Surface.Owner: Surface] = [:]
        for surface in surfaces { previous[surface.owner] = surface }
        var loaded: Set<Surface.Owner> = []

        for slot in items.indices where items[slot].isAlive {
            guard case .resting(let owner, var offset) = items[slot].state else { continue }
            guard let surface = incoming[owner] else {
                drop(slot, from: owner)
                continue
            }
            if let old = previous[owner], abs(surface.width - old.width) > 0.5 {
                // The edge changed length. The item stays where it is on the screen.
                offset -= surface.originX - old.originX
            }
            let x = surface.originX + offset
            guard surface.support.contains(x) else {
                // No edge under it any more.
                drop(slot, from: owner)
                continue
            }
            items[slot].state = .resting(owner: owner, offset: offset)
            items[slot].isCovered = !surface.exposed.contains { $0.contains(x) }
            items[slot].position = CGPoint(x: x, y: surface.y + Self.lift(for: items[slot]))
            loaded.insert(owner)
        }

        for owner in Array(carriages.keys) where incoming[owner] == nil { carriages[owner] = nil }
        for owner in loaded {
            guard case .window = owner, let surface = incoming[owner], let old = previous[owner] else { continue }
            let moved = abs(surface.originX - old.originX) > 0.5 || abs(surface.y - old.y) > 0.5
            let resized = abs(surface.width - old.width) > 0.5
            guard moved || resized else { continue }
            var measured = velocities[owner] ?? .zero
            // An edge that only changed length did not move sideways under what lies on it.
            if resized { measured.dx = 0 }
            var carriage = carriages[owner]
                ?? Carriage(motion: LedgeMotion(at: time), load: RestingLoad(grip: style.grip))
            carriage.motion.read(measured, at: time)
            carriages[owner] = carriage
        }

        surfaces = newSurfaces
    }

    /// A settled item has lost what it was lying on. One that can be seen tumbles down from where
    /// it lay; one that was out of sight behind another window simply goes.
    private mutating func drop(_ slot: Int, from owner: Surface.Owner) {
        if items[slot].isCovered {
            kill(slot)
        } else {
            startFalling(slot, from: owner)
        }
    }

    // MARK: - On a moving window

    /// Carries whatever lies on each window top that is moving, or was a moment ago.
    ///
    /// Friction is what carries it, so a window moved gently keeps everything, however far it
    /// goes. Jerked from under them, the items slide along the edge and those that reach its end
    /// go over; while they slide, some are flicked into the air. A window top that drops away
    /// faster than they can follow leaves them floating, to flutter down after it.
    private mutating func carry(_ dt: CGFloat) {
        guard !carriages.isEmpty else { return }
        for owner in Array(carriages.keys) {
            guard var carriage = carriages[owner] else { continue }
            let step = carriage.load.advance(by: dt, to: time, on: &carriage.motion)
            carriages[owner] = (carriage.motion.isAtRest && carriage.load.isAtRest) ? nil : carriage
            guard !step.isQuiet, let surface = surfaces.first(where: { $0.owner == owner }) else { continue }

            let support = surface.support
            let thrown = Self.thrown(with: carriage.load.velocity)
            let flicked = min(Self.maxLooseRate, step.slipSpeed / Self.looseSpeed) * dt
            let lifted = min(1, step.separation * dt / Self.liftDistance)
            let clearing = min(1, step.slipSpeed / Self.clearingSpeed)

            for slot in items.indices where items[slot].isAlive {
                guard case let .resting(itemOwner, offset) = items[slot].state, itemOwner == owner else { continue }
                let slid = offset + step.slide
                let x = surface.originX + slid

                guard support.contains(x) else {
                    // Slid off the end of the window.
                    if items[slot].isCovered {
                        kill(slot)
                    } else {
                        items[slot].position.x = x
                        startFalling(slot, from: owner, kick: thrown)
                    }
                    continue
                }
                if step.slide != 0 {
                    items[slot].state = .resting(owner: owner, offset: slid)
                    items[slot].position.x = x
                    items[slot].isCovered = !surface.exposed.contains { $0.contains(x) }
                }
                guard !items[slot].isCovered else { continue }

                if lifted > 0, CGFloat.random(in: 0..<1, using: &rng) < lifted {
                    // Left in the air where the window dropped away. It may well come down on it again.
                    startFalling(slot, from: owner, kick: thrown, mayReturn: true)
                } else if flicked > 0, CGFloat.random(in: 0..<1, using: &rng) < flicked {
                    let scatter = max(40, step.slipSpeed * 0.25)
                    let kick = CGVector(
                        dx: thrown.dx + .random(in: -scatter...scatter, using: &rng),
                        dy: max(thrown.dy, 0) + .random(in: 90...220, using: &rng)
                    )
                    // The harder it was slipping, the surer it is to end up clear of the window.
                    let mayReturn = CGFloat.random(in: 0..<1, using: &rng) >= clearing
                    startFalling(slot, from: owner, kick: kick, mayReturn: mayReturn)
                }
            }
        }
    }

    /// The shove an item starts its fall with when it comes away from a window top that was
    /// carrying it at `velocity`.
    private static func thrown(with velocity: CGVector) -> CGVector {
        var kick = CGVector(dx: velocity.dx * thrownCarry, dy: velocity.dy * thrownCarry)
        let speed = hypot(kick.dx, kick.dy)
        if speed > maxThrownSpeed {
            kick.dx *= maxThrownSpeed / speed
            kick.dy *= maxThrownSpeed / speed
        }
        kick.dy = min(kick.dy, maxTossSpeed)
        return kick
    }

    /// Everything lying about is gone within `seconds`: each thing at a moment of its own before
    /// then, and none later than it would have gone anyway. What settles afterwards goes by then too.
    public mutating func hurryRests(within seconds: CGFloat) {
        let window = max(seconds, 0)
        for slot in items.indices where items[slot].isAlive {
            guard case .resting = items[slot].state else { continue }
            let leaves = time + .random(in: 0.08...1, using: &rng) * window
            items[slot].restUntil = min(items[slot].restUntil, leaves)
        }
        restDeadline = time + window
    }

    // MARK: - Stepping

    public mutating func step(deltaTime: CGFloat) {
        let dt = min(max(deltaTime, 0), 1.0 / 20.0)
        guard dt > 0 else { return }
        time += dt
        spawnArrivals(dt)
        carry(dt)
        blow(dt)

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
        let sideShare = Wind.sideEntryShare(drift: driftNow * meanWindFactor, fallSpeed: meanFallSpeed, size: size)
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

        let drift = driftNow
        let sideShare = Wind.sideEntryShare(drift: drift * meanWindFactor, fallSpeed: meanFallSpeed, size: size)
        if !scattered, CGFloat.random(in: 0..<1, using: &rng) < sideShare {
            item.position = CGPoint(
                x: drift > 0 ? -item.size : size.width + item.size,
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
            if let restDeadline { items[slot].restUntil = min(items[slot].restUntil, max(restDeadline, time + 1)) }
            fallingCount -= 1
            restingCount += 1
            return true
        }
        return false
    }

    /// Testing aid: lays `count` items evenly along what can be seen of every window top, to save
    /// waiting for them to land. They lie there far longer than usual.
    public mutating func layDown(count: Int) {
        guard count > 0 else { return }
        for surface in surfaces {
            guard case .window = surface.owner else { continue }
            let visible = surface.exposed.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) }
            guard visible > 0 else { continue }
            for index in 0..<count {
                var along = (CGFloat(index) + 0.5) / CGFloat(count) * visible
                var x = surface.exposed[0].lowerBound
                for stretch in surface.exposed {
                    let length = stretch.upperBound - stretch.lowerBound
                    if along <= length {
                        x = stretch.lowerBound + along
                        break
                    }
                    along -= length
                }
                guard let slot = freeSlots.last else { return }
                spawn(scattered: true)
                items[slot].state = .resting(owner: surface.owner, offset: x - surface.originX)
                items[slot].position = CGPoint(x: x, y: surface.y + Self.lift(for: items[slot]))
                items[slot].restUntil = time + 3600
                fallingCount -= 1
                restingCount += 1
            }
        }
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
    ///
    /// - Parameters:
    ///   - kick: A shove to start it off with, in points per second.
    ///   - mayReturn: Whether it may settle on the same surface again. Otherwise it falls past it.
    private mutating func startFalling(
        _ slot: Int, from owner: Surface.Owner, kick: CGVector = .zero, mayReturn: Bool = false
    ) {
        items[slot].state = .falling
        items[slot].isCovered = false
        items[slot].origin = items[slot].position
        items[slot].birthTime = time
        items[slot].swayPhase = .random(in: 0...(2 * .pi), using: &rng)
        items[slot].ignoredOwner = mayReturn ? nil : owner
        items[slot].kick = kick
        items[slot].generation &+= 1
        restingCount -= 1
        fallingCount += 1
    }

    // MARK: - Sweeping

    /// The pointer brushes through at `point`, moving at `velocity`. Whatever lies or drifts within
    /// `radius` of it is flicked away in the direction it was going, and flutters down again.
    ///
    /// - Returns: How many items were moved.
    @discardableResult
    public mutating func sweep(at point: CGPoint, velocity: CGVector, radius: CGFloat = 34) -> Int {
        let pace = hypot(velocity.dx, velocity.dy)
        guard pace > 1 else { return 0 }
        var moved = 0

        for slot in items.indices where items[slot].isAlive {
            let item = items[slot]
            let away = CGVector(dx: item.position.x - point.x, dy: item.position.y - point.y)
            let distance = hypot(away.dx, away.dy)
            guard distance <= radius, !item.isCovered else { continue }
            // One that has only just been flicked is left to finish its flight.
            if item.state == .falling, time - item.birthTime < 0.35, item.kick != .zero { continue }

            // Mostly the way the pointer was going, partly straight away from it, and always a little up.
            let strength = min(max(pace * 0.55, 110), 520) * CGFloat.random(in: 0.7...1.15, using: &rng)
            let outward = distance > 0.5 ? CGVector(dx: away.dx / distance, dy: away.dy / distance) : .zero
            let kick = CGVector(
                dx: (velocity.dx / pace * 0.75 + outward.dx * 0.45) * strength,
                dy: (velocity.dy / pace * 0.3 + outward.dy * 0.15) * strength
                    // Enough lift to carry it well clear of where it lay before it flutters down.
                    + CGFloat.random(in: 190...340, using: &rng)
            )

            if case .resting = item.state {
                restingCount -= 1
                fallingCount += 1
            }
            items[slot].state = .falling
            items[slot].origin = item.position
            items[slot].birthTime = time
            items[slot].swayPhase = .random(in: 0...(2 * .pi), using: &rng)
            // It may come down on the very edge it was swept from.
            items[slot].ignoredOwner = nil
            items[slot].kick = kick
            items[slot].generation &+= 1
            moved += 1
        }
        return moved
    }
}
