import CoreGraphics
import Foundation

/// One falling piece of snow.
public struct SnowParticle: Sendable {
    public enum Kind: UInt8, Sendable {
        /// A drifting snowflake.
        case flake
        /// A lump that fell off a pile; falls under gravity.
        case clump
        /// A thrown snowball: flies an arc to where it was aimed, then bursts.
        case snowball
    }

    public var isAlive = false
    /// Bumped each time the slot is reused, so a renderer can tell a new particle from the old one.
    public var generation: UInt32 = 0
    public var kind: Kind = .flake
    /// Where the particle is now. Always equal to `SnowSimulation.position(of:at:)` for the current time.
    public var position: CGPoint = .zero
    /// Where and when the particle started. Its whole path follows from these and the fields below.
    public var origin: CGPoint = .zero
    public var birthTime: CGFloat = 0
    /// For a clump, the velocity it started with.
    public var velocity: CGVector = .zero
    public var diameter: CGFloat = 0
    public var opacity: CGFloat = 1
    /// Amount of snow carried, in square points; added to a pile on landing.
    public var area: CGFloat = 0
    public var fallSpeed: CGFloat = 0
    public var windFactor: CGFloat = 1
    /// Where in its side-to-side sway the flake started.
    public var swayPhase: CGFloat = 0
    public var swayRate: CGFloat = 0
    public var swayAmplitude: CGFloat = 0
    /// The surface this particle fell from; it never lands back on it.
    public var ignoredOwner: Surface.Owner?
    /// For a snowball, how long it flies before it bursts.
    public var lifetime: CGFloat = 0
    /// For a snowball, how hard it is pulled down; chosen per throw so every arc peaks above its target.
    public var gravity: CGFloat = 0
}

/// Snowfall for one screen: flakes, the piles they build, and the clumps that fall when a pile is disturbed.
///
/// Pure value-type logic with no rendering. Works in scene coordinates: origin
/// at the bottom-left of the screen, y up, units in points. Surfaces passed in
/// must be in the same space (see `Surface.inScene(of:)`).
public struct SnowSimulation {
    public struct Configuration: Sendable {
        /// Size of the particle pool, flakes and clumps together.
        public var maxParticles = 1500
        /// Flakes in the air per square point of screen.
        public var flakeDensity: CGFloat = 1.0 / 3200
        /// Scales the number of flakes (1 is normal). Halved to save power.
        public var intensity: CGFloat = 1
        /// Most flakes this screen may hold, however large it is.
        public var flakeLimit = 700
        /// Chance that a flake settles on a window top as it passes one; otherwise it falls in front of
        /// that window. Rolled for each window, so windows lower down the screen still get their share.
        public var windowLandingChance: Double = 0.35
        /// Snow each flake adds to a pile, in square points.
        public var flakeArea: CGFloat = 16
        /// Scales snow landing on the ground, which catches far more flakes than any window.
        public var groundAreaFactor: CGFloat = 0.45
        public var gravity: CGFloat = 900
        public var clumpDrag: CGFloat = 1.5
        /// Steady sideways drift in points per second; gusts are layered on top. Negative blows left.
        /// Change it on a running simulation with `setWind(_:)`, not directly.
        public var baseWind: CGFloat = 8
        public var windowPile = SnowPile.Configuration(maxHeight: 28)
        public var groundPile = SnowPile.Configuration(maxHeight: 22, edgeHeight: .infinity)
        public var dockPile = SnowPile.Configuration(maxHeight: 20)
        /// Seconds the shortest snowball throw spends in the air; longer throws take a little longer.
        public var snowballFlightTime: CGFloat = 0.45
        /// Points per second the snowplough drives along the Dock.
        public var ploughSpeed: CGFloat = 110
        /// Typical size of a falling clump, in square points.
        public var clumpArea: CGFloat = 14
        /// Upper bound on clumps from one disturbance; clumps get bigger instead of more numerous.
        public var maxClumpsPerShed = 350
        /// Share of a pile that drops when its window moves, however slowly.
        public var shedBaseFraction: CGFloat = 0.3
        /// Window speed (points per second) at which the whole pile comes off at once.
        public var shedFullSpeed: CGFloat = 900
        /// How much of the window's velocity the falling snow keeps.
        public var shedVelocityCarry: CGFloat = 0.35
        public var maxShedSpeed: CGFloat = 1400

        public init() {}
    }

