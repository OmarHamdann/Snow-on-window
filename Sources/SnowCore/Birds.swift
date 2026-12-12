import CoreGraphics
import Foundation

/// The small birds that come down onto the tops of windows by day.
public enum Birds {
    /// Whether birds are about in a kind of weather. Not after dark, and not in weather that
    /// would knock them about.
    public static func areOut(in kind: EffectKind, isNight: Bool) -> Bool {
        guard !isNight else { return false }
        switch kind {
        case .snow, .sleet, .rain, .leaves, .sakura, .fog, .cloudy, .clear: return true
        case .hail, .sandstorm, .fireflies, .meteors, .aurora: return false
        }
    }

    /// How many there are about in a kind of weather. More come while there are crumbs down.
    public static func count(in kind: EffectKind) -> Int {
        switch kind {
        case .rain, .sleet, .snow, .fog: return 2
        default: return 3
        }
    }

    /// How many more than usual a scatter of crumbs brings.
    public static let drawnByCrumbs = 2

    /// Whether they keep under cover: in the wet they stand only where a window above keeps it off them.
    public static func keepUnderCover(in kind: EffectKind) -> Bool {
        kind == .rain || kind == .sleet
    }

    /// Whether they sit puffed up against the cold.
    public static func areFluffed(in kind: EffectKind) -> Bool {
        kind == .snow || kind == .sleet
    }
}

/// Where a bird can stand out of the rain: under a window.
public enum BirdShelter {
    /// The parts of the places there are to stand that have the underside of a window over them.
    ///
    /// - Parameters:
    ///   - room: The underside has to be at least this far above the edge, for a bird to stand under it.
    ///   - reach: And no further above than this, or the rain blows in under it.
    ///   - width: Pieces narrower than this are left out.
    public static func covered(
        _ perches: [AnimalPerch], by eaves: [Eave],
        room: CGFloat = 44, reach: CGFloat = 360, atLeast width: CGFloat = 24
    ) -> [AnimalPerch] {
        var found: [AnimalPerch] = []
        for perch in perches {
            for eave in eaves where eave.owner != perch.owner {
                let gap = eave.y - perch.y
                guard gap >= room, gap <= reach else { continue }
                for shown in eave.exposed {
                    let lower = max(shown.lowerBound, perch.stretch.lowerBound)
                    let upper = min(shown.upperBound, perch.stretch.upperBound)
                    guard upper - lower >= width else { continue }
                    found.append(AnimalPerch(owner: perch.owner, x: (lower + upper) / 2, y: perch.y, stretch: lower...upper))
                }
            }
        }
        return found
    }
}

/// One hop of a bird along its edge: short and quick.
public struct BirdHop: Equatable, Sendable {
    /// How far it goes: negative is to the left.
    public var distance: CGFloat
    public var height: CGFloat
    public var duration: CGFloat

    public init(distance: CGFloat) {
        self.distance = distance
        height = 3 + abs(distance) * 0.18
        duration = 0.13 + abs(distance) / 160
    }
}

public enum BirdMind {
    /// How near the pointer has to come before a bird takes off.
    public static let startleDistance: CGFloat = 96
    /// When one goes up, those this near to it go up with it.
    public static let flockDistance: CGFloat = 130
    /// A window going faster than this, in points per second, is no place to stand.
    public static let steadiness: CGFloat = 36
    /// How near a crumb has to be for a bird to reach it without hopping.
    public static let reach: CGFloat = 9

    /// What a bird that is standing does next.
    public enum Move: Equatable, Sendable {
        case hop(BirdHop)
        /// Bobs down to the ground with its beak, and takes a crumb if one is there.
        case peck
        /// Looks the other way.
        case turn
        /// Shakes the wet or the cold out of its feathers.
        case shake
    }

    /// Chooses what a bird standing at `x` does next.
    ///
    /// - Parameters:
    ///   - stretch: The part of its edge it has to move about on.
    ///   - crumb: The nearest crumb on its edge, if there are any.
    ///   - isHuddled: It is sheltering, or puffed up against the cold, and moves about little.
    public static func next<G: RandomNumberGenerator>(
        at x: CGFloat, within stretch: ClosedRange<CGFloat>, crumb: CGFloat?, isHuddled: Bool, using generator: inout G
    ) -> Move {
        if let crumb, stretch.contains(crumb) {
            let gap = crumb - x
            if abs(gap) <= reach { return .peck }
            // Towards it, in hops no longer than a bird's, and stopping just short.
            let distance = min(abs(gap) - reach * 0.5, CGFloat.random(in: 14...24, using: &generator))
            return .hop(BirdHop(distance: gap < 0 ? -distance : distance))
        }
        let chance = Double.random(in: 0..<1, using: &generator)
        if isHuddled {
            if chance < 0.45 { return .shake }
            if chance < 0.8 { return .turn }
        } else {
            if chance < 0.24 { return .peck }
            if chance < 0.46 { return .turn }
        }
        let left = x - stretch.lowerBound
        let right = stretch.upperBound - x
        guard max(left, right) >= 8 else { return .turn }
        var goesRight = Bool.random(using: &generator)
        if right < 12, left > right { goesRight = false }
        if left < 12, right > left { goesRight = true }
        let distance = min(CGFloat.random(in: 8...20, using: &generator), goesRight ? right : left)
        return .hop(BirdHop(distance: goesRight ? distance : -distance))
    }
}

