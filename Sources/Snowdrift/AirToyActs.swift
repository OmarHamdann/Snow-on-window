import AppKit
import SnowCore

/// What the things thrown and blown need to know of the weather.
struct ToyWeather: Equatable {
    /// It is raining, or sleeting, or hailing: paper goes limp and bubbles do not last.
    var isWet = false
    /// It is cold enough for snow to lie: a bubble that settles on snow freezes.
    var isFreezing = false
    /// How long something built of snow takes to thaw away here with nothing warm near it, in
    /// seconds: nil where it keeps, as a snowman does.
    var thawTime: CGFloat?
}

/// How far a point is from the nearest part of a line between two others.
private func distance(from point: CGPoint, toLineFrom a: CGPoint, to b: CGPoint) -> CGFloat {
    let along = CGVector(dx: b.x - a.x, dy: b.y - a.y)
    let length = along.dx * along.dx + along.dy * along.dy
    guard length > 0.0001 else { return hypot(point.x - a.x, point.y - a.y) }
    let share = min(max(((point.x - a.x) * along.dx + (point.y - a.y) * along.dy) / length, 0), 1)
    return hypot(point.x - (a.x + along.dx * share), point.y - (a.y + along.dy * share))
}

/// Where the pointer is and how it is moving, from one look to the next.
private struct PointerTrail {
    private var last: (at: CGPoint, time: CFTimeInterval)?
    /// Where it was at the look before this one, if that was not long ago.
    private(set) var from: CGPoint?
    private(set) var at: CGPoint?
    private(set) var velocity = CGVector.zero

    var speed: CGFloat { hypot(velocity.dx, velocity.dy) }

    mutating func note(_ pointer: CGPoint?, at now: CFTimeInterval) {
        at = pointer
        from = nil
        velocity = .zero
        if let pointer, let last, now > last.time, now - last.time < 0.6 {
            let elapsed = CGFloat(now - last.time)
            from = last.at
            velocity = CGVector(dx: (pointer.x - last.at.x) / elapsed, dy: (pointer.y - last.at.y) / elapsed)
        }
        last = pointer.map { ($0, now) }
    }

    /// How near the pointer came to a spot since the last look.
    func nearest(to spot: CGPoint) -> CGFloat? {
        guard let at else { return nil }
        return distance(from: spot, toLineFrom: from ?? at, to: at)
    }
}

/// Paper planes: thrown from the pointer, they glide, stall or loop as they were thrown,
/// bank round at the side of the screen, and come down on whatever is under them. One that
/// is lying there is thrown again by a flick of the pointer past it.
///
/// A whole flight is worked out when it is thrown (`PaperPlanes`) and handed to the system
/// in one piece: where it goes, how its nose points, which way it faces. Nothing is done
/// while it flies but to notice when it is over.
@MainActor
final class PaperPlaneAct: SideAct {
    private unowned let show: Sideshow
    private var planes: [Plane] = []
    private var generator = SystemRandomNumberGenerator()
    private var trail = PointerTrail()
    private var isRetiring = false
    private var picture: CGImage?
    private(set) var thrown = 0

    private enum State {
        /// In the air. `expects` is where the edge it will land on was when it was thrown.
        case flying(PaperFlight, began: CFTimeInterval, expects: CGPoint?)
        case lying(owner: Surface.Owner, offset: CGFloat, until: CFTimeInterval, seated: CFTimeInterval)
        case leaving(until: CFTimeInterval)
    }

    private final class Plane {
        /// Goes where the plane goes, and faces the way it faces.
        let carrier = CALayer()
        /// Points its nose.
        let body = CALayer()
        var state: State
        var isGone = false

        init(state: State) {
            self.state = state
        }
    }

    private static let smooth = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
    /// How it lies when it has landed: a little nose down.
    private static let rest: CGFloat = -0.07

    init(show: Sideshow) {
        self.show = show
    }

    var isFinished: Bool { planes.isEmpty }

    /// Developer aid: places for a pointer that is not there to be at the next few looks.
    private var debugPointers: [CGPoint] = []

    /// Developer aid: `plane-sweep` sweeps such a pointer past the first plane that is lying.
    func debugTrigger(_ name: String) -> Bool {
        guard name == "plane-sweep" else { return false }
        let now = show.now
        guard let plane = planes.first(where: { if case .lying = $0.state { return true } else { return false } }),
              let spot = spot(of: plane, at: now) else { return false }
        debugPointers = [CGPoint(x: spot.x - 70, y: spot.y + 2), CGPoint(x: spot.x + 60, y: spot.y + 24)]
        return true
    }

    var updatesPerSecond: Int {
        guard !planes.isEmpty else { return 0 }
        var rate = debugPointers.isEmpty ? 2 : 12
        for plane in planes {
            switch plane.state {
            case .flying: rate = max(rate, 4)
            case .lying(let owner, let offset, _, _):
                // One that is lying watches for the pointer to come by, and for a whirlwind.
                if show.whirlwindNow != nil { rate = max(rate, 8) }
                if let pointer = show.nearPointer, let spot = show.point(on: owner, at: offset),
                   hypot(pointer.x - spot.x, pointer.y - spot.y) < 280 { rate = max(rate, 12) }
            case .leaving: break
            }
        }
        return rate
    }

    var debugSummary: String {
        guard !planes.isEmpty else { return "" }
        var flying = 0
        var lying = 0
        for plane in planes {
            switch plane.state {
            case .flying: flying += 1
            case .lying: lying += 1
            case .leaving: break
            }
        }
        return "planes=\(flying) flying, \(lying) lying, \(thrown) thrown"
    }

