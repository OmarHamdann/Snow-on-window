import AppKit
import QuartzCore
import SnowCore

/// Small birds come down onto the tops of windows by day. They hop about and peck, go up when
/// the pointer comes close or their window moves, stand under cover in the rain, and come for
/// crumbs.
@MainActor
final class BirdAct: SideAct {
    private enum State {
        case away(until: CFTimeInterval)
        case arriving(until: CFTimeInterval)
        case standing(until: CFTimeInterval)
        case hopping(until: CFTimeInterval)
        case leaving(until: CFTimeInterval)

        var isAway: Bool {
            if case .away = self { return true }
            return false
        }

        var isLeaving: Bool {
            if case .leaving = self { return true }
            return false
        }
    }

    private struct Bird {
        let critter: Critter
        let plumage: Int
        var owner: Surface.Owner?
        /// How far along its edge it is, from the edge's left end.
        var offset: CGFloat = 0
        /// How far above its edge it stands: on top of whatever snow lies there.
        var lift: CGFloat = 0
        var state: State
    }

    /// Crumbs that have been put down, and the layer that shows each one.
    private struct Scatter {
        var crumbs: Crumbs
        var layers: [(offset: CGFloat, layer: CALayer)]
        /// When what has not been eaten is cleared away.
        var goes: CFTimeInterval
    }

    private unowned let show: Sideshow
    private var birds: [Bird] = []
    private var wanted = 0
    private var keepsUnderCover = false
    private var isFluffed = false
    private var scatter: Scatter?
    private var generator = SystemRandomNumberGenerator()
    private var isRetiring = false
    private static let margin: CGFloat = 14
    /// Seconds that crumbs nobody eats are left lying.
    private static let crumbsLast: CFTimeInterval = 150

    init(show: Sideshow) {
        self.show = show
    }

    /// How many there are to be, and how the weather has them behave.
    func set(count: Int, underCover: Bool, fluffed: Bool) {
        wanted = count
        keepsUnderCover = underCover
        isFluffed = fluffed
    }

    var updatesPerSecond: Int {
        if birds.isEmpty, scatter == nil { return isRetiring || wanted == 0 ? 0 : 1 }
        // Often enough to see the pointer coming while any of them is down; hardly at all
        // while they are all away.
        return scatter != nil || birds.contains(where: { !$0.state.isAway }) ? 4 : 1
    }

    var isFinished: Bool { isRetiring && birds.isEmpty && scatter == nil }

    var debugSummary: String {
        let down = birds.filter { $0.owner != nil }.count
        let crumbs = scatter.map { " crumbs=\($0.crumbs.count)" } ?? ""
        return "birds=\(down)/\(birds.count)\(crumbs)"
    }

    private var standingPose: Artwork.BirdPose { isFluffed || keepsUnderCover ? .fluffed : .standing }

