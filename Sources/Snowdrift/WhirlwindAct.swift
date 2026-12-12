import AppKit
import SnowCore

/// A small whirlwind: it forms at one end of an edge, runs along it lifting what lies there,
/// and dies away at the other end.
///
/// Where it goes and how strongly it spins is `Whirlwind`'s business. This draws the funnel:
/// a stack of rings whose dashes run round them, and a few specks of whatever it has picked
/// up going round with them. Every ring and speck is given its turning once, when the
/// whirlwind forms, and the system keeps it turning; the funnel as a whole is handed its way
/// along the edge in one piece. All that is left to do while it runs is to lift what its foot
/// passes over, a few times a second.
@MainActor
final class WhirlwindAct: SideAct {
    private unowned let show: Sideshow
    /// The weather it is in, which is what it is made of and whether one comes by itself.
    private var kind = EffectKind.clear
    private var comesByItself = false
    /// When the next is due to come by itself.
    private var nextDue: CFTimeInterval?
    private var running: Running?
    private var generator = SystemRandomNumberGenerator()
    private var pictures: [Whirlwinds.Load: [CGImage]] = [:]
    private var bodies: [Whirlwinds.Load: CGImage] = [:]

    private struct Running {
        /// Its run, in points along its edge from the left end of the edge.
        var wind: Whirlwind
        let funnel: CALayer
        var lastBite: CFTimeInterval
        /// Set when it has been cut short: it is gone at this time.
        var goesAt: CFTimeInterval?
    }