    var debugSpot: CGPoint? {
        guard let plane = planes.first else { return nil }
        return spot(of: plane, at: show.now)
    }

    /// Where a plane is on the screen at this instant.
    private func spot(of plane: Plane, at now: CFTimeInterval) -> CGPoint? {
        switch plane.state {
        case .flying(let flight, let began, _):
            return flight.sample(at: now - began).position
        case .lying(let owner, let offset, _, _):
            guard let edge = show.point(on: owner, at: offset) else { return nil }
            return CGPoint(x: edge.x, y: edge.y + plane.carrier.position.y)
        case .leaving:
            return nil
        }
    }

    // MARK: - Throwing

    /// Throws a new one from a spot in scene coordinates, or from the middle of the screen.
    @discardableResult
    func throwOne(from spot: CGPoint?, hard: Bool = false) -> Bool {
        guard !isRetiring, show.size.width > 200 else { return false }
        let wanted = spot ?? CGPoint(x: show.size.width / 2 + 1, y: show.size.height * 0.6)
        let from = CGPoint(
            x: min(max(wanted.x, 24), show.size.width - 24),
            y: min(max(wanted.y, 50), show.size.height - show.topInset - 24)
        )
        // No more than a handful at once: the one that has lain longest makes room.
        let now = show.now
        while planes.filter({ if case .leaving = $0.state { return false } else { return true } }).count >= PaperPlanes.most {
            guard let oldest = planes.first(where: { if case .lying = $0.state { return true } else { return false } })
                    ?? planes.first(where: { if case .flying = $0.state { return true } else { return false } }) else { break }
            leave(oldest, at: now)
        }
        let plane = Plane(state: .leaving(until: now))
        if picture == nil { picture = Artwork.paperPlane() }
        for layer in [plane.carrier, plane.body] { layer.actions = CALayer.noImplicitAnimations }
        plane.body.contents = picture
        plane.body.bounds = CGRect(origin: .zero, size: Artwork.paperPlaneSize)
        plane.body.anchorPoint = Artwork.paperPlaneKeel
        plane.carrier.addSublayer(plane.body)
        // In front of the animals and the fire.
        plane.carrier.zPosition = 6
        planes.append(plane)
        var toss = PaperPlanes.toss(from: from, in: show.size, using: &generator)
        // Developer aid: a throw that is always hard enough to go over.
        if hard {
            toss.speed = PaperPlanes.trimSpeed * 3.4
            toss.elevation = 0.12
        }
        launch(plane, toss, at: now)
        Narrator.say("plane: thrown from \(Int(from.x)),\(Int(from.y)) at \(Int(toss.speed)), \(Int(toss.elevation * 180 / .pi)) up, facing \(Int(toss.facing))")
        return true
    }

    /// How a share of facing is shown: never quite end on, which would be nothing at all.
    private static func shown(_ facing: CGFloat) -> CGFloat {
        facing >= 0 ? max(facing, 0.12) : min(facing, -0.12)
    }

    /// Works out a flight and hands the whole of it over.
    private func launch(_ plane: Plane, _ toss: PaperThrow, at now: CFTimeInterval) {
        let flight = PaperPlanes.fly(
            toss, wind: CGFloat(show.wind) * PaperPlanes.fullWind, soggy: show.toyWeather.isWet, in: show.size,
            surfaces: show.surfaces, depth: { [show] in show.snowDepth($0, $1) }
        )
        guard let last = flight.samples.last, flight.duration > 0 else {
            remove(plane)
            return
        }
        var expects: CGPoint?
        var endsFlat = false
        if case .landed(let owner, _) = flight.end {
            expects = show.origin(of: owner)
            endsFlat = true
        }
        CALayer.withoutAnimation {
            plane.carrier.removeAllAnimations()
            plane.body.removeAllAnimations()
            // Out of whatever it was lying on, and on to the screen itself.
            show.layer.addSublayer(plane.carrier)
            plane.carrier.opacity = 1
            plane.carrier.position = last.position
            plane.carrier.setAffineTransform(CGAffineTransform(scaleX: Self.shown(last.facing), y: 1))
            plane.body.setAffineTransform(CGAffineTransform(rotationAngle: endsFlat ? Self.rest : last.pitch))
        }
        let duration = flight.duration
        let keyTimes = flight.samples.map { NSNumber(value: $0.time / duration) }
        func handOver(_ keyPath: String, to layer: CALayer, _ values: [Any]) {
            let animation = CAKeyframeAnimation(keyPath: keyPath)
            animation.values = values
            animation.keyTimes = keyTimes
            animation.duration = duration
            animation.beginTime = now
            animation.calculationMode = .linear
            animation.preferredFrameRateRange = Self.smooth
            layer.add(animation, forKey: keyPath)
        }
        handOver("position", to: plane.carrier, flight.samples.map { NSValue(point: $0.position) })
        handOver("transform.scale.x", to: plane.carrier, flight.samples.map { NSNumber(value: Double(Self.shown($0.facing))) })
        // The last of it settles to how it lies.
        var pitches = flight.samples.map(\.pitch)
        if endsFlat, let flat = pitches.last { pitches[pitches.count - 1] = flat + Self.rest }
        handOver("transform.rotation.z", to: plane.body, pitches.map { NSNumber(value: Double($0)) })
        plane.state = .flying(flight, began: now, expects: expects)
        thrown += 1
    }

    // MARK: - Keeping up