    func advance(at now: CFTimeInterval) {
        sweepCrumbs(at: now)
        let target = isRetiring ? 0 : wanted + (scatter == nil ? 0 : Birds.drawnByCrumbs)
        while birds.count < target {
            let plumage = Int.random(in: 0..<Artwork.birdPlumages)
            // They turn up one at a time, and sooner when there is something to eat.
            let wait: CFTimeInterval = scatter == nil
                ? .random(in: 2...6) + Double(birds.count) * 3
                : .random(in: 0.6...2.2) + Double(birds.count) * 0.4
            birds.append(Bird(
                critter: Critter(image: Artwork.bird(plumage: plumage, pose: standingPose), size: Artwork.birdSize),
                plumage: plumage, state: .away(until: now + wait)
            ))
        }
        if birds.count > target {
            // One that is not down is simply not expected back; failing that, one goes.
            if let index = birds.lastIndex(where: { $0.state.isAway }) {
                birds[index].critter.remove()
                birds.remove(at: index)
            } else if let index = birds.lastIndex(where: { !$0.state.isLeaving }) {
                leave(index, awayFrom: nil, at: now)
            }
        }

        let cover = keepsUnderCover ? BirdShelter.covered(show.perches(atLeast: 24, margin: Self.margin), by: show.eaves) : []
        /// Where one was put up by the pointer, and where the pointer was: those near it go too.
        var flushed: [(spot: CGPoint, danger: CGFloat)] = []
        for index in birds.indices.reversed() {
            switch birds[index].state {
            case .away(let until):
                if isRetiring {
                    birds[index].critter.remove()
                    birds.remove(at: index)
                } else if now >= until {
                    arrive(index, at: now)
                }
            case .arriving(let until):
                if let owner = birds[index].owner, isMoving(owner) {
                    leave(index, awayFrom: nil, at: now)
                } else if now >= until {
                    birds[index].state = .standing(until: now + .random(in: 0.5...1.4))
                }
            case .standing(let until):
                guard let owner = birds[index].owner, let here = show.point(on: owner, at: birds[index].offset),
                      let stretch = show.stretch(on: owner, at: birds[index].offset, margin: Self.margin) else {
                    // Its spot has been covered, or the window has gone.
                    leave(index, awayFrom: nil, at: now)
                    continue
                }
                let atCrumbs = scatter?.crumbs.owner == owner
                if isMoving(owner) {
                    Narrator.say("bird \(index): its window moved, and it is off")
                    leave(index, awayFrom: nil, at: now)
                } else if keepsUnderCover, !atCrumbs,
                          !cover.contains(where: { $0.owner == owner && $0.stretch.contains(here.x) }) {
                    // What kept the rain off it has gone.
                    leave(index, awayFrom: nil, at: now)
                } else if let pointer = show.pointer,
                          hypot(pointer.x - here.x, pointer.y - (here.y + birds[index].lift + 8)) < BirdMind.startleDistance {
                    Narrator.say("bird \(index): put up by the pointer")
                    flushed.append((CGPoint(x: here.x, y: here.y), pointer.x))
                    leave(index, awayFrom: pointer.x, at: now)
                } else if let whirl = show.whirlwindNow, abs(whirl.foot.x - here.x) < 75, abs(whirl.foot.y - here.y) < 70 {
                    Narrator.say("bird \(index): put up by a whirlwind")
                    leave(index, awayFrom: whirl.foot.x, at: now)
                } else if let fire = show.fire, fire.owner == owner, abs(fire.x - here.x) < 34 {
                    // A fire has been lit under it, or it has hopped too near one.
                    Narrator.say("bird \(index): too near the fire")
                    leave(index, awayFrom: fire.x, at: now)
                } else if now >= until {
                    let crumb = atCrumbs ? scatter?.crumbs.nearest(to: birds[index].offset) : nil
                    act(index, on: owner, within: stretch, crumb: crumb, at: now)
                }
            case .hopping(let until):
                guard now >= until else { continue }
                let busy = scatter?.crumbs.owner == birds[index].owner
                birds[index].state = .standing(until: now + (busy ? .random(in: 0.1...0.4) : .random(in: 0.5...2.4)))
            case .leaving(let until):
                guard now >= until else { continue }
                birds[index].critter.remove()
                if isRetiring || birds.count > target {
                    birds.remove(at: index)
                } else {
                    birds[index].owner = nil
                    birds[index].state = .away(until: now + (scatter == nil ? .random(in: 8...24) : .random(in: 3...6)))
                }
            }
        }
        // When one goes up, those near it go up with it.
        for (spot, danger) in flushed {
            for index in birds.indices {
                switch birds[index].state {
                case .standing, .hopping:
                    guard let owner = birds[index].owner, let here = show.point(on: owner, at: birds[index].offset),
                          hypot(here.x - spot.x, here.y - spot.y) < BirdMind.flockDistance else { continue }
                    leave(index, awayFrom: danger, at: now)
                default: continue
                }
            }
        }
    }

    /// Whether a spot on an edge is taken: another bird is standing there, or as good as.
    private func isCrowded(_ owner: Surface.Owner, at offset: CGFloat, apartFrom index: Int) -> Bool {
        birds.indices.contains { other in
            other != index && birds[other].owner == owner && !birds[other].state.isAway
                && !birds[other].state.isLeaving && abs(birds[other].offset - offset) < 17
        }
    }

