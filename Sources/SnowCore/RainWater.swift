import CoreGraphics
import Foundation

/// Rain water lying on one flat edge (a window top, the Dock), stored as a row of column depths.
///
/// Column 0 starts at the edge's `originX`. Depths are measured upward from the edge. All amounts
/// of water are areas in square points, so water is conserved as it goes from rain to film to drip.
///
/// A flat top holds only a shallow film. Water that lands where the film is already full does not
/// stand any deeper: it runs off, and the caller sends it over the nearer end of the edge.
public struct WaterFilm: Equatable, Sendable {
    public struct Configuration: Equatable, Sendable {
        public var columnWidth: CGFloat
        /// The deepest water stands on a flat top. Rain that lands on a full film runs off.
        public var fullDepth: CGFloat
        /// How much the full depth varies along the edge, as a share of it, so that a full film
        /// has gentle swells and is not ruler-flat.
        public var unevenness: CGFloat
        /// Water no deeper than this clings where it landed, as beads do, and does not run.
        public var beadDepth: CGFloat
        /// How much of the difference between neighbouring columns evens out in a second.
        public var levelling: CGFloat
        /// Water standing deeper than this at an open end goes over it.
        public var brimDepth: CGFloat
        /// The share of what stands above the brim that goes over the end in a second.
        public var brimRate: CGFloat

        public init(
            columnWidth: CGFloat = 4,
            fullDepth: CGFloat = 3.2,
            unevenness: CGFloat = 0.4,
            beadDepth: CGFloat = 0.7,
            levelling: CGFloat = 5,
            brimDepth: CGFloat = 1.3,
            brimRate: CGFloat = 2.5
        ) {
            self.columnWidth = columnWidth
            self.fullDepth = fullDepth
            self.unevenness = unevenness
            self.beadDepth = beadDepth
            self.levelling = levelling
            self.brimDepth = brimDepth
            self.brimRate = brimRate
        }
    }

    /// Water that left the film over its ends, in square points.
    public struct Runoff: Equatable, Sendable {
        public var left: CGFloat = 0
        public var right: CGFloat = 0

        public init(left: CGFloat = 0, right: CGFloat = 0) {
            self.left = left
            self.right = right
        }

        public var total: CGFloat { left + right }
    }

    /// What one spell of settling did.
    public struct Settling: Equatable, Sendable {
        public var runoff = Runoff()
        /// Total depth that changed hands; near nothing means the film has come to rest.
        public var moved: CGFloat = 0
    }

    public let configuration: Configuration
    public private(set) var depths: [CGFloat]
    /// The most water each column holds; between `fullDepth * (1 - unevenness)` and `fullDepth`.
    public let limits: [CGFloat]

    /// - Parameter seed: Picks where the swells of a full film fall.
    public init(width: CGFloat, configuration: Configuration = Configuration(), seed: UInt64 = 0) {
        self.configuration = configuration
        let count = max(1, Int((max(width, 0) / configuration.columnWidth).rounded(.up)))
        depths = Array(repeating: 0, count: count)

        let unevenness = min(max(configuration.unevenness, 0), 1)
        var generator = SeededGenerator(seed: seed)
        let phases = (0..<3).map { _ in CGFloat.random(in: 0...(2 * .pi), using: &generator) }
        limits = (0..<count).map { index in
            let x = CGFloat(index) * configuration.columnWidth
            // Three overlapping waves of different lengths; together they stay within 0...1.
            let wave = 0.5
                + 0.25 * sin(x / 53 + phases[0])
                + 0.15 * sin(x / 131 + phases[1])
                + 0.10 * sin(x / 23 + phases[2])
            return configuration.fullDepth * (1 - unevenness * wave)
        }
    }

    public var columnCount: Int { depths.count }

    public var totalArea: CGFloat {
        depths.reduce(0, +) * configuration.columnWidth
    }

    public var isEmpty: Bool { totalArea < 0.01 }

    public func area(in ranges: [Range<Int>]) -> CGFloat {
        var sum: CGFloat = 0
        for range in ranges {
            for index in range.clamped(to: depths.indices) { sum += depths[index] }
        }
        return sum * configuration.columnWidth
    }

    /// Columns that lie entirely inside a stretch of the edge given relative to column 0.
    public func columnRange(forLocalRange range: ClosedRange<CGFloat>) -> Range<Int> {
        let width = configuration.columnWidth
        let lower = min(depths.count, max(0, Int((range.lowerBound / width).rounded(.up))))
        let upper = min(depths.count, max(0, Int((range.upperBound / width).rounded(.down))))
        return lower < upper ? lower..<upper : lower..<lower
    }

    /// Depth of the water at a point along the edge, in points.
    public func depth(atLocalX x: CGFloat) -> CGFloat {
        guard x.isFinite, !depths.isEmpty else { return 0 }
        let index = Int((x / configuration.columnWidth).rounded(.down))
        guard depths.indices.contains(index) else { return 0 }
        return depths[index]
    }

