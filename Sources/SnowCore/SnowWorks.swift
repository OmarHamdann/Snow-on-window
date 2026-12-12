import CoreGraphics
import Foundation

/// The things that can be built of snowballs besides a snowman.
public enum SnowWork: String, CaseIterable, Codable, Sendable {
    /// Three courses of snowballs, laid like bricks.
    case wall
    /// Two pillars and a round span over them, wide enough to walk under.
    case arch
    /// A cone of snowballs, hollow, with a doorway at the foot and a candle inside.
    case lantern

    /// The one built after this, when they are built in turn.
    public var next: SnowWork {
        let all = SnowWork.allCases
        return all[((all.firstIndex(of: self) ?? 0) + 1) % all.count]
    }
}

/// Where one of them is to be built.
public struct SnowWorkSite: Equatable, Sendable {
    public var owner: Surface.Owner
    /// Where along the screen the middle of its foot goes, and how high the edge is there.
    public var x: CGFloat
    public var y: CGFloat
    /// How far its snowballs can roll either side of that: the clear edge there is, measured
    /// from the middle of its foot.
    public var room: ClosedRange<CGFloat>
}

/// How one of them is put together: every snowball's place in it, what each rests on, and
/// how and when each rolls in and is lifted into place.
///
/// Like the building of a snowman, where each ball is at any time is an exact function of
/// the time, so the whole of the building can be handed over at once. Everything is measured
/// from the middle of the foot of the work: x across, y up from the edge it stands on.
public struct SnowWorkPlan: Equatable, Sendable {
    public struct Ball: Equatable, Sendable {
        /// Where its middle is when it is in place.
        public var center: CGPoint
        public var radius: CGFloat
        /// 0 for those on the ground.
        public var course: Int
        /// Part of the round span of an arch, which stands or falls as one.
        public var isSpan: Bool
        /// Which others it rests on.
        public var restsOn: [Int]
        /// When it starts to roll in, leaves the ground, and is in place: seconds from the start.
        public var rollsAt: Double
        public var hopsAt: Double
        public var placedAt: Double
        /// Where along the ground it starts to roll and where it leaves it.
        public var rollFrom: CGFloat
        public var rollTo: CGFloat
    }

    public struct BallState: Equatable, Sendable {
        public var center: CGPoint
        /// How big it is yet, as a share of its full size.
        public var scale: CGFloat
        /// How far it has turned, in radians: rolling to the right is clockwise, negative.
        public var angle: CGFloat
        /// False before it has appeared.
        public var isOut: Bool
        /// True while it is rolling along the ground, gathering snow.
        public var isRolling: Bool
    }

    public var kind: SnowWork
    public var balls: [Ball]
    /// How wide it stands on the ground, and how high.
    public var width: CGFloat
    public var height: CGFloat
    /// When the last ball is in place and has been patted down.
    public var finishTime: Double

    /// How big a snowball of each is, before each one's own bit more or less.
    public static func ballRadius(of kind: SnowWork) -> CGFloat {
        kind == .lantern ? 7.4 : 8.6
    }

    /// How much of an edge one takes up where it stands, in points.
    public static func footprint(of kind: SnowWork) -> CGFloat {
        let radius = ballRadius(of: kind)
        let pitch = radius * 2 * 0.92
        switch kind {
        case .wall: return 5 * pitch + 2 * radius
        case .arch: return 2 * archHalfSpan + 2 * radius
        case .lantern: return 4 * pitch + 2 * radius
        }
    }

    /// How far the middle of each pillar of an arch is from the middle of the arch.
    public static let archHalfSpan: CGFloat = 30
    /// How far from the foot of the work a ball starts to roll in, when there is the room.
    public static let rollIn: ClosedRange<CGFloat> = 46...78
    /// How long there is between one ball and the next, how long each rolls, and how long it
    /// takes to be lifted into place.
    static let between: Double = 0.34
    static let rollTime: Double = 0.55
    static let hopTime: Double = 0.34
    /// How many there are of these on one screen at once.
    public static let most = 4
    /// How hard its edge has to be jerked to knock the top off it, and to bring it all down:
    /// how fast what lies on the edge slips or is left behind, in points a second. Packed snow
    /// holds together better than a stack of tin cans does, and an ordinary move of a window
    /// gives nothing like either.
    public static let topples: CGFloat = 190
    public static let collapses: CGFloat = 420
    /// How much clear edge one needs besides what it stands on, for its snowballs to roll in;
    /// and how far it keeps from whatever else stands on its edge.
    public static let rollingRoom: CGFloat = 44
    public static let clearance: CGFloat = 8
    /// How fast a snowball has to be going to knock one out of it, in points a second, and
    /// the share of its speed it keeps when it does.
    public static let knockingSpeed: CGFloat = 90
    public static let speedKept: CGFloat = 0.45
    /// How many of a lantern's balls have to be standing for its candle to stay alight.
    public static let shelters = 8
    /// How long one takes to melt away right beside a fire, in seconds.
    public static let fireTime: CGFloat = 14

