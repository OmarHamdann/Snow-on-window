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
    /// A drop of rain falling among the snow, as in sleet. It falls as a flake does, only far
    /// faster and without swaying; `diameter` is then the length of its streak. It adds nothing
    /// to the snow where it lands.
    public var isRain = false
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
        /// A window top this full of snow, from 0 to 1, has more than it can hold, and sooner or
        /// later the lot slides off one end.
        public var avalancheFullness: CGFloat = 0.8
        /// Once a window top is that full, the chance in each second that it goes: after about a
        /// minute and a half, as often as not sooner.
        public var avalancheChance: CGFloat = 0.012
        /// How far the snow slides, as a share of the length of the edge, and the most in points.
        public var avalancheReach: ClosedRange<CGFloat> = 0.45...0.7
        public var avalancheMaxDistance: CGFloat = 480
        /// How quickly the slab gets going, and the fastest it slides.
        public var avalancheAcceleration: CGFloat = 1500
        public var avalancheTopSpeed: CGFloat = 640
        /// The share of its speed along the edge the snow still has once it is over the end and
        /// falling. Most of it goes into tumbling.
        public var avalancheCarry: CGFloat = 0.35
        /// The most clumps one slide breaks into.
        public var avalancheClumps = 260
        /// Seconds after one before the same window top can go again.
        public var avalancheRest: CGFloat = 60
        /// Whether deep snow slides off by itself at all.
        public var avalanches = true
        /// Whether icicles grow under windows that have snow on top.
        public var icicles = true
        /// The least snow, in points of depth averaged over what shows of a window top, for
        /// icicles to grow under that window.
        public var icicleSnow: CGFloat = 1.2
        /// What the snow is like: powder, wet, slush, or as it usually is. See `SnowCondition`.
        public var traits = SnowTraits()
        /// Whether a steady wind moves settled snow along window tops and builds overhangs.
        public var drifts = true
        /// The wind, in points per second, in which snow drifts along a window top as fast as
        /// it ever does.
        public var driftWind: CGFloat = 90
        /// A wind weaker than this share of that moves nothing.
        public var driftThreshold: CGFloat = 0.12
        /// How fast ordinary snow travels along a window top in such a wind, in points per second.
        public var driftSpeed: CGFloat = 2.2
        /// Snow shallower than this, in points, lies out of the wind and stays where it is.
        public var driftShelter: CGFloat = 1.2
        /// Seconds after an overhang has broken off before another starts to grow in its place.
        public var overhangRest: CGFloat = 20
        /// The least time, in seconds, between one wisp of drifting snow leaving the end of a
        /// window top and the next. When more is on the move the wisps are bigger, not more.
        public var wispInterval: ClosedRange<CGFloat> = 0.45...0.9
        /// How fast the wind wears away an overhang it is blowing against, in points of reach
        /// per second at its hardest.
        public var overhangWear: CGFloat = 0.6
        /// Sand runs off the end of an edge in a thin stream. One starts once this much sand
        /// has gathered at the end, in square points.
        public var pourStart: CGFloat = 24
        /// The least sand a stream carries, in square points a second.
        public var pourFlow: CGFloat = 36
        /// However much has gathered, a stream has let it go in about this many seconds: more
        /// sand makes a thicker stream, not a longer one.
        public var pourTime: CGFloat = 2.5

        public init() {}
    }

    /// How far the overhang beyond each end of an edge reaches, in points.
    public struct Overhangs: Equatable, Sendable {
        public var left: CGFloat = 0
        public var right: CGFloat = 0

        public init(left: CGFloat = 0, right: CGFloat = 0) {
            self.left = left
            self.right = right
        }

        public var isEmpty: Bool { left <= 0 && right <= 0 }

        /// The one beyond the end on `side`: -1 for the left end, +1 for the right.
        public subscript(side: CGFloat) -> CGFloat {
            get { side > 0 ? right : left }
            set { if side > 0 { right = newValue } else { left = newValue } }
        }
    }

    /// A thin stream of sand running off one end of an edge, as it runs out of an hourglass.
    struct Pour: Equatable {
        /// Sand waiting to go, in square points.
        var owed: CGFloat = 0
        /// Whether it is running. It starts once enough has gathered, and runs until that has gone.
        var isRunning = false
    }

    /// A stream of sand that is running, for whoever draws it.
    public struct SandStream: Equatable, Sendable {
        /// The edge it is running off, and which end: -1 the left, +1 the right.
        public var owner: Surface.Owner
        public var side: CGFloat
        /// Where it leaves the edge.
        public var mouth: CGPoint
        /// Where it comes down: on top of the heap it is making, or below the bottom of the
        /// screen if there is nothing under it.
        public var foot: CGPoint
        public var lands: Bool
        /// How much sand it carries, from a thread (0) to as thick as they come (1).
        public var weight: CGFloat
    }

    /// The streams off the two ends of an edge.
    struct Pours: Equatable {
        var left = Pour()
        var right = Pour()

        subscript(side: CGFloat) -> Pour {
            get { side > 0 ? right : left }
            set { if side > 0 { right = newValue } else { left = newValue } }
        }

        var isRunning: Bool { left.isRunning || right.isRunning }
        var isEmpty: Bool { left.owed <= 0 && right.owed <= 0 }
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
        public internal(set) var ledgeColumns: Range<Int> = 0..<0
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
        /// Snow squeezed out from under a finger with nowhere to lie, saved up the same way.
        var pressOwed: CGFloat = 0
        /// Snow a squall has loosened from the top, saved up until it is enough to make a wisp.
        var skimOwed: CGFloat = 0
        /// The slide the whole pile is in the middle of, if it has grown too deep to stay.
        var avalanche: Avalanche?
        /// When it last went.
        var lastAvalanche: CGFloat = -1000
        /// Snow that has melted since the last drip, in square points, and when the next drip may fall.
        var meltOwed: CGFloat = 0
        var nextDrip: CGFloat = 0
        /// The overhangs the wind has built out beyond the ends of the edge: nothing, nearly always.
        public internal(set) var overhang = Overhangs()
        /// How far each may reach before it breaks off, settled as it starts to grow.
        var overhangLimit = Overhangs()
        /// When one last broke off.
        var overhangBrokeAt: CGFloat = -1000
        /// Snow the wind has taken over the downwind end, saved up until it is enough to make a
        /// wisp, and when the next wisp may go.
        var driftOwed: CGFloat = 0
        var nextWisp: CGFloat = 0
        /// Sand on its way off the ends of the edge in streams: nothing, for snow.
        var pours = Pours()

        /// Whether sand is running off the end of the edge on `side` just now: -1 for the left
        /// end, +1 for the right.
        public func isPouring(off side: CGFloat) -> Bool { pours[side].isRunning }
        /// Whether sand is running off either end.
        public var isPouring: Bool { pours.isRunning }
        /// Whether the whole pile is sliding off just now.
        public var isSliding: Bool { avalanche != nil }
        /// How full the stretches that can be seen are, from 0 to 1.
        public var fullness: CGFloat {
            let capacity = pile.capacity(in: exposedColumns)
            return capacity > 0 ? min(pile.area(in: exposedColumns) / capacity, 1) : 0
        }

        /// Whether the snow is being carried, slid or shaken by a moving window right now.
        public var isInMotion: Bool { motion != nil }
        /// How much of the snow is on stretches that can be seen, in square points.
        public var visibleArea: CGFloat { pile.area(in: exposedColumns) }
    }

    /// A pile sliding off its edge under its own weight.
    struct Avalanche: Equatable {
        /// -1 towards the left end, +1 towards the right.
        var direction: CGFloat
        var speed: CGFloat = 0
        /// How far it still has to slide, in points.
        var left: CGFloat
        /// How big the clumps it breaks into are, settled once so that the whole slide stays
        /// within a few hundred of them.
        var clumpArea: CGFloat
        var lastPuff: CGFloat = -1
    }

    /// Something for whoever draws the snow to show: powder flying where a slide is pouring over
    /// the end of an edge.
    public struct Powder: Equatable, Sendable {
        public var point: CGPoint
        /// -1 if the snow is going over the left end, +1 the right.
        public var direction: CGFloat
        /// How much snow is on the move, from a little (0) to a great deal (1).
        public var weight: CGFloat
    }

    /// A drop of meltwater leaving the end of an edge.
    public struct MeltDrip: Equatable, Sendable {
        public var start: CGPoint
        public var end: CGPoint
        public var duration: CGFloat
        public var lands: Bool
    }

    /// Tunable while running, except `maxParticles`, which sizes the pool once at creation.
    public var configuration: Configuration {
        didSet {
            updateLandingBands()
            if configuration.traits != oldValue.traits { traitsDidChange() }
        }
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
    /// What is warm near the snow: a fire, a lamp. In scene coordinates. Snow lying near one
    /// melts, so that what falls there never lies for long.
    public var heat: [HeatSource] = []
    /// A thaw under way: how many seconds of it are left, and how long it takes in all.
    private var thawLeft: CGFloat = 0
    private var thawDuration: CGFloat = 0
    /// How fast everything that has settled is melting just now, in points of depth a second: 0
    /// while it is cold. Set when the weather turns to something snow does not keep in.
    public var thawRate: CGFloat = 0
    /// How fast the icicles are melting just now, in points of length a second: 0 while it is cold.
    public var iceMeltRate: CGFloat = 0
    /// The icicles under the windows.
    public private(set) var ice = IceField()
    private var powder: [Powder] = []
    private var meltDrips: [MeltDrip] = []
    /// The streams of sand running at this moment.
    public private(set) var sandStreams: [SandStream] = []
    private var avalancheTimer: CGFloat = 0
    private var driftTimer: CGFloat = 0

    private static let sideMargin: CGFloat = 80
    /// Typical flake fall speed, used to estimate how long a flake stays in the air.
    private static let meanFallSpeed: CGFloat = 61
    private static let pileInterval: CGFloat = 1.0 / 30.0
    /// The wind moves settled snow slowly, and is looked at this often.
    private static let driftInterval: CGFloat = 0.2
    /// Typical speed of a drop of rain among the snow.
    private static let meanRainSpeed: CGFloat = 660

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
        let wanted = Int(
            size.width * size.height * configuration.flakeDensity * max(configuration.intensity, 0)
                * max(configuration.traits.amount, 0)
        )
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
        ice.reset()
        powder.removeAll()
        meltDrips.removeAll()
        sandStreams.removeAll()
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
                breakOverhangs(&state, owner: owner)
                shed(&state, owner: owner, fraction: 1, columns: state.exposedColumns)
                continue
            }

            let previous = state.surface
            let moved = abs(surface.originX - previous.originX) > 0.5 || abs(surface.y - previous.y) > 0.5
            let resized = abs(surface.width - previous.width) > 0.5
            state.surface = surface

            if resized {
                // The end an overhang hung from is somewhere else now.
                breakOverhangs(&state, owner: owner)
                refit(&state, from: previous)
            }
            state.ledgeColumns = Self.ledgeColumns(of: surface, in: state.pile)
            state.exposedColumns = Self.exposedColumns(of: surface, in: state.pile)
            // An overhang hangs from an end that can be seen. Covered, it is knocked off.
            for side in [CGFloat(-1), 1] where state.overhang[side] > 0 && !Self.endIsOpen(state, side) {
                breakOverhang(&state, owner: owner, side: side)
            }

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

    /// Replaces the undersides of windows that icicles can hang from. Told alongside
    /// `setSurfaces`, with the same speeds.
    public mutating func setEaves(_ eaves: [Eave], velocities: [Surface.Owner: CGVector] = [:]) {
        ice.setEaves(eaves, velocities: velocities)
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
        runAvalanches(dt)
        carryPiles(dt)
        blowPiles(dt)
        driftPiles(dt)
        runPours(dt)
        thawPiles(dt)
        warmPiles(dt)
        growIce(dt)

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
        from owner: Surface.Owner, stretch: ClosedRange<CGFloat>, share: CGFloat, speed: CGFloat,
        lean: CGFloat = 0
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
            // Something that lands in it knocks it out to both sides. A whirlwind takes it
            // nearly straight up, and it comes down further along the way the whirlwind is going.
            let velocity = lean == 0
                ? CGVector(
                    dx: outward * speed * .random(in: 0.25...0.9, using: &rng),
                    dy: speed * .random(in: 0.35...0.85, using: &rng)
                )
                : CGVector(
                    dx: lean * speed * .random(in: 0.08...0.5, using: &rng) + speed * .random(in: -0.1...0.1, using: &rng),
                    dy: speed * .random(in: 0.5...1, using: &rng)
                )
            spawnClump(
                at: CGPoint(x: x, y: state.surface.y + clump.height + 1),
                velocity: velocity,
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

    // MARK: - Drawing in the snow

    /// Presses something round into whatever settled snow it is in, as the pointer drawn
    /// through the snow does: it leaves a furrow, with the snow heaped up either side.
    ///
    /// - Parameters:
    ///   - point: Its middle, in scene coordinates.
    ///   - push: Which way it is moving along the edge; see `SnowPile.press`.
    /// - Returns: How much snow it pressed down, in square points. Nothing if it is not in any.
    @discardableResult
    public mutating func press(at point: CGPoint, radius: CGFloat, push: CGFloat) -> CGFloat {
        var pressed: CGFloat = 0
        for (owner, var state) in piles {
            let surface = state.surface
            // In this pile's snow: over the edge, not under it, and no higher than the snow stands.
            let localX = point.x - surface.originX - state.offset
            guard point.y >= surface.y - 1, point.y - radius < surface.y + state.pile.configuration.maxHeight * 1.2,
                  localX > -radius, localX < surface.width + radius else { continue }
            let column = Int((localX / state.pile.configuration.columnWidth).rounded(.down))
            // Only where the snow can be seen, and the heaps stay within that stretch.
            guard let stretch = state.exposedColumns.first(where: { $0.contains(column) }) else { continue }
            let done = state.pile.press(
                atLocalX: localX, bottom: point.y - radius - surface.y, radius: radius, push: push, within: stretch
            )
            guard done.pressed > 0 else { continue }
            pressed += done.pressed
            // What found no room beside the mark comes away as a bit of loose snow.
            state.pressOwed += done.spilled
            if state.pressOwed >= configuration.clumpArea * 0.6 {
                let side: CGFloat = push != 0 ? (push > 0 ? 1 : -1) : (Bool.random(using: &rng) ? 1 : -1)
                spawnClump(
                    at: CGPoint(x: point.x + side * radius, y: surface.y + state.pile.height(atLocalX: localX) + radius + 2),
                    velocity: CGVector(
                        dx: side * .random(in: 30...80, using: &rng), dy: .random(in: 40...90, using: &rng)
                    ),
                    area: state.pressOwed, ignoring: owner
                )
                state.pressOwed = 0
            }
            state.revision += 1
            state.disturbance += 1
            state.needsRelax = true
            piles[owner] = state
        }
        return pressed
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
        // are blown off the far side sooner, so more are needed. Heavy flakes come down sooner
        // too, and with rain among the snow there are drops to feed in besides.
        let traits = configuration.traits
        let fallSpeed = Self.meanFallSpeed * max(traits.fallSpeed, 0.1)
        var meanLifetime = size.height / fallSpeed
        // What the wind has nearly flat is across the screen long before it would have reached
        // the bottom of it.
        let carried = driftNow * traits.windCarry
        if traits.windCarry > 1, abs(carried) > 1 {
            meanLifetime = min(meanLifetime, (size.width + 2 * Self.sideMargin) / abs(carried))
        }
        let sideShare = Wind.sideEntryShare(drift: carried, fallSpeed: fallSpeed, size: size)
        spawnBudget += CGFloat(target) / meanLifetime * (1.25 + 1.5 * sideShare) * dt / (1 - traits.rainShare)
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
        let traits = configuration.traits
        // In sleet some of what falls is rain.
        let isRain = traits.rainShare > 0 && CGFloat.random(in: 0..<1, using: &rng) < traits.rainShare
        let diameter = isRain ? 13 + 10 * depth : (2.2 + 4.3 * depth) * traits.flakeSize

        var particle = SnowParticle()
        particle.isAlive = true
        particle.generation = particles[slot].generation &+ 1
        particle.kind = .flake
        particle.isRain = isRain
        particle.diameter = diameter
        particle.opacity = isRain ? 0.8 + 0.2 * depth : 0.55 + 0.45 * depth
        particle.area = isRain ? 0 : configuration.flakeArea * traits.flakeArea
        let jitter = CGFloat.random(in: -6...6, using: &rng)
        particle.fallSpeed = isRain
            ? Self.meanRainSpeed + 220 * (depth - 0.5) + 6 * jitter
            : (34 + 70 * depth + jitter) * traits.fallSpeed
        particle.windFactor = isRain ? 2.2 + 0.8 * depth : (0.6 + 0.8 * depth) * traits.windHold
        particle.swayPhase = .random(in: 0...(2 * .pi), using: &rng)
        particle.swayRate = .random(in: 0.8...2.2, using: &rng)
        particle.swayAmplitude = .random(in: 6...22, using: &rng) * (isRain ? 0 : traits.sway)
        let drift = driftNow * traits.windCarry
        let fallSpeed = isRain ? Self.meanRainSpeed : Self.meanFallSpeed * max(traits.fallSpeed, 0.1)
        let sideShare = Wind.sideEntryShare(drift: drift, fallSpeed: fallSpeed, size: size)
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

    /// How fast the air is moving sideways at this moment, in points per second: the steady
    /// wind and whatever squall is blowing.
    public var windSpeedNow: CGFloat { driftNow }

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
            // A drop of rain ends where it lands, and leaves the snow as it was.
            if particle.isRain { return true }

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
        state.load = RestingLoad(grip: configuration.grip.scaled(by: configuration.traits.grip))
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
            // Wet snow stands steeper than dry, and an overhang holds up the end it hangs from.
            let traits = configuration.traits
            let usual = state.pile.configuration
            let edge = usual.edgeHeight * traits.edge
            let result = state.pile.relax(
                exposed: settling, open: state.ledgeColumns, slope: usual.maxSlope * traits.slope,
                edges: (
                    Cornice.edgeHeight(edge, reach: state.overhang.left),
                    Cornice.edgeHeight(edge, reach: state.overhang.right)
                )
            )
            let lee = leeSide(of: owner)

            for spill in result.spills {
                // Sand does not drop off in lumps: it runs off the end in a stream.
                if traits.pours {
                    let side = spill.direction != 0 ? spill.direction : (lee != 0 ? lee : 1)
                    state.pours[side].owed += spill.area
                    continue
                }
                // What goes over the downwind end in a wind does not simply drop: the wind has it.
                if lee != 0, spill.direction == lee {
                    blowOver(&state, owner: owner, area: spill.area, side: lee)
                    continue
                }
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
                // Whatever shakes snow loose brings down what was hanging over the ends.
                breakOverhangs(&state, owner: owner)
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
    /// - Parameter pouring: For snow sliding off under its own weight: how fast it leaves the
    ///   end, and how big the clumps it breaks into are. It does not come back down on its own edge.
    private mutating func slide(
        _ state: inout PileState, by distance: CGFloat, pouring: (speed: CGFloat, clumpArea: CGFloat)? = nil
    ) -> Bool {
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
        let size = max(clumpArea(for: state.pile.area(in: [leaving])), pouring?.clumpArea ?? 0)
        let fallen = state.pile.shift(by: columns, keeping: ledge, clumpArea: size)

        // It goes over the end at the speed the snow was sliding, not the speed of the window.
        let velocity = CGVector(dx: pouring?.speed ?? state.load.velocity.dx, dy: state.motion?.velocity.dy ?? 0)
        release(fallen, from: state.surface, velocity: velocity, ignoring: pouring == nil ? nil : state.surface.owner)
        return true
    }

    // MARK: - Avalanches

    /// Snow that has grown deeper on a window top than the top can hold does not stay for ever.
    /// Sooner or later the whole cover lets go: it slides along the edge, faster and faster, and
    /// pours over one end, to land on whatever is below. What had not reached the end when the
    /// slide ran out stays where it stopped.
    private mutating func runAvalanches(_ dt: CGFloat) {
        avalancheTimer += dt
        if avalancheTimer >= 0.5 {
            let waited = avalancheTimer
            avalancheTimer = 0
            if configuration.avalanches, thawRate == 0, thawLeft == 0 { startDueAvalanches(after: waited) }
        }

        for owner in Array(piles.keys) where piles[owner]!.avalanche != nil {
            guard var state = piles.removeValue(forKey: owner), var slide = state.avalanche else { continue }
            slide.speed = min(configuration.avalancheTopSpeed, slide.speed + configuration.avalancheAcceleration * dt)
            let distance = min(slide.speed * dt, slide.left)
            slide.left -= distance
            let before = state.pile.totalArea
            _ = self.slide(
                &state, by: slide.direction * distance,
                pouring: (slide.direction * slide.speed * configuration.avalancheCarry, slide.clumpArea)
            )
            let poured = before - state.pile.totalArea

            // Powder flies where it is pouring over, a few times a second while it lasts.
            if poured > 0, time - slide.lastPuff >= 0.12 {
                slide.lastPuff = time
                let ledge = state.surface.support
                powder.append(Powder(
                    point: CGPoint(x: slide.direction > 0 ? ledge.upperBound : ledge.lowerBound, y: state.surface.y),
                    direction: slide.direction,
                    weight: min(1, poured / 400)
                ))
            }

            state.revision += 1
            state.disturbance += 1
            state.needsRelax = true
            if slide.left <= 0.01 || state.pile.isEmpty {
                state.avalanche = nil
                state.lastAvalanche = time
            } else {
                state.avalanche = slide
            }
            piles[owner] = state
        }
    }

    /// Sets off the window tops that are due to go.
    private mutating func startDueAvalanches(after seconds: CGFloat) {
        let chance = 1 - pow(1 - min(max(configuration.avalancheChance, 0), 1), seconds)
        for owner in Array(piles.keys) {
            guard case .window = owner, let state = piles[owner],
                  state.avalanche == nil, state.motion == nil,
                  time - state.lastAvalanche >= configuration.avalancheRest,
                  state.fullness >= configuration.avalancheFullness,
                  CGFloat.random(in: 0..<1, using: &rng) < chance else { continue }
            startAvalanche(on: owner)
        }
    }

    /// Sets the snow on one window top sliding now.
    /// - Returns: False if there is no snow there to slide, or it is sliding already.
    @discardableResult
    public mutating func startAvalanche(on owner: Surface.Owner) -> Bool {
        guard var state = piles[owner], state.avalanche == nil, !state.pile.isEmpty else { return false }
        // Downwind if there is any wind to speak of, and otherwise whichever way it happens to go.
        let wind = driftNow
        let direction: CGFloat = abs(wind) > 12 ? (wind > 0 ? 1 : -1) : (Bool.random(using: &rng) ? 1 : -1)
        let ledge = state.surface.support
        let length = max(ledge.upperBound - ledge.lowerBound, 1)
        let reach = min(length * .random(in: configuration.avalancheReach, using: &rng), configuration.avalancheMaxDistance)
        // About this much of the snow goes over the end.
        let expected = state.pile.totalArea * reach / length
        state.avalanche = Avalanche(
            direction: direction, left: reach,
            clumpArea: max(configuration.clumpArea, expected / CGFloat(max(configuration.avalancheClumps, 1)))
        )
        state.spillCarry.removeAll()
        // The overhangs go first.
        breakOverhangs(&state, owner: owner)
        piles[owner] = state
        return true
    }

    /// Testing aid: sets off the window top with the most snow showing.
    @discardableResult
    public mutating func startDeepestAvalanche() -> Bool {
        var deepest: (owner: Surface.Owner, area: CGFloat)?
        for (owner, state) in piles {
            guard case .window = owner, !state.isSliding else { continue }
            let area = state.visibleArea
            if area > (deepest?.area ?? 1) { deepest = (owner, area) }
        }
        guard let deepest else { return false }
        return startAvalanche(on: deepest.owner)
    }

    /// Where powder is flying, since this was last asked.
    public mutating func drainPowder() -> [Powder] {
        defer { powder.removeAll(keepingCapacity: true) }
        return powder
    }

    /// The drops of meltwater that fell since this was last asked.
    public mutating func drainMeltDrips() -> [MeltDrip] {
        defer { meltDrips.removeAll(keepingCapacity: true) }
        return meltDrips
    }

    // MARK: - Ice

    /// Icicles grow under a window while it is snowing and snow lies on top of it, faster the
    /// harder it snows. In a thaw they melt at the pace the snow does.
    private mutating func growIce(_ dt: CGFloat) {
        // Sleet is too mild for ice: nothing grows in it, and what there is drips slowly away.
        let mild = configuration.traits.seep > 0
        let snowing = configuration.icicles && configuration.intensity > 0 && thawRate == 0 && thawLeft == 0 && !mild
        let rate = min(max(configuration.intensity, 0.5), 2.2)
        let needed = configuration.icicleSnow
        let lying = piles
        var melt = iceMeltRate
        if mild { melt = max(melt, 0.35) }
        // Clearing the snow takes the icicles with it, and so does switching them off.
        if thawLeft > 0 { melt = max(melt, 44 / max(thawDuration, 0.05)) }
        if !configuration.icicles { melt = max(melt, 8) }
        guard snowing || !ice.rows.isEmpty else { return }
        ice.step(
            deltaTime: dt,
            growth: { owner in
                guard snowing, let state = lying[owner] else { return 0 }
                return Self.shownDepth(of: state) >= needed ? rate : 0
            },
            melt: melt,
            surfaces: surfaces
        )
    }

    /// How deep the snow lies, on average, along what can be seen of an edge.
    private static func shownDepth(of state: PileState) -> CGFloat {
        var shown: CGFloat = 0
        for columns in state.exposedColumns { shown += CGFloat(columns.count) }
        guard shown > 0 else { return 0 }
        return state.pile.area(in: state.exposedColumns) / (shown * state.pile.configuration.columnWidth)
    }

    /// Testing aid: icicles at once under every window with snow enough on top of it to grow
    /// them, the longest that share of its full length.
    public mutating func layDownIce(share: CGFloat = 1) {
        let needed = configuration.icicleSnow
        let snowy = piles.filter { Self.shownDepth(of: $0.value) >= needed }.map(\.key)
        ice.layDown(share: share, under: Set(snowy))
    }

    /// The icicles that broke off since this was last asked.
    public mutating func drainShards() -> [IceField.Shard] {
        ice.drainShards()
    }

    /// The drops that fell from melting icicles since this was last asked.
    public mutating func drainIceDrips() -> [IceField.Drip] {
        ice.drainDrips()
    }

    // MARK: - Keeping what lies

    /// What is lying on every edge, for writing down.
    public func keptPiles() -> [KeptPile] {
        piles.compactMap { owner, state in
            guard !state.pile.isEmpty else { return nil }
            return KeptPile(
                owner: KeptPile.name(of: owner), width: Double(state.surface.width),
                columnWidth: Double(state.pile.configuration.columnWidth),
                heights: state.pile.heights.map { (Double($0) * 10).rounded() / 10 },
                originX: Double(state.surface.originX), y: Double(state.surface.y)
            )
        }
        .sorted { $0.owner < $1.owner }
    }

    /// Puts back what was lying when it was written down, on every edge that is still here and
    /// still as long as it was. A window is known by its number. One whose number is nowhere on
    /// the screen any more (the Mac was restarted, and its windows came back under new numbers)
    /// is known by its place instead: a window's edge of the same length in the very same spot.
    /// An edge that has something on it already keeps that.
    /// - Parameter fallen: As much again on top of each one put back, this many points deep.
    /// - Returns: The names, as they were written down, of those that were put back.
    @discardableResult
    public mutating func restore(_ kept: [KeptPile], fallen: CGFloat = 0) -> [String] {
        let here = Set(surfaces.map { KeptPile.name(of: $0.owner) })
        var restored: [String] = []
        for surface in surfaces {
            let name = KeptPile.name(of: surface.owner)
            var found = kept.first { $0.owner == name }
            if found == nil, case .window = surface.owner {
                found = kept.first {
                    $0.isWindow && !here.contains($0.owner) && !restored.contains($0.owner)
                        && $0.sat(atX: Double(surface.originX), y: Double(surface.y))
                }
            }
            guard let was = found, abs(was.width - Double(surface.width)) <= 1.5,
                  piles[surface.owner]?.pile.isEmpty ?? true else { continue }
            var state = piles[surface.owner] ?? makePileState(for: surface)
            guard abs(was.columnWidth - Double(state.pile.configuration.columnWidth)) < 0.01,
                  was.heights.count == state.pile.columnCount else { continue }
            state.pile.restore(heights: was.heights.map { CGFloat($0) })
            if fallen > 0 { _ = fall(depth: fallen, on: &state) }
            state.revision += 1
            state.disturbance += 1
            state.needsRelax = true
            piles[surface.owner] = state
            restored.append(was.owner)
        }
        return restored
    }

    /// Lets this much more come down on one edge, in gentle waves along it, so that it does not
    /// come out ruled flat, and as far as the edge has room.
    /// - Returns: How much came down, in square points.
    private mutating func fall(depth: CGFloat, on state: inout PileState) -> CGFloat {
        let phase = CGFloat.random(in: 0...(2 * .pi), using: &rng)
        let width = state.pile.configuration.columnWidth
        var added: CGFloat = 0
        for columns in state.exposedColumns {
            added += state.pile.addFall(depth: depth, to: columns) { index in
                let x = CGFloat(index) * width
                return 1 + 0.22 * sin(x / 41 + phase) + 0.12 * sin(x / 13 + phase * 2)
            }
        }
        return added
    }

    /// It went on falling while nobody was looking: everything that can be seen is this much
    /// deeper, more here and less there as it falls, as far as each edge has room.
    /// - Returns: How much came down, in square points.
    @discardableResult
    public mutating func addFall(depth: CGFloat) -> CGFloat {
        guard depth > 0 else { return 0 }
        var total: CGFloat = 0
        for surface in surfaces where !surface.exposed.isEmpty {
            var state = piles[surface.owner] ?? makePileState(for: surface)
            let added = fall(depth: depth, on: &state)
            guard added > 0 else { continue }
            total += added
            state.revision += 1
            state.disturbance += 1
            state.needsRelax = true
            piles[surface.owner] = state
        }
        return total
    }

    /// How deep the deepest settled snow is anywhere, in points.
    public var deepestSnow: CGFloat {
        var deepest: CGFloat = 0
        for state in piles.values {
            if let most = state.pile.heights.max() { deepest = max(deepest, most) }
        }
        return deepest
    }

    /// Whether anything that has settled is on the move: riding a window, slipping on it, or sliding off.
    public var hasMotion: Bool {
        piles.values.contains { $0.motion != nil || $0.avalanche != nil || $0.pours.isRunning }
            || ice.rows.values.contains { $0.isInMotion }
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
        let traits = configuration.traits
        guard configuration.squall > 0, traits.skim > 0, !piles.isEmpty else { return }
        let gust = squallNow
        let strength = abs(gust) / configuration.squall
        guard strength > configuration.skimThreshold else { return }
        let force = (strength - configuration.skimThreshold) / max(1 - configuration.skimThreshold, 0.01)
        let downwind: CGFloat = gust > 0 ? 1 : -1

        for owner in Array(piles.keys) {
            // Snow on a window that is itself being thrown about has other things happening to it.
            guard case .window = owner, var state = piles[owner], state.motion == nil else { continue }
            let depth = state.pile.configuration.maxHeight * configuration.skimDepth * traits.shelter
            let loose = state.pile.area(above: depth, in: state.exposedColumns)
            guard loose > 0.5 else {
                if state.skimOwed != 0 {
                    state.skimOwed = 0
                    piles[owner] = state
                }
                continue
            }
            state.skimOwed += loose * min(configuration.skimRate * traits.skim, 1) * force * dt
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
        if thawRate > 0 { thawSteadily(dt) }
        if configuration.traits.seep > 0 { seepPiles(dt) }
        guard thawLeft > 0 else { return }
        let part = min(dt, thawLeft)
        thawLeft -= part
        let isLast = thawLeft <= 0.0001
        if isLast { thawLeft = 0 }
        for owner in Array(piles.keys) {
            guard var state = piles[owner] else { continue }
            // The same depth goes everywhere in each moment, so the deepest snow is the last to go.
            let depth = isLast ? .infinity : state.pile.configuration.maxHeight * 1.2 * part / thawDuration
            let hadOverhang = !state.overhang.isEmpty
            if hadOverhang {
                let share = isLast ? 0 : max(1 - 1.5 * part / thawDuration, 0)
                state.overhang = Overhangs(left: state.overhang.left * share, right: state.overhang.right * share)
            }
            guard state.pile.melt(by: depth) > 0 || hadOverhang else { continue }
            state.revision += 1
            state.disturbance += 1
            if isLast {
                state.spillCarry.removeAll()
                state.looseOwed = 0
                state.skimOwed = 0
                state.driftOwed = 0
                state.pours = Pours()
            }
            piles[owner] = state
        }
    }

    /// Snow lying near something warm melts, and the meltwater drips off the ends of its edge.
    /// Sand takes no notice.
    private mutating func warmPiles(_ dt: CGFloat) {
        guard !heat.isEmpty, !configuration.traits.pours else { return }
        for owner in Array(piles.keys) {
            guard var state = piles[owner], !state.pile.isEmpty else { continue }
            var melted: CGFloat = 0
            for source in heat {
                let above = source.centre.y - state.surface.y
                // Too far above this edge, or below it, to reach anything lying on it.
                guard above > -source.radius, above < source.radius + state.pile.configuration.maxHeight else { continue }
                melted += state.pile.warm(
                    atLocalX: source.centre.x - state.surface.originX, above: above,
                    radius: source.radius, depth: source.meltRate * dt
                )
            }
            guard melted > 0 else { continue }
            noteMelt(&state, owner: owner, melted: melted, dt)
            // The snow round the hollow slumps into it.
            state.needsRelax = true
            piles[owner] = state
        }
    }

    /// The slow thaw of weather that snow does not keep in: every pile goes down at `thawRate`,
    /// and the meltwater drips off the ends of the window tops. A pile that has melted right
    /// away is forgotten.
    private mutating func thawSteadily(_ dt: CGFloat) {
        for owner in Array(piles.keys) {
            guard var state = piles[owner] else { continue }
            // What hangs over the ends melts back faster than the snow lying melts down.
            let hadOverhang = !state.overhang.isEmpty
            if hadOverhang {
                let lost = thawRate * dt * 3
                state.overhang = Overhangs(
                    left: max(state.overhang.left - lost, 0), right: max(state.overhang.right - lost, 0)
                )
            }
            let melted = state.pile.melt(by: thawRate * dt)
            guard melted > 0 || hadOverhang else {
                if state.pile.isEmpty, state.motion == nil, state.avalanche == nil { piles[owner] = nil }
                continue
            }
            noteMelt(&state, owner: owner, melted: melted, dt)
            piles[owner] = state
        }
    }

    /// Slush is half water, and the water runs out of it as it lies: the deeper it is, the
    /// faster it goes. So sleet never lies deep, and deep snow that sleet falls on sinks.
    private mutating func seepPiles(_ dt: CGFloat) {
        let share = configuration.traits.seep * dt
        for owner in Array(piles.keys) {
            guard var state = piles[owner] else { continue }
            let melted = state.pile.seep(share: share)
            guard melted > 0 else { continue }
            noteMelt(&state, owner: owner, melted: melted, dt)
            piles[owner] = state
        }
    }

    /// Snow on an edge has melted: its outline has changed, and the meltwater drips off the
    /// ends of the edge.
    private mutating func noteMelt(_ state: inout PileState, owner: Surface.Owner, melted: CGFloat, _ dt: CGFloat) {
        // Only the outline changes, and slowly: it is redrawn at the pace growing snow is.
        state.revision += 1
        if configuration.traits.pours {
            // Sand does not melt. What goes from a dune trickles off the ends of its edge, and
            // from the ground, which has no ends, it simply blows away.
            guard owner != .ground else { return }
            let open = [CGFloat(-1), 1].filter { Self.endIsOpen(state, $0) }
            for side in open { state.pours[side].owed += melted / CGFloat(open.count) }
            return
        }
        state.meltOwed += melted
        state.nextDrip -= dt
        if state.meltOwed >= 26, state.nextDrip <= 0, owner != .ground {
            state.meltOwed = 0
            state.nextDrip = .random(in: 0.3...0.95, using: &rng)
            drip(from: state.surface)
        }
    }

    // MARK: - Streams of sand

    /// Lets the streams of sand run. Each end of an edge that has enough sand gathered at it
    /// lets it go in a thin steady stream, straight down on to whatever is below, until it
    /// has run out: more sand waiting makes a thicker stream, not a longer one.
    private mutating func runPours(_ dt: CGFloat) {
        guard configuration.traits.pours else { return }
        if !sandStreams.isEmpty { sandStreams.removeAll(keepingCapacity: true) }
        guard piles.values.contains(where: { !$0.pours.isEmpty }) else { return }
        for owner in Array(piles.keys) {
            guard var state = piles[owner], !state.pours.isEmpty else { continue }
            for side in [CGFloat(-1), 1] {
                var pour = state.pours[side]
                guard pour.owed > 0 else { continue }
                defer { state.pours[side] = pour }
                guard let mouth = pourMouth(of: state, side) else {
                    // An end that cannot be seen pours unseen.
                    pour = Pour()
                    continue
                }
                if !pour.isRunning {
                    guard pour.owed >= configuration.pourStart else { continue }
                    pour.isRunning = true
                }
                let flow = max(configuration.pourFlow, pour.owed / max(configuration.pourTime, 0.1))
                let amount = min(flow * dt, pour.owed)
                pour.owed -= amount
                if pour.owed < 0.01 {
                    pour.owed = 0
                    pour.isRunning = false
                }

                let landing = RainWater.landing(
                    from: mouth, velocity: .zero, gravity: configuration.gravity,
                    surfaces: surfaces, ignoring: owner, bottom: -20
                )
                var foot = landing.point
                if let below = landing.owner, let surface = surfaces.first(where: { $0.owner == below }) {
                    deposit(amount, on: surface, at: foot.x)
                    foot.y = surface.y + (piles[below]?.pile.height(atLocalX: foot.x - surface.originX) ?? 0)
                }
                let most = configuration.pourFlow * 4
                sandStreams.append(SandStream(
                    owner: owner, side: side, mouth: mouth, foot: foot, lands: landing.owner != nil,
                    weight: min(max((flow - configuration.pourFlow) / max(most - configuration.pourFlow, 1), 0), 1)
                ))
            }
            piles[owner] = state
        }
    }

    /// Adds sand a stream has brought to the heap where it lands. Where the heap is as high as
    /// it can be, the sand is lost.
    private mutating func deposit(_ area: CGFloat, on surface: Surface, at x: CGFloat) {
        guard area > 0, let stretch = surface.exposed.first(where: { $0.contains(x) }) else { return }
        let owner = surface.owner
        if piles[owner] == nil { piles[owner] = makePileState(for: surface) }
        let origin = surface.originX
        let columns = piles[owner]!.pile.columnRange(
            forLocalRange: (stretch.lowerBound - origin)...(stretch.upperBound - origin)
        )
        let landed = area * (Self.catchesEverything(owner) ? configuration.groundAreaFactor : 1)
        guard piles[owner]!.pile.deposit(area: landed, atLocalX: x - origin, within: columns) else { return }
        piles[owner]!.needsRelax = true
        piles[owner]!.revision += 1
    }

    /// Where sand running off the end of an edge on `side` leaves it: just clear of the end, at
    /// the top of the sand there. Nil when that end cannot be seen.
    private func pourMouth(of state: PileState, _ side: CGFloat) -> CGPoint? {
        guard Self.endIsOpen(state, side) else { return nil }
        let ledge = state.surface.support
        let x = (side > 0 ? ledge.upperBound : ledge.lowerBound) + side * 1.5
        guard x > 0, x < size.width else { return nil }
        return CGPoint(x: x, y: state.surface.y + min(Self.endDepth(of: state, side), 6) * 0.5 + 0.5)
    }

    // MARK: - Drifts and overhangs

    /// The side of a window top the wind is blowing towards, if it is blowing hard enough to
    /// move snow that lies on one: -1 for the left end, +1 for the right, and 0 when nothing
    /// drifts. Only window tops are in the wind; the ground and the Dock are in the lee of
    /// everything.
    private func leeSide(of owner: Surface.Owner) -> CGFloat {
        guard case .window = owner, driftStrength > 0 else { return 0 }
        return driftNow > 0 ? 1 : -1
    }

    /// How hard the wind of the moment moves snow along a window top, from 0 (not at all) to 1.
    /// Only snow that is still falling drifts: once the fall is over, what lies has settled and
    /// stays where the wind left it.
    public var driftStrength: CGFloat {
        guard configuration.drifts, configuration.intensity > 0, configuration.traits.drifting > 0,
              configuration.driftWind > 0 else { return 0 }
        let share = abs(driftNow) / configuration.driftWind
        let threshold = min(max(configuration.driftThreshold, 0), 0.95)
        return min(max((share - threshold) / (1 - threshold), 0), 1)
    }

    /// Whether the end of an edge on `side` can be seen and has nothing beyond it: the kind of
    /// end snow can be blown over, and an overhang can hang from.
    private static func endIsOpen(_ state: PileState, _ side: CGFloat) -> Bool {
        let ledge = state.ledgeColumns
        guard !ledge.isEmpty else { return false }
        if side > 0 {
            guard let last = state.exposedColumns.last else { return false }
            return last.upperBound >= ledge.upperBound
        }
        guard let first = state.exposedColumns.first else { return false }
        return first.lowerBound <= ledge.lowerBound
    }

    /// How deep the snow is at the end of an edge on `side`.
    private static func endDepth(of state: PileState, _ side: CGFloat) -> CGFloat {
        let ledge = state.ledgeColumns.clamped(to: state.pile.heights.indices)
        guard !ledge.isEmpty else { return 0 }
        return state.pile.heights[side > 0 ? ledge.upperBound - 1 : ledge.lowerBound]
    }

    /// A steady wind moves the snow on window tops along them, slowly. The upwind end is scoured
    /// thin, and the snow fetches up at the downwind end: in a drift against whatever stands in
    /// its way there, or, where the end is open, going over it. Some of what goes over sticks
    /// and builds an overhang out beyond the end, until that breaks off under its own weight;
    /// the rest blows away.
    private mutating func driftPiles(_ dt: CGFloat) {
        driftTimer += dt
        guard driftTimer >= Self.driftInterval else { return }
        let elapsed = driftTimer
        driftTimer = 0
        guard !piles.isEmpty else { return }

        let traits = configuration.traits
        let strength = driftStrength
        let lee: CGFloat = strength > 0 ? (driftNow > 0 ? 1 : -1) : 0

        for owner in Array(piles.keys) {
            guard case .window = owner, var state = piles[owner] else { continue }
            // Snow on a window that is being thrown about, or sliding off it, has other things
            // happening to it.
            guard state.motion == nil, state.avalanche == nil else { continue }
            var changed = false

            // An overhang with no snow left behind it has nothing to hang from.
            for side in [CGFloat(-1), 1] where state.overhang[side] > 0 && Self.endDepth(of: state, side) < 0.4 {
                breakOverhang(&state, owner: owner, side: side)
                changed = true
            }

            // An overhang the wind is blowing against is worn back, and what comes off it is
            // blown back on to the end it hung from.
            if lee != 0, state.overhang[-lee] > 0 {
                let worn = min(state.overhang[-lee], configuration.overhangWear * strength * elapsed)
                let area = Cornice.area(reach: worn, root: Self.endDepth(of: state, -lee))
                state.overhang[-lee] -= worn
                let ledge = state.ledgeColumns
                if !ledge.isEmpty {
                    let column = -lee > 0 ? ledge.upperBound - 1 : ledge.lowerBound
                    let width = state.pile.configuration.columnWidth
                    _ = state.pile.deposit(area: area, atLocalX: (CGFloat(column) + 0.5) * width, within: ledge)
                }
                changed = true
            }

            if lee != 0, !state.pile.isEmpty {
                let width = state.pile.configuration.columnWidth
                let share = min(configuration.driftSpeed * traits.drifting * strength * elapsed / width, 0.5)
                let result = state.pile.drift(
                    share: share, rightward: lee > 0, sheltered: configuration.driftShelter,
                    exposed: state.exposedColumns, open: state.ledgeColumns
                )
                if result.carriedOff > 0 { blowOver(&state, owner: owner, area: result.carriedOff, side: lee) }
                if result.moved > 0.02 { changed = true }
            }

            if changed {
                state.revision += 1
                state.needsRelax = true
                piles[owner] = state
            }
        }
    }

    /// Snow the wind has taken over the downwind end of a window top. Some of it sticks there,
    /// building the overhang out; the rest is carried off as wisps.
    private mutating func blowOver(_ state: inout PileState, owner: Surface.Owner, area: CGFloat, side: CGFloat) {
        let traits = configuration.traits
        // Sand the wind takes over the end runs off there like the rest.
        if traits.pours {
            state.pours[side].owed += area
            return
        }
        var blown = area
        if traits.sticking > 0, traits.overhang > 0, Self.endIsOpen(state, side),
           time - state.overhangBrokeAt >= configuration.overhangRest {
            let kept = area * traits.sticking
            blown -= kept
            if state.overhang[side] <= 0 {
                // How far this one gets before it goes is settled now, and is never quite the same twice.
                state.overhangLimit[side] = traits.overhang * .random(in: 0.8...1.2, using: &rng)
            }
            state.overhang[side] += Cornice.growth(for: kept, root: Self.endDepth(of: state, side))
            state.revision += 1
            if state.overhang[side] >= state.overhangLimit[side] {
                breakOverhang(&state, owner: owner, side: side)
            }
        }

        let ledge = state.surface.support
        let wind = abs(driftNow)
        // A lot going over at once is the end of the pile giving way, as it does when the
        // overhang that held it up has gone. That is not picked off by the wind: it falls in
        // lumps from where it stood.
        if blown >= configuration.clumpArea {
            spawnClump(
                at: CGPoint(
                    x: (side > 0 ? ledge.upperBound : ledge.lowerBound) + side * .random(in: 1...5, using: &rng),
                    y: state.surface.y + Self.endDepth(of: state, side) * .random(in: 0.4...1, using: &rng) + 1
                ),
                velocity: CGVector(
                    dx: side * (wind * 0.2 + .random(in: 6...34, using: &rng)),
                    dy: .random(in: -20...14, using: &rng)
                ),
                area: blown,
                ignoring: owner
            )
            return
        }

        state.driftOwed += blown
        guard state.driftOwed >= configuration.skimClumpArea, time >= state.nextWisp else { return }
        state.nextWisp = time + .random(in: configuration.wispInterval, using: &rng)
        spawnClump(
            at: CGPoint(
                x: (side > 0 ? ledge.upperBound : ledge.lowerBound) + side * (state.overhang[side] + 2),
                y: state.surface.y + Self.endDepth(of: state, side) + 1
            ),
            velocity: CGVector(
                dx: side * (wind * .random(in: 0.5...0.9, using: &rng) + .random(in: 15...45, using: &rng)),
                dy: .random(in: 5...45, using: &rng)
            ),
            area: state.driftOwed,
            ignoring: owner
        )
        state.driftOwed = 0
    }

    /// An overhang breaks off under its own weight, or is knocked off: it comes away in a few
    /// lumps from where it hung, in a puff of powder.
    private mutating func breakOverhang(_ state: inout PileState, owner: Surface.Owner, side: CGFloat) {
        let reach = state.overhang[side]
        guard reach > 0 else { return }
        let root = max(Self.endDepth(of: state, side), Cornice.leastRoot)
        let area = Cornice.area(reach: reach, root: root)
        state.overhang[side] = 0
        state.overhangBrokeAt = time

        let ledge = state.surface.support
        let edge = side > 0 ? ledge.upperBound : ledge.lowerBound
        let pieces = max(1, min(8, Int(area / max(configuration.clumpArea, 1))))
        for index in 0..<pieces {
            let along = (CGFloat(index) + 0.5) / CGFloat(pieces)
            spawnClump(
                at: CGPoint(x: edge + side * reach * along, y: state.surface.y + root * 0.5),
                velocity: CGVector(
                    dx: side * .random(in: 0...18, using: &rng) + (state.motion?.velocity.dx ?? 0),
                    dy: .random(in: -25...8, using: &rng)
                ),
                area: area / CGFloat(pieces),
                ignoring: owner
            )
        }
        powder.append(Powder(
            point: CGPoint(x: edge + side * reach * 0.5, y: state.surface.y + root * 0.5),
            direction: side, weight: min(1, area / 250)
        ))
        state.revision += 1
        state.disturbance += 1
        state.needsRelax = true
    }

    private mutating func breakOverhangs(_ state: inout PileState, owner: Surface.Owner) {
        breakOverhang(&state, owner: owner, side: -1)
        breakOverhang(&state, owner: owner, side: 1)
    }

    /// The snow has become another kind of snow. What lies takes on its ways from now on: it
    /// settles to the new steepness, holds on as the new kind does, and an overhang longer than
    /// the new kind can carry breaks off.
    private mutating func traitsDidChange() {
        let traits = configuration.traits
        for owner in Array(piles.keys) {
            guard var state = piles[owner] else { continue }
            state.load.grip = configuration.grip.scaled(by: traits.grip)
            state.needsRelax = true
            for side in [CGFloat(-1), 1] where state.overhang[side] > traits.overhang {
                breakOverhang(&state, owner: owner, side: side)
            }
            piles[owner] = state
        }
    }

    /// Testing aid: builds an overhang `reach` points long beyond one end of a window top's
    /// snow, as the wind would have in time. It breaks off, as any other does, when it grows
    /// further than it can carry.
    public mutating func layOverhang(on owner: Surface.Owner, side: CGFloat, reach: CGFloat) {
        guard case .window = owner, var state = piles[owner], Self.endIsOpen(state, side) else { return }
        if state.overhangLimit[side] <= 0 { state.overhangLimit[side] = configuration.traits.overhang }
        state.overhang[side] = max(reach, 0)
        state.revision += 1
        state.disturbance += 1
        state.needsRelax = true
        piles[owner] = state
    }

    /// A drop of meltwater runs round one corner of an edge and falls.
    private mutating func drip(from surface: Surface) {
        let support = surface.support
        let atRight = Bool.random(using: &rng)
        // A corner that cannot be seen drips unseen.
        if atRight {
            guard let last = surface.exposed.last, last.upperBound >= support.upperBound - 1 else { return }
        } else {
            guard let first = surface.exposed.first, first.lowerBound <= support.lowerBound + 1 else { return }
        }
        let x = atRight
            ? max(support.upperBound, surface.originX + surface.width) + 1.5
            : min(support.lowerBound, surface.originX) - 1.5
        guard x > 0, x < size.width else { return }
        let start = CGPoint(x: x, y: surface.y - 2)
        let landing = RainWater.landing(
            from: start, velocity: .zero, gravity: 1700, surfaces: surfaces, ignoring: surface.owner, bottom: -20
        )
        meltDrips.append(MeltDrip(start: start, end: landing.point, duration: landing.time, lands: landing.owner != nil))
    }

    /// Testing aid: an overhang `reach` points long at one end of every window top that has snow
    /// and that end in the open.
    public mutating func layOverhangs(side: CGFloat, reach: CGFloat) {
        for owner in Array(piles.keys) { layOverhang(on: owner, side: side, reach: reach) }
    }

    /// The longest overhang there is anywhere, in points.
    public var longestOverhang: CGFloat {
        piles.values.reduce(0) { max($0, $1.overhang.left, $1.overhang.right) }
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
