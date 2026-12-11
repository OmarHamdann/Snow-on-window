import CoreGraphics
import Foundation

/// The loose snowballs lying, rolling and flying about, and the snowmen and stacks of snowballs
/// standing among them.
///
/// Each snowball is a `SnowballBody` and each thing standing has a `SnowmanBalance`. This is where
/// they meet one another and whatever they are on: a ledge that is jerked sets its snowballs
/// rolling and its snowmen rocking, rolling snowballs bump, a snowball thrown at a snowman rocks it
/// or brings it down, and a snowman that goes over comes apart into snowballs again.
///
/// It keeps no clock of its own. Whoever owns it calls `step` while `isBusy` says there is
/// something to move, and acts on the events that come back. Any coordinates, as long as y points up.
public struct SnowballField: Sendable {
    public typealias ID = String

    /// A snowman, or a stack of snowballs on the way to being one: something that stands on an edge.
    public struct Stander: Equatable, Sendable {
        /// The middle of its base.
        public var feet: CGPoint
        /// The snowballs it is made of, bottom one first.
        public var radii: [CGFloat]
        /// How high the middle of each is above its feet.
        public var heights: [CGFloat]
        public var owner: Surface.Owner?
        public var balance: SnowmanBalance

        public init(
            feet: CGPoint, radii: [CGFloat], heights: [CGFloat], owner: Surface.Owner?,
            balance: SnowmanBalance = SnowmanBalance()
        ) {
            self.feet = feet
            self.radii = radii
            self.heights = heights
            self.owner = owner
            self.balance = balance
        }

        /// Snowballs resting on one another.
        public static func stack(feet: CGPoint, radii: [CGFloat], on owner: Surface.Owner?) -> Stander {
            Stander(feet: feet, radii: radii, heights: SnowballStack.centerHeights(for: radii), owner: owner)
        }

        /// A finished snowman, `scale` times the standard size.
        public static func snowman(
            feet: CGPoint, scale: CGFloat, on owner: Surface.Owner?, shape: SnowmanBuild.Shape = SnowmanBuild.Shape()
        ) -> Stander {
            Stander(
                feet: feet, radii: shape.radii.map { $0 * scale }, heights: shape.heights.map { $0 * scale }, owner: owner
            )
        }

        /// How heavy it is, in the unit of a snowball's radius squared.
        public var weight: CGFloat { radii.reduce(0) { $0 + $1 * $1 } }

        /// How far its top is above its feet.
        public var height: CGFloat { zip(heights, radii).map { $0 + $1 }.max() ?? 0 }

        /// Whether another snowball can be put on top. A snowman is finished.
        public var canTakeAnother: Bool { radii.count < SnowballStack.complete }
    }

    public enum Event: Equatable, Sendable {
        /// A snowball came down whole on an edge, meeting it at `speed`.
        case landed(ID, on: Surface.Owner, speed: CGFloat)
        /// A snowball broke and has been taken out of the field. `ball` is the ball as it was,
        /// `point` where it broke and `velocity` what it was doing.
        /// - `onAnEdge`: It broke by coming down on something flat, not against something in its way.
        case broke(ID, ball: SnowballBody, at: CGPoint, velocity: CGVector, onAnEdge: Bool)
        /// A snowball rolled off the end of what it was on.
        case rolledOff(ID)
        case cameToRest(ID)
        /// Two snowballs on the same edge ran into each other at `speed`.
        case bumped(ID, ID, speed: CGFloat)
        /// Something standing was hit at `speed`, and is rocking. `at` is where the middle of what
        /// hit it was, and `velocity` what that was doing as they met.
        case struck(ID, speed: CGFloat, at: CGPoint, velocity: CGVector)
        /// A snowball came gently down on top of a snowball or a stack and stayed there. The ball
        /// has been taken out of the field, and what it landed on is a stack one ball taller.
        case stacked(ID, onto: ID)
        /// Something standing went over. It has been taken out of the field, and the snowballs it
        /// was made of put in under these names, bottom one first.
        case toppled(ID, into: [ID])
    }