    /// How long one takes to thaw away in a kind of weather, with nothing warm near it, in
    /// seconds. Nil where it keeps. It goes with the rest of the snow, snowmen and all: it
    /// stands while it is cold, goes slowly in sleet, fast in rain, and at its own pace in
    /// anything milder.
    public static func thawTime(in kind: EffectKind) -> CGFloat? {
        Handover.snow(under: kind).lifetime
    }

    /// Plans one.
    /// - Parameter room: How far to the left and right of its middle balls can roll along
    ///   the ground: the stretch of edge there is, measured from the middle of the work.
    public static func make<G: RandomNumberGenerator>(
        _ kind: SnowWork, room: ClosedRange<CGFloat> = -200...200, using generator: inout G
    ) -> SnowWorkPlan {
        let radius = ballRadius(of: kind)
        let pitch = radius * 2 * 0.92
        let rise = radius * 2 * 0.84
        // Where each goes, course by course from the ground, and from the middle outwards on
        // the ground so that none has to be lifted over another there.
        var places: [(center: CGPoint, course: Int, isSpan: Bool)] = []
        func course(_ number: Int, at xs: [CGFloat]) {
            let y = radius + CGFloat(number) * rise
            for x in xs.sorted(by: { abs($0) < abs($1) }) { places.append((CGPoint(x: x, y: y), number, false)) }
        }
        func row(_ count: Int) -> [CGFloat] {
            (0..<count).map { (CGFloat($0) - CGFloat(count - 1) / 2) * pitch }
        }
        switch kind {
        case .wall:
            course(0, at: row(6))
            course(1, at: row(5))
            course(2, at: row(6))
        case .lantern:
            // The doorway is the gap in the middle of the bottom course.
            course(0, at: row(5).filter { abs($0) > 1 })
            course(1, at: row(4))
            course(2, at: row(3))
            course(3, at: row(2))
            course(4, at: row(1))
        case .arch:
            let half = archHalfSpan
            let step = radius * 2 * 0.95
            for level in 0..<3 {
                for side in [-1.0, 1.0] as [CGFloat] {
                    places.append((CGPoint(x: side * half, y: radius + CGFloat(level) * step), level, false))
                }
            }
            // The span springs from the tops of the pillars: the two lowest of it first, the
            // keystone last.
            let spring = radius + 2 * step
            for (number, degrees) in [150.0, 30, 120, 60, 90].enumerated() {
                let angle = CGFloat(degrees) * .pi / 180
                places.append((CGPoint(x: half * cos(angle), y: spring + half * sin(angle)), 3 + number / 2, true))
            }
        }

        var balls: [Ball] = []
        let half = footprint(of: kind) / 2
        for (index, place) in places.enumerated() {
            let size = radius * .random(in: 0.94...1.06, using: &generator)
            // Each comes from its own side; one in the very middle from either.
            var side: CGFloat = place.center.x < -0.5 ? -1 : (place.center.x > 0.5 ? 1 : (Bool.random(using: &generator) ? 1 : -1))
            let far = half + .random(in: rollIn, using: &generator)
            // Where there is no room on its own side it comes from the other.
            let reach = side < 0 ? -room.lowerBound : room.upperBound
            let other = side < 0 ? room.upperBound : -room.lowerBound
            if reach < half + 24, other > reach { side = -side }
            let limit = max((side < 0 ? -room.lowerBound : room.upperBound) - size, half + size)
            let from = side * min(far, limit)
            // On the ground it rolls right to its place. Higher up it rolls to the foot of the
            // work and is lifted from there.
            let to = place.course == 0 ? place.center.x : side * (half + size + 1)
            let rollsAt = Double(index) * between
            let hopsAt = rollsAt + rollTime
            let placedAt = hopsAt + (place.course == 0 ? 0 : hopTime)
            // It rests on whatever is under it and touching it.
            var under: [Int] = []
            for (earlier, lower) in balls.enumerated() where lower.center.y < place.center.y - 2 {
                let apart = hypot(lower.center.x - place.center.x, lower.center.y - place.center.y)
                if apart < (lower.radius + size) * 1.14 { under.append(earlier) }
            }
            balls.append(Ball(
                center: place.center, radius: size, course: place.course, isSpan: place.isSpan, restsOn: under,
                rollsAt: rollsAt, hopsAt: hopsAt, placedAt: placedAt, rollFrom: from, rollTo: to
            ))
        }
        let top = balls.map { $0.center.y + $0.radius }.max() ?? 0
        let last = balls.map(\.placedAt).max() ?? 0
        return SnowWorkPlan(kind: kind, balls: balls, width: half * 2, height: top, finishTime: last + 0.25)
    }