/// A scatter of crumbs lying on an edge.
public struct Crumbs: Equatable, Sendable {
    public let owner: Surface.Owner
    /// How far along its edge each crumb that is left lies, from the edge's left end.
    public private(set) var offsets: [CGFloat]

    /// - Parameters:
    ///   - offset: The middle of the scatter, along the edge.
    ///   - stretch: The part of the edge they may lie on; every crumb is kept inside it.
    public init<G: RandomNumberGenerator>(
        owner: Surface.Owner, around offset: CGFloat, count: Int = 9, spread: CGFloat = 24,
        within stretch: ClosedRange<CGFloat>, using generator: inout G
    ) {
        self.owner = owner
        offsets = (0..<max(count, 0)).map { _ in
            let wanted = offset + CGFloat.random(in: -spread...spread, using: &generator)
            return min(max(wanted, stretch.lowerBound), stretch.upperBound)
        }.sorted()
    }

    public var isEmpty: Bool { offsets.isEmpty }
    public var count: Int { offsets.count }

    /// The crumb nearest to a spot along the edge.
    public func nearest(to x: CGFloat) -> CGFloat? {
        offsets.min { abs($0 - x) < abs($1 - x) }
    }

    /// A bird standing at `x` takes the nearest crumb it can reach.
    /// - Returns: Where the crumb it took was lying; nil if none was in reach.
    public mutating func peck(at x: CGFloat, reach: CGFloat = BirdMind.reach) -> CGFloat? {
        guard let index = offsets.indices.min(by: { abs(offsets[$0] - x) < abs(offsets[$1] - x) }),
              abs(offsets[index] - x) <= reach else { return nil }
        return offsets.remove(at: index)
    }
}

/// The way a bird comes down to an edge and the way it leaves it: each a single curve.
public struct BirdFlight: Equatable, Sendable {
    public var start: CGPoint
    /// What the curve bends towards on its way.
    public var control: CGPoint
    public var end: CGPoint
    public var duration: CGFloat

    /// Which way it is going: 1 to the right, -1 to the left.
    public var heading: CGFloat { end.x >= start.x ? 1 : -1 }

    /// Down to a place to stand, from somewhere up and to one side: steeply at first, and
    /// flattening out as it arrives.
    /// - Parameter size: Of the screen. It does not start from below the screen or far off its sides.
    public static func approach<G: RandomNumberGenerator>(
        to perch: CGPoint, in size: CGSize, using generator: inout G
    ) -> BirdFlight {
        // From whichever side has more of the screen on it, more often than not.
        var side: CGFloat = perch.x < size.width / 2 ? 1 : -1
        if Double.random(in: 0..<1, using: &generator) < 0.3 { side = -side }
        let across = CGFloat.random(in: 240...420, using: &generator)
        let up = CGFloat.random(in: 150...300, using: &generator)
        let start = CGPoint(
            x: min(max(perch.x + side * across, -40), size.width + 40),
            y: min(perch.y + up, size.height + 30)
        )
        let control = CGPoint(x: perch.x + (start.x - perch.x) * 0.3, y: perch.y + 14)
        return BirdFlight(start: start, control: control, end: perch, duration: time(from: start, to: perch, speed: 390))
    }

    /// Up and away from where it stands, the other way from `danger` if something drove it off.
    public static func escape<G: RandomNumberGenerator>(
        from spot: CGPoint, awayFrom danger: CGFloat?, using generator: inout G
    ) -> BirdFlight {
        let side: CGFloat
        if let danger, abs(danger - spot.x) > 1 {
            side = danger < spot.x ? 1 : -1
        } else {
            side = Bool.random(using: &generator) ? 1 : -1
        }
        let end = CGPoint(
            x: spot.x + side * CGFloat.random(in: 260...460, using: &generator),
            y: spot.y + CGFloat.random(in: 220...380, using: &generator)
        )
        let control = CGPoint(x: spot.x + side * 46, y: spot.y + 130)
        return BirdFlight(start: spot, control: control, end: end, duration: time(from: spot, to: end, speed: 470))
    }

    private static func time(from: CGPoint, to: CGPoint, speed: CGFloat) -> CGFloat {
        max(hypot(to.x - from.x, to.y - from.y) / speed, 0.35)
    }

    /// Where it is a share of the way along: 0 at the start, 1 at the end.
    public func position(at share: CGFloat) -> CGPoint {
        let t = min(max(share, 0), 1)
        let a = (1 - t) * (1 - t)
        let b = 2 * (1 - t) * t
        let c = t * t
        return CGPoint(x: a * start.x + b * control.x + c * end.x, y: a * start.y + b * control.y + c * end.y)
    }
}