    public struct PileState {
        public internal(set) var surface: Surface
        public internal(set) var pile: SnowPile
        /// Changes whenever the pile's shape or visible stretches change.
        public internal(set) var revision = 0
        /// Changes only when the pile was disturbed: its surface moved, was covered, or snow was knocked off.
        /// A renderer can redraw at once for these and take its time over slow growth.
        public internal(set) var disturbance = 0
        var exposedColumns: [Range<Int>] = []
        var needsRelax = false
        var spillCarry: [Int: CGFloat] = [:]
    }

    /// Tunable while running, except `maxParticles`, which sizes the pool once at creation.
    public var configuration: Configuration {
        didSet { updateLandingBands() }
    }
    public private(set) var size: CGSize
    /// Fixed-size pool. A particle keeps its slot for its whole life.
    public private(set) var particles: [SnowParticle]
    public private(set) var surfaces: [Surface] = []
    public private(set) var piles: [Surface.Owner: PileState] = [:]
    public private(set) var liveCount = 0
    public private(set) var flakeCount = 0
    /// The snowplough, while one is out.
    public private(set) var plough: Plough?

    private var freeSlots: [Int]
    private var impacts: [CGPoint] = []
    private var ploughRuns = 0
    private var ploughClearedTo: CGFloat = 0
    /// For each surface, the range of heights in which something could land on it: from the edge up to
    /// the tallest its pile can be. Lets the per-particle loop rule out almost every particle at a glance.
    private var landingBands: [ClosedRange<CGFloat>] = []
    private var rng: SeededGenerator
    /// Seconds of snowfall simulated so far. A renderer lines its own clock up with this.
    public private(set) var time: CGFloat = 0
    private var spawnBudget: CGFloat = 0
    private var pileTimer: CGFloat = 0

    private static let sideMargin: CGFloat = 80
    /// Typical flake fall speed, used to estimate how long a flake stays in the air.
    private static let meanFallSpeed: CGFloat = 61
    private static let pileInterval: CGFloat = 1.0 / 30.0

    public init(
        size: CGSize,
        configuration: Configuration = Configuration(),
        seed: UInt64 = UInt64.random(in: 1...UInt64.max)
    ) {
        self.size = size
        self.configuration = configuration
        particles = Array(repeating: SnowParticle(), count: configuration.maxParticles)
        freeSlots = Array((0..<configuration.maxParticles).reversed())
        rng = SeededGenerator(seed: seed)
    }

    // MARK: - Queries

    /// How many flakes the screen should hold at its current size.
    public var targetFlakeCount: Int {
        let wanted = Int(size.width * size.height * configuration.flakeDensity * max(configuration.intensity, 0))
        return max(0, min(wanted, configuration.flakeLimit, configuration.maxParticles * 3 / 5))
    }

    public var totalPileArea: CGFloat {
        piles.values.reduce(0) { $0 + $1.pile.totalArea }
    }

    // MARK: - Lifecycle

    public mutating func resize(to newSize: CGSize) {
        size = newSize
    }

    /// Removes every particle and pile.
    public mutating func reset() {
        for index in particles.indices { particles[index].isAlive = false }
        freeSlots = Array((0..<particles.count).reversed())
        liveCount = 0
        flakeCount = 0
        piles.removeAll()
        spawnBudget = 0
        plough = nil
        impacts.removeAll()
    }

    /// Fills the air with flakes at random heights so the screen is not empty when the effect starts.
    public mutating func prewarm() {
        let wanted = targetFlakeCount * 7 / 10
        while flakeCount < wanted, !freeSlots.isEmpty {
            spawnFlake(scattered: true)
        }
    }

    // MARK: - Surfaces