    /// Adds water around `x`, spread over three columns.
    ///
    /// - Parameter ledge: The columns water can lie on.
    /// - Returns: What did not fit, in square points: the film there is full, or there is no edge
    ///   under it. That water runs off.
    @discardableResult
    public mutating func add(_ area: CGFloat, atLocalX x: CGFloat, within ledge: Range<Int>) -> CGFloat {
        let kept = ledge.clamped(to: depths.indices)
        guard area > 0, !kept.isEmpty else { return max(area, 0) }
        let width = configuration.columnWidth
        let centre = min(max(Int((x / width).rounded(.down)), kept.lowerBound), kept.upperBound - 1)

        var left = area / width // As depth over one column.
        for (offset, weight) in [(0, CGFloat(0.5)), (-1, 0.25), (1, 0.25)] {
            let index = centre + offset
            guard kept.contains(index) else { continue }
            let taken = min(max(limits[index] - depths[index], 0), area / width * weight)
            depths[index] += taken
            left -= taken
        }
        // Whatever the neighbours had no room for the middle column may still take.
        if left > 0.0001 {
            let taken = min(max(limits[centre] - depths[centre], 0), left)
            depths[centre] += taken
            left -= taken
        }
        return max(left, 0) * width
    }

    /// Lets the water find its level for `dt` seconds. Water deeper than a bead runs towards
    /// shallower neighbours, and what stands above the brim at an open end goes over it.
    ///
    /// - Parameter ledge: The columns water can lie on. Both ends of it are open.
    public mutating func settle(_ dt: CGFloat, ledge: Range<Int>) -> Settling {
        var result = Settling()
        let kept = ledge.clamped(to: depths.indices)
        guard dt > 0, !kept.isEmpty else { return result }
        let width = configuration.columnWidth

        if kept.count > 1 {
            // Half the difference is the most that can move without the pair swapping places.
            let share = min(0.5, configuration.levelling * dt / 2)
            // One sweep each way, so the water is not carried along in the direction of the sweep.
            for pass in 0..<2 {
                var index = pass == 0 ? kept.lowerBound : kept.upperBound - 2
                while index >= kept.lowerBound, index < kept.upperBound - 1 {
                    let difference = depths[index] - depths[index + 1]
                    if abs(difference) > 0.02 {
                        let source = difference > 0 ? index : index + 1
                        let target = difference > 0 ? index + 1 : index
                        let free = depths[source] - configuration.beadDepth
                        if free > 0 {
                            let amount = min(free, abs(difference) * share)
                            depths[source] -= amount
                            depths[target] += amount
                            result.moved += amount
                        }
                    }
                    index += pass == 0 ? 1 : -1
                }
            }
        }

        let part = min(1, configuration.brimRate * dt)
        let first = kept.lowerBound
        let last = kept.upperBound - 1
        if depths[first] > configuration.brimDepth {
            let over = (depths[first] - configuration.brimDepth) * part
            depths[first] -= over
            result.runoff.left += over * width
        }
        if last != first, depths[last] > configuration.brimDepth {
            let over = (depths[last] - configuration.brimDepth) * part
            depths[last] -= over
            result.runoff.right += over * width
        }
        return result
    }

    /// Lowers the water everywhere by `depth` points, as drying does. What dries is gone.
    /// - Returns: How much went, in square points.
    @discardableResult
    public mutating func dry(by depth: CGFloat) -> CGFloat {
        guard depth > 0 else { return 0 }
        var gone: CGFloat = 0
        for index in depths.indices where depths[index] > 0 {
            let lowered = max(depths[index] - depth, 0)
            gone += depths[index] - lowered
            depths[index] = lowered
        }
        return gone * configuration.columnWidth
    }

    /// Slides all the water `columns` columns along the edge, as when the edge is jerked from
    /// under it. Positive is towards higher columns.
    ///
    /// - Parameter ledge: The columns water can lie on. Water pushed beyond them goes over that end.
    /// - Returns: What went over each end.
    public mutating func shift(by columns: Int, keeping ledge: Range<Int>) -> Runoff {
        var off = Runoff()
        guard columns != 0 else { return off }
        let kept = ledge.clamped(to: depths.indices)
        let width = configuration.columnWidth

        var shifted = [CGFloat](repeating: 0, count: depths.count)
        for index in depths.indices where depths[index] > 0 {
            let target = index + columns
            if kept.contains(target) {
                shifted[target] += depths[index]
            } else if target >= kept.upperBound {
                off.right += depths[index] * width
            } else {
                off.left += depths[index] * width
            }
        }
        depths = shifted
        return off
    }