    /// The longest stretch of time everything is taken forward in one go. Whether a ball holds on
    /// to a ledge, or two balls meet, must not depend on how often the caller happens to step.
    public static let finestStep: CGFloat = 1.0 / 120.0
    /// For this long after it is let fly, a snowball runs into nothing: it is still leaving the hand.
    public static let leavingTime: CGFloat = 0.08

    public private(set) var balls: [ID: SnowballBody] = [:]
    public private(set) var standers: [ID: Stander] = [:]
    /// The order things were put in, so that what happens does not depend on how a dictionary is laid out.
    private var ballOrder: [ID] = []
    private var standerOrder: [ID] = []
    /// The ledges that are moving, or have been.
    private var ledges: [Surface.Owner: CarriedLedge] = [:]
    /// When each snowball in the air was let fly.
    private var launched: [ID: CGFloat] = [:]

    public init() {}

    // MARK: - What is in it

    /// Puts a snowball in, or replaces the one of that name.
    /// - Parameter time: When it was let fly, if it was thrown: see `leavingTime`.
    public mutating func put(_ ball: SnowballBody, as id: ID, launchedAt time: CGFloat? = nil) {
        if balls[id] == nil { ballOrder.append(id) }
        balls[id] = ball
        launched[id] = time
    }

    @discardableResult
    public mutating func removeBall(_ id: ID) -> SnowballBody? {
        guard let ball = balls.removeValue(forKey: id) else { return nil }
        ballOrder.removeAll { $0 == id }
        launched[id] = nil
        return ball
    }

    /// Changes a snowball that is in the field: a push, a new place.
    public mutating func change(ball id: ID, _ change: (inout SnowballBody) -> Void) {
        guard var ball = balls[id] else { return }
        change(&ball)
        balls[id] = ball
    }

    /// Stands something in the field, or replaces what is there under that name.
    public mutating func stand(_ stander: Stander, as id: ID) {
        if standers[id] == nil { standerOrder.append(id) }
        standers[id] = stander
    }

    @discardableResult
    public mutating func removeStander(_ id: ID) -> Stander? {
        guard let stander = standers.removeValue(forKey: id) else { return nil }
        standerOrder.removeAll { $0 == id }
        return stander
    }

    public mutating func removeAll() {
        balls.removeAll()
        standers.removeAll()
        ballOrder.removeAll()
        standerOrder.removeAll()
        ledges.removeAll()
        launched.removeAll()
    }

    /// Moves a snowball or something standing by `offset`: what it is on has moved, and carried it.
    public mutating func shift(_ id: ID, by offset: CGVector) {
        if var ball = balls[id] {
            ball.center.x += offset.dx
            ball.center.y += offset.dy
            balls[id] = ball
        }
        if var stander = standers[id] {
            stander.feet.x += offset.dx
            stander.feet.y += offset.dy
            standers[id] = stander
        }
    }

    /// Changes where something standing is, or what it stands on, leaving its rocking as it is.
    public mutating func place(stander id: ID, feet: CGPoint, on owner: Surface.Owner?) {
        guard var stander = standers[id] else { return }
        stander.feet = feet
        stander.owner = owner
        standers[id] = stander
    }

    /// Sets something standing leaning at `rate` radians per second.
    public mutating func nudge(_ id: ID, by rate: CGFloat) {
        standers[id]?.balance.nudge(by: rate)
    }

    // MARK: - Ledges

    /// A new reading of a ledge that is moving: since the reading before, it moved at `velocity`.
    public mutating func ledgeMoved(_ owner: Surface.Owner, at velocity: CGVector, time: CGFloat) {
        if ledges[owner] == nil {
            // A ledge with nothing on it has nothing to shake.
            let carries = balls.values.contains { $0.owner == owner } || standers.values.contains { $0.owner == owner }
            guard carries else { return }
            ledges[owner] = CarriedLedge(at: time)
        }
        ledges[owner]?.read(velocity, at: time)
    }

