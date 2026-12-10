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
        /// How hard the wind blows in a squall, in points per second on top of the steady wind;
        /// 0 for a wind without squalls. Change it on a running simulation with `setWind(_:squall:)`.
        public var squall: CGFloat = 0
        /// A squall scours the tops of the piles on windows. Snow lower than this share of the
        /// deepest a pile gets is sheltered from it and stays.
        public var skimDepth: CGFloat = 0.6
        /// The share of the snow above that depth a squall at its peak carries off each second.
        public var skimRate: CGFloat = 0.18
        /// A squall weaker than this share of its peak leaves the snow lying.
        public var skimThreshold: CGFloat = 0.3
        /// The size of the wisps of snow a squall carries off, in square points.
        public var skimClumpArea: CGFloat = 22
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
        /// How well settled snow holds on to a window that moves under it. A window moved gently
        /// keeps all its snow, however far it goes; see `RestingLoad`.
        public var grip = RestingLoad.Grip()
        /// How far a window top has to drop away from its snow, beyond what the snow can follow,
        /// for about two thirds of the pile to be left in the air.
        public var liftDistance: CGFloat = 40
        /// Snow slipping along its window top at this speed (points per second) has all of its
        /// loose snow shaken off in a second.
        public var looseSpeed: CGFloat = 1500
        /// The most of a pile that slipping can shake loose, as a share per second.
        public var maxLooseRate: CGFloat = 1.2
        /// How widely snow shaken loose is scattered sideways, as a share of the speed it was
        /// slipping at. A slow slip drops it back where it lay; a violent one sends much of it
        /// clear of the window.
        public var looseScatter: CGFloat = 0.25
        /// Snow shaken loose while slipping this fast (points per second) all tumbles off the front
        /// of the window. Slower, a share of it drops back on the pile instead. This is what lets
        /// a good shake clear a window that a quick drag leaves almost untouched.
        public var clearingSpeed: CGFloat = 900
        /// The fastest snow leaves a pile, however hard its window was thrown about.
        public var maxShedSpeed: CGFloat = 900
        /// The fastest snow leaves a pile upwards. A window stopped dead on its way up tosses its
        /// snow a hand's breadth into the air, not across the screen.
        public var maxTossSpeed: CGFloat = 320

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
        /// The columns snow can lie on, seen or not.
        var ledgeColumns: Range<Int> = 0..<0
        var needsRelax = false
        var spillCarry: [Int: CGFloat] = [:]
        /// Picks the pile's uneven top; kept so the pile can be rebuilt the same when its edge changes length.
        var seed: UInt64 = 0
        /// How the edge under the snow is moving. Nil while it is still, which is nearly always.
        var motion: LedgeMotion?
        /// The snow as a load carried on that edge.
        public internal(set) var load = RestingLoad()
        /// How far the snow has slid along the edge beyond the whole columns already moved, in points.
        /// The pile's columns say where the snow is to the nearest column; this is the rest.
        public internal(set) var offset: CGFloat = 0
        /// Loose snow owed to the air, saved up until it is enough to make a clump.
        var looseOwed: CGFloat = 0
        /// Snow a squall has loosened from the top, saved up until it is enough to make a wisp.
        var skimOwed: CGFloat = 0

        /// Whether the snow is being carried, slid or shaken by a moving window right now.
        public var isInMotion: Bool { motion != nil }
        /// How much of the snow is on stretches that can be seen, in square points.
        public var visibleArea: CGFloat { pile.area(in: exposedColumns) }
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
    private var strikes: [Strike] = []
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
    /// A thaw under way: how many seconds of it are left, and how long it takes in all.
    private var thawLeft: CGFloat = 0
    private var thawDuration: CGFloat = 0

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
        strikes.removeAll()
        thawLeft = 0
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
    /// Settled snow is a real thing lying on its edge, and what happens to it follows from what
    /// happened to the edge:
    ///
    /// - An edge that moved carries its snow with it. Nothing falls because a window moved; it
    ///   falls only if the window was jerked harder than the snow can hold on (see `carryPiles`).
    /// - An edge that changed length keeps the snow that still has edge under it, exactly where it was.
    /// - A stretch covered by another window keeps its snow too, out of sight, until it shows again.
    /// - An edge that is gone drops all of its snow from where it was.
    ///
    /// - Parameter velocities: Speed of each moved surface in points per second, scene coordinates.
    public mutating func setSurfaces(_ newSurfaces: [Surface], velocities: [Surface.Owner: CGVector] = [:]) {
        var incoming: [Surface.Owner: Surface] = [:]
        for surface in newSurfaces { incoming[surface.owner] = surface }

        // Edges that came up the screen may have come up under snow that was falling.
        var raised: [(surface: Surface, from: CGFloat)] = []
        for old in surfaces {
            if let new = incoming[old.owner], new.y - old.y > 0.5 { raised.append((new, old.y)) }
        }

        for owner in Array(piles.keys) {
            guard var state = piles.removeValue(forKey: owner) else { continue }

            guard let surface = incoming[owner] else {
                // Snow that was out of sight behind another window goes unseen.
                shed(&state, owner: owner, fraction: 1, columns: state.exposedColumns)
                continue
            }

            let previous = state.surface
            let moved = abs(surface.originX - previous.originX) > 0.5 || abs(surface.y - previous.y) > 0.5
            let resized = abs(surface.width - previous.width) > 0.5
            state.surface = surface

            if resized { refit(&state, from: previous) }
            state.ledgeColumns = Self.ledgeColumns(of: surface, in: state.pile)
            state.exposedColumns = Self.exposedColumns(of: surface, in: state.pile)

            if moved || resized, case .window = owner {
                var measured = velocities[owner] ?? .zero
                // An edge that only changed length did not move sideways under its snow.
                if resized { measured.dx = 0 }
                var motion = state.motion ?? LedgeMotion(at: time)
                motion.read(measured, at: time)
                state.motion = motion
            }

            state.needsRelax = true
            state.revision += 1
            if moved || resized || surface.exposed != previous.exposed {
                state.disturbance += 1
            }
            piles[owner] = state
        }

        surfaces = newSurfaces
        updateLandingBands()
        for edge in raised { catchSnow(on: edge.surface, raisedFrom: edge.from) }
    }

    private mutating func updateLandingBands() {
        // An edge with nothing showing cannot be landed on.
        landingBands = surfaces.filter { !$0.exposed.isEmpty }.map { surface in
            surface.y...(surface.y + pileConfiguration(for: surface.owner).maxHeight)
        }
    }

    /// The edge under a pile changed length, or its left end moved. The snow stays where it is on
    /// the screen, and what is left with no edge under it falls.
    private mutating func refit(_ state: inout PileState, from previous: Surface) {
        let surface = state.surface
        let width = state.pile.configuration.columnWidth
        // To stay put on the screen the snow moves along the columns, against the way the left end went.
        let total = state.offset - (surface.originX - previous.originX)
        let columns = Int((total / width).rounded())
        state.offset = total - CGFloat(columns) * width

        let support = surface.support
        let result = state.pile.refitted(
            toWidth: surface.width,
            movedBy: columns,
            keeping: (support.lowerBound - surface.originX)...(support.upperBound - surface.originX),
            seed: state.seed,
            clumpArea: clumpArea(for: state.pile.totalArea)
        )
        state.pile = result.pile
        state.spillCarry.removeAll()
        release(result.fallen, from: surface, velocity: .zero, ignoring: surface.owner)
    }

    /// A ledge that comes up under falling snow catches it. Stepping only notices a clump crossing
    /// an edge that stays where it is, so an edge that has just moved up past one is checked here.
    private mutating func catchSnow(on surface: Surface, raisedFrom oldY: CGFloat) {
        guard !surface.exposed.isEmpty else { return }
        let owner = surface.owner
        let limit = pileConfiguration(for: owner).maxHeight

        for slot in particles.indices where particles[slot].isAlive && particles[slot].kind == .clump {
            let particle = particles[slot]
            let x = particle.position.x
            let y = particle.position.y
            guard y >= oldY - 1, y <= surface.y + limit, particle.ignoredOwner != owner,
                  let stretch = surface.exposed.first(where: { $0.contains(x) }) else { continue }
            // It was above the edge, and the top of the snow is now above it. The top is read
            // afresh for each clump: the pile grows as it takes them in.
            let depth = piles[owner]?.pile.height(atLocalX: x - surface.originX) ?? 0
            guard y <= surface.y + depth else { continue }
            if settle(particle, on: surface, stretch: stretch) { kill(slot) }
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
        carryPiles(dt)
        blowPiles(dt)
        thawPiles(dt)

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

    /// A thrown snowball arriving where it was aimed.
    public struct Strike: Equatable, Sendable {
        public var point: CGPoint
        /// How fast it was going as it arrived, in points per second.
        public var velocity: CGVector
        public var radius: CGFloat
    }

    /// The thrown snowballs that have arrived since this was last asked, so that whatever stands
    /// where one came down can be knocked by it.
    public mutating func drainStrikes() -> [Strike] {
        defer { strikes.removeAll() }
        return strikes
    }

    private mutating func burst(_ slot: Int) {
        let snowball = particles[slot]
        let center = Motion(configuration: configuration)
            .position(of: snowball, at: snowball.birthTime + snowball.lifetime)
        kill(slot)
        impacts.append(center)
        strikes.append(Strike(
            point: center,
            velocity: CGVector(dx: snowball.velocity.dx, dy: snowball.velocity.dy - snowball.gravity * snowball.lifetime),
            radius: snowball.diameter / 2
        ))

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

    // MARK: - Loose snow

    /// Throws loose snow into the air at a spot, as a snowball breaking there does. It falls and
    /// settles like any other snow, on that edge or whatever else it comes down on.
    ///
    /// - Parameters:
    ///   - area: How much snow, in square points.
    ///   - pieces: The lumps it flies out in; see `SnowballBurst.pieces`.
    ///   - mark: Whether the spot is reported by `drainImpacts()`, for a renderer to leave a mark.
    public mutating func scatter(area: CGFloat, at point: CGPoint, pieces: [SnowballBurst.Piece], mark: Bool = true) {
        if mark { impacts.append(point) }
        guard area > 0 else { return }
        for piece in pieces {
            spawnClump(
                at: CGPoint(x: point.x + piece.offset.x, y: point.y + piece.offset.y),
                velocity: piece.velocity,
                area: area * piece.share,
                ignoring: nil
            )
        }
    }

    /// Knocks a share of the snow on a stretch of an edge into the air, as something heavy landing
    /// on it does. It is thrown up and outwards from the middle of the stretch and comes down
    /// again round about.
    ///
    /// - Parameters:
    ///   - stretch: In scene coordinates along the edge.
    ///   - speed: About how fast the snow is thrown, in points per second.
    /// - Returns: The area of snow knocked up, in square points.
    @discardableResult
    public mutating func kickUp(
        from owner: Surface.Owner, stretch: ClosedRange<CGFloat>, share: CGFloat, speed: CGFloat
    ) -> CGFloat {
        guard share > 0, var state = piles[owner] else { return 0 }
        let origin = state.surface.originX
        let columns = state.pile.columnRange(forLocalRange: (stretch.lowerBound - origin)...(stretch.upperBound - origin))
        let reached = state.exposedColumns.map { $0.clamped(to: columns) }.filter { !$0.isEmpty }
        let area = state.pile.area(in: reached) * min(share, 1)
        guard area >= configuration.clumpArea * 0.5 else { return 0 }

        let clumps = state.pile.shed(fraction: share, in: reached, clumpArea: clumpArea(for: area))
        let middle = (stretch.lowerBound + stretch.upperBound) / 2
        for clump in clumps {
            let x = origin + clump.localX
            let outward: CGFloat = x >= middle ? 1 : -1
            spawnClump(
                at: CGPoint(x: x, y: state.surface.y + clump.height + 1),
                velocity: CGVector(
                    dx: outward * speed * .random(in: 0.25...0.9, using: &rng),
                    dy: speed * .random(in: 0.35...0.85, using: &rng)
                ),
                area: clump.area,
                ignoring: nil
            )
        }
        state.revision += 1
        state.disturbance += 1
        state.needsRelax = true
        piles[owner] = state
        return area
    }

    // MARK: - Gathering snow

    /// Takes the snow off a stretch of a pile, as a rolling snowball gathers it up. The snow either
    /// side then slumps into the track it leaves.
    ///
    /// - Parameter stretch: The stretch to clear, in scene coordinates along the surface.
    /// - Returns: The area of snow taken, in square points.
    @discardableResult
    public mutating func scoop(from owner: Surface.Owner, stretch: ClosedRange<CGFloat>) -> CGFloat {
        guard var state = piles[owner] else { return 0 }
        let origin = state.surface.originX
        let columns = state.pile.columnRange(forLocalRange: (stretch.lowerBound - origin)...(stretch.upperBound - origin))
        guard !columns.isEmpty else { return 0 }
        let taken = state.pile.area(in: [columns])
        guard taken > 0.01 else { return 0 }

        _ = state.pile.shed(fraction: 1, in: [columns], clumpArea: max(taken, 1))
        state.revision += 1
        state.disturbance += 1
        state.needsRelax = true
        piles[owner] = state
        return taken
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
            wind = Wind(base: configuration.baseWind, squall: configuration.squall)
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
        let sideShare = Wind.sideEntryShare(drift: driftNow, fallSpeed: Self.meanFallSpeed, size: size)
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
        let drift = driftNow
        let sideShare = Wind.sideEntryShare(drift: drift, fallSpeed: Self.meanFallSpeed, size: size)
        if !scattered, CGFloat.random(in: 0..<1, using: &rng) < sideShare {
            // Blown in from the upwind edge, at any height.
            particle.position = CGPoint(
                x: drift > 0 ? -diameter : size.width + diameter,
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

    /// What the squalls are adding to the wind at this moment, in points per second: 0 between them.
    public var squallNow: CGFloat {
        Wind(base: configuration.baseWind, gustiness: 0, squall: configuration.squall).squallSpeed(at: time)
    }

    /// The steady wind and the squall of the moment together, in points per second: what decides
    /// which side of the screen snow is blowing in from.
    private var driftNow: CGFloat { configuration.baseWind + squallNow }

    /// Changes the steady wind, and how hard it blows in a squall. Flakes in the air carry on from
    /// exactly where they are, on a new course.
    public mutating func setWind(_ base: CGFloat, squall: CGFloat? = nil) {
        let squall = max(squall ?? configuration.squall, 0)
        guard base != configuration.baseWind || squall != configuration.squall else { return }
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
        configuration.squall = squall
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
            guard y <= landingY else { continue }
            // A flake has to come down through the top of the snow. A clump only has to reach it:
            // when a lot of snow comes down together the pile rises to meet the last of it, and
            // that must settle on top, not fall through.
            guard previousY >= landingY || particle.kind == .clump else { continue }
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

            if settle(particle, on: hit.surface, stretch: hit.stretch) { return true }
            // Full here; keep falling.
        }
        return false
    }

    /// Adds a particle's snow to the pile on `surface`, within one visible stretch of it.
    /// - Returns: False if the pile is full where the particle came down.
    private mutating func settle(_ particle: SnowParticle, on surface: Surface, stretch: ClosedRange<CGFloat>) -> Bool {
        let owner = surface.owner
        if piles[owner] == nil {
            piles[owner] = makePileState(for: surface)
        }
        let origin = surface.originX
        let columns = piles[owner]!.pile.columnRange(
            forLocalRange: (stretch.lowerBound - origin)...(stretch.upperBound - origin)
        )
        let area = particle.area * (Self.catchesEverything(owner) ? configuration.groundAreaFactor : 1)
        guard piles[owner]!.pile.deposit(area: area, atLocalX: particle.position.x - origin, within: columns) else {
            return false
        }
        piles[owner]!.needsRelax = true
        piles[owner]!.revision += 1
        // Snow coming back down on a window after being thrown off is seen to land straight away.
        if particle.kind == .clump, case .window = owner { piles[owner]!.disturbance += 1 }
        return true
    }

    private mutating func makePileState(for surface: Surface) -> PileState {
        let seed = rng.next()
        let pile = SnowPile(width: surface.width, configuration: pileConfiguration(for: surface.owner), seed: seed)
        var state = PileState(surface: surface, pile: pile)
        state.seed = seed
        state.load = RestingLoad(grip: configuration.grip)
        state.exposedColumns = Self.exposedColumns(of: surface, in: pile)
        state.ledgeColumns = Self.ledgeColumns(of: surface, in: pile)
        return state
    }

    // MARK: - Piles

    private mutating func relaxPiles() {
        for owner in piles.keys where piles[owner]!.needsRelax {
            guard var state = piles.removeValue(forKey: owner) else { continue }
            // Behind a snowplough's blade the surface stays clear: snow ahead of it may not slump back.
            let settling = Self.removing(ploughedColumns(of: owner, in: state), from: state.exposedColumns)
            let result = state.pile.relax(exposed: settling, open: state.ledgeColumns)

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
    /// They do not land back on the edge they came from.
    private mutating func shed(
        _ state: inout PileState,
        owner: Surface.Owner,
        fraction: CGFloat,
        columns: [Range<Int>]
    ) {
        let area = state.pile.area(in: columns) * fraction
        guard area > 0.01 else { return }
        let clumps = state.pile.shed(fraction: fraction, in: columns, clumpArea: clumpArea(for: area))
        release(clumps, from: state.surface, velocity: .zero, ignoring: owner)
    }

    /// How big to make the clumps when `area` square points of snow leave a pile: the usual size,
    /// or bigger when there is so much that the usual size would be too many clumps, or when there
    /// is little room left for more particles.
    private func clumpArea(for area: CGFloat) -> CGFloat {
        let room = max(1, min(configuration.maxClumpsPerShed, freeSlots.count / 2))
        return max(configuration.clumpArea, area / CGFloat(room))
    }

    /// Sets snow taken off a pile falling, from where it was.
    ///
    /// - Parameters:
    ///   - velocity: What the snow was doing when it came away. Each clump gets this, give or take.
    ///   - kick: Extra upward speed, for snow that was shaken loose.
    ///   - scatter: The most sideways speed each clump gains or loses, at random.
    ///   - owner: An edge the clumps must not land on. Nil lets them come back down on the edge
    ///     they left, if it is still under them.
    private mutating func release(
        _ clumps: [SnowPile.Clump],
        from surface: Surface,
        velocity: CGVector,
        kick: ClosedRange<CGFloat> = -10...40,
        scatter: CGFloat = 25,
        ignoring owner: Surface.Owner?
    ) {
        var carried = velocity
        let speed = hypot(carried.dx, carried.dy)
        if speed > configuration.maxShedSpeed {
            let scale = configuration.maxShedSpeed / speed
            carried.dx *= scale
            carried.dy *= scale
        }
        carried.dy = min(carried.dy, configuration.maxTossSpeed)

        for clump in clumps {
            let position = CGPoint(
                x: surface.originX + clump.localX + .random(in: -2...2, using: &rng),
                y: surface.y + clump.height + .random(in: 0...1.5, using: &rng)
            )
            let spread = CGFloat.random(in: 0.85...1.1, using: &rng)
            spawnClump(
                at: position,
                velocity: CGVector(
                    dx: carried.dx * spread + .random(in: -scatter...scatter, using: &rng),
                    dy: carried.dy * spread + .random(in: kick, using: &rng)
                ),
                area: clump.area,
                ignoring: owner
            )
        }
    }

    // MARK: - Snow on a moving window

    /// Carries the snow on every window top that is moving, or was a moment ago.
    ///
    /// A pile rides on its window by friction. While the window is moved gently nothing happens to
    /// the snow at all. Jerked harder than the snow can hold on, the pile slides along the edge
    /// the other way and what reaches the end goes over it; slipping also shakes some loose snow
    /// into the air. A window top that drops away faster than snow can follow leaves part of its
    /// pile hanging, to fall after it. All of that snow can come back down on the same window.
    private mutating func carryPiles(_ dt: CGFloat) {
        for owner in Array(piles.keys) where piles[owner]!.motion != nil {
            guard var state = piles.removeValue(forKey: owner), var motion = state.motion else { continue }
            let step = state.load.advance(by: dt, to: time, on: &motion)
            var changed = false

            if step.slide != 0, slide(&state, by: step.slide) { changed = true }

            if step.slipSpeed > 1 {
                let rate = min(configuration.maxLooseRate, step.slipSpeed / max(configuration.looseSpeed, 1))
                state.looseOwed += state.pile.area(in: state.exposedColumns) * rate * dt
                // Flung up from the snow as it goes, and scattered the harder it is slipping.
                let flung = CGVector(dx: state.load.velocity.dx, dy: motion.velocity.dy)
                if loosen(&state, velocity: flung, slipSpeed: step.slipSpeed) { changed = true }
            } else {
                state.looseOwed = 0
            }

            if step.separation > 0 {
                let share = min(1, step.separation * dt / max(configuration.liftDistance, 1))
                if lift(&state, share: share) { changed = true }
            }

            if changed {
                state.revision += 1
                state.disturbance += 1
                state.needsRelax = true
            }
            state.motion = (motion.isAtRest && state.load.isAtRest) ? nil : motion
            piles[owner] = state
        }
    }

    /// Slides a pile along its edge by `distance` points. What goes past either end falls from there.
    /// - Returns: Whether the pile changed.
    private mutating func slide(_ state: inout PileState, by distance: CGFloat) -> Bool {
        let width = state.pile.configuration.columnWidth
        let total = state.offset + distance
        let columns = Int((total / width).rounded())
        state.offset = total - CGFloat(columns) * width
        guard columns != 0, !state.pile.isEmpty else { return false }

        // The columns about to go over the end, to size the clumps they break into.
        let ledge = state.ledgeColumns
        let leaving = columns > 0
            ? max(ledge.lowerBound, ledge.upperBound - columns)..<ledge.upperBound
            : ledge.lowerBound..<min(ledge.upperBound, ledge.lowerBound - columns)
        let size = clumpArea(for: state.pile.area(in: [leaving]))
        let fallen = state.pile.shift(by: columns, keeping: ledge, clumpArea: size)

        // It goes over the end at the speed the snow was sliding, not the speed of the window.
        let velocity = CGVector(dx: state.load.velocity.dx, dy: state.motion?.velocity.dy ?? 0)
        release(fallen, from: state.surface, velocity: velocity, ignoring: nil)
        return true
    }

    /// Shakes the loose snow a pile owes into the air, once there is enough of it to make a clump.
    /// - Returns: Whether the pile changed.
    private mutating func loosen(_ state: inout PileState, velocity: CGVector, slipSpeed: CGFloat) -> Bool {
        let area = state.pile.area(in: state.exposedColumns)
        guard area > 0.01 else {
            state.looseOwed = 0
            return false
        }
        guard state.looseOwed >= configuration.clumpArea else { return false }
        let share = min(1, state.looseOwed / area)
        state.looseOwed = 0
        let clumps = state.pile.shed(fraction: share, in: state.exposedColumns, clumpArea: clumpArea(for: area * share))

        // The harder the snow is slipping, the more of what is shaken loose goes over the front of
        // the window and is gone. The rest comes back down on the pile, if it is still underneath.
        let clearing = min(1, slipSpeed / max(configuration.clearingSpeed, 1))
        var gone: [SnowPile.Clump] = []
        var staying: [SnowPile.Clump] = []
        for clump in clumps {
            if CGFloat.random(in: 0..<1, using: &rng) < clearing { gone.append(clump) } else { staying.append(clump) }
        }
        let scatter = max(25, slipSpeed * configuration.looseScatter)
        let owner = state.surface.owner
        release(gone, from: state.surface, velocity: velocity, kick: 50...170, scatter: scatter, ignoring: owner)
        release(staying, from: state.surface, velocity: velocity, kick: 50...170, scatter: scatter, ignoring: nil)
        return !clumps.isEmpty
    }

    /// Leaves a share of a pile in the air, where the window top dropped away from it.
    /// - Returns: Whether the pile changed.
    private mutating func lift(_ state: inout PileState, share: CGFloat) -> Bool {
        let area = state.pile.area(in: state.exposedColumns) * share
        guard area >= configuration.clumpArea * 0.5 else { return false }
        let clumps = state.pile.shed(fraction: share, in: state.exposedColumns, clumpArea: clumpArea(for: area))
        // It keeps the speed the snow had, which is slower downward than the window's.
        release(clumps, from: state.surface, velocity: state.load.velocity, kick: -8...8, ignoring: nil)
        return !clumps.isEmpty
    }

    // MARK: - Wind and thaw

    /// While a squall blows, it carries snow off the tops of the piles on windows, downwind and
    /// clear of the window. Only what stands above the sheltered depth goes, so a squall trims a
    /// deep pile and leaves a shallow one alone. The ground and the Dock are in the lee of everything.
    private mutating func blowPiles(_ dt: CGFloat) {
        guard configuration.squall > 0, !piles.isEmpty else { return }
        let gust = squallNow
        let strength = abs(gust) / configuration.squall
        guard strength > configuration.skimThreshold else { return }
        let force = (strength - configuration.skimThreshold) / max(1 - configuration.skimThreshold, 0.01)
        let downwind: CGFloat = gust > 0 ? 1 : -1

        for owner in Array(piles.keys) {
            // Snow on a window that is itself being thrown about has other things happening to it.
            guard case .window = owner, var state = piles[owner], state.motion == nil else { continue }
            let depth = state.pile.configuration.maxHeight * configuration.skimDepth
            let loose = state.pile.area(above: depth, in: state.exposedColumns)
            guard loose > 0.5 else {
                if state.skimOwed != 0 {
                    state.skimOwed = 0
                    piles[owner] = state
                }
                continue
            }
            state.skimOwed += loose * configuration.skimRate * force * dt
            guard state.skimOwed >= configuration.skimClumpArea else {
                piles[owner] = state
                continue
            }
            let share = min(1, state.skimOwed / loose)
            state.skimOwed = 0
            let wisps = state.pile.skim(
                above: depth, share: share, in: state.exposedColumns,
                clumpArea: max(configuration.skimClumpArea, clumpArea(for: loose * share))
            )
            for wisp in wisps {
                spawnClump(
                    at: CGPoint(x: state.surface.originX + wisp.localX, y: state.surface.y + wisp.height + 1),
                    velocity: CGVector(
                        dx: downwind * (abs(gust) * .random(in: 0.9...1.6, using: &rng) + .random(in: 20...60, using: &rng)),
                        dy: .random(in: 25...95, using: &rng)
                    ),
                    area: wisp.area,
                    ignoring: owner
                )
            }
            if !wisps.isEmpty {
                state.revision += 1
                state.disturbance += 1
                state.needsRelax = true
            }
            piles[owner] = state
        }
    }

    /// Whether settled snow is melting away just now.
    public var isThawing: Bool { thawLeft > 0 }

    /// Melts away everything that has settled, on windows, the Dock and the ground alike, over
    /// `seconds`. Snow in the air is left falling, and starts to settle again afterwards.
    public mutating func thawSettled(over seconds: CGFloat = 1.6) {
        thawDuration = max(seconds, 0.05)
        thawLeft = thawDuration
    }

    private mutating func thawPiles(_ dt: CGFloat) {
        guard thawLeft > 0 else { return }
        let part = min(dt, thawLeft)
        thawLeft -= part
        let isLast = thawLeft <= 0.0001
        if isLast { thawLeft = 0 }
        for owner in Array(piles.keys) {
            guard var state = piles[owner] else { continue }
            // The same depth goes everywhere in each moment, so the deepest snow is the last to go.
            let depth = isLast ? .infinity : state.pile.configuration.maxHeight * 1.2 * part / thawDuration
            guard state.pile.melt(by: depth) > 0 else { continue }
            state.revision += 1
            state.disturbance += 1
            if isLast {
                state.spillCarry.removeAll()
                state.looseOwed = 0
                state.skimOwed = 0
            }
            piles[owner] = state
        }
    }

    /// Testing aid: lays snow `depth` points deep along every visible stretch of every window top,
    /// to save waiting for it to fall.
    public mutating func layDown(depth: CGFloat) {
        for surface in surfaces {
            guard case .window = surface.owner, !surface.exposed.isEmpty else { continue }
            var state = piles[surface.owner] ?? makePileState(for: surface)
            let width = state.pile.configuration.columnWidth
            for columns in state.exposedColumns {
                for column in columns {
                    let room = depth - state.pile.heights[column]
                    guard room > 0 else { continue }
                    _ = state.pile.deposit(
                        area: room * width, atLocalX: (CGFloat(column) + 0.5) * width, within: column..<(column + 1)
                    )
                }
            }
            state.revision += 1
            state.disturbance += 1
            state.needsRelax = true
            piles[surface.owner] = state
        }
    }

    private static func ledgeColumns(of surface: Surface, in pile: SnowPile) -> Range<Int> {
        let support = surface.support
        return pile.columnRange(forLocalRange: (support.lowerBound - surface.originX)...(support.upperBound - surface.originX))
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