    private static let rings = 7
    private static let specks = 10
    private static let smooth = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)

    init(show: Sideshow) {
        self.show = show
    }

    var updatesPerSecond: Int {
        if running != nil { return 8 }
        return nextDue == nil ? 0 : 1
    }

    var isFinished: Bool { running == nil }

    var debugSummary: String {
        guard let running else { return "" }
        let now = show.now
        return "whirlwind=\(Whirlwinds.load(in: kind).rawValue)@\(Int(running.wind.x(at: now)))"
            + ",strength=\(Int((running.wind.strength(at: now) * 100).rounded())) "
    }

    var debugSpot: CGPoint? {
        guard let running else { return nil }
        return show.point(on: running.wind.owner, at: running.wind.x(at: show.now))
    }

    /// Where one is at this instant, for whatever else on the screen it might catch up: its
    /// foot in scene coordinates, and how strongly it is spinning.
    var whereabouts: (foot: CGPoint, strength: CGFloat)? {
        guard let running, running.goesAt == nil else { return nil }
        let now = show.now
        guard let foot = show.point(on: running.wind.owner, at: running.wind.x(at: now)) else { return nil }
        return (foot, running.wind.strength(at: now))
    }

    /// The weather has changed, or whether whirlwinds are wanted has.
    func set(kind new: EffectKind, comesByItself comes: Bool) {
        kind = new
        guard comes != comesByItself else { return }
        comesByItself = comes
        // The first is not long in coming, so that there is one to be seen.
        nextDue = comes ? show.now + .random(in: 25...70, using: &generator) : nil
    }

    func advance(at now: CFTimeInterval) {
        if var run = running {
            if run.wind.isOver(at: now) || (run.goesAt.map { now >= $0 } ?? false) {
                finish()
            } else if run.goesAt == nil, run.wind.lifts(at: now), now - run.lastBite >= Whirlwind.biteInterval - 0.03 {
                run.lastBite = now
                running = run
                bite(run.wind, at: now)
            }
            return
        }
        if let due = nextDue, now >= due {
            // With nowhere to run just now, it looks again before long.
            nextDue = now + (start(near: nil, at: now) ? .random(in: Whirlwinds.interval, using: &generator) : 20)
        }
    }

    /// Sends one now, along whatever is below `point` if a spot is given.
    /// - Returns: False if one is out already, or nothing on the screen is long enough for one.
    @discardableResult
    func send(near point: CGPoint?) -> Bool {
        start(near: point, at: show.now)
    }

    func forget(_ owner: Surface.Owner) {
        // The layer that rode with the edge has gone already, and the funnel with it.
        if running?.wind.owner == owner { running = nil }
    }

    func surfacesDidChange() {
        guard let running, running.goesAt == nil else { return }
        // A window has come in front of where it is, and it is not to be drawn on top of that.
        if show.stretch(on: running.wind.owner, at: running.wind.x(at: show.now), margin: 0) == nil {
            dieAway(at: show.now)
        }
    }

    func clear() {
        finish()
        nextDue = comesByItself ? show.now + .random(in: Whirlwinds.interval, using: &generator) : nil
    }

    func retire() {
        nextDue = nil
        comesByItself = false
        if running != nil { dieAway(at: show.now) }
    }

    // MARK: - One whirlwind

    private func start(near point: CGPoint?, at now: CFTimeInterval) -> Bool {
        guard running == nil else { return false }
        let perches = show.perches(atLeast: Whirlwind.leastRun, margin: 14)
        guard let route = Whirlwinds.route(among: perches, wind: show.wind, near: point, using: &generator),
              let surface = show.surface(of: route.owner), let anchor = show.anchor(for: route.owner) else { return false }

        let wind = Whirlwind(
            owner: route.owner, from: route.from - surface.originX, to: route.to - surface.originX,
            speed: .random(in: Whirlwind.speed, using: &generator), start: now,
            wander: .random(in: 4...10, using: &generator), wanderRate: .random(in: 1.4...2.6, using: &generator)
        )
        let load = Whirlwinds.load(in: kind)
        let funnel = makeFunnel(of: load, for: wind, on: surface)
        anchor.addSublayer(funnel)
        running = Running(wind: wind, funnel: funnel, lastBite: now)
        show.cue(.whoosh)
        show.note(.whirlwind)
        Narrator.say(
            "whirlwind: of \(load.rawValue) on \(route.owner) from \(Int(route.from)) to \(Int(route.to)) at \(Int(wind.speed))"
        )
        return true
    }

    private func finish() {
        guard let run = running else { return }
        CALayer.withoutAnimation { run.funnel.removeFromSuperlayer() }
        running = nil
    }

    /// Cut short: it fades where it is.
    private func dieAway(at now: CFTimeInterval) {
        guard var run = running, run.goesAt == nil else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = Float(run.wind.strength(at: now))
        fade.toValue = 0
        fade.duration = 0.35
        fade.beginTime = run.funnel.convertTime(CACurrentMediaTime(), from: nil)
        fade.fillMode = .both
        fade.isRemovedOnCompletion = false
        run.funnel.add(fade, forKey: "strength")
        run.goesAt = now + 0.4
        running = run
    }

    /// Lifts what lies under its foot.
    private func bite(_ wind: Whirlwind, at now: CFTimeInterval) {
        let offset = wind.x(at: now)
        guard show.stretch(on: wind.owner, at: offset, margin: 0) != nil,
              let foot = show.point(on: wind.owner, at: offset) else {
            dieAway(at: now)
            return
        }
        show.whirl(wind.owner, (foot.x - Whirlwind.reach)...(foot.x + Whirlwind.reach), foot, wind.direction)
    }

    // MARK: - Drawing

    private static func tint(of load: Whirlwinds.Load) -> (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        switch load {
        case .snow: return (0.95, 0.97, 1, 0.9)
        case .sand: return (0.90, 0.73, 0.45, 0.85)
        case .leaves: return (0.78, 0.66, 0.46, 0.6)
        case .petals: return (0.99, 0.86, 0.9, 0.75)
        case .dust: return (0.80, 0.76, 0.68, 0.6)
        }
    }

    private func specks(of load: Whirlwinds.Load) -> [CGImage] {
        if let known = pictures[load] { return known }
        let made: [CGImage]
        switch load {
        case .snow: made = [Artwork.snowDot()].compactMap { $0 }
        case .sand: made = [Artwork.sandGrain()].compactMap { $0 }
        case .leaves: made = Artwork.leaves()
        case .petals: made = Artwork.petals()
        case .dust: made = [Artwork.whirlDust()].compactMap { $0 }
        }
        pictures[load] = made
        return made
    }

    private static func speckSize(of load: Whirlwinds.Load) -> ClosedRange<CGFloat> {
        switch load {
        case .snow: return 3.5...6
        case .sand: return 2.5...4
        case .leaves: return 8...12
        case .petals: return 6...9
        case .dust: return 4...7
        }
    }

    /// Builds the funnel, already turning, and already on its way along the edge.
    private func makeFunnel(of load: Whirlwinds.Load, for wind: Whirlwind, on surface: Surface) -> CALayer {
        let funnel = CALayer()
        funnel.actions = CALayer.noImplicitAnimations
        funnel.anchorPoint = .zero
        funnel.bounds = .zero
        funnel.opacity = 0
        let colour = Self.tint(of: load)
        let begin = funnel.convertTime(CACurrentMediaTime(), from: nil)
        let direction = wind.direction

        // The body of it: a faint column of whatever it has taken up.
        if bodies[load] == nil {
            bodies[load] = Artwork.whirlBody(red: colour.red, green: colour.green, blue: colour.blue)
        }
        let body = CALayer()
        body.actions = CALayer.noImplicitAnimations
        body.contents = bodies[load]
        body.bounds = CGRect(x: 0, y: 0, width: Whirlwind.topWidth + 14, height: Whirlwind.height + 8)
        body.anchorPoint = CGPoint(x: 0.5, y: 0)
        body.position = CGPoint(x: -direction * 4, y: -2)
        // The picture trails off to the left, as one going to the right does.
        if direction < 0 { body.transform = CATransform3DMakeScale(-1, 1, 1) }
        body.opacity = 0.9
        funnel.addSublayer(body)

        // The rings, from the foot up. The top of the funnel trails behind the foot.
        for index in 0..<Self.rings {
            let share = (CGFloat(index) + 0.5) / CGFloat(Self.rings)
            let height = Whirlwind.height * share
            let width = Whirlwind.width(atHeight: height)
            let tall = max(width * 0.3, 4)
            let lean = -direction * 13 * pow(share, 1.6)

            let ring = CALayer()
            ring.actions = CALayer.noImplicitAnimations
            ring.anchorPoint = .zero
            ring.bounds = .zero
            ring.position = CGPoint(x: lean, y: height)
            funnel.addSublayer(ring)

            // It snakes: each ring sways a little later than the one below it.
            let reach = 1.5 + 5 * share
            let sway = CAKeyframeAnimation(keyPath: "position.x")
            sway.values = (0...12).map { step in
                lean + reach * sin(2 * .pi * CGFloat(step) / 12 - CGFloat(index) * 0.7)
            }
            sway.calculationMode = .cubic
            sway.duration = 1.15
            sway.repeatCount = .infinity
            sway.beginTime = begin
            sway.preferredFrameRateRange = Self.smooth
            ring.add(sway, forKey: "sway")

            // The far half of each ring is fainter than the near half, and the dashes run the
            // other way along it, which is what makes it look as if it were going round.
            let around = CGFloat.pi * (3 * (width + tall) / 2 - sqrt((3 * width + tall) * (width + 3 * tall)) / 2)
            let dashes = width > 30 ? 2 : 1
            let period = around / 2 / CGFloat(dashes)
            let turn = 0.34 + 0.3 * Double(share)
            for (isNear, alpha) in [(false, 0.38), (true, 1.0)] {
                let arc = CAShapeLayer()
                arc.actions = CALayer.noImplicitAnimations
                let path = CGMutablePath()
                // Near: from the left round the bottom to the right. Far: from the right over the top to the left.
                path.addEllipticArc(width: width, height: tall, from: isNear ? .pi : 0, to: isNear ? 2 * .pi : .pi)
                arc.path = path
                arc.fillColor = nil
                arc.strokeColor = Artwork.color(colour.red, colour.green, colour.blue, colour.alpha * CGFloat(alpha))
                arc.lineWidth = 1.9 - 0.7 * share
                arc.lineCap = .round
                arc.lineDashPattern = [NSNumber(value: Double(period * 0.6)), NSNumber(value: Double(period * 0.4))]
                let spin = CABasicAnimation(keyPath: "lineDashPhase")
                spin.fromValue = 0
                spin.toValue = -period
                spin.duration = turn
                spin.repeatCount = .infinity
                spin.beginTime = begin
                spin.preferredFrameRateRange = Self.smooth
                arc.add(spin, forKey: "spin")
                ring.addSublayer(arc)
            }
        }

        // What it has picked up, going round.
        let images = specks(of: load)
        let sizes = Self.speckSize(of: load)
        for _ in 0..<(images.isEmpty ? 0 : Self.specks) {
            guard let image = images.randomElement(using: &generator) else { break }
            let share = CGFloat.random(in: 0.08...0.96, using: &generator)
            let height = Whirlwind.height * share
            let width = Whirlwind.width(atHeight: height) * .random(in: 0.85...1.25, using: &generator)
            let tall = max(width * 0.3, 4)
            let lean = -direction * 13 * pow(share, 1.6)
            let size = CGFloat.random(in: sizes, using: &generator)

            let speck = CALayer()
            speck.actions = CALayer.noImplicitAnimations
            speck.contents = image
            speck.bounds = CGRect(x: 0, y: 0, width: size, height: size * CGFloat(image.height) / CGFloat(max(image.width, 1)))
            speck.position = CGPoint(x: lean + width / 2, y: height)
            funnel.addSublayer(speck)

            let turn = Double.random(in: 0.42...0.8, using: &generator)
            let offset = Double.random(in: 0...turn, using: &generator)
            let orbit = CAKeyframeAnimation(keyPath: "position")
            orbit.path = CGPath(
                ellipseIn: CGRect(x: lean - width / 2, y: height - tall / 2, width: width, height: tall), transform: nil
            )
            orbit.calculationMode = .paced
            orbit.duration = turn
            orbit.repeatCount = .infinity
            orbit.beginTime = begin
            orbit.timeOffset = offset
            orbit.preferredFrameRateRange = Self.smooth
            speck.add(orbit, forKey: "orbit")

            // An ellipse is drawn from its right-hand end over the top, which is the far side.
            let depth = CAKeyframeAnimation(keyPath: "opacity")
            depth.values = [0.75, 0.35, 0.75, 1, 0.75]
            depth.keyTimes = [0, 0.25, 0.5, 0.75, 1]
            depth.duration = turn
            depth.repeatCount = .infinity
            depth.beginTime = begin
            depth.timeOffset = offset
            depth.preferredFrameRateRange = Self.smooth
            speck.add(depth, forKey: "depth")

            if load == .leaves || load == .petals {
                let tumble = CABasicAnimation(keyPath: "transform.rotation.z")
                tumble.fromValue = 0
                tumble.toValue = 2 * Double.pi * (Bool.random(using: &generator) ? 1 : -1)
                tumble.duration = turn * 1.7
                tumble.repeatCount = .infinity
                tumble.beginTime = begin
                tumble.preferredFrameRateRange = Self.smooth
                speck.add(tumble, forKey: "tumble")
            }
        }

        // Its way along the edge, in one piece. It stands on what is lying there.
        let whole = wind.end - wind.start
        let steps = max(Int((whole / 0.1).rounded(.up)), 2)
        var places: [NSValue] = []
        for step in 0...steps {
            let time = wind.start + whole * Double(step) / Double(steps)
            let x = wind.x(at: time)
            let lift = min(show.snowDepth(wind.owner, surface.originX + x) * 0.35, 8)
            places.append(NSValue(point: CGPoint(x: x, y: lift)))
        }
        funnel.position = CGPoint(x: wind.to, y: 0)
        let travel = CAKeyframeAnimation(keyPath: "position")
        travel.values = places
        travel.calculationMode = .linear
        travel.duration = whole
        travel.beginTime = begin
        travel.fillMode = .both
        travel.isRemovedOnCompletion = false
        travel.preferredFrameRateRange = Self.smooth
        funnel.add(travel, forKey: "travel")

        let formed = Whirlwind.formTime / whole
        let arrived = (wind.arrival - wind.start) / whole
        let strength = CAKeyframeAnimation(keyPath: "opacity")
        strength.values = [0, 1, 1, 0]
        strength.keyTimes = [0, NSNumber(value: formed), NSNumber(value: arrived), 1]
        strength.duration = whole
        strength.beginTime = begin
        strength.fillMode = .both
        strength.isRemovedOnCompletion = false
        funnel.add(strength, forKey: "strength")

        // It grows out of the ground as it spins up, and thins as it dies.
        let grow = CAKeyframeAnimation(keyPath: "transform.scale.y")
        grow.values = [0.3, 1, 1, 0.55]
        grow.keyTimes = strength.keyTimes
        grow.duration = whole
        grow.beginTime = begin
        grow.fillMode = .both
        grow.isRemovedOnCompletion = false
        funnel.add(grow, forKey: "grow")
        let widen = CAKeyframeAnimation(keyPath: "transform.scale.x")
        widen.values = [0.5, 1, 1, 0.6]
        widen.keyTimes = strength.keyTimes
        widen.duration = whole
        widen.beginTime = begin
        widen.fillMode = .both
        widen.isRemovedOnCompletion = false
        funnel.add(widen, forKey: "widen")
        return funnel
    }
}

private extension CGMutablePath {
    /// Half an ellipse about the origin, `width` across and `height` tall, between two angles.
    func addEllipticArc(width: CGFloat, height: CGFloat, from start: CGFloat, to end: CGFloat) {
        let steps = 14
        for step in 0...steps {
            let angle = start + (end - start) * CGFloat(step) / CGFloat(steps)
            let point = CGPoint(x: cos(angle) * width / 2, y: sin(angle) * height / 2)
            if step == 0 { move(to: point) } else { addLine(to: point) }
        }
    }
}