    /// How fast a ledge is moving now, steadied.
    public func velocity(of owner: Surface.Owner) -> CGVector {
        ledges[owner]?.velocity ?? .zero
    }

    /// Whether anything is moving, so that the clock that drives the field can rest when nothing is.
    public var isBusy: Bool {
        !ledges.isEmpty
            || balls.values.contains { ball in
                if case .resting = ball.phase { return false }
                return true
            }
            || standers.values.contains { !$0.balance.isStill }
    }

    // MARK: - Stepping

    /// Moves everything on by `interval` seconds, ending at `time`.
    ///
    /// - Parameter gather: Takes the snow off a stretch of an edge a ball has just rolled over,
    ///   and answers how much there was, in square points.
    public mutating func step(
        _ interval: CGFloat,
        at time: CGFloat,
        surfaces: [Surface],
        gather: (Surface.Owner, ClosedRange<CGFloat>) -> CGFloat = { _, _ in 0 }
    ) -> [Event] {
        guard interval > 0 else { return [] }
        var events: [Event] = []
        let count = max(1, Int((interval / Self.finestStep).rounded(.up)))
        let part = interval / CGFloat(count)
        for index in 1...count {
            let now = time - interval + part * CGFloat(index)
            carry(by: part, to: now)
            moveBalls(by: part, surfaces: surfaces, gather: gather, events: &events)
            meetInTheAir(at: now, events: &events)
            meetOnEdges(events: &events)
            rock(by: part, at: now, events: &events)
        }
        ledges = ledges.filter { !$0.value.isAtRest }
        return events
    }

    /// Takes every moving ledge forward, and tells what is on it how its speed changed.
    private mutating func carry(by part: CGFloat, to now: CGFloat) {
        for owner in Array(ledges.keys) {
            guard let change = ledges[owner]?.advance(by: part, to: now), change.dx != 0 else { continue }
            for id in ballOrder where balls[id]?.owner == owner {
                balls[id]?.ledgeChangedSpeed(by: change.dx, over: part)
            }
            for id in standerOrder where standers[id]?.owner == owner {
                standers[id]?.balance.ledgeChangedSpeed(by: change.dx)
            }
        }
    }

    private mutating func moveBalls(
        by part: CGFloat,
        surfaces: [Surface],
        gather: (Surface.Owner, ClosedRange<CGFloat>) -> CGFloat,
        events: inout [Event]
    ) {
        let ledges = ledges
        for id in ballOrder {
            guard var ball = balls[id] else { continue }
            if case .resting = ball.phase { continue }
            var isBroken = false
            let happened = ball.step(
                part, surfaces: surfaces, ledgeVelocity: { ledges[$0]?.velocity ?? .zero }, gather: gather
            )
            for event in happened {
                switch event {
                case .landed(let owner, _, let speed):
                    launched[id] = nil
                    events.append(.landed(id, on: owner, speed: speed))
                case .broke(_, let point, let velocity):
                    isBroken = true
                    events.append(.broke(id, ball: ball, at: point, velocity: velocity, onAnEdge: true))
                case .rolledOff(let owner):
                    // It leaves with the speed of what it was on as well as its own.
                    if let ledge = ledges[owner]?.velocity {
                        ball.velocity.dx += ledge.dx
                        ball.velocity.dy += ledge.dy
                    }
                    events.append(.rolledOff(id))
                case .cameToRest:
                    events.append(.cameToRest(id))
                }
            }
            if isBroken {
                removeBall(id)
            } else {
                balls[id] = ball
            }
        }
    }

    // MARK: - Meeting in the air