    /// The same water on an edge that changed length, or whose left end moved. The water stays
    /// where it is on the screen.
    ///
    /// - Parameters:
    ///   - columns: How many columns the water moves relative to the edge's left end.
    ///   - ledge: The stretch of the new edge water can lie on, measured from its left end.
    /// - Returns: The new film, and what was left with no edge under it.
    public func refitted(
        toWidth width: CGFloat, movedBy columns: Int, keeping ledge: ClosedRange<CGFloat>, seed: UInt64
    ) -> (film: WaterFilm, runoff: Runoff) {
        var film = WaterFilm(width: width, configuration: configuration, seed: seed)
        let kept = film.columnRange(forLocalRange: ledge)
        var off = Runoff()
        for index in depths.indices where depths[index] > 0 {
            let target = index + columns
            if kept.contains(target) {
                film.depths[target] = min(film.depths[target] + depths[index], film.limits[target])
            } else if target >= kept.upperBound {
                off.right += depths[index] * configuration.columnWidth
            } else {
                off.left += depths[index] * configuration.columnWidth
            }
        }
        return (film, off)
    }
}

/// Rain water on the ground. It does not lie evenly: it gathers in a few shallow hollows, each
/// of which fills as rain lands in and around it and shows as a puddle that widens as it fills.
///
/// The hollows lie in the ground that can be seen. With the Dock along the bottom of the screen
/// that is only a short strip at either side of it, and each strip wide enough has a hollow of
/// its own: laid out across the whole width, most of them would be under the Dock for good.
public struct GroundPuddles: Equatable, Sendable {
    public struct Hollow: Equatable, Sendable {
        /// Where along the ground its middle is, in scene coordinates.
        public var center: CGFloat
        /// Half the width of the puddle when the hollow is full.
        public var halfWidth: CGFloat
        /// How much water it holds when full, in square points.
        public var capacity: CGFloat
        public internal(set) var volume: CGFloat = 0
        /// How wide the water was, from its middle to its edge, when whoever draws it was last
        /// told that it had changed.
        var announced: CGFloat = 0

        /// From 0, dry, to 1, full.
        public var fill: CGFloat { capacity > 0 ? min(max(volume / capacity, 0), 1) : 0 }

        /// Half the width of the water lying in it now. A puddle starts small and spreads.
        public var shownHalfWidth: CGFloat {
            fill < 0.02 ? 0 : halfWidth * (0.25 + 0.75 * fill.squareRoot())
        }

        /// Rain landing this far from its middle runs into it.
        public var catchment: CGFloat { halfWidth * 1.8 }
    }

    public private(set) var hollows: [Hollow] = []
    /// Changes whenever any puddle changes size, and when the hollows are laid out afresh.
    public private(set) var revision = 0
    /// The stretches of the ground that can be seen, which is where the hollows lie.
    public private(set) var stretches: [ClosedRange<CGFloat>]
    private let seed: UInt64

    /// A puddle narrower than this, from its middle to its edge, is not worth a hollow.
    static let smallestHalfWidth: CGFloat = 22
    /// Bare ground left at each end of a stretch.
    static let endMargin: CGFloat = 10

    /// - Parameter width: The width of the ground: the screen's. Until `setExposed` says
    ///   otherwise, all of it can be seen.
    public init(width: CGFloat, seed: UInt64) {
        self.seed = seed
        stretches = width > 0 ? [0...width] : []
        hollows = Self.hollows(in: stretches, seed: seed)
    }

    /// Hollows along each stretch, the same ones every time for the same stretches and seed.
    private static func hollows(in stretches: [ClosedRange<CGFloat>], seed: UInt64) -> [Hollow] {
        var generator = SeededGenerator(seed: seed)
        var result: [Hollow] = []
        for stretch in stretches {
            let end = stretch.upperBound - endMargin
            var cursor = stretch.lowerBound + endMargin
            var isFirst = true
            while true {
                // Mostly small ones, and now and then a wide one. One that would run past the end
                // of its stretch is made to fit, if a puddle worth the name still does.
                let size = CGFloat.random(in: 0...1, using: &generator)
                let halfWidth = min(26 + 58 * size * size, (end - cursor) / 2)
                guard halfWidth >= smallestHalfWidth else { break }
                if isFirst {
                    // The first lies wherever it fits near the start of its stretch.
                    cursor += .random(in: 0...min(end - cursor - 2 * halfWidth, 140), using: &generator)
                    isFirst = false
                }
                result.append(Hollow(center: cursor + halfWidth, halfWidth: halfWidth, capacity: halfWidth * 4.5))
                cursor += 2 * halfWidth + .random(in: 60...250, using: &generator)
            }
        }
        return result
    }

    public var isEmpty: Bool { !hollows.contains { $0.fill >= 0.02 } }

    /// Empties every hollow but those named.
    public mutating func empty(allBut kept: Set<Int>) {
        for index in hollows.indices where !kept.contains(index) && hollows[index].volume > 0 {
            hollows[index].volume = 0
            announce(index)
        }
    }

    public var totalVolume: CGFloat { hollows.reduce(0) { $0 + $1.volume } }

    /// Says so when a puddle is no longer the width it was last said to be. Water mostly comes
    /// and goes a little at a time, so it is what has built up since then that counts, not
    /// what the last drop did.
    private mutating func announce(_ index: Int) {
        let shown = hollows[index].shownHalfWidth
        let told = hollows[index].announced
        guard abs(shown - told) > 0.25 || (shown == 0) != (told == 0) else { return }
        hollows[index].announced = shown
        revision += 1
    }