    func advance(at now: CFTimeInterval) {
        trail.note(debugPointers.isEmpty ? show.nearPointer : debugPointers.removeFirst(), at: now)
        let whirl = show.whirlwindNow
        for plane in planes {
            switch plane.state {
            case .flying(let flight, let began, let expects):
                guard now >= began + flight.duration else { continue }
                land(plane, flight, expects: expects, at: now)

            case .lying(let owner, let offset, let until, let seated):
                guard let edge = show.point(on: owner, at: offset),
                      show.stretch(on: owner, at: offset, margin: 0) != nil else {
                    // What it was lying on has been covered, or has gone from under it.
                    slipOff(plane, at: now, push: 0)
                    continue
                }
                if now >= until || isRetiring {
                    leave(plane, at: now)
                    continue
                }
                let spot = CGPoint(x: edge.x, y: edge.y + plane.carrier.position.y)
                if let whirl, whirl.strength > 0.25, abs(whirl.foot.x - spot.x) < 46, abs(whirl.foot.y - spot.y) < 50 {
                    // A whirlwind has it: up it goes.
                    let facing: CGFloat = Bool.random(using: &generator) ? 1 : -1
                    launch(plane, PaperThrow(
                        from: CGPoint(x: spot.x, y: spot.y + 6),
                        speed: PaperPlanes.trimSpeed * .random(in: 2.6...3.5, using: &generator),
                        elevation: .random(in: 0.95...1.3, using: &generator), facing: facing
                    ), at: now)
                    Narrator.say("plane: caught up by the whirlwind at \(Int(spot.x))")
                    continue
                }
                if trail.speed >= PaperPlanes.flickSpeed, let near = trail.nearest(to: CGPoint(x: spot.x, y: spot.y + 5)),
                   near <= PaperPlanes.flickReach {
                    let toss = PaperPlanes.flick(from: CGPoint(x: spot.x, y: spot.y + 4), pointerVelocity: trail.velocity)
                    launch(plane, toss, at: now)
                    Narrator.say("plane: flicked from \(Int(spot.x)),\(Int(spot.y)) at \(Int(toss.speed)), \(Int(toss.elevation * 180 / .pi)) up, facing \(Int(toss.facing))")
                    continue
                }
                // It lies on top of the snow as the snow gets deeper.
                if now - seated > 2.5 {
                    let depth = show.snowDepth(owner, edge.x)
                    if abs(depth - plane.carrier.position.y) > 0.6 {
                        CALayer.withoutAnimation { plane.carrier.position.y = depth }
                    }
                    plane.state = .lying(owner: owner, offset: offset, until: until, seated: now)
                }

            case .leaving(let until):
                if now >= until { remove(plane) }
            }
        }
        planes.removeAll(where: \.isGone)
    }

    /// A flight is over: it lies where it came down, if that is still there.
    private func land(_ plane: Plane, _ flight: PaperFlight, expects: CGPoint?, at now: CFTimeInterval) {
        if flight.loops > 0 { show.note(.paperPlaneLoop) }
        guard case .landed(let owner, let offset) = flight.end, let last = flight.samples.last else {
            remove(plane)
            return
        }
        guard !isRetiring, let expects, let origin = show.origin(of: owner),
              hypot(origin.x - expects.x, origin.y - expects.y) < 3, let anchor = show.anchor(for: owner),
              show.stretch(on: owner, at: offset, margin: 0) != nil else {
            // The window moved while it was in the air: it goes on down from where it is.
            if isRetiring {
                leave(plane, at: now)
            } else {
                launch(plane, PaperThrow(
                    from: last.position, speed: PaperPlanes.trimSpeed * 0.85, elevation: -0.35, facing: last.facing
                ), at: now)
            }
            return
        }
        let facing: CGFloat = last.facing < 0 ? -1 : 1
        CALayer.withoutAnimation {
            plane.carrier.removeAllAnimations()
            plane.body.removeAllAnimations()
            // It rides whatever it landed on from here on.
            anchor.addSublayer(plane.carrier)
            plane.carrier.position = CGPoint(x: offset, y: last.position.y - origin.y)
            plane.carrier.setAffineTransform(CGAffineTransform(scaleX: facing, y: 1))
            plane.body.setAffineTransform(CGAffineTransform(rotationAngle: Self.rest))
        }
        let lies = show.toyWeather.isWet ? PaperPlanes.liesWet : PaperPlanes.lies
        plane.state = .lying(owner: owner, offset: offset, until: now + .random(in: lies, using: &generator), seated: now)
        Narrator.say("plane: down on \(KeptPile.name(of: owner)) at \(Int(last.position.x)),\(Int(last.position.y)) after \(String(format: "%.1f", flight.duration)) s, \(flight.loops) loops, \(flight.stalls) stalls, \(flight.turns) turns")
    }

    /// One that is lying loses its footing and glides off from where it is.
    private func slipOff(_ plane: Plane, at now: CFTimeInterval, push: CGFloat) {
        guard !isRetiring else {
            leave(plane, at: now)
            return
        }
        let from = plane.carrier.convert(CGPoint.zero, to: show.layer)
        let facing: CGFloat = push != 0 ? (push < 0 ? -1 : 1) : (plane.carrier.affineTransform().a < 0 ? -1 : 1)
        launch(plane, PaperThrow(
            from: CGPoint(x: from.x, y: from.y + 3), speed: PaperPlanes.trimSpeed * 0.9,
            elevation: 0.12, facing: facing
        ), at: now)
        Narrator.say("plane: slips off at \(Int(from.x)),\(Int(from.y))")
    }