    /// Replaces the surfaces snow can land on.
    ///
    /// Piles react to what happened to their surface: a surface that is gone
    /// drops all its snow, one that moved drops a share that grows with speed,
    /// and stretches newly covered by another window drop theirs.
    ///
    /// - Parameter velocities: Speed of each moved surface in points per second, scene coordinates.
    public mutating func setSurfaces(_ newSurfaces: [Surface], velocities: [Surface.Owner: CGVector] = [:]) {
        var incoming: [Surface.Owner: Surface] = [:]
        for surface in newSurfaces { incoming[surface.owner] = surface }

        for owner in Array(piles.keys) {
            guard var state = piles.removeValue(forKey: owner) else { continue }

            guard let surface = incoming[owner] else {
                shed(&state, owner: owner, fraction: 1, columns: nil, velocity: .zero)
                continue
            }

            let previous = state.surface
            let moved = abs(surface.originX - previous.originX) > 0.5 || abs(surface.y - previous.y) > 0.5
            let resized = abs(surface.width - previous.width) > 0.5

            if moved || resized {
                let velocity = velocities[owner] ?? .zero
                let speed = hypot(velocity.dx, velocity.dy)
                let fraction = resized
                    ? 1
                    : min(1, configuration.shedBaseFraction + speed / configuration.shedFullSpeed)
                // Clumps start where the pile was; what is left rides along with the window.
                shed(&state, owner: owner, fraction: fraction, columns: nil, velocity: velocity)
                if resized {
                    state.pile = SnowPile(width: surface.width, configuration: state.pile.configuration, seed: rng.next())
                    state.spillCarry.removeAll()
                }
            }

            state.surface = surface
            state.exposedColumns = Self.exposedColumns(of: surface, in: state.pile)
            let hidden = Self.complement(of: state.exposedColumns, count: state.pile.columnCount)
            shed(&state, owner: owner, fraction: 1, columns: hidden, velocity: .zero)
            state.needsRelax = true
            state.revision += 1
            if moved || resized || surface.exposed != previous.exposed {
                state.disturbance += 1
            }
            piles[owner] = state
        }

        surfaces = newSurfaces
        updateLandingBands()
    }

    private mutating func updateLandingBands() {
        landingBands = surfaces.map { surface in
            surface.y...(surface.y + pileConfiguration(for: surface.owner).maxHeight)
        }
    }

    private func pileConfiguration(for owner: Surface.Owner) -> SnowPile.Configuration {
        switch owner {
        case .ground: return configuration.groundPile
        case .dock: return configuration.dockPile
        case .window: return configuration.windowPile
        }
    }

    /// The ground and the Dock catch everything that reaches them; window tops let some snow fall past.
    private static func catchesEverything(_ owner: Surface.Owner) -> Bool {
        owner == .ground || owner == .dock
    }

    // MARK: - Stepping

    /// Advances the simulation by `deltaTime` seconds.
    public mutating func step(deltaTime: CGFloat) {
        let dt = min(max(deltaTime, 0), 1.0 / 20.0)
        guard dt > 0 else { return }
        time += dt

        spawnFlakes(dt)

        let now = time
        let motion = Motion(configuration: configuration)
        let windTravelNow = motion.windTravel(at: now)
        let leftLimit = -Self.sideMargin
        let rightLimit = size.width + Self.sideMargin
        let bands = landingBands

        // This loop runs for every particle on every frame, so it only moves them, in place.
        // The few that might have landed or have left the screen are noted and dealt with afterwards.
        var needsAttention: [(slot: Int, previousY: CGFloat, mayLand: Bool, isGone: Bool)] = []
        var bursting: [Int] = []

        particles.withUnsafeMutableBufferPointer { buffer in
            for slot in buffer.indices where buffer[slot].isAlive {
                let previousY = buffer[slot].position.y
                let position = motion.position(of: buffer[slot], at: now, windTravel: windTravelNow)
                buffer[slot].position = position

                let x = position.x
                let y = position.y

                if buffer[slot].kind == .snowball {
                    // Snowballs fly over everything and end only where they were aimed.
                    if now - buffer[slot].birthTime >= buffer[slot].lifetime { bursting.append(slot) }
                    continue
                }

                var mayLand = false
                if y < previousY {
                    for band in bands where previousY >= band.lowerBound && y <= band.upperBound {
                        mayLand = true
                        break
                    }
                }
                let isGone = y < -buffer[slot].diameter || x < leftLimit || x > rightLimit
                if mayLand || isGone {
                    needsAttention.append((slot, previousY, mayLand, isGone))
                }
            }
        }

        for item in needsAttention {
            // Landing is checked before leaving the screen: a fast clump can cross the ground line
            // and the bottom edge in the same step, and it should settle rather than vanish.
            if item.mayLand, land(particles[item.slot], previousY: item.previousY) {
                kill(item.slot)
            } else if item.isGone {
                kill(item.slot)
            }
        }
        for slot in bursting { burst(slot) }
        advancePlough()

        pileTimer += dt
        if pileTimer >= Self.pileInterval {
            pileTimer = 0
            relaxPiles()
        }
    }

    // MARK: - Snowballs

