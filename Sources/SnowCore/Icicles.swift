import CoreGraphics
import Foundation

/// The underside of a window: the edge icicles hang from.
///
/// Like `Surface`, the same shape is used in global display coordinates (y down), which is what
/// `EaveComputer` produces, and in a screen's scene coordinates (origin bottom-left, y up).
public struct Eave: Equatable, Sendable {
    public var owner: Surface.Owner
    /// Height of the window's bottom edge.
    public var y: CGFloat
    /// Left end of the window's bottom edge, even where it is off-screen.
    public var originX: CGFloat
    /// Full width of the edge.
    public var width: CGFloat
    /// The stretches an icicle can hang from and be seen: on this screen, with clear room below,
    /// and not behind a window in front. Sorted, non-overlapping. Empty when the whole edge is
    /// out of sight: what hangs from it waits.
    public var exposed: [ClosedRange<CGFloat>]

    public init(owner: Surface.Owner, y: CGFloat, originX: CGFloat, width: CGFloat, exposed: [ClosedRange<CGFloat>]) {
        self.owner = owner
        self.y = y
        self.originX = originX
        self.width = width
        self.exposed = exposed
    }

    /// Converts from global display coordinates to the scene coordinates of `screen`.
    public func inScene(of screen: CGRect) -> Eave {
        Eave(
            owner: owner,
            y: screen.maxY - y,
            originX: originX - screen.minX,
            width: width,
            exposed: exposed.map { ($0.lowerBound - screen.minX)...($0.upperBound - screen.minX) }
        )
    }
}

public struct EaveOptions: Equatable, Sendable {
    /// Height of the menu bar. A window bottom at or above its lower edge has nothing to show.
    public var topInset: CGFloat
    /// Kept clear at each end of a window's bottom edge, where the corner curves away.
    public var cornerInset: CGFloat
    /// The clear room an icicle needs below the edge, in points: the longest one, and a little over.
    public var drop: CGFloat
    /// Exposed stretches narrower than this are dropped.
    public var minimumSegmentWidth: CGFloat
    /// The Dock on this screen, if it is showing along the bottom. It is in front of every window.
    public var dock: DockGeometry?

    public init(
        topInset: CGFloat = 0, cornerInset: CGFloat = 12, drop: CGFloat = 40,
        minimumSegmentWidth: CGFloat = 16, dock: DockGeometry? = nil
    ) {
        self.topInset = topInset
        self.cornerInset = cornerInset
        self.drop = drop
        self.minimumSegmentWidth = minimumSegmentWidth
        self.dock = dock
    }
}

public enum EaveComputer {
    /// Works out where icicles can hang on one screen.
    ///
    /// - Parameters:
    ///   - windows: Tracked windows, front to back, in global display coordinates.
    ///   - screen: The screen's frame in the same coordinates.
    /// - Returns: One eave for each window whose bottom edge is on this screen with room below
    ///   it, front to back, in global display coordinates. An eave that is wholly behind other
    ///   windows is included, with nothing exposed.
    public static func eaves(
        for windows: [WindowInfo], screen: CGRect, options: EaveOptions = EaveOptions()
    ) -> [Eave] {
        var result: [Eave] = []

        for (index, window) in windows.enumerated() {
            let bounds = window.bounds
            let edgeY = bounds.maxY

            // Below the menu bar, and with room under it before the bottom of the screen.
            guard edgeY > screen.minY + options.topInset + 8, edgeY + options.drop <= screen.maxY else { continue }

            let lower = max(bounds.minX + options.cornerInset, screen.minX)
            let upper = min(bounds.maxX - options.cornerInset, screen.maxX)
            guard upper - lower >= options.minimumSegmentWidth else { continue }

            // Any window in front that reaches into the room below the edge hides what hangs there.
            var cuts: [ClosedRange<CGFloat>] = []
            for occluder in windows[..<index] {
                let other = occluder.bounds
                guard other.minY < edgeY + options.drop, other.maxY > edgeY - 1,
                      other.maxX > lower, other.minX < upper else { continue }
                cuts.append((other.minX - 2)...(other.maxX + 2))
            }
            if let dock = options.dock, edgeY + options.drop > dock.topY, edgeY < screen.maxY {
                cuts.append(dock.keepClear)
            }

            let exposed = SurfaceComputer.subtract(cuts, from: lower...upper)
                .filter { $0.upperBound - $0.lowerBound >= options.minimumSegmentWidth }

            result.append(Eave(
                owner: .window(window.id), y: edgeY, originX: bounds.minX, width: bounds.width, exposed: exposed
            ))
        }
        return result
    }
}