    /// Tidied away: it fades where it is.
    private func leave(_ plane: Plane, at now: CFTimeInterval) {
        if case .leaving = plane.state { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = plane.carrier.presentation()?.opacity ?? plane.carrier.opacity
        fade.toValue = 0
        fade.duration = 0.7
        fade.beginTime = now
        CALayer.withoutAnimation { plane.carrier.opacity = 0 }
        plane.carrier.add(fade, forKey: "leave")
        plane.state = .leaving(until: now + 0.7)
    }

    private func remove(_ plane: Plane) {
        CALayer.withoutAnimation { plane.carrier.removeFromSuperlayer() }
        plane.isGone = true
    }

    // MARK: - What happens to what they lie on

    func forget(_ owner: Surface.Owner) {
        let now = show.now
        for plane in planes {
            guard case .lying(let its, _, _, _) = plane.state, its == owner else { continue }
            slipOff(plane, at: now, push: 0)
        }
        planes.removeAll(where: \.isGone)
    }

    func jolt(_ owner: Surface.Owner, by step: RestingLoad.Step) {
        // Paper is light: any jerk hard enough to be told of sends it off.
        guard max(abs(step.slipSpeed), step.separation) > 40 else { return }
        let now = show.now
        for plane in planes {
            guard case .lying(let its, _, _, _) = plane.state, its == owner else { continue }
            // It goes the way it was slipping: `slipSpeed` says only how fast.
            slipOff(plane, at: now, push: step.slide)
        }
    }

    func clear() {
        for plane in planes { CALayer.withoutAnimation { plane.carrier.removeFromSuperlayer() } }
        planes.removeAll()
    }

    func retire() {
        isRetiring = true
        let now = show.now
        for plane in planes { leave(plane, at: now) }
    }

    /// Wanted again after having been sent off.
    func comeBack() {
        isRetiring = false
    }
}

/// Soap bubbles, or the seeds of a dandelion clock: a breath of them from the pointer, each
/// carried off on the wind in its own way.
///
/// The whole way of each is worked out when it is blown (`Drifters`) and handed to the
/// system in one piece. While any are out this looks a few times a second for the pointer:
/// a bubble bursts at its touch, and a seed is sent off again by it. Where each one is at
/// that moment is worked out from its way, never asked of the screen.
@MainActor
final class DriftToyAct: SideAct {
    let kind: Drifters.Kind
    private unowned let show: Sideshow
    private var items: [Item] = []
    private var generator = SystemRandomNumberGenerator()
    private var trail = PointerTrail()
    private var isRetiring = false
    private var pictures: [String: CGImage] = [:]
    /// The head of a clock that has just been blown, fading where it was held.
    private var heads: [(layer: CALayer, until: CFTimeInterval)] = []
    private(set) var blown = 0
    private(set) var burst = 0
    private(set) var frozen = 0

    private enum State {
        /// In the air, from `began`, which may be a moment off yet.
        case drifting(Drift, began: CFTimeInterval, expects: CGPoint?)
        case settled(owner: Surface.Owner, offset: CGFloat, until: CFTimeInterval, isFrozen: Bool)
        case ending(until: CFTimeInterval)
    }

    private final class Item {
        /// Goes where it goes.
        let carrier = CALayer()
        /// The picture of it, which sways or wobbles.
        let body = CALayer()
        let radius: CGFloat
        var state: State
        var isGone = false
        /// Whether the pointer's touch counts yet. It is blown from the pointer, and has to
        /// have got clear of it first.
        var isClear = false

        init(radius: CGFloat, state: State) {
            self.radius = radius
            self.state = state
        }
    }

    private static let easy = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)

    init(show: Sideshow, kind: Drifters.Kind) {
        self.show = show
        self.kind = kind
    }

    var isFinished: Bool { items.isEmpty && heads.isEmpty }

    /// Developer aid: places for a pointer that is not there to be at the next few looks, and
    /// whether it is to be put on the first one in the air at the next look.
    private var debugPointers: [CGPoint] = []
    private var debugTouches = false

    /// Developer aid: `bubbles-touch` and `seeds-touch` put such a pointer on the first one in
    /// the air; `bubbles-sweep` and `seeds-sweep` sweep it past the first one that has settled.
    func debugTrigger(_ name: String) -> Bool {
        let mine = kind == .bubble ? "bubbles" : "seeds"
        if name == mine + "-touch" {
            debugTouches = items.contains { if case .drifting = $0.state { return true } else { return false } }
            return debugTouches
        }
        guard name == mine + "-sweep" else { return false }
        let now = show.now
        guard let item = items.first(where: { if case .settled = $0.state { return true } else { return false } }),
              let spot = spot(of: item, at: now) else { return false }
        debugPointers = [CGPoint(x: spot.x - 50, y: spot.y + 1), CGPoint(x: spot.x + 40, y: spot.y + 9)]
        return true
    }

    var updatesPerSecond: Int {
        guard !items.isEmpty else { return heads.isEmpty ? 0 : 2 }
        var rate = debugPointers.isEmpty ? 2 : 12
        for item in items {
            switch item.state {
            case .drifting:
                // In the air they are watched for the pointer's touch.
                return 10
            case .settled(let owner, let offset, _, _):
                if show.whirlwindNow != nil { rate = max(rate, 8) }
                if let pointer = show.nearPointer, let spot = show.point(on: owner, at: offset),
                   hypot(pointer.x - spot.x, pointer.y - spot.y) < 220 { rate = max(rate, 10) }
            case .ending: break
            }
        }
        return rate
    }