    /// Says which stretches of the ground can be seen: the rest of it is under the Dock. When
    /// that changes, which is seldom, the hollows are laid out afresh in what can be seen now,
    /// each as full as the puddles were on the whole.
    public mutating func setExposed(_ visible: [ClosedRange<CGFloat>]) {
        guard visible != stretches else { return }
        let room = hollows.reduce(0) { $0 + $1.capacity }
        let share = room > 0 ? totalVolume / room : 0
        stretches = visible
        hollows = Self.hollows(in: visible, seed: seed)
        for index in hollows.indices {
            hollows[index].volume = hollows[index].capacity * share
            hollows[index].announced = hollows[index].shownHalfWidth
        }
        revision += 1
    }

    /// Water lands on the ground at `x`. It runs into the hollow it landed in the catchment of,
    /// if there is one; the rest of the ground soaks it up.
    /// - Returns: Whether a hollow took it.
    @discardableResult
    public mutating func add(_ area: CGFloat, at x: CGFloat) -> Bool {
        guard area > 0 else { return false }
        var best: (index: Int, distance: CGFloat)?
        for (index, hollow) in hollows.enumerated() {
            let distance = abs(x - hollow.center)
            guard distance <= hollow.catchment else { continue }
            if best == nil || distance < best!.distance { best = (index, distance) }
        }
        guard let best else { return false }
        hollows[best.index].volume = min(hollows[best.index].volume + area, hollows[best.index].capacity)
        announce(best.index)
        return true
    }

    /// Testing aid: every hollow is at once `share` full.
    public mutating func fill(toShare share: CGFloat) {
        for index in hollows.indices {
            hollows[index].volume = hollows[index].capacity * min(max(share, 0), 1)
            hollows[index].announced = hollows[index].shownHalfWidth
        }
        revision += 1
    }

    /// Every puddle loses `share` of what its hollow holds when full, as drying does.
    public mutating func dry(byShare share: CGFloat) {
        guard share > 0 else { return }
        for index in hollows.indices where hollows[index].volume > 0 {
            hollows[index].volume = max(hollows[index].volume - hollows[index].capacity * share, 0)
            announce(index)
        }
    }
}

/// All the rain water lying about on one screen: a film on every window top and on the Dock, and
/// puddles on the ground.
///
/// Water is a real thing lying on its edge, as settled snow is, and what happens to it follows
/// from what happens to the edge:
///
/// - Rain that lands on an edge joins the film there. The film finds its level, and once it is as
///   deep as a flat top holds, what lands on it runs off the nearer end in drips.
/// - A drip falls to whatever is below it and joins the water there.
/// - An edge that moves carries its water with it. Jerk the edge harder than the water can hold
///   on and it is left behind: it slides the other way and what reaches the end goes over it.
/// - When the rain has stopped everything dries.
///
/// Pure logic in scene coordinates (origin bottom-left, y up).
public struct RainWater {
    public struct Configuration: Sendable {
        public var windowFilm = WaterFilm.Configuration()
        public var dockFilm = WaterFilm.Configuration(fullDepth: 2.6, brimDepth: 1.1)
        /// What one raindrop adds to the water where it lands, in square points.
        public var dropArea: CGFloat = 0.6
        /// The share of the rain landing in a hollow's catchment that ends up in its puddle.
        public var groundShare: CGFloat = 0.1
        /// How big a drip from the end of an edge is, in square points.
        public var dripArea: ClosedRange<CGFloat> = 9...16
        /// The biggest a drip gets when water is coming off faster than drips of the usual size can carry.
        public var largestDrip: CGFloat = 44
        /// Most drips one end lets go in one step.
        public var dripsPerStep = 2
        /// What drops of water fall under, in points per second squared.
        public var gravity: CGFloat = 1700
        public var grip = RestingLoad.Grip()
        /// Seconds a full film takes to dry once the rain has stopped.
        public var dryTime: CGFloat = 42
        /// Most drops a single spill breaks into.
        public var maxSpillDrops = 14

        public init() {}
    }

    public struct FilmState {
        public internal(set) var surface: Surface
        public internal(set) var film: WaterFilm
        /// Changes whenever the film's shape or visible stretches change.
        public internal(set) var revision = 0
        /// Changes only when the film was disturbed: its edge moved or was covered, or it was jerked.
        public internal(set) var disturbance = 0
        /// How far the water has slid along the edge beyond the whole columns already moved, in points.
        public internal(set) var offset: CGFloat = 0
        var exposedColumns: [Range<Int>] = []
        var ledgeColumns: Range<Int> = 0..<0
        var seed: UInt64 = 0
        var motion: LedgeMotion?
        var load = RestingLoad()
        /// Water owed to each end, saved up until there is enough for a drip, and how big the next drip is.
        var owedLeft: CGFloat = 0
        var owedRight: CGFloat = 0
        var nextLeft: CGFloat = 0
        var nextRight: CGFloat = 0
        var isSettling = false