    /// Throws a snowball that lands on `target` and bursts into loose snow there.
    public mutating func throwSnowball(to target: CGPoint) {
        guard let slot = freeSlots.popLast() else { return }
        // Thrown from below the screen, a little to one side, as if by whoever is sitting in front of it.
        let start = CGPoint(x: target.x + .random(in: -220...220, using: &rng), y: -24)
        let rise = max(target.y - start.y, 1)
        let flight = configuration.snowballFlightTime + rise / 2500
        // The arc tops out a little above the target and drops onto it. Rising `rise + over` and then
        // falling `over` takes exactly `flight` seconds under this pull.
        let over = 26 + rise * 0.07
        let pull = pow(((2 * (rise + over)).squareRoot() + (2 * over).squareRoot()) / flight, 2)

        var particle = SnowParticle()
        particle.isAlive = true
        particle.generation = particles[slot].generation &+ 1
        particle.kind = .snowball
        particle.position = start
        particle.origin = start
        particle.birthTime = time
        particle.lifetime = flight
        particle.gravity = pull
        particle.velocity = CGVector(
            dx: (target.x - start.x) / flight,
            dy: (2 * pull * (rise + over)).squareRoot()
        )
        particle.diameter = 13
        particle.opacity = 1
        particle.area = configuration.flakeArea * 14
        particles[slot] = particle
        liveCount += 1
    }

    /// Where snowballs have burst since this was last asked, so a renderer can leave a mark.
    public mutating func drainImpacts() -> [CGPoint] {
        defer { impacts.removeAll() }
        return impacts
    }

    private mutating func burst(_ slot: Int) {
        let snowball = particles[slot]
        let center = Motion(configuration: configuration)
            .position(of: snowball, at: snowball.birthTime + snowball.lifetime)
        kill(slot)
        impacts.append(center)

        // Loose snow flies outward and mostly upward, then falls and settles like any other.
        let pieces = 12
        for _ in 0..<pieces {
            let angle = CGFloat.random(in: 0.15...(CGFloat.pi - 0.15), using: &rng)
            let speed = CGFloat.random(in: 70...260, using: &rng)
            spawnClump(
                at: CGPoint(x: center.x + .random(in: -4...4, using: &rng), y: center.y + .random(in: -4...4, using: &rng)),
                velocity: CGVector(dx: cos(angle) * speed, dy: sin(angle) * speed),
                area: snowball.area / CGFloat(pieces),
                ignoring: nil
            )
        }
    }

    // MARK: - Snowplough

    /// A snowplough on its way along a surface, clearing the snow as it goes.
    public struct Plough: Equatable, Sendable {
        /// Changes with each new run, so a renderer can tell one from the next.
        public var id: Int
        public var owner: Surface.Owner
        public var startTime: CGFloat
        /// Where the blade starts and where it stops, in scene coordinates.
        public var fromX: CGFloat
        public var toX: CGFloat
        public var speed: CGFloat

        public var duration: CGFloat { abs(toX - fromX) / max(speed, 1) }

        /// Where the blade is at `time`.
        public func x(at time: CGFloat) -> CGFloat {
            let progress = min(max((time - startTime) / max(duration, 0.001), 0), 1)
            return fromX + (toX - fromX) * progress
        }
    }

    /// How full a surface's pile is, from 0 (bare) to 1 (as deep as it gets).
    public func fullness(of owner: Surface.Owner) -> CGFloat {
        guard let state = piles[owner] else { return 0 }
        let columns = state.exposedColumns.reduce(0) { $0 + $1.count }
        guard columns > 0 else { return 0 }
        let width = state.pile.configuration.columnWidth
        return state.pile.area(in: state.exposedColumns) / (CGFloat(columns) * width * state.pile.configuration.maxHeight)
    }

    /// Sends the snowplough along a surface, end to end. Does nothing if one is already out, or the surface is not there.
    @discardableResult
    public mutating func sendPlough(on owner: Surface.Owner = .dock) -> Bool {
        guard plough == nil, let surface = surfaces.first(where: { $0.owner == owner }),
              let first = surface.exposed.first, let last = surface.exposed.last else { return false }
        // It drives on from beyond one end and off beyond the other, either way round.
        let overrun: CGFloat = 46
        let leftToRight = Bool.random(using: &rng)
        let left = first.lowerBound - overrun
        let right = last.upperBound + overrun
        ploughRuns += 1
        plough = Plough(
            id: ploughRuns, owner: owner, startTime: time,
            fromX: leftToRight ? left : right, toX: leftToRight ? right : left,
            speed: configuration.ploughSpeed
        )
        ploughClearedTo = plough!.fromX
        return true
    }