/// One icicle hanging from an eave.
public struct Icicle: Equatable, Sendable {
    /// Where along the eave its root is, measured from the window's left end.
    public var x: CGFloat
    /// How long it gets, given time.
    public var fullLength: CGFloat
    /// How wide its root is when it is full grown.
    public var fullWidth: CGFloat
    /// How quickly it grows next to its neighbours.
    public var pace: CGFloat
    /// How far its tip hangs to one side of its root, as a share of its length.
    public var lean: CGFloat
    /// How firmly it is frozen on, next to its neighbours: no two break at quite the same jolt.
    public var hold: CGFloat = 1
    /// How far jerks that did not quite break it have weakened it, from 0 to 1. It freezes firm
    /// again as it grows.
    public var wear: CGFloat = 0
    /// How long it is now.
    public var length: CGFloat = 0

    /// How wide its root is now: an icicle thickens as it lengthens.
    public var width: CGFloat {
        fullWidth * (0.45 + 0.55 * min(length / max(fullLength, 1), 1))
    }
}

/// The icicles along one eave. Where each hangs and how long it can get is decided once, from a
/// seed; from then on they only lengthen, melt back, or break off.
public struct IcicleRow: Equatable, Sendable {
    public struct Configuration: Equatable, Sendable {
        /// The longest and shortest an icicle gets when full grown.
        public var longest: CGFloat
        public var shortest: CGFloat
        /// The gap between one icicle and the next.
        public var spacing: ClosedRange<CGFloat>
        /// How fast the longest grows in ordinary snowfall, in points per second.
        public var growth: CGFloat
        /// Kept clear at each end of the eave.
        public var endInset: CGFloat
        /// How hard a jerk an icicle of middling length stands: how quickly its window changes
        /// speed, in points per second squared. A full-grown one breaks at a little over half of
        /// this, and a short one stands half as much again.
        ///
        /// Like the grip of settled snow this is far more than anything real, because a window is
        /// thrown about far harder for its size than a real roof. The weakest icicle holds on a
        /// little better than snow does, so whatever leaves the snow lying leaves every icicle hanging.
        public var snapPull: CGFloat
        /// How quickly a jerk that comes near to breaking an icicle weakens it, as a share of its
        /// strength for each second of such jerking.
        public var weakening: CGFloat

        public init(
            longest: CGFloat = 34, shortest: CGFloat = 5, spacing: ClosedRange<CGFloat> = 7...26,
            growth: CGFloat = 0.2, endInset: CGFloat = 14, snapPull: CGFloat = 40000, weakening: CGFloat = 1.7
        ) {
            self.longest = longest
            self.shortest = shortest
            self.spacing = spacing
            self.growth = growth
            self.endInset = endInset
            self.snapPull = snapPull
            self.weakening = weakening
        }

        /// No jerk gentler than this breaks an icicle or weakens one: it is what the weakest
        /// full-grown one stands when it is sound.
        public var gentlestBreak: CGFloat { snapPull * 0.45 }
    }

    public let configuration: Configuration
    public private(set) var icicles: [Icicle] = []
    /// Changes whenever the row has changed enough to be drawn again.
    public private(set) var revision = 0
    private var changeOwed: CGFloat = 0