    /// Whether a window is on the move, fast enough to be no place to stand.
    private func isMoving(_ owner: Surface.Owner) -> Bool {
        guard let velocity = show.velocities[owner] else { return false }
        return hypot(velocity.dx, velocity.dy) > BirdMind.steadiness
    }

    // MARK: - Coming and going

    /// A bird flies in to somewhere it can stand: beside the crumbs if there are any.
    private func arrive(_ index: Int, at now: CFTimeInterval) {
        var places = show.perches(atLeast: 44, margin: Self.margin)
        var chosen: AnimalPerch?
        if let scatter, let surface = show.surface(of: scatter.crumbs.owner), let crumb = scatter.crumbs.offsets.randomElement() {
            let x = surface.originX + crumb
            if var place = places.first(where: { $0.owner == scatter.crumbs.owner && $0.stretch.contains(x) }) {
                // Beside the crumbs, and not on top of one that is there already.
                for _ in 0..<6 {
                    place.x = min(max(x + .random(in: -40...40), place.stretch.lowerBound), place.stretch.upperBound)
                    if !isCrowded(place.owner, at: place.x - surface.originX, apartFrom: index) { break }
                }
                chosen = place
            }
        }
        if chosen == nil {
            if keepsUnderCover { places = BirdShelter.covered(places, by: show.eaves) }
            let taken = birds.compactMap(\.owner)
            chosen = AnimalPerches.choose(
                from: places,
                // On the tops of windows while there are any, and not all on the same one.
                prefers: {
                    guard case .window = $0.owner else { return false }
                    return show.debugKeepsToWindows || !taken.contains($0.owner) || places.count < 2
                },
                using: &generator
            )
        }
        guard var perch = chosen, let surface = show.surface(of: perch.owner), let anchor = show.anchor(for: perch.owner) else {
            // Nowhere to come down just now: no shelter in the rain, or nothing to stand on.
            birds[index].state = .away(until: now + 4)
            return
        }
        // Not on top of another, where there is room to stand clear of it.
        for _ in 0..<4 where isCrowded(perch.owner, at: perch.x - surface.originX, apartFrom: index) {
            perch.x = .random(in: perch.stretch)
        }
        // And not while the pointer is hanging about there.
        if let pointer = show.pointer, hypot(pointer.x - perch.x, pointer.y - perch.y) < BirdMind.startleDistance * 1.6 {
            birds[index].state = .away(until: now + 2)
            return
        }
        // Nor into a whirlwind.
        if let whirl = show.whirlwindNow, abs(whirl.foot.x - perch.x) < 140, abs(whirl.foot.y - perch.y) < 90 {
            birds[index].state = .away(until: now + 3)
            return
        }
        // Nor onto the fire.
        if let fire = show.fire, fire.owner == perch.owner, abs(fire.x - perch.x) < 48 {
            birds[index].state = .away(until: now + 2)
            return
        }
        let critter = birds[index].critter
        let offset = perch.x - surface.originX
        let lift = show.snowDepth(perch.owner, perch.x)
        var flight = BirdFlight.approach(to: CGPoint(x: perch.x, y: perch.y + lift), in: show.size, using: &generator)
        // Inside the layer that rides its edge, everything is measured from the edge's left end.
        let origin = CGPoint(x: surface.originX, y: surface.y)
        flight.start = CGPoint(x: flight.start.x - origin.x, y: flight.start.y - origin.y)
        flight.control = CGPoint(x: flight.control.x - origin.x, y: flight.control.y - origin.y)
        flight.end = CGPoint(x: offset, y: lift)

        birds[index].owner = perch.owner
        birds[index].offset = offset
        birds[index].lift = lift
        critter.remove()
        critter.show(Artwork.bird(plumage: birds[index].plumage, pose: standingPose), size: Artwork.birdSize)
        CALayer.withoutAnimation {
            critter.holder.opacity = 1
            critter.holder.position = flight.end
            anchor.addSublayer(critter.holder)
        }
        critter.face(flight.heading)
        fly(critter, plumage: birds[index].plumage, along: flight, staying: true)
        birds[index].state = .arriving(until: now + CFTimeInterval(flight.duration))
        Narrator.say("bird \(index): comes down on \(perch.owner) at \(Int(perch.x)),\(Int(perch.y))")
    }