    /// The columns of a pile the snowplough has already cleared on its current run, if it is on that pile.
    private func ploughedColumns(of owner: Surface.Owner, in state: PileState) -> Range<Int>? {
        guard let plough, plough.owner == owner else { return nil }
        let width = state.pile.configuration.columnWidth
        let count = state.pile.columnCount
        let lower = min(plough.fromX, ploughClearedTo) - state.surface.originX
        let upper = max(plough.fromX, ploughClearedTo) - state.surface.originX
        let first = min(max(Int((lower / width).rounded(.down)), 0), count)
        let last = min(max(Int((upper / width).rounded(.up)), first), count)
        return first..<last
    }

    /// `ranges` with `cut` taken out of them.
    static func removing(_ cut: Range<Int>?, from ranges: [Range<Int>]) -> [Range<Int>] {
        guard let cut, !cut.isEmpty else { return ranges }
        var result: [Range<Int>] = []
        for range in ranges {
            if cut.upperBound <= range.lowerBound || cut.lowerBound >= range.upperBound {
                result.append(range)
                continue
            }
            if range.lowerBound < cut.lowerBound { result.append(range.lowerBound..<cut.lowerBound) }
            if cut.upperBound < range.upperBound { result.append(cut.upperBound..<range.upperBound) }
        }
        return result
    }

    private mutating func advancePlough() {
        guard let current = plough else { return }
        guard let surface = surfaces.first(where: { $0.owner == current.owner }) else {
            plough = nil
            return
        }

        let blade = current.x(at: time)
        let direction: CGFloat = current.toX > current.fromX ? 1 : -1
        if var state = piles.removeValue(forKey: current.owner) {
            // Everything between where the blade was and where it is now is pushed off.
            let lower = min(ploughClearedTo, blade) - surface.originX
            let upper = max(ploughClearedTo, blade) - surface.originX
            let width = state.pile.configuration.columnWidth
            // The blade starts and finishes beyond the ends of the surface, so keep within the pile.
            let count = state.pile.columnCount
            let first = min(max(Int((lower / width).rounded(.down)), 0), count)
            let last = min(max(Int((upper / width).rounded(.up)), first), count)
            let columns = first..<last
            if !columns.isEmpty, state.pile.area(in: [columns]) > 0.01 {
                let clumps = state.pile.shed(fraction: 1, in: [columns], clumpArea: configuration.clumpArea * 1.5)
                for clump in clumps {
                    // Thrown up and ahead of the blade; it falls clear of the Dock.
                    spawnClump(
                        at: CGPoint(x: surface.originX + clump.localX, y: surface.y + clump.height + 2),
                        velocity: CGVector(
                            dx: direction * .random(in: 90...240, using: &rng),
                            dy: .random(in: 140...330, using: &rng)
                        ),
                        area: clump.area,
                        ignoring: current.owner
                    )
                }
                state.revision += 1
                state.disturbance += 1
                state.needsRelax = true
            }
            piles[current.owner] = state
        }
        ploughClearedTo = blade

        if time - current.startTime >= current.duration { plough = nil }
    }

    // MARK: - Paths

    /// Where the particle in `slot` is at `time`, if nothing stops it.
    public func position(ofSlot slot: Int, at time: CGFloat) -> CGPoint {
        Motion(configuration: configuration).position(of: particles[slot], at: time)
    }

    /// Where the particle in `slot` will be from now on, sampled every `interval` seconds until it
    /// leaves the screen, assuming nothing stops it. The first point is where it is now.
    ///
    /// A particle's whole path is fixed the moment it is created, so a renderer can hand the path to
    /// the system once and let it animate, instead of moving the particle on every frame.
    public func futurePath(ofSlot slot: Int, interval: CGFloat, maxSamples: Int = 600) -> [CGPoint] {
        let particle = particles[slot]
        guard particle.isAlive, interval > 0 else { return [] }
        let motion = Motion(configuration: configuration)
        let leftLimit = -Self.sideMargin
        let rightLimit = size.width + Self.sideMargin

        var path: [CGPoint] = []
        for index in 0..<maxSamples {
            var moment = time + CGFloat(index) * interval
            // A snowball's path ends exactly where and when it bursts.
            let end = particle.birthTime + particle.lifetime
            let isLast = particle.kind == .snowball && moment >= end
            if isLast { moment = end }

            let point = motion.position(of: particle, at: moment)
            path.append(point)
            if isLast { break }
            if particle.kind != .snowball,
               point.y < -particle.diameter || point.x < leftLimit || point.x > rightLimit { break }
        }
        return path
    }