    var debugSummary: String {
        guard !items.isEmpty else { return "" }
        var drifting = 0
        var settled = 0
        var ice = 0
        for item in items {
            switch item.state {
            case .drifting: drifting += 1
            case .settled(_, _, _, let isFrozen):
                settled += 1
                if isFrozen { ice += 1 }
            case .ending: break
            }
        }
        let name = kind == .bubble ? "bubbles" : "seeds"
        return "\(name)=\(drifting) in the air, \(settled) settled"
            + (kind == .bubble ? ", \(ice) frozen, \(burst) burst" : "") + ", \(blown) blown"
    }

    var debugSpot: CGPoint? {
        guard let item = items.first else { return nil }
        return spot(of: item, at: show.now)
    }

    private func picture(_ name: String, _ make: () -> CGImage?) -> CGImage? {
        if let made = pictures[name] { return made }
        let made = make()
        pictures[name] = made
        return made
    }

    /// Where one is on the screen at this instant.
    private func spot(of item: Item, at now: CFTimeInterval) -> CGPoint? {
        switch item.state {
        case .drifting(let drift, let began, _):
            return drift.position(at: now - began)
        case .settled(let owner, let offset, _, _):
            guard let edge = show.point(on: owner, at: offset) else { return nil }
            return CGPoint(x: edge.x, y: edge.y + item.carrier.position.y)
        case .ending:
            return nil
        }
    }

    // MARK: - Blowing

    /// Blows a breath of them from a spot in scene coordinates, or from the middle of the screen.
    @discardableResult
    func blow(from spot: CGPoint?) -> Bool {
        guard !isRetiring, show.size.width > 200 else { return false }
        let wanted = spot ?? CGPoint(x: show.size.width / 2 + 1, y: show.size.height * 0.55)
        let from = CGPoint(
            x: min(max(wanted.x, 20), show.size.width - 20),
            y: min(max(wanted.y, 40), show.size.height - show.topInset - 20)
        )
        let now = show.now
        // Towards whichever side there is more room on, unless the wind says otherwise.
        var way: CGFloat = from.x < show.size.width / 2 ? 1 : -1
        if abs(show.wind) > 0.25 { way = show.wind > 0 ? 1 : -1 }
        let count = Int.random(in: kind == .bubble ? Drifters.bubblesInABreath : Drifters.seedsOnAClock, using: &generator)
        // Room is made for them by the ones that have been out longest.
        let most = kind == .bubble ? Drifters.mostBubbles : Drifters.mostSeeds
        var out = items.filter { if case .ending = $0.state { return false } else { return true } }
        while out.count + count > most, let oldest = out.first {
            end(oldest, at: now, quietly: true)
            out.removeFirst()
        }

        for index in 0..<count {
            let radius: CGFloat
            let puff: CGVector
            let delay: Double
            switch kind {
            case .bubble:
                // More small ones than big.
                let share = CGFloat.random(in: 0...1, using: &generator)
                radius = Drifters.bubbleRadius.lowerBound
                    + (Drifters.bubbleRadius.upperBound - Drifters.bubbleRadius.lowerBound) * share * share
                let speed = CGFloat.random(in: 110...220, using: &generator)
                let rise = CGFloat.random(in: -0.3...0.45, using: &generator)
                puff = CGVector(dx: way * speed * cos(rise), dy: speed * sin(rise) + 18)
                // One after another, as they leave the ring.
                delay = Double(index) * 0.085 + .random(in: 0...0.04, using: &generator)
            case .seed:
                radius = 5
                let speed = CGFloat.random(in: 50...170, using: &generator)
                let rise = CGFloat.random(in: -0.5...0.95, using: &generator)
                puff = CGVector(dx: way * speed * cos(rise), dy: speed * sin(rise) + 22)
                delay = .random(in: 0...0.5, using: &generator)
            }
            let item = Item(radius: radius, state: .ending(until: now))
            for layer in [item.carrier, item.body] { layer.actions = CALayer.noImplicitAnimations }
            dress(item, isFrozen: false)
            item.carrier.addSublayer(item.body)
            item.carrier.zPosition = 5
            items.append(item)
            start(item, from: from, puff: puff, at: now + delay)
        }
        if kind == .seed { showHead(at: from, at: now) }
        blown += count
        Narrator.say("\(kind == .bubble ? "bubbles" : "seeds"): \(count) blown from \(Int(from.x)),\(Int(from.y))")
        return true
    }

    /// Gives one its picture, at its size.
    private func dress(_ item: Item, isFrozen: Bool) {
        CALayer.withoutAnimation {
            switch kind {
            case .bubble:
                item.body.contents = isFrozen
                    ? picture("frozen") { Artwork.frozenBubble() } : picture("bubble") { Artwork.soapBubble() }
                let side = Artwork.bubbleSide * item.radius / Artwork.bubbleDrawnRadius
                item.body.bounds = CGRect(x: 0, y: 0, width: side, height: side)
                item.body.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            case .seed:
                item.body.contents = picture("seed") { Artwork.dandelionSeed() }
                item.body.bounds = CGRect(origin: .zero, size: Artwork.dandelionSeedSize)
                item.body.anchorPoint = Artwork.dandelionSeedFoot
            }
        }
    }