        /// How much of the water is on stretches that can be seen, in square points.
        public var visibleArea: CGFloat { film.area(in: exposedColumns) }
        public var isInMotion: Bool { motion != nil }
    }

    /// A drop of water in the air: where it leaves from, how it sets off, and where and when it lands.
    public struct Drop: Equatable, Sendable {
        public var start: CGPoint
        public var velocity: CGVector
        public var end: CGPoint
        /// Seconds from start to end.
        public var duration: CGFloat
        public var area: CGFloat
        /// Whether it comes down on something, and so makes a ring there.
        public var lands: Bool

        /// Where it is `time` seconds after setting off, falling under `gravity`.
        public func position(at time: CGFloat, gravity: CGFloat) -> CGPoint {
            let t = min(max(time, 0), duration)
            return CGPoint(x: start.x + velocity.dx * t, y: start.y + velocity.dy * t - gravity * t * t / 2)
        }
    }

    private struct Arrival {
        var time: CGFloat
        var owner: Surface.Owner
        var x: CGFloat
        var area: CGFloat
    }

    public var configuration: Configuration
    public private(set) var size: CGSize
    public private(set) var surfaces: [Surface] = []
    public private(set) var films: [Surface.Owner: FilmState] = [:]
    public private(set) var puddles: GroundPuddles
    public private(set) var time: CGFloat = 0
    /// The rain has stopped: everything dries, and is gone in under a minute.
    public var isDrying = false
    /// It has turned cold: the water is ice. It neither runs nor drips, and a jerk does not move it.
    public var isFrozen = false

    private var drops: [Drop] = []
    private var arrivals: [Arrival] = []
    private var rng: SeededGenerator
    private let seed: UInt64

    public init(size: CGSize, configuration: Configuration = Configuration(), seed: UInt64 = UInt64.random(in: 1...UInt64.max)) {
        self.size = size
        self.configuration = configuration
        self.seed = seed
        rng = SeededGenerator(seed: seed)
        puddles = GroundPuddles(width: size.width, seed: seed)
    }

    // MARK: - Queries

    /// All the water on window tops and the Dock, in square points.
    public var totalFilmArea: CGFloat {
        films.values.reduce(0) { $0 + $1.film.totalArea }
    }

    /// Whether the water on any edge is on the move with its window, or sliding along it.
    public var hasMotion: Bool {
        films.values.contains { $0.motion != nil }
    }

    /// Whether there is no water anywhere, lying or falling.
    public var isDry: Bool {
        totalFilmArea < 0.5 && puddles.isEmpty && arrivals.isEmpty && drops.isEmpty
    }

    /// How deep the water lies on an edge at `x`, in points. Scene coordinates.
    public func depth(on owner: Surface.Owner, at x: CGFloat) -> CGFloat {
        guard let state = films[owner] else { return 0 }
        return state.film.depth(atLocalX: x - state.surface.originX - state.offset)
    }

    // MARK: - Lifecycle

    public mutating func resize(to newSize: CGSize) {
        guard newSize != size else { return }
        size = newSize
        puddles = GroundPuddles(width: newSize.width, seed: seed)
        if let ground = surfaces.first(where: { $0.owner == .ground }) { puddles.setExposed(ground.exposed) }
    }

    /// Takes away the water on the window tops and the Dock, and the puddles other than those
    /// named, and leaves those puddles as they are.
    public mutating func reset(keepingPuddles kept: Set<Int>) {
        films.removeAll()
        arrivals.removeAll()
        drops.removeAll()
        puddles.empty(allBut: kept)
    }

    /// Dries everything at once.
    public mutating func reset() {
        films.removeAll()
        arrivals.removeAll()
        drops.removeAll()
        puddles = GroundPuddles(width: size.width, seed: seed)
        if let ground = surfaces.first(where: { $0.owner == .ground }) { puddles.setExposed(ground.exposed) }
    }

    // MARK: - Surfaces