    public init(width: CGFloat, seed: UInt64, configuration: Configuration = Configuration()) {
        self.configuration = configuration
        var generator = SeededGenerator(seed: seed)
        var cursor = configuration.endInset + .random(in: 0...12, using: &generator)
        while cursor < width - configuration.endInset {
            // Mostly short ones, with a long one here and there.
            let size = CGFloat.random(in: 0...1, using: &generator)
            let full = configuration.shortest + (configuration.longest - configuration.shortest) * size * size
            icicles.append(Icicle(
                x: cursor,
                fullLength: full,
                fullWidth: 2.6 + full * 0.12,
                pace: .random(in: 0.6...1.2, using: &generator),
                lean: .random(in: -0.1...0.1, using: &generator),
                hold: .random(in: 0.75...1.25, using: &generator)
            ))
            cursor += .random(in: configuration.spacing, using: &generator)
        }
    }

    /// Whether nothing worth drawing hangs here.
    public var isBare: Bool { !icicles.contains { $0.length >= 1 } }

    public var longestNow: CGFloat { icicles.map(\.length).max() ?? 0 }

    public var totalLength: CGFloat { icicles.reduce(0) { $0 + $1.length } }

    /// Lengthens every icicle for `dt` seconds. A `rate` of 1 is ordinary snowfall.
    public mutating func grow(_ dt: CGFloat, rate: CGFloat) {
        guard dt > 0, rate > 0 else { return }
        var most: CGFloat = 0
        for index in icicles.indices where icicles[index].length < icicles[index].fullLength {
            let icicle = icicles[index]
            // A long one grows faster than a short one, so that they are all part grown together.
            let speed = configuration.growth * rate * icicle.pace * (icicle.fullLength / configuration.longest).squareRoot()
            let grown = min(speed * dt, icicle.fullLength - icicle.length)
            icicles[index].length += grown
            most = max(most, grown)
        }
        // And any that a jerk has cracked freeze firm again.
        for index in icicles.indices where icicles[index].wear > 0 {
            icicles[index].wear = max(icicles[index].wear - dt * rate / 60, 0)
        }
        note(most)
    }

    /// Shortens every icicle by `length` points, as a thaw does.
    /// - Returns: How much length went in all.
    @discardableResult
    public mutating func melt(by length: CGFloat) -> CGFloat {
        guard length > 0 else { return 0 }
        var gone: CGFloat = 0
        for index in icicles.indices where icicles[index].length > 0 {
            let lost = min(length, icicles[index].length)
            icicles[index].length -= lost
            gone += lost
        }
        if gone > 0 { note(length) }
        return gone
    }

    /// How hard a jerk an icicle stands before it breaks, in points per second squared. A long
    /// one has more weight hanging from its root than a short one, and goes first.
    public func strength(of icicle: Icicle) -> CGFloat {
        configuration.snapPull * icicle.hold * (1 - icicle.wear)
            * (1.5 - 0.9 * min(icicle.length / max(configuration.longest, 1), 1))
    }

    /// Breaks off the icicles that a jerk is too much for, leaving a stub at the root of each.
    /// - Parameters:
    ///   - pull: How hard the eave was jerked: how quickly it changed speed, in points per second
    ///     squared. Nil breaks every one long enough to break.
    ///   - duration: How long the jerk went on, in seconds. It is what weakens those that held.
    /// - Returns: The pieces that came away, each as long as what broke off.
    public mutating func snap(over pull: CGFloat? = nil, lasting duration: CGFloat = 0, leaving stub: CGFloat = 1.5) -> [Icicle] {
        var pieces: [Icicle] = []
        for index in icicles.indices where icicles[index].length > stub + 2 {
            if let pull {
                guard pull >= configuration.gentlestBreak else { continue }
                let strength = strength(of: icicles[index])
                if pull < strength {
                    // A jerk that came near to breaking it leaves it weaker for the next one, so
                    // that shaking a window for longer brings more of them down.
                    if pull > strength * 0.6 {
                        icicles[index].wear = min(icicles[index].wear + configuration.weakening * max(duration, 0), 0.6)
                    }
                    continue
                }
            }
            icicles[index].wear = 0
            var piece = icicles[index]
            piece.length -= stub
            pieces.append(piece)
            icicles[index].length = stub
        }
        if !pieces.isEmpty { revision += 1 }
        return pieces
    }