    /// The head of the clock shows for a moment where it was held, and thins as they leave it.
    private func showHead(at spot: CGPoint, at now: CFTimeInterval) {
        let head = CALayer()
        head.actions = CALayer.noImplicitAnimations
        head.contents = picture("clock") { Artwork.dandelionClock() }
        head.bounds = CGRect(x: 0, y: 0, width: Artwork.dandelionClockSide, height: Artwork.dandelionClockSide)
        head.position = spot
        head.opacity = 0
        head.zPosition = 5
        CALayer.withoutAnimation { show.layer.addSublayer(head) }
        let thin = CAKeyframeAnimation(keyPath: "opacity")
        thin.values = [0, 1, 0.9, 0]
        thin.keyTimes = [0, 0.12, 0.35, 1]
        thin.duration = 0.8
        thin.beginTime = now
        head.add(thin, forKey: "thin")
        let shrink = CABasicAnimation(keyPath: "transform.scale")
        shrink.fromValue = 1
        shrink.toValue = 0.45
        shrink.duration = 0.8
        shrink.beginTime = now
        shrink.timingFunction = CAMediaTimingFunction(name: .easeIn)
        head.add(shrink, forKey: "shrink")
        heads.append((head, now + 0.8))
    }

    /// Works out the way of one from here and hands the whole of it over.
    private func start(_ item: Item, from: CGPoint, puff: CGVector, at began: CFTimeInterval) {
        let weather = show.toyWeather
        let life = Drifters.bubbleLife(radius: item.radius, isWet: weather.isWet, using: &generator)
        let drift = Drifters.drift(
            kind, from: from, puff: puff, radius: item.radius, life: life,
            wind: CGFloat(show.wind) * Drifters.fullWind, isWet: weather.isWet, in: show.size,
            surfaces: show.surfaces, depth: { [show] in show.snowDepth($0, $1) }, using: &generator
        )
        guard let last = drift.samples.last, drift.duration > 0 else {
            remove(item)
            return
        }
        var expects: CGPoint?
        if case .settled(let owner, _) = drift.end { expects = show.origin(of: owner) }
        let now = show.now
        CALayer.withoutAnimation {
            item.carrier.removeAllAnimations()
            item.body.removeAllAnimations()
            show.layer.addSublayer(item.carrier)
            item.carrier.opacity = 1
            item.carrier.position = last.position
            item.body.setAffineTransform(.identity)
        }
        let move = CAKeyframeAnimation(keyPath: "position")
        move.values = drift.samples.map { NSValue(point: $0.position) }
        move.keyTimes = drift.samples.map { NSNumber(value: $0.time / drift.duration) }
        move.duration = drift.duration
        move.beginTime = began
        // Smoothly through each place it is to be at, at the time it is to be there.
        move.calculationMode = .cubic
        // Until its turn comes it waits where it starts, unseen.
        move.fillMode = .backwards
        move.preferredFrameRateRange = Self.easy
        item.carrier.add(move, forKey: "drift")
        if began > now {
            let appear = CABasicAnimation(keyPath: "opacity")
            appear.fromValue = 0
            appear.toValue = 1
            appear.duration = 0.12
            appear.beginTime = began
            appear.fillMode = .backwards
            item.carrier.add(appear, forKey: "appear")
        }
        // It grows out of the ring, or off the clock, as it leaves.
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.3
        grow.toValue = 1
        grow.duration = kind == .bubble ? 0.35 : 0.2
        grow.beginTime = began
        grow.fillMode = .backwards
        item.carrier.add(grow, forKey: "grow")
        sway(item, from: began)
        item.isClear = false
        item.state = .drifting(drift, began: began, expects: expects)
    }

    /// A bubble wobbles as it goes, and a seed swings under its down. Set going once.
    private func sway(_ item: Item, from began: CFTimeInterval) {
        switch kind {
        case .bubble:
            let wobble = CAKeyframeAnimation(keyPath: "transform.scale.x")
            wobble.values = [1, 1.06, 0.95, 1.03, 1]
            wobble.duration = .random(in: 0.9...1.5, using: &generator)
            wobble.repeatCount = .infinity
            wobble.beginTime = began
            wobble.preferredFrameRateRange = Self.easy
            item.body.add(wobble, forKey: "wobble")
        case .seed:
            let swing = CABasicAnimation(keyPath: "transform.rotation.z")
            let lean = CGFloat.random(in: 0.14...0.3, using: &generator)
            swing.fromValue = -lean
            swing.toValue = lean
            swing.duration = .random(in: 0.9...1.5, using: &generator)
            swing.autoreverses = true
            swing.repeatCount = .infinity
            swing.beginTime = began - .random(in: 0...1, using: &generator)
            swing.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            swing.preferredFrameRateRange = Self.easy
            item.body.add(swing, forKey: "swing")
        }
    }

    // MARK: - Keeping up