    /// Where ball `index` is at a time since the start, how big, and how far it has turned.
    public func state(of index: Int, at time: Double) -> BallState {
        let ball = balls[index]
        let small: CGFloat = 0.3
        guard time >= ball.rollsAt else {
            return BallState(
                center: CGPoint(x: ball.rollFrom, y: ball.radius * small), scale: small, angle: 0,
                isOut: false, isRolling: false
            )
        }
        // Rolling: quick at first, slowing as the ball gets heavy.
        let rolled = CGFloat(min((time - ball.rollsAt) / Self.rollTime, 1))
        let progress = 1 - (1 - rolled) * (1 - rolled)
        let scale = small + (1 - small) * progress
        let x = ball.rollFrom + (ball.rollTo - ball.rollFrom) * progress
        // It turns as far as it has rolled, for its size.
        let turned = (x - ball.rollFrom) / (ball.radius * (small + 1) / 2)
        var state = BallState(
            center: CGPoint(x: x, y: ball.radius * scale), scale: scale, angle: -turned,
            isOut: true, isRolling: rolled < 1
        )
        guard rolled >= 1, ball.placedAt > ball.hopsAt else {
            if rolled >= 1 { state.center = ball.center }
            return state
        }
        // Lifted into place: up and over in an arc.
        let hopped = CGFloat(min((time - ball.hopsAt) / (ball.placedAt - ball.hopsAt), 1))
        let eased = hopped * hopped * (3 - 2 * hopped)
        let from = CGPoint(x: ball.rollTo, y: ball.radius)
        let arc = (12 + 3 * CGFloat(ball.course)) * 4 * hopped * (1 - hopped)
        state.center = CGPoint(
            x: from.x + (ball.center.x - from.x) * eased,
            y: from.y + (ball.center.y - from.y) * eased + arc
        )
        state.angle -= (ball.rollTo > ball.rollFrom ? 1 : -1) * eased * 0.8
        return state
    }

    /// The stretches of ground the balls that are rolling at a time are on, across from the
    /// middle of the work: what they gather up as they come.
    public func rollingStretches(at time: Double) -> [ClosedRange<CGFloat>] {
        var stretches: [ClosedRange<CGFloat>] = []
        for index in balls.indices {
            let state = state(of: index, at: time)
            guard state.isOut, state.isRolling else { continue }
            let reach = balls[index].radius * state.scale
            stretches.append((state.center.x - reach)...(state.center.x + reach))
        }
        return stretches
    }

    /// What comes down when one ball is knocked out: that one, everything that rests on it,
    /// everything that rests on that, and so on. The span of an arch comes down entire if any
    /// of it goes, or anything it stands on.
    public func falling(when index: Int, isKnockedOutOf standing: Set<Int>) -> Set<Int> {
        guard standing.contains(index) else { return [] }
        var down: Set<Int> = [index]
        var grew = true
        while grew {
            grew = false
            for other in standing where !down.contains(other) {
                let ball = balls[other]
                let lostFooting = ball.restsOn.contains(where: down.contains)
                let spanGone = ball.isSpan && down.contains(where: { balls[$0].isSpan })
                if lostFooting || spanGone {
                    down.insert(other)
                    grew = true
                }
            }
        }
        return down
    }