    /// A snowball in the air runs into something standing, or into a snowball on an edge.
    private mutating func meetInTheAir(at now: CGFloat, events: inout [Event]) {
        for id in ballOrder {
            guard let ball = balls[id], ball.isAirborne else { continue }
            if let since = launched[id], now - since <= Self.leavingTime { continue }
            if let hit = standerHit(by: ball) {
                flyInto(stander: hit.id, ball: id, events: &events)
            } else if let other = ballHit(by: ball, except: id) {
                flyInto(ball: other, ball: id, events: &events)
            }
        }
    }

    private func standerHit(by ball: SnowballBody) -> (id: ID, part: Int)? {
        for id in standerOrder {
            guard let stander = standers[id] else { continue }
            for index in stander.radii.indices.reversed() where index < stander.heights.count {
                let center = CGPoint(x: stander.feet.x, y: stander.feet.y + stander.heights[index])
                let reach = (ball.radius + stander.radii[index]) * 0.8
                if hypot(ball.center.x - center.x, ball.center.y - center.y) < reach { return (id, index) }
            }
        }
        return nil
    }

    /// A snowball on an edge that a ball in the air has run into.
    private func ballHit(by ball: SnowballBody, except id: ID) -> ID? {
        ballOrder.first { other in
            guard other != id, let lying = balls[other], !lying.isAirborne else { return false }
            let reach = (ball.radius + lying.radius) * 0.8
            return hypot(ball.center.x - lying.center.x, ball.center.y - lying.center.y) < reach
        }
    }

    private mutating func flyInto(stander target: ID, ball id: ID, events: inout [Event]) {
        guard var ball = balls[id], var stander = standers[target] else { return }
        let ledge = stander.owner.map { velocity(of: $0) } ?? .zero
        let meeting = CGVector(dx: ball.velocity.dx - ledge.dx, dy: ball.velocity.dy - ledge.dy)
        let speed = hypot(meeting.dx, meeting.dy)

        // Lobbed gently onto a stack, it settles on top.
        if speed < ThrownSnowball.burstingSpeed, meeting.dy < 0, stander.canTakeAnother, let top = stander.radii.last,
           SnowballStack.canRest(ball.radius, on: top),
           SnowballStack.lands(
               ballAt: ball.center, radius: ball.radius,
               onStackWithTop: CGPoint(x: stander.feet.x, y: stander.feet.y + stander.height), topRadius: top
           ) {
            removeBall(id)
            stander.radii.append(ball.radius)
            stander.heights = SnowballStack.centerHeights(for: stander.radii)
            standers[target] = stander
            events.append(.stacked(id, onto: target))
            return
        }

        let height = stander.height > 0 ? (ball.center.y - stander.feet.y) / stander.height : 0.5
        stander.balance.knock(byBallOfRadius: ball.radius, velocity: meeting, atHeight: height, weight: stander.weight)
        standers[target] = stander
        events.append(.struck(target, speed: speed, at: ball.center, velocity: meeting))

        if ball.isFragile || speed >= ball.rules.breakingSpeed {
            removeBall(id)
            events.append(.broke(id, ball: ball, at: ball.center, velocity: ball.velocity, onAnEdge: false))
        } else {
            // Too slow to break: it glances off and drops down beside it.
            let side: CGFloat = ball.center.x != stander.feet.x
                ? (ball.center.x > stander.feet.x ? 1 : -1)
                : (meeting.dx > 0 ? -1 : 1)
            let widest = stander.radii.max() ?? 0
            ball.center.x = stander.feet.x + side * (widest + ball.radius + 1)
            ball.velocity.dx = ledge.dx + side * max(abs(meeting.dx) * ball.rules.bounce, 30)
            balls[id] = ball
        }
    }