    func advance(at now: CFTimeInterval) {
        var pointer = debugPointers.isEmpty ? show.nearPointer : debugPointers.removeFirst()
        if debugTouches {
            debugTouches = false
            let first = items.first { item in
                if case .drifting(_, let began, _) = item.state { return now >= began }
                return false
            }
            if let first, let spot = spot(of: first, at: now) { pointer = spot }
        }
        trail.note(pointer, at: now)
        let whirl = show.whirlwindNow
        if !heads.isEmpty {
            for head in heads where now >= head.until { CALayer.withoutAnimation { head.layer.removeFromSuperlayer() } }
            heads.removeAll { now >= $0.until }
        }
        for item in items {
            switch item.state {
            case .drifting(let drift, let began, let expects):
                let time = now - began
                guard time >= 0 else { continue }
                if time >= drift.duration {
                    arrive(item, drift, expects: expects, at: now)
                    continue
                }
                let spot = drift.position(at: time)
                if let whirl, whirl.strength > 0.25, abs(whirl.foot.x - spot.x) < 56,
                   spot.y > whirl.foot.y - 10, spot.y < whirl.foot.y + 150 {
                    caught(item, at: spot, by: whirl.foot, at: now)
                    continue
                }
                let near = trail.nearest(to: spot)
                if !item.isClear {
                    item.isClear = near.map { $0 > item.radius + Drifters.touch + 12 } ?? true
                } else if let near, near <= item.radius + Drifters.touch {
                    touched(item, at: spot, at: now)
                }

            case .settled(let owner, let offset, let until, _):
                guard let edge = show.point(on: owner, at: offset),
                      show.stretch(on: owner, at: offset, margin: 0) != nil else {
                    disturb(item, at: now, lift: 30)
                    continue
                }
                if now >= until || isRetiring {
                    end(item, at: now, quietly: false)
                    continue
                }
                let spot = CGPoint(x: edge.x, y: edge.y + item.carrier.position.y)
                if let whirl, whirl.strength > 0.25, abs(whirl.foot.x - spot.x) < 50, abs(whirl.foot.y - spot.y) < 50 {
                    caught(item, at: spot, by: whirl.foot, at: now)
                    continue
                }
                guard let near = trail.nearest(to: spot) else { continue }
                switch kind {
                case .bubble:
                    if near <= item.radius + Drifters.touch { end(item, at: now, quietly: false) }
                case .seed:
                    // A lying seed is lifted by the pointer brushing past, not by its resting there.
                    if near <= 26, trail.speed >= Drifters.liftSpeed { touched(item, at: spot, at: now) }
                }

            case .ending(let until):
                if now >= until { remove(item) }
            }
        }
        items.removeAll(where: \.isGone)
    }

    /// Its way through the air is over.
    private func arrive(_ item: Item, _ drift: Drift, expects: CGPoint?, at now: CFTimeInterval) {
        guard let last = drift.samples.last else {
            remove(item)
            return
        }
        switch drift.end {
        case .gone:
            Narrator.say("\(kind.rawValue): off the screen at \(Int(last.position.x)),\(Int(last.position.y)) after \(String(format: "%.1f", drift.duration)) s")
            remove(item)
        case .spent:
            Narrator.say("\(kind.rawValue): its time up at \(Int(last.position.x)),\(Int(last.position.y)) after \(String(format: "%.1f", drift.duration)) s")
            end(item, at: now, quietly: false)
        case .settled(let owner, let offset):
            guard !isRetiring, let expects, let origin = show.origin(of: owner),
                  hypot(origin.x - expects.x, origin.y - expects.y) < 3, let anchor = show.anchor(for: owner),
                  show.stretch(on: owner, at: offset, margin: 0) != nil else {
                // What it was coming down on has moved: a bubble has had its time, a seed goes on down.
                if kind == .seed, !isRetiring {
                    start(item, from: last.position, puff: .zero, at: now)
                } else {
                    end(item, at: now, quietly: false)
                }
                return
            }
            let weather = show.toyWeather
            let depth = show.snowDepth(owner, last.position.x)
            var stays: Double
            var isFrozen = false
            switch kind {
            case .bubble:
                // On snow, in the cold, it freezes where it sits.
                isFrozen = weather.isFreezing && depth > 1.5
                stays = .random(in: isFrozen ? Drifters.frozenFor : Drifters.bubbleSits, using: &generator)
                if weather.isWet { stays = min(stays, 1.2) }
            case .seed:
                stays = .random(in: Drifters.seedLies, using: &generator)
                if weather.isWet { stays *= 0.2 }
            }
            let lean = CGFloat.random(in: 0.5...1.1, using: &generator) * (Bool.random(using: &generator) ? 1 : -1)
            CALayer.withoutAnimation {
                item.carrier.removeAllAnimations()
                item.body.removeAllAnimations()
                anchor.addSublayer(item.carrier)
                item.carrier.position = CGPoint(x: offset, y: last.position.y - origin.y)
                switch kind {
                case .bubble:
                    // It sits a little flattened where it touches.
                    item.body.setAffineTransform(CGAffineTransform(scaleX: 1.04, y: 0.93))
                case .seed:
                    // It lies over on its down.
                    item.body.setAffineTransform(CGAffineTransform(rotationAngle: lean))
                }
            }
            if isFrozen {
                dress(item, isFrozen: true)
                let frost = CABasicAnimation(keyPath: "opacity")
                frost.fromValue = 0.35
                frost.toValue = 1
                frost.duration = 1.1
                frost.beginTime = now
                item.body.add(frost, forKey: "frost")
                frozen += 1
                show.note(.frozenBubble)
                Narrator.say("bubbles: one froze on \(KeptPile.name(of: owner)) at \(Int(last.position.x))")
            }
            item.state = .settled(owner: owner, offset: offset, until: now + stays, isFrozen: isFrozen)
            if kind == .bubble, !isFrozen {
                Narrator.say("bubble: sits on \(KeptPile.name(of: owner)) at \(Int(last.position.x)),\(Int(last.position.y)) for \(String(format: "%.1f", stays)) s, snow \(String(format: "%.1f", depth)) deep")
            }
        }
    }