    /// Up and away from where it is, the other way from `danger` if something put it up.
    /// - Parameter danger: Where along the screen what frightened it is.
    private func leave(_ index: Int, awayFrom danger: CGFloat?, at now: CFTimeInterval) {
        let critter = birds[index].critter
        guard let owner = birds[index].owner, critter.holder.superlayer != nil else {
            birds[index].state = .leaving(until: now)
            return
        }
        let from = critter.shownPosition
        critter.holder.removeAnimation(forKey: "move")
        critter.holder.removeAnimation(forKey: "fade")
        critter.picture.removeAllAnimations()
        let left = show.origin(of: owner)?.x ?? 0
        let flight = BirdFlight.escape(from: from, awayFrom: danger.map { $0 - left }, using: &generator)
        critter.face(flight.heading)
        fly(critter, plumage: birds[index].plumage, along: flight, staying: false)
        birds[index].state = .leaving(until: now + CFTimeInterval(flight.duration))
    }

    /// Hands the whole of a flight over to be drawn: the way through the air and the beat of the wings.
    /// - Parameter staying: It ends standing where the flight ends. Otherwise it fades out as it goes.
    private func fly(_ critter: Critter, plumage: Int, along flight: BirdFlight, staying: Bool) {
        let duration = CFTimeInterval(flight.duration)
        let path = CGMutablePath()
        path.move(to: flight.start)
        path.addQuadCurve(to: flight.end, control: flight.control)
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.duration = duration
        move.calculationMode = .paced
        // It slows as it comes in to land, and gathers speed as it gets away.
        move.timingFunction = CAMediaTimingFunction(name: staying ? .easeOut : .easeIn)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = staying ? [0, 1, 1] : [1, 1, 0]
        fade.keyTimes = staying ? [0, 0.18, 1] : [0, 0.6, 1]
        fade.duration = duration
        if !staying {
            for animation in [move, fade] as [CAAnimation] {
                animation.fillMode = .forwards
                animation.isRemovedOnCompletion = false
            }
        }
        critter.holder.add(move, forKey: "move")
        critter.holder.add(fade, forKey: "fade")

        // Nine beats of its wings a second, for as long as it is in the air.
        let up = Artwork.bird(plumage: plumage, pose: .wingsUp)
        let down = Artwork.bird(plumage: plumage, pose: .wingsDown)
        let beats = max(Int((duration * 9).rounded()), 2)
        let wings = CAKeyframeAnimation(keyPath: "contents")
        wings.values = (0..<beats * 2).map { ($0 % 2 == 0 ? up : down) as Any }
        wings.calculationMode = .discrete
        wings.duration = duration
        let flying = CGRect(origin: .zero, size: Artwork.birdFlyingSize)
        let shape = CAKeyframeAnimation(keyPath: "bounds")
        shape.values = [NSValue(rect: flying), NSValue(rect: flying)]
        shape.calculationMode = .discrete
        shape.duration = duration
        let air = CAAnimationGroup()
        air.animations = [wings, shape]
        air.duration = duration
        if !staying {
            air.fillMode = .forwards
            air.isRemovedOnCompletion = false
        }
        critter.picture.add(air, forKey: "air")
    }

    // MARK: - On its edge