    /// The same icicles under an eave that changed length, or whose left end moved. Each stays
    /// where it is on the screen, and one left with no eave over it is gone.
    /// - Parameter shift: How far the icicles move relative to the eave's left end, in points.
    public mutating func refit(toWidth width: CGFloat, shiftedBy shift: CGFloat) {
        for index in icicles.indices { icicles[index].x += shift }
        icicles.removeAll { $0.x < configuration.endInset || $0.x > width - configuration.endInset }
        revision += 1
    }

    private mutating func note(_ change: CGFloat) {
        changeOwed += change
        if changeOwed >= 0.3 {
            changeOwed = 0
            revision += 1
        }
    }
}

/// All the icicles on one screen.
///
/// Icicles grow under a window while snow lies on top of it and it is snowing. They ride along
/// with the window however far it is moved. Jerk it harder than snow would hold on and the
/// longest break off and fall; the harder the jerk, the more of them go. In a thaw they drip and
/// shorten until they are gone.
///
/// Pure logic in scene coordinates (origin bottom-left, y up).
public struct IceField {
    public struct Configuration: Sendable {
        public var row = IcicleRow.Configuration()
        /// What broken icicles and drips fall under, in points per second squared.
        public var gravity: CGFloat = 1700
        /// Seconds between one drip and the next from a row of melting icicles, at its quickest.
        public var dripInterval: ClosedRange<CGFloat> = 0.35...1.1

        public init() {}
    }

    public struct RowState {
        public internal(set) var eave: Eave
        public internal(set) var row: IcicleRow
        /// Changes when the row was disturbed: its eave moved or was covered, or icicles broke off.
        public internal(set) var disturbance = 0
        var seed: UInt64
        var motion: LedgeMotion?
        var nextDrip: CGFloat = 0

        public var isInMotion: Bool { motion != nil }
    }

    /// An icicle that has broken off: what it looked like, how it set off, and where it comes down.
    public struct Shard: Equatable, Sendable {
        /// Where its root was, in scene coordinates.
        public var root: CGPoint
        public var length: CGFloat
        public var width: CGFloat
        public var lean: CGFloat
        public var velocity: CGVector
        /// Where its tip comes down, and after how long.
        public var landing: CGPoint
        public var duration: CGFloat
        /// Whether it comes down on something, and breaks there.
        public var lands: Bool
    }

    /// A drop of meltwater leaving the tip of an icicle.
    public struct Drip: Equatable, Sendable {
        public var start: CGPoint
        public var end: CGPoint
        public var duration: CGFloat
        public var lands: Bool
    }

    public var configuration: Configuration
    public private(set) var eaves: [Eave] = []
    public private(set) var rows: [Surface.Owner: RowState] = [:]
    public private(set) var time: CGFloat = 0

    private var shards: [Shard] = []
    private var drips: [Drip] = []
    private var rng: SeededGenerator

    public init(configuration: Configuration = Configuration(), seed: UInt64 = UInt64.random(in: 1...UInt64.max)) {
        self.configuration = configuration
        rng = SeededGenerator(seed: seed)
    }

    /// Whether there is not an icicle anywhere.
    public var isBare: Bool { !rows.values.contains { !$0.row.isBare } }

    public var totalLength: CGFloat { rows.values.reduce(0) { $0 + $1.row.totalLength } }

    public mutating func reset() {
        rows.removeAll()
        shards.removeAll()
        drips.removeAll()
    }