    /// The formulas for how particles move. Positions are exact functions of time, not accumulated
    /// frame by frame, so the same particle is in the same place however often the simulation is stepped.
    struct Motion {
        let wind: Wind
        let gravity: CGFloat
        let drag: CGFloat

        init(configuration: Configuration) {
            wind = Wind(base: configuration.baseWind)
            gravity = configuration.gravity
            drag = configuration.clumpDrag
        }

        /// How far the wind has carried a fully exposed flake since time zero.
        func windTravel(at time: CGFloat) -> CGFloat {
            wind.travel(at: time)
        }

        func position(of particle: SnowParticle, at time: CGFloat) -> CGPoint {
            position(of: particle, at: time, windTravel: windTravel(at: time))
        }

        /// - Parameter windTravel: `windTravel(at: time)`, passed in so a loop over particles computes it once.
        func position(of particle: SnowParticle, at time: CGFloat, windTravel travelNow: CGFloat) -> CGPoint {
            let age = max(time - particle.birthTime, 0)
            switch particle.kind {
            case .flake:
                // Carried by the wind, swaying from side to side, falling at a steady speed.
                let blown = particle.windFactor * (travelNow - windTravel(at: particle.birthTime))
                let swayed = particle.swayRate > 0
                    ? particle.swayAmplitude / particle.swayRate
                        * (cos(particle.swayPhase) - cos(particle.swayPhase + particle.swayRate * age))
                    : 0
                return CGPoint(
                    x: particle.origin.x + blown + swayed,
                    y: particle.origin.y - particle.fallSpeed * age
                )
            case .snowball:
                // A clean arc: thrown hard enough that the air hardly slows it.
                return CGPoint(
                    x: particle.origin.x + particle.velocity.dx * age,
                    y: particle.origin.y + particle.velocity.dy * age - particle.gravity * age * age / 2
                )
            case .clump:
                // Thrown, then pulled down by gravity and slowed by the air.
                guard drag > 0.0001 else {
                    return CGPoint(
                        x: particle.origin.x + particle.velocity.dx * age,
                        y: particle.origin.y + particle.velocity.dy * age - gravity * age * age / 2
                    )
                }
                let slowed = (1 - exp(-drag * age)) / drag
                let terminal = gravity / drag
                return CGPoint(
                    x: particle.origin.x + particle.velocity.dx * slowed,
                    y: particle.origin.y + (particle.velocity.dy + terminal) * slowed - terminal * age
                )
            }
        }
    }

    // MARK: - Particles

    private mutating func spawnFlakes(_ dt: CGFloat) {
        let target = targetFlakeCount
        guard target > 0, size.height > 0 else { return }
        // Feed flakes in at the rate that keeps `target` of them in the air. In a strong wind they
        // are blown off the far side sooner, so more are needed.
        let meanLifetime = size.height / Self.meanFallSpeed
        let sideShare = Wind.sideEntryShare(drift: configuration.baseWind, fallSpeed: Self.meanFallSpeed, size: size)
        spawnBudget += CGFloat(target) / meanLifetime * (1.25 + 1.5 * sideShare) * dt
        spawnBudget = min(spawnBudget, 40)
        while spawnBudget >= 1 {
            spawnBudget -= 1
            if flakeCount < target { spawnFlake(scattered: false) }
        }
    }

    private mutating func spawnFlake(scattered: Bool) {
        guard let slot = freeSlots.popLast() else { return }

        // Depth fakes distance: near flakes are bigger, brighter and faster. Most are far.
        let depth = pow(CGFloat.random(in: 0...1, using: &rng), 1.6)
        let diameter = 2.2 + 4.3 * depth

        var particle = SnowParticle()
        particle.isAlive = true
        particle.generation = particles[slot].generation &+ 1
        particle.kind = .flake
        particle.diameter = diameter
        particle.opacity = 0.55 + 0.45 * depth
        particle.area = configuration.flakeArea
        particle.fallSpeed = 34 + 70 * depth + .random(in: -6...6, using: &rng)
        particle.windFactor = 0.6 + 0.8 * depth
        particle.swayPhase = .random(in: 0...(2 * .pi), using: &rng)
        particle.swayRate = .random(in: 0.8...2.2, using: &rng)
        particle.swayAmplitude = .random(in: 6...22, using: &rng)
        let sideShare = Wind.sideEntryShare(drift: configuration.baseWind, fallSpeed: Self.meanFallSpeed, size: size)
        if !scattered, CGFloat.random(in: 0..<1, using: &rng) < sideShare {
            // Blown in from the upwind edge, at any height.
            particle.position = CGPoint(
                x: configuration.baseWind > 0 ? -diameter : size.width + diameter,
                y: .random(in: 0...max(size.height, 1), using: &rng)
            )
        } else {
            particle.position = CGPoint(
                x: .random(in: -Self.sideMargin...(size.width + Self.sideMargin), using: &rng),
                y: scattered ? .random(in: 0...max(size.height, 1), using: &rng) : size.height + diameter
            )
        }
        particle.origin = particle.position
        particle.birthTime = time

        particles[slot] = particle
        liveCount += 1
        flakeCount += 1
    }