    /// Replaces the edges water can lie on.
    ///
    /// - Parameter velocities: Speed of each moved edge in points per second, scene coordinates.
    public mutating func setSurfaces(_ newSurfaces: [Surface], velocities: [Surface.Owner: CGVector] = [:]) {
        var incoming: [Surface.Owner: Surface] = [:]
        for surface in newSurfaces { incoming[surface.owner] = surface }

        for owner in Array(films.keys) {
            guard var state = films.removeValue(forKey: owner) else { continue }

            guard let surface = incoming[owner] else {
                // The edge has gone, and its water falls from where it was.
                pour(state.visibleArea, from: state, velocity: .zero)
                continue
            }

            let previous = state.surface
            let moved = abs(surface.originX - previous.originX) > 0.5 || abs(surface.y - previous.y) > 0.5
            let resized = abs(surface.width - previous.width) > 0.5
            state.surface = surface

            if resized {
                // To stay put on the screen the water moves along the columns, against the way the left end went.
                let width = state.film.configuration.columnWidth
                let total = state.offset - (surface.originX - previous.originX)
                let columns = Int((total / width).rounded())
                state.offset = total - CGFloat(columns) * width
                let support = surface.support
                let result = state.film.refitted(
                    toWidth: surface.width, movedBy: columns,
                    keeping: (support.lowerBound - surface.originX)...(support.upperBound - surface.originX),
                    seed: state.seed
                )
                state.film = result.film
                state.owedLeft += result.runoff.left
                state.owedRight += result.runoff.right
            }
            state.ledgeColumns = Self.ledgeColumns(of: surface, in: state.film)
            state.exposedColumns = Self.exposedColumns(of: surface, in: state.film)

            if moved || resized, case .window = owner, !isFrozen {
                var measured = velocities[owner] ?? .zero
                // An edge that only changed length did not move sideways under its water.
                if resized { measured.dx = 0 }
                var motion = state.motion ?? LedgeMotion(at: time)
                motion.read(measured, at: time)
                state.motion = motion
            }

            state.isSettling = true
            state.revision += 1
            if moved || resized || surface.exposed != previous.exposed { state.disturbance += 1 }
            films[owner] = state
        }

        surfaces = newSurfaces
        puddles.setExposed(incoming[.ground]?.exposed ?? [])
    }

    // MARK: - Water arriving

    /// Rain, or anything else wet, lands on an edge.
    /// - Parameters:
    ///   - area: How much, in square points.
    ///   - x: Where along the edge, in scene coordinates.
    public mutating func land(_ area: CGFloat, on owner: Surface.Owner, at x: CGFloat) {
        guard area > 0, !isFrozen else { return }
        if owner == .ground {
            puddles.add(area, at: x)
            return
        }
        guard let surface = surfaces.first(where: { $0.owner == owner }) else { return }
        // Taken out while it is changed, so that its columns are changed where they are and not copied.
        var state = films.removeValue(forKey: owner) ?? makeFilmState(for: surface)
        let local = x - surface.originX - state.offset
        let spare = state.film.add(area, atLocalX: local, within: state.ledgeColumns)
        if spare > 0 {
            // A full film sheds what lands on it over the nearer end.
            let support = surface.support
            if x - support.lowerBound <= support.upperBound - x {
                state.owedLeft += spare
            } else {
                state.owedRight += spare
            }
        }
        if spare < area { state.revision += 1 }
        state.isSettling = true
        films[owner] = state
    }

    /// A shower of rain over `seconds`: each drop's lane lands that share of a drop where it ends.
    /// - Parameter lanes: Where each lane ends, which edge that is on, and how many times a second a drop comes down it.
    public mutating func rain(_ lanes: [(owner: Surface.Owner, x: CGFloat, rate: CGFloat)], for seconds: CGFloat) {
        guard seconds > 0, !isFrozen else { return }
        for lane in lanes {
            let area = configuration.dropArea * lane.rate * seconds
            land(lane.owner == .ground ? area * configuration.groundShare : area, on: lane.owner, at: lane.x)
        }
    }

    private mutating func makeFilmState(for surface: Surface) -> FilmState {
        let filmSeed = UInt64.random(in: 1...UInt64.max, using: &rng)
        let film = WaterFilm(
            width: surface.width,
            configuration: surface.owner == .dock ? configuration.dockFilm : configuration.windowFilm,
            seed: filmSeed
        )
        var state = FilmState(surface: surface, film: film)
        state.seed = filmSeed
        state.ledgeColumns = Self.ledgeColumns(of: surface, in: film)
        state.exposedColumns = Self.exposedColumns(of: surface, in: film)
        state.nextLeft = .random(in: configuration.dripArea, using: &rng)
        state.nextRight = .random(in: configuration.dripArea, using: &rng)
        return state
    }

    // MARK: - Stepping

    /// Advances everything by `deltaTime` seconds.
    public mutating func step(deltaTime: CGFloat) {
        let dt = min(max(deltaTime, 0), 1.0 / 20.0)
        guard dt > 0 else { return }
        time += dt

        if !arrivals.isEmpty {
            let due = arrivals.filter { $0.time <= time }
            if !due.isEmpty {
                arrivals.removeAll { $0.time <= time }
                for arrival in due { land(arrival.area, on: arrival.owner, at: arrival.x) }
            }
        }
        guard !isFrozen || isDrying else { return }

        for owner in Array(films.keys) {
            guard var state = films.removeValue(forKey: owner) else { continue }

            if !isFrozen {
                if var motion = state.motion {
                    let moved = state.load.advance(by: dt, to: time, on: &motion)
                    if moved.slide != 0, slide(&state, by: moved.slide) {
                        state.revision += 1
                        state.disturbance += 1
                        state.isSettling = true
                    }
                    state.motion = (motion.isAtRest && state.load.isAtRest) ? nil : motion
                }
                if state.isSettling {
                    let settling = state.film.settle(dt, ledge: state.ledgeColumns)
                    state.owedLeft += settling.runoff.left
                    state.owedRight += settling.runoff.right
                    if settling.moved > 0.005 || settling.runoff.total > 0 {
                        state.revision += 1
                    } else {
                        state.isSettling = false
                    }
                }
                drip(&state)
            }

            if isDrying {
                let depth = state.film.configuration.fullDepth * dt / max(configuration.dryTime, 0.1)
                if state.film.dry(by: depth) > 0 { state.revision += 1 }
                state.owedLeft = 0
                state.owedRight = 0
            }
            // A film that has dried right out is forgotten, unless its window is in the middle of something.
            if state.film.isEmpty, state.motion == nil, !state.isSettling || isDrying,
               state.owedLeft + state.owedRight < 0.01 {
                continue
            }
            films[owner] = state
        }

        if isDrying { puddles.dry(byShare: dt / max(configuration.dryTime, 0.1)) }
    }