    private mutating func flyInto(ball target: ID, ball id: ID, events: inout [Event]) {
        guard let ball = balls[id], var lying = balls[target] else { return }
        let ledge = lying.owner.map { velocity(of: $0) } ?? .zero
        let meeting = CGVector(dx: ball.velocity.dx - ledge.dx - lying.velocity.dx, dy: ball.velocity.dy - ledge.dy)
        let speed = hypot(meeting.dx, meeting.dy)
        let share = ball.radius * ball.radius / (ball.radius * ball.radius + lying.radius * lying.radius)

        // Lobbed gently onto another ball, it settles on top: the start of a snowman.
        if speed < ThrownSnowball.burstingSpeed, meeting.dy < 0, SnowballStack.canRest(ball.radius, on: lying.radius),
           SnowballStack.lands(
               ballAt: ball.center, radius: ball.radius,
               onStackWithTop: CGPoint(x: lying.center.x, y: lying.center.y + lying.radius), topRadius: lying.radius
           ) {
            removeBall(id)
            removeBall(target)
            stand(.stack(
                feet: CGPoint(x: lying.center.x, y: lying.center.y - lying.radius),
                radii: [lying.radius, ball.radius], on: lying.owner
            ), as: target)
            events.append(.stacked(id, onto: target))
            return
        }

        let hard = ball.isFragile ? speed >= ThrownSnowball.burstingSpeed : speed >= ball.rules.breakingSpeed
        guard ball.isFragile || hard else {
            // Falling slowly, it comes down beside the other; they are parted once both are on the edge.
            return
        }
        removeBall(id)
        events.append(.broke(id, ball: ball, at: ball.center, velocity: ball.velocity, onAnEdge: false))
        if hard {
            // Hit hard, the other ball breaks too.
            removeBall(target)
            events.append(.broke(
                target, ball: lying, at: lying.center,
                velocity: CGVector(dx: ball.velocity.dx * share, dy: ball.velocity.dy * share), onAnEdge: false
            ))
        } else {
            lying.shove(at: lying.velocity.dx + meeting.dx * share)
            balls[target] = lying
            events.append(.bumped(id, target, speed: speed))
        }
    }

    // MARK: - Meeting on an edge

    /// How far apart along an edge the middles of two round things of these sizes are when they touch.
    public static func touchingDistance(_ first: CGFloat, _ second: CGFloat) -> CGFloat {
        2 * (first * second).squareRoot()
    }

    private mutating func meetOnEdges(events: inout [Event]) {
        let lying = ballOrder.filter { balls[$0]?.owner != nil }
        guard !lying.isEmpty else { return }

        // Snowballs that run into something standing rock it and come back off it.
        for id in lying {
            guard var ball = balls[id], let owner = ball.owner else { continue }
            for target in standerOrder {
                guard var stander = standers[target], stander.owner == owner, let base = stander.radii.first,
                      abs(stander.feet.y - (ball.center.y - ball.radius)) < 3 else { continue }
                let gap = Self.touchingDistance(ball.radius, base)
                let offset = ball.center.x - stander.feet.x
                guard abs(offset) < gap else { continue }
                let side: CGFloat = offset >= 0 ? 1 : -1
                let closing = -ball.velocity.dx * side
                if closing > ball.rules.stoppingSpeed {
                    let height = stander.height > 0 ? ball.radius / stander.height : 0
                    stander.balance.knock(
                        byBallOfRadius: ball.radius, velocity: ball.velocity, atHeight: height, weight: stander.weight
                    )
                    standers[target] = stander
                    ball.center.x = stander.feet.x + side * gap
                    ball.shove(at: side * closing * ball.rules.bounce)
                    events.append(.struck(target, speed: closing, at: ball.center, velocity: ball.velocity))
                } else {
                    // Lying against it, or set down in its way: it eases clear.
                    if closing > 0 { ball.shove(at: 0) }
                    ball.center.x += side * min(gap - abs(offset), 4)
                }
                balls[id] = ball
            }
        }

        // Snowballs that run into each other share out what speed they have between them.
        for (index, first) in lying.enumerated() {
            for second in lying[(index + 1)...] {
                guard var one = balls[first], var other = balls[second], let owner = one.owner, other.owner == owner,
                      abs((one.center.y - one.radius) - (other.center.y - other.radius)) < 3 else { continue }
                // `one` is the one on the left.
                let swapped = one.center.x > other.center.x
                if swapped { swap(&one, &other) }
                let gap = Self.touchingDistance(one.radius, other.radius)
                let overlap = gap - (other.center.x - one.center.x)
                guard overlap > 0 else { continue }

                let weights = (one.radius * one.radius, other.radius * other.radius)
                let total = weights.0 + weights.1
                let closing = one.velocity.dx - other.velocity.dx
                if closing > 0 {
                    let after = SnowballBody.afterBump(
                        one.velocity.dx, other.velocity.dx, weights: weights, bounce: one.rules.bounce
                    )
                    one.shove(at: after.0)
                    other.shove(at: after.1)
                    if closing > 40 { events.append(.bumped(first, second, speed: closing)) }
                } else if overlap > 0.5, -closing < 30 {
                    // Lying in each other's way without having run together: one was set down on
                    // the other, or they came down in the same spot. They ease apart.
                    let parting = min(30 + overlap * 8, 140)
                    one.shove(at: one.velocity.dx - parting * weights.1 / total)
                    other.shove(at: other.velocity.dx + parting * weights.0 / total)
                }
                // Two things cannot be in the same place. The lighter one gives way the more.
                let ease = min(overlap, 4)
                one.center.x -= ease * weights.1 / total
                other.center.x += ease * weights.0 / total

                balls[first] = swapped ? other : one
                balls[second] = swapped ? one : other
            }
        }
    }