    /// Changes the steady wind. Flakes in the air carry on from exactly where they are, on a new course.
    public mutating func setWind(_ base: CGFloat) {
        guard base != configuration.baseWind else { return }
        for slot in particles.indices where particles[slot].isAlive && particles[slot].kind == .flake {
            // A path is fixed by where and when it started, so start a fresh one from here.
            let age = time - particles[slot].birthTime
            particles[slot].swayPhase += particles[slot].swayRate * age
            particles[slot].origin = particles[slot].position
            particles[slot].birthTime = time
            // A new generation tells a renderer the old path no longer holds.
            particles[slot].generation &+= 1
        }
        configuration.baseWind = base
    }

    private mutating func spawnClump(at position: CGPoint, velocity: CGVector, area: CGFloat, ignoring owner: Surface.Owner?) {
        guard area > 0, let slot = freeSlots.popLast() else { return }

        var particle = SnowParticle()
        particle.isAlive = true
        particle.generation = particles[slot].generation &+ 1
        particle.kind = .clump
        particle.position = position
        particle.origin = position
        particle.birthTime = time
        particle.velocity = velocity
        particle.area = area
        particle.diameter = min(max(area.squareRoot() * 1.15, 3), 9)
        particle.opacity = 0.95
        particle.ignoredOwner = owner

        particles[slot] = particle
        liveCount += 1
    }

    private mutating func kill(_ slot: Int) {
        if particles[slot].kind == .flake { flakeCount -= 1 }
        particles[slot].isAlive = false
        freeSlots.append(slot)
        liveCount -= 1
    }

    // MARK: - Landing

    /// Settles the particle on a surface whose snow line it crossed this step, if any.
    private mutating func land(_ particle: SnowParticle, previousY: CGFloat) -> Bool {
        let x = particle.position.x
        let y = particle.position.y

        var crossed: [(surface: Surface, stretch: ClosedRange<CGFloat>, landingY: CGFloat)] = []

        for surface in surfaces {
            let limit = pileConfiguration(for: surface.owner).maxHeight
            // Skip surfaces the particle started below, or has not come down to yet.
            guard previousY >= surface.y, y <= surface.y + limit else { continue }
            if let ignored = particle.ignoredOwner, ignored == surface.owner { continue }
            guard let stretch = surface.exposed.first(where: { $0.contains(x) }) else { continue }

            let depth = piles[surface.owner]?.pile.height(atLocalX: x - surface.originX) ?? 0
            let landingY = surface.y + depth
            guard previousY >= landingY, y <= landingY else { continue }
            crossed.append((surface, stretch, landingY))
        }

        guard !crossed.isEmpty else { return false }
        if crossed.count > 1 { crossed.sort { $0.landingY > $1.landingY } }

        // Highest first: that is the one the particle reaches first.
        for hit in crossed {
            let owner = hit.surface.owner

            // A flake passing a window top either settles or carries on in front of the window.
            // The ground and the Dock always catch, and so does anything a falling clump reaches.
            if !Self.catchesEverything(owner), particle.kind == .flake,
               Double.random(in: 0..<1, using: &rng) >= configuration.windowLandingChance {
                continue
            }

            if piles[owner] == nil {
                piles[owner] = makePileState(for: hit.surface)
            }
            let origin = hit.surface.originX
            let columns = piles[owner]!.pile.columnRange(
                forLocalRange: (hit.stretch.lowerBound - origin)...(hit.stretch.upperBound - origin)
            )
            let area = particle.area * (Self.catchesEverything(owner) ? configuration.groundAreaFactor : 1)
            guard piles[owner]!.pile.deposit(area: area, atLocalX: x - origin, within: columns) else {
                continue // Full here; keep falling.
            }
            piles[owner]!.needsRelax = true
            piles[owner]!.revision += 1
            return true
        }
        return false
    }