    /// The balls nothing else rests on: what a jolt shakes off first.
    public func topmost(of standing: Set<Int>) -> Set<Int> {
        var carrying: Set<Int> = []
        for index in standing {
            for under in balls[index].restsOn where standing.contains(under) { carrying.insert(under) }
        }
        let free = standing.subtracting(carrying)
        // Of those, the highest: a wall loses its top course, not its ends.
        guard let highest = free.map({ balls[$0].course }).max() else { return [] }
        return free.filter { balls[$0].course == highest }
    }

    /// Where one is built: on the edge under a spot and as near to it as there is clear room,
    /// or with no spot given, anywhere there is room.
    ///
    /// - Parameters:
    ///   - perches: The stretches of edge that can be seen, each already kept clear of its ends.
    ///   - point: The spot it is wanted under, in the same coordinates.
    ///   - taken: What already stands on the edges: nothing is built on top of it.
    public static func site<G: RandomNumberGenerator>(
        for kind: SnowWork, among perches: [AnimalPerch], near point: CGPoint?,
        avoiding taken: [(owner: Surface.Owner, across: ClosedRange<CGFloat>)], using generator: inout G
    ) -> SnowWorkSite? {
        let foot = footprint(of: kind)
        let needed = foot + rollingRoom
        var places: [AnimalPerch] = []
        for perch in perches {
            var free = [perch.stretch]
            for span in taken where span.owner == perch.owner {
                let lower = span.across.lowerBound - clearance
                let upper = span.across.upperBound + clearance
                free = free.flatMap { stretch -> [ClosedRange<CGFloat>] in
                    guard upper > stretch.lowerBound, lower < stretch.upperBound else { return [stretch] }
                    var left: [ClosedRange<CGFloat>] = []
                    if lower > stretch.lowerBound { left.append(stretch.lowerBound...lower) }
                    if upper < stretch.upperBound { left.append(upper...stretch.upperBound) }
                    return left
                }
            }
            for stretch in free where stretch.upperBound - stretch.lowerBound >= needed {
                places.append(AnimalPerch(
                    owner: perch.owner, x: (stretch.lowerBound + stretch.upperBound) / 2, y: perch.y, stretch: stretch
                ))
            }
        }
        guard !places.isEmpty else { return nil }
        let half = foot / 2
        func site(on place: AnimalPerch, at wanted: CGFloat) -> SnowWorkSite {
            let x = min(max(wanted, place.stretch.lowerBound + half), place.stretch.upperBound - half)
            return SnowWorkSite(
                owner: place.owner, x: x, y: place.y,
                room: (place.stretch.lowerBound - x)...(place.stretch.upperBound - x)
            )
        }
        if let point {
            var best: (site: SnowWorkSite, score: CGFloat)?
            for place in places {
                let candidate = site(on: place, at: point.x)
                let drop = point.y - place.y
                // What is under the spot, and near it. An edge above it is the last resort.
                let score = abs(candidate.x - point.x) + (drop >= -24 ? max(drop, 0) * 0.5 : 3000 - drop)
                if best == nil || score < best!.score { best = (candidate, score) }
            }
            return best?.site
        }
        // Anywhere: each place as likely as it is long.
        let total = places.reduce(CGFloat(0)) { $0 + ($1.stretch.upperBound - $1.stretch.lowerBound) }
        var pick = CGFloat.random(in: 0..<max(total, 1), using: &generator)
        var chosen = places[places.count - 1]
        for place in places {
            pick -= place.stretch.upperBound - place.stretch.lowerBound
            if pick < 0 {
                chosen = place
                break
            }
        }
        let wanted = CGFloat.random(in: (chosen.stretch.lowerBound + half)...(chosen.stretch.upperBound - half), using: &generator)
        return site(on: chosen, at: wanted)
    }

    /// Which standing ball a blow at a point lands on, if any: the nearest whose edge is
    /// within `reach` of it.
    public func ball(at point: CGPoint, of standing: Set<Int>, reach: CGFloat) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for index in standing {
            let ball = balls[index]
            let distance = hypot(ball.center.x - point.x, ball.center.y - point.y)
            guard distance <= ball.radius + reach else { continue }
            if best == nil || distance < best!.distance { best = (index, distance) }
        }
        return best?.index
    }
}