    // MARK: - Rocking and going over

    private mutating func rock(by part: CGFloat, at now: CGFloat, events: inout [Event]) {
        for id in standerOrder {
            guard var stander = standers[id], !stander.balance.isStill else { continue }
            let wentOver = stander.balance.step(part)
            standers[id] = stander
            if wentOver { topple(id, at: now, events: &events) }
        }
    }

    private mutating func topple(_ id: ID, at now: CGFloat, events: inout [Event]) {
        guard let stander = removeStander(id) else { return }
        let ledge = stander.owner.map { velocity(of: $0) } ?? .zero
        var names: [ID] = []
        let pieces = stander.balance.pieces(
            feet: stander.feet, radii: stander.radii, heights: stander.heights, on: stander.owner
        )
        for (index, var piece) in pieces.enumerated() {
            // In the air it keeps the speed of what it stood on.
            if piece.isAirborne {
                piece.velocity.dx += ledge.dx
                piece.velocity.dy += ledge.dy
            }
            let name = "\(id)/\(index)"
            put(piece, as: name, launchedAt: now)
            names.append(name)
        }
        events.append(.toppled(id, into: names))
    }

    // MARK: - Hit from outside

    /// A snowball that is not one of the field's own arrives at `point`: one thrown by the weather.
    /// Whatever is standing there is rocked by it, and a snowball lying there is shoved.
    public mutating func strike(at point: CGPoint, radius: CGFloat, velocity: CGVector) -> [Event] {
        let speed = hypot(velocity.dx, velocity.dy)
        for id in standerOrder {
            guard var stander = standers[id] else { continue }
            let isHit = stander.radii.indices.contains { index in
                index < stander.heights.count && hypot(
                    point.x - stander.feet.x, point.y - (stander.feet.y + stander.heights[index])
                ) < stander.radii[index] + radius
            }
            guard isHit else { continue }
            let height = stander.height > 0 ? (point.y - stander.feet.y) / stander.height : 0.5
            stander.balance.knock(byBallOfRadius: radius, velocity: velocity, atHeight: height, weight: stander.weight)
            standers[id] = stander
            return [.struck(id, speed: speed, at: point, velocity: velocity)]
        }
        for id in ballOrder {
            guard var ball = balls[id], !ball.isAirborne,
                  hypot(point.x - ball.center.x, point.y - ball.center.y) < ball.radius + radius else { continue }
            let share = radius * radius / (radius * radius + ball.radius * ball.radius)
            ball.shove(at: ball.velocity.dx + velocity.dx * share)
            balls[id] = ball
            return []
        }
        return []
    }
}