    private mutating func makePileState(for surface: Surface) -> PileState {
        let pile = SnowPile(width: surface.width, configuration: pileConfiguration(for: surface.owner), seed: rng.next())
        var state = PileState(surface: surface, pile: pile)
        state.exposedColumns = Self.exposedColumns(of: surface, in: pile)
        return state
    }

    // MARK: - Piles

    private mutating func relaxPiles() {
        for owner in piles.keys where piles[owner]!.needsRelax {
            guard var state = piles.removeValue(forKey: owner) else { continue }
            // Behind a snowplough's blade the surface stays clear: snow ahead of it may not slump back.
            let settling = Self.removing(ploughedColumns(of: owner, in: state), from: state.exposedColumns)
            let result = state.pile.relax(exposed: settling)

            for spill in result.spills {
                let carried = state.spillCarry[spill.column, default: 0] + spill.area
                guard carried >= configuration.clumpArea * 0.6 else {
                    state.spillCarry[spill.column] = carried
                    continue
                }
                state.spillCarry[spill.column] = nil
                let width = state.pile.configuration.columnWidth
                let x = state.surface.originX
                    + (CGFloat(spill.column) + 0.5) * width
                    + spill.direction * (width * 0.5 + 2)
                spawnClump(
                    at: CGPoint(x: x, y: state.surface.y + spill.height + 1),
                    velocity: CGVector(
                        dx: spill.direction * .random(in: 12...45, using: &rng),
                        dy: .random(in: -5...10, using: &rng)
                    ),
                    area: carried,
                    ignoring: owner
                )
            }

            if result.moved > 0.01 || !result.spills.isEmpty {
                state.revision += 1
            } else {
                state.needsRelax = false
            }
            piles[owner] = state
        }
    }

    /// Turns part of a pile into falling clumps, starting from where the pile currently sits.
    private mutating func shed(
        _ state: inout PileState,
        owner: Surface.Owner,
        fraction: CGFloat,
        columns: [Range<Int>]?,
        velocity: CGVector
    ) {
        let ranges = columns ?? [0..<state.pile.columnCount]
        let area = state.pile.area(in: ranges) * fraction
        guard area > 0.01 else { return }

        let clumpArea = max(configuration.clumpArea, area / CGFloat(configuration.maxClumpsPerShed))
        let clumps = state.pile.shed(fraction: fraction, in: ranges, clumpArea: clumpArea)

        var carried = CGVector(
            dx: velocity.dx * configuration.shedVelocityCarry,
            dy: velocity.dy * configuration.shedVelocityCarry
        )
        let speed = hypot(carried.dx, carried.dy)
        if speed > configuration.maxShedSpeed {
            let scale = configuration.maxShedSpeed / speed
            carried.dx *= scale
            carried.dy *= scale
        }

        for clump in clumps {
            let position = CGPoint(
                x: state.surface.originX + clump.localX + .random(in: -2...2, using: &rng),
                y: state.surface.y + clump.height + .random(in: 0...1.5, using: &rng)
            )
            let spread = CGFloat.random(in: 0.6...1.1, using: &rng)
            spawnClump(
                at: position,
                velocity: CGVector(
                    dx: carried.dx * spread + .random(in: -25...25, using: &rng),
                    dy: carried.dy * spread + .random(in: -10...40, using: &rng)
                ),
                area: clump.area,
                ignoring: owner
            )
        }
    }

    private static func exposedColumns(of surface: Surface, in pile: SnowPile) -> [Range<Int>] {
        surface.exposed
            .map { pile.columnRange(forLocalRange: ($0.lowerBound - surface.originX)...($0.upperBound - surface.originX)) }
            .filter { !$0.isEmpty }
    }

    /// The column ranges not covered by `ranges` (which must be sorted and non-overlapping).
    static func complement(of ranges: [Range<Int>], count: Int) -> [Range<Int>] {
        var gaps: [Range<Int>] = []
        var cursor = 0
        for range in ranges {
            if range.lowerBound > cursor { gaps.append(cursor..<range.lowerBound) }
            cursor = max(cursor, range.upperBound)
        }
        if cursor < count { gaps.append(cursor..<count) }
        return gaps
    }
}