    /// Replaces the eaves icicles can hang from.
    ///
    /// - Parameter velocities: Speed of each window that moved, in points per second, scene coordinates.
    public mutating func setEaves(_ newEaves: [Eave], velocities: [Surface.Owner: CGVector] = [:]) {
        var incoming: [Surface.Owner: Eave] = [:]
        for eave in newEaves { incoming[eave.owner] = eave }

        for owner in Array(rows.keys) {
            guard var state = rows.removeValue(forKey: owner) else { continue }
            // A window that has closed, or whose underside has left the screen, takes its icicles with it.
            guard let eave = incoming[owner] else { continue }

            let previous = state.eave
            let moved = abs(eave.originX - previous.originX) > 0.5 || abs(eave.y - previous.y) > 0.5
            let resized = abs(eave.width - previous.width) > 0.5
            state.eave = eave
            if resized {
                state.row.refit(toWidth: eave.width, shiftedBy: previous.originX - eave.originX)
            }
            if moved, !resized {
                var motion = state.motion ?? LedgeMotion(at: time)
                motion.read(velocities[owner] ?? .zero, at: time)
                state.motion = motion
            }
            if moved || resized || eave.exposed != previous.exposed { state.disturbance += 1 }
            rows[owner] = state
        }
        eaves = newEaves
    }

    /// Advances every row by `deltaTime` seconds.
    ///
    /// - Parameters:
    ///   - growth: How fast icicles are growing under each window: 0 for not at all, 1 for
    ///     ordinary snowfall with snow lying on top of it.
    ///   - melt: How fast they are melting everywhere, in points of length per second.
    ///   - surfaces: What a falling piece or drip can come down on.
    public mutating func step(
        deltaTime: CGFloat, growth: (Surface.Owner) -> CGFloat, melt: CGFloat = 0, surfaces: [Surface] = []
    ) {
        let dt = min(max(deltaTime, 0), 1.0 / 20.0)
        guard dt > 0 else { return }
        time += dt

        for eave in eaves {
            let owner = eave.owner
            let rate = melt > 0 ? 0 : growth(owner)
            guard var state = rows[owner] ?? (rate > 0 ? makeRow(for: eave) : nil) else { continue }

            if var motion = state.motion {
                // Ice is frozen on, and does not slide as snow does. What breaks it is how
                // quickly its window changes speed. That is looked at in steps short enough for
                // the answer not to depend on how often this is called.
                let count = max(1, Int((dt / RestingLoad.finestStep).rounded(.up)))
                let part = dt / CGFloat(count)
                var hardest: CGFloat = 0
                var carried = motion.velocity
                for index in 1...count {
                    let before = motion.velocity
                    motion.advance(by: part, to: time - dt + part * CGFloat(index))
                    let pull = hypot(motion.velocity.dx - before.dx, motion.velocity.dy - before.dy) / part
                    if pull > hardest {
                        hardest = pull
                        // What breaks off was going as its window was until that moment.
                        carried = before
                    }
                }
                // The longest break first, and more of them the harder the jerk.
                if hardest >= configuration.row.gentlestBreak {
                    breakOff(
                        &state, over: hardest, lasting: dt,
                        velocity: CGVector(dx: carried.dx, dy: min(carried.dy, 0)), surfaces: surfaces
                    )
                }
                state.motion = motion.isAtRest ? nil : motion
            }

            if rate > 0 { state.row.grow(dt, rate: rate) }
            if melt > 0, state.row.totalLength > 0 {
                state.row.melt(by: melt * dt)
                // The last stubs, too short to be seen, melt away without a drip.
                if !state.row.isBare {
                    state.nextDrip -= dt
                    if state.nextDrip <= 0 {
                        state.nextDrip = .random(in: configuration.dripInterval, using: &rng)
                        drip(from: state, surfaces: surfaces)
                    }
                }
            }

            // A row that has melted right away is forgotten, and starts afresh another time.
            if melt > 0, state.row.totalLength < 0.5, state.motion == nil {
                rows[owner] = nil
            } else {
                rows[owner] = state
            }
        }
    }