    /// A standing bird does the next thing: a hop, a peck, a look the other way.
    private func act(
        _ index: Int, on owner: Surface.Owner, within stretch: ClosedRange<CGFloat>, crumb: CGFloat?, at now: CFTimeInterval
    ) {
        let critter = birds[index].critter
        let huddled = standingPose == .fluffed && crumb == nil
        switch BirdMind.next(at: birds[index].offset, within: stretch, crumb: crumb, isHuddled: huddled, using: &generator) {
        case .hop(let hop):
            if isCrowded(owner, at: birds[index].offset + hop.distance, apartFrom: index) {
                // Another is standing where it meant to go: it looks about and waits.
                critter.face(hop.distance)
                birds[index].state = .standing(until: now + .random(in: 0.4...1.2))
            } else {
                self.hop(index, hop, on: owner, at: now)
            }
        case .peck:
            let bob = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            bob.values = [0, -0.62, -0.1, -0.62, 0]
            bob.keyTimes = [0, 0.22, 0.5, 0.74, 1]
            bob.duration = 0.5
            critter.picture.add(bob, forKey: "peck")
            if let taken = scatter?.crumbs.owner == owner ? scatter?.crumbs.peck(at: birds[index].offset) : nil {
                eat(crumbAt: taken)
            }
            birds[index].state = .standing(until: now + .random(in: 0.55...1.0))
        case .turn:
            critter.face(-critter.facing)
            birds[index].state = .standing(until: now + .random(in: 0.6...2.2))
        case .shake:
            let wiggle = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            wiggle.values = [0, 0.13, -0.13, 0.1, -0.08, 0]
            wiggle.duration = 0.42
            let puff = CAKeyframeAnimation(keyPath: "transform.scale.x")
            puff.values = [1, 1.1, 1]
            puff.duration = 0.42
            critter.picture.add(wiggle, forKey: "shake")
            critter.picture.add(puff, forKey: "puff")
            birds[index].state = .standing(until: now + .random(in: 2...5))
        }
    }

    private func hop(_ index: Int, _ hop: BirdHop, on owner: Surface.Owner, at now: CFTimeInterval) {
        let critter = birds[index].critter
        let from = CGPoint(x: birds[index].offset, y: birds[index].lift)
        let left = show.surface(of: owner)?.originX ?? 0
        let to = CGPoint(x: from.x + hop.distance, y: show.snowDepth(owner, left + from.x + hop.distance))
        let duration = CFTimeInterval(hop.duration)
        critter.face(hop.distance)
        let path = CGMutablePath()
        path.move(to: from)
        path.addQuadCurve(
            to: to, control: CGPoint(x: (from.x + to.x) / 2, y: max(from.y, to.y) + hop.height * 2)
        )
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.duration = duration
        move.calculationMode = .linear
        CALayer.withoutAnimation { critter.holder.position = to }
        critter.holder.add(move, forKey: "move")
        birds[index].offset = to.x
        birds[index].lift = to.y
        birds[index].state = .hopping(until: now + duration)
    }

    // MARK: - Crumbs

    /// Puts a scatter of crumbs down on whatever is below a spot, for the birds to come to.
    /// - Parameter point: In scene coordinates.
    /// - Returns: Whether there was something below it for them to lie on.
    @discardableResult
    func scatterCrumbs(at point: CGPoint) -> Bool {
        guard !isRetiring, wanted > 0,
              let surface = Perching.landing(below: point, in: show.surfaces, reach: 0),
              let anchor = show.anchor(for: surface.owner),
              let stretch = show.stretch(on: surface.owner, at: point.x - surface.originX, margin: 4) else { return false }
        clearCrumbs(fading: true)
        let now = show.now
        let crumbs = Crumbs(owner: surface.owner, around: point.x - surface.originX, within: stretch, using: &generator)
        let picture = Artwork.crumb()
        let drop = max(point.y - surface.y, 0)
        var layers: [(CGFloat, CALayer)] = []
        CALayer.withoutAnimation {
            for offset in crumbs.offsets {
                let layer = CALayer()
                layer.actions = CALayer.noImplicitAnimations
                layer.contents = picture
                layer.bounds = CGRect(origin: .zero, size: Artwork.crumbSize)
                let rest = CGPoint(x: offset, y: show.snowDepth(surface.owner, surface.originX + offset) + 1.2)
                layer.position = rest
                anchor.addSublayer(layer)
                // Each falls from the hand that let it go, a little after the one before.
                let fall = CABasicAnimation(keyPath: "position")
                fall.fromValue = NSValue(point: CGPoint(x: point.x - surface.originX + (offset - (point.x - surface.originX)) * 0.3, y: drop))
                fall.toValue = NSValue(point: rest)
                fall.duration = max(Double(drop) / 520, 0.12)
                fall.timingFunction = CAMediaTimingFunction(name: .easeIn)
                fall.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + .random(in: 0...0.12)
                fall.fillMode = .backwards
                layer.add(fall, forKey: "fall")
                layers.append((offset, layer))
            }
        }
        scatter = Scatter(crumbs: crumbs, layers: layers, goes: now + Self.crumbsLast)
        // Those that are away are not long in coming.
        var wait: CFTimeInterval = 0.8
        for index in birds.indices where birds[index].state.isAway {
            birds[index].state = .away(until: now + wait + .random(in: 0...0.8))
            wait += 0.7
        }
        Narrator.say("crumbs: \(crumbs.count) on \(surface.owner) at \(Int(point.x))")
        return true
    }