    /// The drops that set off since this was last asked, for whoever draws them.
    public mutating func drainDrops() -> [Drop] {
        defer { drops.removeAll(keepingCapacity: true) }
        return drops
    }

    // MARK: - Leaving an edge

    /// Lets go of the drips an edge owes, from whichever of its ends they are owed to.
    private mutating func drip(_ state: inout FilmState) {
        guard state.owedLeft > 0 || state.owedRight > 0 else { return }
        (state.owedLeft, state.nextLeft) = release(state.owedLeft, next: state.nextLeft, from: state.surface, atRight: false)
        (state.owedRight, state.nextRight) = release(state.owedRight, next: state.nextRight, from: state.surface, atRight: true)
    }

    /// Lets go of as many drips as one end owes and may let go in one step.
    /// - Returns: What it still owes, and how big its next drip is.
    private mutating func release(
        _ owed: CGFloat, next: CGFloat, from surface: Surface, atRight: Bool
    ) -> (owed: CGFloat, next: CGFloat) {
        var owed = owed
        var next = next
        let support = surface.support
        var released = 0
        while owed >= next, released < configuration.dripsPerStep {
            // When water is coming off faster than drips of the usual size can carry, the drips grow.
            let area = owed > next * 4 ? min(owed / 2, configuration.largestDrip) : next
            owed -= area
            next = .random(in: configuration.dripArea, using: &rng)
            released += 1

            // A drip from a corner that is out of sight falls unseen.
            guard endIsInSight(of: surface, atRight: atRight) else { continue }
            // It runs round the corner and falls from just beside the edge.
            let x = atRight
                ? max(support.upperBound, surface.originX + surface.width) + 1.5
                : min(support.lowerBound, surface.originX) - 1.5
            launch(
                area, from: CGPoint(x: x, y: surface.y - 2),
                velocity: CGVector(dx: (atRight ? 1 : -1) * .random(in: 0...6, using: &rng), dy: 0),
                leaving: surface.owner
            )
        }
        // What an end is owed cannot pile up without limit.
        return (min(owed, configuration.largestDrip * 4), next)
    }

    /// Whether the corner at one end of an edge can be seen, and with it a drip leaving it.
    private func endIsInSight(of surface: Surface, atRight: Bool) -> Bool {
        let support = surface.support
        if atRight {
            guard let last = surface.exposed.last else { return false }
            return last.upperBound >= support.upperBound - 1 && surface.originX + surface.width < size.width - 1
        }
        guard let first = surface.exposed.first else { return false }
        return first.lowerBound <= support.lowerBound + 1 && surface.originX > 1
    }

    /// Slides a film along its edge by `distance` points. What goes past either end is thrown off it.
    /// - Returns: Whether the film changed.
    private mutating func slide(_ state: inout FilmState, by distance: CGFloat) -> Bool {
        let width = state.film.configuration.columnWidth
        let total = state.offset + distance
        let columns = Int((total / width).rounded())
        state.offset = total - CGFloat(columns) * width
        guard columns != 0, !state.film.isEmpty else { return false }

        let off = state.film.shift(by: columns, keeping: state.ledgeColumns)
        // It goes over the end at the speed the water was sliding, not the speed of the window.
        let velocity = CGVector(dx: state.load.velocity.dx, dy: max(state.motion?.velocity.dy ?? 0, 0))
        spill(off.left, from: state.surface, atRight: false, velocity: velocity)
        spill(off.right, from: state.surface, atRight: true, velocity: velocity)
        return true
    }

    /// Water thrown off one end of an edge, as a burst of drops: a spray of many small ones, so
    /// that a window jerked in the rain is seen to throw its water off.
    private mutating func spill(_ area: CGFloat, from surface: Surface, atRight: Bool, velocity: CGVector) {
        guard area > 0.5 else { return }
        let count = min(max(Int(area / 4), 2), configuration.maxSpillDrops)
        let support = surface.support
        let x = atRight ? support.upperBound : support.lowerBound
        var carried = velocity
        carried.dx = min(max(carried.dx, -700), 700)
        for _ in 0..<count {
            launch(
                area / CGFloat(count),
                from: CGPoint(
                    x: x + (atRight ? 1 : -1) * .random(in: 0...10, using: &rng),
                    y: surface.y + .random(in: 0...3, using: &rng)
                ),
                velocity: CGVector(
                    dx: carried.dx * .random(in: 0.7...1.1, using: &rng) + .random(in: -35...35, using: &rng),
                    dy: carried.dy * 0.3 + .random(in: 20...150, using: &rng)
                ),
                leaving: surface.owner
            )
        }
    }