    /// Breaks off every icicle on the screen, as when the snow is cleared.
    public mutating func clear() {
        rows.removeAll()
    }

    /// Testing aid: icicles under every eave at once, the longest of each row `share` of its full length.
    /// - Parameter owners: Only under these windows, if given.
    public mutating func layDown(share: CGFloat, under owners: Set<Surface.Owner>? = nil) {
        for eave in eaves where owners?.contains(eave.owner) ?? true {
            var state = rows[eave.owner] ?? makeRow(for: eave)
            // Growing for long enough at a great rate brings each to its full length; then melt back.
            state.row.grow(10_000, rate: 100)
            let full = state.row.longestNow
            state.row.melt(by: full * (1 - min(max(share, 0), 1)))
            state.disturbance += 1
            rows[eave.owner] = state
        }
    }

    /// The icicles that broke off since this was last asked.
    public mutating func drainShards() -> [Shard] {
        defer { shards.removeAll(keepingCapacity: true) }
        return shards
    }

    /// The drips that fell since this was last asked.
    public mutating func drainDrips() -> [Drip] {
        defer { drips.removeAll(keepingCapacity: true) }
        return drips
    }

    // MARK: - Rows

    private mutating func makeRow(for eave: Eave) -> RowState {
        let seed = UInt64.random(in: 1...UInt64.max, using: &rng)
        return RowState(eave: eave, row: IcicleRow(width: eave.width, seed: seed, configuration: configuration.row), seed: seed)
    }

    /// Whether an icicle at `x` along an eave hangs where it can be seen.
    private static func isInSight(_ x: CGFloat, on eave: Eave) -> Bool {
        eave.exposed.contains { $0.contains(eave.originX + x) }
    }

    private mutating func breakOff(
        _ state: inout RowState, over pull: CGFloat, lasting duration: CGFloat, velocity: CGVector, surfaces: [Surface]
    ) {
        let pieces = state.row.snap(over: pull, lasting: duration)
        guard !pieces.isEmpty else { return }
        state.disturbance += 1
        var carried = velocity
        carried.dx = min(max(carried.dx, -600), 600)
        for piece in pieces where Self.isInSight(piece.x, on: state.eave) {
            let root = CGPoint(x: state.eave.originX + piece.x, y: state.eave.y)
            let thrown = CGVector(
                dx: carried.dx * .random(in: 0.8...1.1, using: &rng) + .random(in: -25...25, using: &rng),
                dy: carried.dy + .random(in: -30...10, using: &rng)
            )
            // It is its tip that comes down first.
            let tip = CGPoint(x: root.x + piece.lean * piece.length, y: root.y - piece.length)
            let landing = RainWater.landing(
                from: tip, velocity: thrown, gravity: configuration.gravity,
                surfaces: surfaces, ignoring: state.eave.owner, bottom: -40
            )
            shards.append(Shard(
                root: root, length: piece.length, width: piece.width, lean: piece.lean, velocity: thrown,
                landing: landing.point, duration: landing.time, lands: landing.owner != nil
            ))
        }
    }

    private mutating func drip(from state: RowState, surfaces: [Surface]) {
        let hanging = state.row.icicles.filter { $0.length >= 2.5 && Self.isInSight($0.x, on: state.eave) }
        guard !hanging.isEmpty else { return }
        let icicle = hanging[Int.random(in: 0..<hanging.count, using: &rng)]
        let tip = CGPoint(
            x: state.eave.originX + icicle.x + icicle.lean * icicle.length,
            y: state.eave.y - icicle.length - 1
        )
        let landing = RainWater.landing(
            from: tip, velocity: .zero, gravity: configuration.gravity,
            surfaces: surfaces, ignoring: state.eave.owner, bottom: -20
        )
        drips.append(Drip(start: tip, end: landing.point, duration: landing.time, lands: landing.owner != nil))
    }
}