    /// Takes away the crumb a bird has just eaten.
    private func eat(crumbAt offset: CGFloat) {
        guard let index = scatter?.layers.firstIndex(where: { $0.offset == offset }) else { return }
        let layer = scatter?.layers.remove(at: index).layer
        // As its beak comes down on it.
        let gone = CABasicAnimation(keyPath: "opacity")
        gone.fromValue = 1
        gone.toValue = 0
        gone.duration = 0.12
        gone.beginTime = (layer?.convertTime(CACurrentMediaTime(), from: nil) ?? 0) + 0.1
        gone.fillMode = .both
        gone.isRemovedOnCompletion = false
        layer?.add(gone, forKey: "eaten")
        eaten.append((layer, show.now + 0.4))
    }

    /// Layers of crumbs that have been eaten or cleared, which are taken away once they have faded.
    private var eaten: [(layer: CALayer?, goes: CFTimeInterval)] = []

    private func sweepCrumbs(at now: CFTimeInterval) {
        if let first = eaten.first, first.goes <= now {
            CALayer.withoutAnimation {
                for item in eaten where item.goes <= now { item.layer?.removeFromSuperlayer() }
            }
            eaten.removeAll { $0.goes <= now }
        }
        guard let scatter else { return }
        if scatter.crumbs.isEmpty {
            self.scatter = nil
        } else if now >= scatter.goes || show.surface(of: scatter.crumbs.owner) == nil {
            clearCrumbs(fading: true)
        }
    }

    private func clearCrumbs(fading: Bool) {
        guard let scatter else { return }
        let now = show.now
        for (_, layer) in scatter.layers {
            guard fading else {
                layer.removeFromSuperlayer()
                continue
            }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = 0.5
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false
            layer.add(fade, forKey: "eaten")
            eaten.append((layer, now + 0.6))
        }
        self.scatter = nil
    }

    // MARK: - What happens to them

    func forget(_ owner: Surface.Owner) {
        for index in birds.indices where birds[index].owner == owner {
            // The window has closed under it, and the layer it stood in has gone.
            birds[index].critter.remove()
            birds[index].owner = nil
            birds[index].state = .leaving(until: 0)
        }
        if scatter?.crumbs.owner == owner { scatter = nil }
    }

    func jolt(_ owner: Surface.Owner, by step: RestingLoad.Step) {
        // Nothing so small holds on: any jerk at all and they are in the air.
        let now = show.now
        for index in birds.indices where birds[index].owner == owner {
            switch birds[index].state {
            case .standing, .hopping, .arriving: leave(index, awayFrom: nil, at: now)
            default: continue
            }
        }
    }

    var debugSpot: CGPoint? {
        for bird in birds {
            guard case .standing = bird.state, let owner = bird.owner,
                  let spot = show.point(on: owner, at: bird.offset) else { continue }
            return CGPoint(x: spot.x, y: spot.y + bird.lift)
        }
        return nil
    }

    func retire() {
        isRetiring = true
        clearCrumbs(fading: true)
        let now = show.now
        for index in birds.indices where !birds[index].state.isLeaving && !birds[index].state.isAway {
            leave(index, awayFrom: nil, at: now)
        }
    }

    func clear() {
        for bird in birds { bird.critter.remove() }
        birds.removeAll()
        clearCrumbs(fading: false)
        for item in eaten { item.layer?.removeFromSuperlayer() }
        eaten.removeAll()
    }

    func debugTrigger(_ name: String) -> Bool {
        guard name == "birds" else { return false }
        let now = show.now
        for index in birds.indices {
            if case .standing = birds[index].state { birds[index].state = .standing(until: now) }
            if case .away = birds[index].state { birds[index].state = .away(until: now) }
        }
        return true
    }
}