    /// The pointer has touched it: a bubble bursts, a seed is sent off again.
    private func touched(_ item: Item, at spot: CGPoint, at now: CFTimeInterval) {
        Narrator.say("\(kind.rawValue): touched at \(Int(spot.x)),\(Int(spot.y)), the pointer at \(Int(trail.at?.x ?? -1)),\(Int(trail.at?.y ?? -1)) going \(Int(trail.speed))")
        switch kind {
        case .bubble:
            pin(item, at: spot)
            end(item, at: now, quietly: false)
        case .seed:
            // Away from the pointer, and up, the harder the faster it came by.
            let pace = min(trail.speed, 900)
            var away = CGVector(dx: trail.velocity.dx, dy: trail.velocity.dy)
            if pace < 30, let pointer = trail.at {
                away = CGVector(dx: spot.x - pointer.x, dy: spot.y - pointer.y)
            }
            let length = max(hypot(away.dx, away.dy), 1)
            let push = 50 + pace * 0.22
            let puff = CGVector(
                dx: away.dx / length * push + .random(in: -25...25, using: &generator),
                dy: abs(away.dy / length) * push * 0.5 + .random(in: 45...95, using: &generator)
            )
            start(item, from: CGPoint(x: spot.x, y: spot.y + 2), puff: puff, at: now)
        }
    }

    /// A whirlwind has it: a bubble bursts, a seed is carried up and round.
    private func caught(_ item: Item, at spot: CGPoint, by foot: CGPoint, at now: CFTimeInterval) {
        switch kind {
        case .bubble:
            pin(item, at: spot)
            end(item, at: now, quietly: false)
        case .seed:
            let side: CGFloat = spot.x < foot.x ? 1 : -1
            let puff = CGVector(
                dx: side * .random(in: 40...130, using: &generator), dy: .random(in: 170...290, using: &generator)
            )
            start(item, from: CGPoint(x: spot.x, y: spot.y + 3), puff: puff, at: now)
        }
    }

    /// Stops one that is in the air where it is, so that what happens to it next happens there.
    private func pin(_ item: Item, at spot: CGPoint) {
        guard case .drifting = item.state else { return }
        CALayer.withoutAnimation {
            item.carrier.removeAnimation(forKey: "drift")
            item.carrier.position = spot
        }
    }

    /// One that has settled loses what it was on: a bubble bursts, a seed is in the air again.
    private func disturb(_ item: Item, at now: CFTimeInterval, lift: CGFloat) {
        switch kind {
        case .bubble:
            end(item, at: now, quietly: false)
        case .seed:
            guard !isRetiring else {
                end(item, at: now, quietly: true)
                return
            }
            let from = item.carrier.convert(CGPoint.zero, to: show.layer)
            start(item, from: CGPoint(x: from.x, y: from.y + 2),
                  puff: CGVector(dx: .random(in: -40...40, using: &generator), dy: lift), at: now)
        }
    }

    /// It is over for this one: a bubble bursts into droplets, a frozen one falls in, a seed fades.
    private func end(_ item: Item, at now: CFTimeInterval, quietly: Bool) {
        if case .ending = item.state { return }
        if case .drifting(let drift, let began, _) = item.state {
            // Wherever it has got to.
            pin(item, at: drift.position(at: now - began))
        }
        var isFrozen = false
        if case .settled(_, _, _, let frozen) = item.state { isFrozen = frozen }
        let length: Double
        if kind == .bubble, !quietly, !isFrozen {
            // The film is gone at once, and its droplets fly a little way out.
            CALayer.withoutAnimation {
                item.body.removeAllAnimations()
                item.body.setAffineTransform(.identity)
                item.body.contents = picture("pop") { Artwork.bubblePop() }
            }
            length = 0.26
            let spread = CABasicAnimation(keyPath: "transform.scale")
            spread.fromValue = 0.85
            spread.toValue = 1.7
            spread.duration = length
            spread.beginTime = now
            spread.timingFunction = CAMediaTimingFunction(name: .easeOut)
            item.body.add(spread, forKey: "spread")
            burst += 1
        } else if isFrozen {
            // It crumples in on itself.
            length = 0.9
            let fall = CABasicAnimation(keyPath: "transform.scale.y")
            fall.fromValue = 0.93
            fall.toValue = 0.2
            fall.duration = length
            fall.beginTime = now
            fall.timingFunction = CAMediaTimingFunction(name: .easeIn)
            item.body.add(fall, forKey: "fall")
        } else {
            length = 0.6
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = length
        fade.beginTime = now
        CALayer.withoutAnimation { item.carrier.opacity = 0 }
        item.carrier.add(fade, forKey: "end")
        item.state = .ending(until: now + length)
    }

    private func remove(_ item: Item) {
        CALayer.withoutAnimation { item.carrier.removeFromSuperlayer() }
        item.isGone = true
    }

    // MARK: - What happens to what they lie on

    func forget(_ owner: Surface.Owner) {
        let now = show.now
        for item in items {
            guard case .settled(let its, _, _, _) = item.state, its == owner else { continue }
            disturb(item, at: now, lift: 20)
        }
    }

    func jolt(_ owner: Surface.Owner, by step: RestingLoad.Step) {
        guard max(abs(step.slipSpeed), step.separation) > 40 else { return }
        let now = show.now
        for item in items {
            guard case .settled(let its, _, _, _) = item.state, its == owner else { continue }
            disturb(item, at: now, lift: 60 + min(step.separation, 200) * 0.3)
        }
    }

    func clear() {
        CALayer.withoutAnimation {
            for item in items { item.carrier.removeFromSuperlayer() }
            for head in heads { head.layer.removeFromSuperlayer() }
        }
        items.removeAll()
        heads.removeAll()
    }

    func retire() {
        isRetiring = true
        let now = show.now
        for item in items { end(item, at: now, quietly: kind == .seed) }
    }

    /// Wanted again after having been sent off.
    func comeBack() {
        isRetiring = false
    }
}