    /// The water on an edge that has gone falls from where it was, as a scatter of drops.
    private mutating func pour(_ area: CGFloat, from state: FilmState, velocity: CGVector) {
        guard area > 0.5 else { return }
        let width = state.film.configuration.columnWidth
        let count = min(max(Int(area / 12), 1), configuration.maxSpillDrops)
        let wet = state.exposedColumns.flatMap { Array($0) }.filter { state.film.depths[$0] > 0.05 }
        guard !wet.isEmpty else { return }
        for _ in 0..<count {
            let column = wet[Int.random(in: 0..<wet.count, using: &rng)]
            launch(
                area / CGFloat(count),
                from: CGPoint(x: state.surface.originX + (CGFloat(column) + 0.5) * width, y: state.surface.y + 1),
                velocity: CGVector(dx: velocity.dx + .random(in: -15...15, using: &rng), dy: .random(in: -10...25, using: &rng)),
                leaving: state.surface.owner
            )
        }
    }

    /// Sets a drop falling, works out where it comes down, and books the water in for when it does.
    private mutating func launch(_ area: CGFloat, from start: CGPoint, velocity: CGVector, leaving owner: Surface.Owner) {
        let landing = Self.landing(
            from: start, velocity: velocity, gravity: configuration.gravity,
            surfaces: surfaces, ignoring: owner, bottom: -20
        )
        drops.append(Drop(
            start: start, velocity: velocity, end: landing.point, duration: landing.time,
            area: area, lands: landing.owner != nil
        ))
        if let landedOn = landing.owner {
            arrivals.append(Arrival(time: time + landing.time, owner: landedOn, x: landing.point.x, area: area))
        }
    }

    /// Follows a drop thrown from `start` at `velocity` and falling under `gravity`, and finds
    /// where it comes down.
    ///
    /// - Parameters:
    ///   - ignored: An edge it cannot come down on: the one it has just left.
    ///   - bottom: How far below the screen it is followed if nothing is in its way.
    /// - Returns: Where and after how long, and on which edge: nil if it left the screen.
    public static func landing(
        from start: CGPoint, velocity: CGVector, gravity: CGFloat,
        surfaces: [Surface], ignoring ignored: Surface.Owner?, bottom: CGFloat
    ) -> (point: CGPoint, time: CGFloat, owner: Surface.Owner?) {
        let g = max(gravity, 1)
        /// Seconds until the drop, having gone over the top of its arc if it was thrown upward, is at height `y`.
        func time(toReach y: CGFloat) -> CGFloat {
            let fall = max(start.y - y, 0)
            return (velocity.dy + (velocity.dy * velocity.dy + 2 * g * fall).squareRoot()) / g
        }

        var best: (point: CGPoint, time: CGFloat, owner: Surface.Owner?)?
        for surface in surfaces where surface.owner != ignored && surface.y < start.y {
            let t = time(toReach: surface.y)
            let x = start.x + velocity.dx * t
            guard surface.exposed.contains(where: { $0.contains(x) }) else { continue }
            if best == nil || t < best!.time {
                best = (CGPoint(x: x, y: surface.y), t, surface.owner)
            }
        }
        if let best { return best }
        let t = time(toReach: bottom)
        return (CGPoint(x: start.x + velocity.dx * t, y: bottom), t, nil)
    }

    // MARK: - Helpers

    /// Testing aid: lays water `depth` points deep along every visible stretch of every window top,
    /// and fills the puddles on the ground to match.
    public mutating func layDown(depth: CGFloat) {
        puddles.fill(toShare: depth / max(configuration.windowFilm.fullDepth, 0.1))
        for surface in surfaces {
            guard case .window = surface.owner, !surface.exposed.isEmpty else { continue }
            let width = (films[surface.owner]?.film ?? WaterFilm(width: surface.width)).configuration.columnWidth
            for stretch in surface.exposed {
                var x = stretch.lowerBound + width / 2
                while x < stretch.upperBound {
                    land(depth * width, on: surface.owner, at: x)
                    x += width
                }
            }
            if var state = films[surface.owner] {
                state.disturbance += 1
                films[surface.owner] = state
            }
        }
    }

    private static func ledgeColumns(of surface: Surface, in film: WaterFilm) -> Range<Int> {
        let support = surface.support
        return film.columnRange(forLocalRange: (support.lowerBound - surface.originX)...(support.upperBound - surface.originX))
    }

    private static func exposedColumns(of surface: Surface, in film: WaterFilm) -> [Range<Int>] {
        surface.exposed
            .map { film.columnRange(forLocalRange: ($0.lowerBound - surface.originX)...($0.upperBound - surface.originX)) }
            .filter { !$0.isEmpty }
    }
}
