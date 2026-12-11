import AppKit
import QuartzCore
import SnowCore

/// The layers of one small animal that stands on an edge: where its feet are, which way it
/// faces, and its picture, which stands on the middle of its bottom edge.
@MainActor
final class Critter {
    /// Where its feet are. Inside the layer that rides its edge, so it goes where the edge goes.
    let holder = CALayer()
    private let facer = CALayer()
    let picture = CALayer()
    private(set) var facing: CGFloat = 1

    init(image: CGImage?, size: CGSize) {
        for layer in [holder, facer, picture] { layer.actions = CALayer.noImplicitAnimations }
        picture.anchorPoint = CGPoint(x: 0.5, y: 0)
        holder.addSublayer(facer)
        facer.addSublayer(picture)
        show(image, size: size)
    }

    /// - Parameter turnsAboutMiddle: For a picture that is going to roll: it turns about its
    ///   middle, where one that stands turns about its feet.
    func show(_ image: CGImage?, size: CGSize, turnsAboutMiddle: Bool = false) {
        CALayer.withoutAnimation {
            picture.contents = image
            picture.bounds = CGRect(origin: .zero, size: size)
            picture.anchorPoint = CGPoint(x: 0.5, y: turnsAboutMiddle ? 0.5 : 0)
            picture.position = CGPoint(x: 0, y: turnsAboutMiddle ? size.height / 2 : 0)
        }
    }

    /// Turns it to face the way it is going: 1 right, -1 left.
    func face(_ direction: CGFloat) {
        facing = direction < 0 ? -1 : 1
        CALayer.withoutAnimation { facer.setAffineTransform(CGAffineTransform(scaleX: facing, y: 1)) }
    }

    /// Where its feet are being shown at this instant, part of the way through any move.
    var shownPosition: CGPoint { holder.presentation()?.position ?? holder.position }

    /// Stops it where it is being shown.
    func halt() {
        let here = shownPosition
        holder.removeAnimation(forKey: "move")
        CALayer.withoutAnimation { holder.position = here }
    }

    /// Fades it out where it is, over `duration` seconds.
    func fade(over duration: CFTimeInterval) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = holder.presentation()?.opacity ?? holder.opacity
        fade.toValue = 0
        fade.duration = duration
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        holder.add(fade, forKey: "fade")
    }

    /// Pops into being.
    func appear() {
        holder.removeAnimation(forKey: "fade")
        let pop = CAKeyframeAnimation(keyPath: "transform.scale")
        pop.values = [0.3, 1.1, 1]
        pop.keyTimes = [0, 0.7, 1]
        pop.duration = 0.24
        picture.add(pop, forKey: "appear")
    }

    func remove() {
        holder.removeAllAnimations()
        picture.removeAllAnimations()
        holder.removeFromSuperlayer()
    }
}

// MARK: - Frog

/// Frogs come out in the rain. They sit on window tops, the Dock and the bottom of the screen,
/// hop a little way now and then, and hop off smartly when the pointer comes close.
@MainActor
final class FrogAct: SideAct {
    private enum State {
        case away(until: CFTimeInterval)
        case sitting(until: CFTimeInterval)
        case hopping(until: CFTimeInterval)
        case leaving(until: CFTimeInterval)
    }

    private struct Frog {
        let critter: Critter
        /// How hard its window has to be jerked before it lets go, as the speed its footing
        /// slips at, in points per second. Each one differs, so they do not all go at once.
        let nerve = CGFloat.random(in: 60...420)
        var owner: Surface.Owner?
        /// How far along its edge it is, from the edge's left end.
        var offset: CGFloat = 0
        var state: State
    }

    private unowned let show: Sideshow
    private var frogs: [Frog] = []
    private var wanted: Int
    private var generator = SystemRandomNumberGenerator()
    private var isRetiring = false
    private static let margin: CGFloat = 20

    init(show: Sideshow, intensity: Double) {
        self.show = show
        wanted = Animal.frog.count(intensity: intensity)
    }

    func setIntensity(_ intensity: Double) {
        wanted = Animal.frog.count(intensity: intensity)
    }

    var updatesPerSecond: Int { frogs.isEmpty && (isRetiring || wanted == 0) ? 0 : 8 }
    var isFinished: Bool { isRetiring && frogs.isEmpty }
    var debugSummary: String {
        let out = frogs.filter { $0.owner != nil }.count
        return "frogs=\(out)/\(frogs.count)"
    }

    func advance(at now: CFTimeInterval) {
        if !isRetiring {
            // They turn up one at a time, a few seconds apart.
            while frogs.count < wanted {
                frogs.append(Frog(
                    critter: Critter(image: Artwork.frog(), size: Artwork.frogSize),
                    state: .away(until: now + .random(in: 1...3) + Double(frogs.count) * 2.5)
                ))
            }
            if frogs.count > wanted, let index = frogs.lastIndex(where: { if case .leaving = $0.state { return false } else { return true } }) {
                leave(index, at: now)
            }
        }
        for index in frogs.indices.reversed() {
            switch frogs[index].state {
            case .away(let until):
                if isRetiring {
                    frogs[index].critter.remove()
                    frogs.remove(at: index)
                } else if now >= until {
                    arrive(index, at: now)
                }
            case .sitting(let until):
                guard let owner = frogs[index].owner, let here = show.point(on: owner, at: frogs[index].offset),
                      let stretch = show.stretch(on: owner, at: frogs[index].offset, margin: Self.margin) else {
                    // Its spot has been covered, or the window has gone.
                    leave(index, at: now)
                    continue
                }
                if let pointer = show.pointer,
                   hypot(pointer.x - here.x, pointer.y - (here.y + 10)) < FrogMind.startleDistance {
                    if let hop = FrogMind.escape(
                        from: frogs[index].offset, within: stretch,
                        awayFrom: frogs[index].offset + (pointer.x - here.x), using: &generator
                    ) {
                        Narrator.say("frog \(index): hops \(Int(hop.distance)) away from the pointer")
                        self.hop(index, hop, at: now)
                    } else {
                        // Cornered: off the edge it goes, and turns up somewhere else.
                        leave(index, at: now)
                    }
                } else if now >= until {
                    if Double.random(in: 0..<1) < 0.3 {
                        croak(index)
                        frogs[index].state = .sitting(until: now + .random(in: 1.5...3.5))
                    } else if let hop = FrogMind.hop(from: frogs[index].offset, within: stretch, using: &generator) {
                        self.hop(index, hop, at: now)
                    } else {
                        frogs[index].state = .sitting(until: now + 2)
                    }
                }
            case .hopping(let until):
                if now >= until { frogs[index].state = .sitting(until: now + .random(in: 1.4...4.5)) }
            case .leaving(let until):
                guard now >= until else { continue }
                frogs[index].critter.remove()
                if isRetiring || frogs.count > wanted {
                    frogs.remove(at: index)
                } else {
                    frogs[index].owner = nil
                    frogs[index].state = .away(until: now + .random(in: 2.5...6))
                }
            }
        }
    }

    /// A frog turns up: it hops into view on some edge.
    private func arrive(_ index: Int, at now: CFTimeInterval) {
        let taken = frogs.compactMap(\.owner)
        guard let perch = AnimalPerches.choose(
            from: show.perches(atLeast: 90, margin: Self.margin),
            // Not all on the same edge, if there are others to be had.
            prefers: { show.debugKeepsToWindows ? show.debugLikes($0) : !taken.contains($0.owner) },
            using: &generator
        ), let surface = show.surface(of: perch.owner), let anchor = show.anchor(for: perch.owner) else {
            frogs[index].state = .away(until: now + 3)
            return
        }
        let critter = frogs[index].critter
        let offset = perch.x - surface.originX
        frogs[index].owner = perch.owner
        frogs[index].offset = offset
        critter.remove()
        CALayer.withoutAnimation {
            critter.holder.opacity = 1
            critter.holder.position = CGPoint(x: offset, y: 0)
            anchor.addSublayer(critter.holder)
        }
        critter.face(Bool.random() ? 1 : -1)
        critter.appear()
        breathe(critter)
        frogs[index].state = .sitting(until: now + .random(in: 1...3))
        Narrator.say("frog \(index): turns up on \(perch.owner) at \(Int(perch.x)),\(Int(perch.y))")
    }

    private func breathe(_ critter: Critter) {
        let breath = CABasicAnimation(keyPath: "transform.scale.y")
        breath.fromValue = 1
        breath.toValue = 1.045
        breath.duration = .random(in: 0.7...0.95)
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        critter.picture.add(breath, forKey: "breathe")
    }

    /// Its throat swells twice.
    private func croak(_ index: Int) {
        let swell = CAKeyframeAnimation(keyPath: "transform.scale.x")
        swell.values = [1, 1.09, 1, 1.09, 1]
        swell.keyTimes = [0, 0.2, 0.45, 0.7, 1]
        swell.duration = 0.7
        frogs[index].critter.picture.add(swell, forKey: "croak")
    }

    private func hop(_ index: Int, _ hop: FrogHop, at now: CFTimeInterval) {
        let critter = frogs[index].critter
        let from = frogs[index].offset
        let to = from + hop.distance
        let duration = CFTimeInterval(hop.duration)
        critter.face(hop.distance)

        // Up and over: a curve whose top is as high as the hop says.
        let path = CGMutablePath()
        path.move(to: CGPoint(x: from, y: 0))
        path.addQuadCurve(to: CGPoint(x: to, y: 0), control: CGPoint(x: (from + to) / 2, y: hop.height * 2))
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.duration = duration
        move.calculationMode = .linear
        CALayer.withoutAnimation { critter.holder.position = CGPoint(x: to, y: 0) }
        critter.holder.add(move, forKey: "move")

        // Stretched out while it is in the air, nose up and then nose down, and a squash as it lands.
        let pose = CAKeyframeAnimation(keyPath: "contents")
        pose.values = [Artwork.frogLeaping() as Any, Artwork.frogLeaping() as Any]
        pose.calculationMode = .discrete
        pose.duration = duration
        let shape = CAKeyframeAnimation(keyPath: "bounds")
        let leaping = CGRect(origin: .zero, size: Artwork.frogLeapSize)
        shape.values = [NSValue(rect: leaping), NSValue(rect: leaping)]
        shape.calculationMode = .discrete
        shape.duration = duration
        let lean = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        lean.values = [0.42, 0.1, -0.38]
        lean.keyTimes = [0, 0.5, 1]
        lean.duration = duration
        let air = CAAnimationGroup()
        air.animations = [pose, shape, lean]
        air.duration = duration
        critter.picture.add(air, forKey: "air")

        let squash = CAKeyframeAnimation(keyPath: "transform.scale.y")
        squash.values = [1, 0.76, 1.06, 1]
        squash.keyTimes = [0, 0.35, 0.75, 1]
        squash.duration = 0.2
        squash.beginTime = critter.picture.convertTime(CACurrentMediaTime(), from: nil) + duration
        critter.picture.add(squash, forKey: "land")

        frogs[index].offset = to
        frogs[index].state = .hopping(until: now + duration)
    }

    /// One great leap off its edge and out of sight.
    private func leave(_ index: Int, at now: CFTimeInterval) {
        let critter = frogs[index].critter
        guard frogs[index].owner != nil, critter.holder.superlayer != nil else {
            frogs[index].state = .leaving(until: now)
            return
        }
        let from = critter.shownPosition
        let side: CGFloat = Bool.random() ? 1 : -1
        critter.holder.removeAnimation(forKey: "move")
        critter.face(side)
        critter.show(Artwork.frogLeaping(), size: Artwork.frogLeapSize)
        let path = CGMutablePath()
        path.move(to: from)
        path.addQuadCurve(
            to: CGPoint(x: from.x + side * 70, y: from.y - 30), control: CGPoint(x: from.x + side * 30, y: from.y + 80)
        )
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.duration = 0.5
        move.fillMode = .forwards
        move.isRemovedOnCompletion = false
        critter.holder.add(move, forKey: "move")
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 1, 0]
        fade.keyTimes = [0, 0.55, 1]
        fade.duration = 0.5
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        critter.holder.add(fade, forKey: "fade")
        frogs[index].state = .leaving(until: now + 0.5)
    }

    func forget(_ owner: Surface.Owner) {
        for index in frogs.indices where frogs[index].owner == owner {
            // The window has closed under it, and the layer it sat in has gone.
            frogs[index].critter.remove()
            frogs[index].owner = nil
            frogs[index].state = .leaving(until: 0)
        }
    }

    func jolt(_ owner: Surface.Owner, by step: RestingLoad.Step) {
        let now = show.now
        for index in frogs.indices where frogs[index].owner == owner {
            if case .leaving = frogs[index].state { continue }
            guard max(step.slipSpeed, step.separation) > frogs[index].nerve else { continue }
            Narrator.say("frog \(index): shaken off, slip \(Int(step.slipSpeed)) drop \(Int(step.separation))")
            leave(index, at: now)
        }
    }

    var debugSpot: CGPoint? {
        for frog in frogs {
            guard case .sitting = frog.state, let owner = frog.owner,
                  let spot = show.point(on: owner, at: frog.offset) else { continue }
            return spot
        }
        return nil
    }

    func retire() {
        isRetiring = true
        let now = show.now
        for index in frogs.indices {
            if case .leaving = frogs[index].state { continue }
            leave(index, at: now)
        }
    }

    func clear() {
        for frog in frogs { frog.critter.remove() }
        frogs.removeAll()
    }

    func debugTrigger(_ name: String) -> Bool {
        guard name == "frog" else { return false }
        let now = show.now
        for index in frogs.indices {
            if case .sitting = frogs[index].state { frogs[index].state = .sitting(until: now) }
            if case .away = frogs[index].state { frogs[index].state = .away(until: now) }
        }
        return true
    }
}

// MARK: - Hedgehog

/// A hedgehog comes out among the fallen leaves. It trundles along its edge, stops to snuffle,
/// and rolls up into a ball when the pointer comes close or its window is jerked.
@MainActor
final class HedgehogAct: SideAct {
    private enum State {
        case away(until: CFTimeInterval)
        case walking(until: CFTimeInterval)
        case snuffling(until: CFTimeInterval)
        /// Rolled up since something came near; `calm` is when it last was.
        case curled(calm: CFTimeInterval)
        case leaving(until: CFTimeInterval)
    }

    private unowned let show: Sideshow
    private let critter = Critter(image: Artwork.hedgehog(), size: Artwork.hedgehogSize)
    private var owner: Surface.Owner?
    private var offset: CGFloat = 0
    private var state: State = .away(until: 0)
    private var generator = SystemRandomNumberGenerator()
    private var isRetiring = false
    private var hasStarted = false
    /// How far round the rolled-up ball has turned.
    private var turn: CGFloat = 0
    private static let margin: CGFloat = 24
    /// How near the pointer comes before it rolls up, and how long after it has gone it stays rolled up.
    private static let shyDistance: CGFloat = 74
    private static let patience: CFTimeInterval = 1.7

    init(show: Sideshow) {
        self.show = show
    }

    var updatesPerSecond: Int { isFinished ? 0 : 8 }
    private(set) var isFinished = false
    var debugSummary: String {
        switch state {
        case .away: return "hedgehog=away"
        case .walking: return "hedgehog=walking"
        case .snuffling: return "hedgehog=snuffling"
        case .curled: return "hedgehog=curled"
        case .leaving: return "hedgehog=leaving"
        }
    }

    private var here: CGPoint? {
        guard let owner, let origin = show.origin(of: owner) else { return nil }
        return CGPoint(x: origin.x + critter.shownPosition.x, y: origin.y)
    }

    private var pointerIsNear: Bool {
        guard let pointer = show.pointer, let here else { return false }
        return hypot(pointer.x - here.x, pointer.y - (here.y + 10)) < Self.shyDistance
    }

    func advance(at now: CFTimeInterval) {
        if !hasStarted {
            hasStarted = true
            state = .away(until: now + .random(in: 1.5...4))
        }
        switch state {
        case .away(let until):
            if isRetiring {
                isFinished = true
            } else if now >= until {
                arrive(at: now)
            }
        case .walking(let until):
            guard stillHasFooting(at: now) else { return }
            if pointerIsNear {
                curl(at: now)
            } else if now >= until {
                snuffle(at: now)
            }
        case .snuffling(let until):
            guard stillHasFooting(at: now) else { return }
            if pointerIsNear {
                curl(at: now)
            } else if now >= until {
                walk(at: now)
            }
        case .curled(let calm):
            guard stillHasFooting(at: now) else { return }
            if pointerIsNear {
                state = .curled(calm: now)
            } else if now - calm >= Self.patience {
                uncurl(at: now)
            }
        case .leaving(let until):
            guard now >= until else { return }
            critter.remove()
            owner = nil
            if isRetiring {
                isFinished = true
            } else {
                state = .away(until: now + .random(in: 3...7))
            }
        }
    }

    /// Whether it is still on a part of its edge that can be seen. If not it is taken off, to
    /// turn up somewhere else.
    private func stillHasFooting(at now: CFTimeInterval) -> Bool {
        guard let owner, show.stretch(on: owner, at: critter.shownPosition.x, margin: 4) != nil else {
            critter.fade(over: 0.25)
            state = .leaving(until: now + 0.25)
            return false
        }
        return true
    }

    private func arrive(at now: CFTimeInterval) {
        guard let perch = AnimalPerches.choose(
            from: show.perches(atLeast: 150, margin: Self.margin), prefers: { show.debugLikes($0) }, using: &generator
        ), let surface = show.surface(of: perch.owner), let anchor = show.anchor(for: perch.owner) else {
            state = .away(until: now + 4)
            return
        }
        owner = perch.owner
        offset = perch.x - surface.originX
        critter.remove()
        critter.show(Artwork.hedgehog(), size: Artwork.hedgehogSize)
        CALayer.withoutAnimation {
            critter.holder.opacity = 1
            critter.holder.position = CGPoint(x: offset, y: 0)
            anchor.addSublayer(critter.holder)
        }
        critter.appear()
        Narrator.say("hedgehog: turns up on \(perch.owner) at \(Int(perch.x)),\(Int(perch.y))")
        walk(at: now)
    }

    var debugSpot: CGPoint? { owner == nil ? nil : here }

    private func walk(at now: CFTimeInterval) {
        guard let owner, let stretch = show.stretch(on: owner, at: offset, margin: Self.margin) else {
            state = .snuffling(until: now + 1)
            return
        }
        // Somewhere else on its stretch, a fair way off if there is room.
        var goal = CGFloat.random(in: stretch, using: &generator)
        if abs(goal - offset) < 40 {
            goal = offset + (stretch.upperBound - offset > offset - stretch.lowerBound ? 60 : -60)
            goal = min(max(goal, stretch.lowerBound), stretch.upperBound)
        }
        let distance = goal - offset
        guard abs(distance) > 4 else {
            state = .snuffling(until: now + 1.5)
            return
        }
        let duration = CFTimeInterval(abs(distance) / CGFloat.random(in: 13...18, using: &generator))
        critter.face(distance)
        let move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = offset
        move.toValue = goal
        move.duration = duration
        CALayer.withoutAnimation { critter.holder.position = CGPoint(x: goal, y: 0) }
        critter.holder.add(move, forKey: "move")

        let trundle = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        trundle.values = [0.035, -0.035, 0.035]
        trundle.duration = 0.34
        trundle.repeatCount = Float(duration / 0.34)
        critter.picture.add(trundle, forKey: "gait")
        offset = goal
        state = .walking(until: now + duration)
    }

    private func snuffle(at now: CFTimeInterval) {
        let seconds = CFTimeInterval.random(in: 1.2...3.2)
        critter.picture.removeAnimation(forKey: "gait")
        let nod = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        nod.values = [0, -0.09, -0.03, -0.09, 0]
        nod.duration = 0.9
        nod.repeatCount = Float(seconds / 0.9)
        critter.picture.add(nod, forKey: "gait")
        state = .snuffling(until: now + seconds)
    }

    private func curl(at now: CFTimeInterval) {
        critter.halt()
        offset = critter.holder.position.x
        critter.picture.removeAnimation(forKey: "gait")
        critter.show(Artwork.hedgehogBall(), size: Artwork.hedgehogBallSize, turnsAboutMiddle: true)
        let tuck = CAKeyframeAnimation(keyPath: "transform.scale")
        tuck.values = [1.25, 0.9, 1]
        tuck.keyTimes = [0, 0.6, 1]
        tuck.duration = 0.18
        critter.picture.add(tuck, forKey: "tuck")
        state = .curled(calm: now)
        Narrator.say("hedgehog: rolls up at \(Int(offset))")
    }

    private func uncurl(at now: CFTimeInterval) {
        turn = 0
        CALayer.withoutAnimation { critter.picture.setValue(0, forKeyPath: "transform.rotation.z") }
        critter.show(Artwork.hedgehog(), size: Artwork.hedgehogSize)
        let stretch = CAKeyframeAnimation(keyPath: "transform.scale")
        stretch.values = [0.8, 1.06, 1]
        stretch.keyTimes = [0, 0.7, 1]
        stretch.duration = 0.22
        critter.picture.add(stretch, forKey: "tuck")
        state = .snuffling(until: now + .random(in: 0.7...1.4))
        Narrator.say("hedgehog: unrolls")
    }

    func forget(_ owner: Surface.Owner) {
        guard self.owner == owner else { return }
        critter.remove()
        self.owner = nil
        state = .leaving(until: 0)
    }

    func jolt(_ owner: Surface.Owner, by step: RestingLoad.Step) {
        guard self.owner == owner else { return }
        let now = show.now
        switch state {
        case .walking, .snuffling:
            curl(at: now)
        case .curled:
            state = .curled(calm: now)
            roll(by: step.slide, at: now)
        case .away, .leaving:
            break
        }
    }

    /// Rolled up, it is a ball lying on a ledge: jerk the ledge and it is left behind a little,
    /// as the snow is, rolling as it goes. Off the end of its footing, it drops.
    private func roll(by slide: CGFloat, at now: CFTimeInterval) {
        guard slide != 0, let owner else { return }
        let radius = Artwork.hedgehogBallSize.width / 2
        let goal = offset + slide
        turn -= slide / radius
        CALayer.withoutAnimation {
            critter.holder.position = CGPoint(x: goal, y: 0)
            critter.picture.setValue(turn, forKeyPath: "transform.rotation.z")
        }
        offset = goal
        guard show.stretch(on: owner, at: goal, margin: 2) == nil else { return }
        // Over the edge: it drops out of sight, and turns up again somewhere when all is quiet.
        Narrator.say("hedgehog: rolls off the end at \(Int(goal))")
        let fall = CABasicAnimation(keyPath: "position.y")
        fall.fromValue = 0
        fall.toValue = -260
        fall.duration = 0.55
        fall.timingFunction = CAMediaTimingFunction(name: .easeIn)
        fall.fillMode = .forwards
        fall.isRemovedOnCompletion = false
        critter.holder.add(fall, forKey: "move")
        critter.fade(over: 0.55)
        state = .leaving(until: now + 0.55)
    }

    func retire() {
        isRetiring = true
        guard owner != nil else { return }
        critter.fade(over: 0.6)
        state = .leaving(until: show.now + 0.6)
    }

    func clear() {
        critter.remove()
        owner = nil
        hasStarted = false
        state = .away(until: 0)
        if isRetiring { isFinished = true }
    }

    func debugTrigger(_ name: String) -> Bool {
        guard name == "hedgehog" else { return false }
        if case .away = state { state = .away(until: show.now) }
        return true
    }
}

// MARK: - Butterflies

/// Butterflies come out with the blossom. They wander about the screen, never in a straight
/// line, settle on a window top now and then, and one of them settles on the pointer when it
/// has been still for a while.
@MainActor
final class ButterflyAct: SideAct {
    private enum Purpose {
        case wander
        case alight(owner: Surface.Owner, offset: CGFloat)
        case pointer
        case away
    }

    private enum State {
        case waiting(until: CFTimeInterval)
        case flying(until: CFTimeInterval, purpose: Purpose)
        case resting(until: CFTimeInterval, owner: Surface.Owner)
        case onPointer(until: CFTimeInterval)
    }

    private final class Butterfly {
        /// Where it is: on the screen while it flies, inside its edge's layer while it rests.
        let holder = CALayer()
        let tilt = CALayer()
        let wings: [CALayer]
        var state: State
        /// How hard the window it has settled on has to be jerked before it takes off.
        let nerve = CGFloat.random(in: 20...240)

        init(colour: Int, state: State) {
            self.state = state
            let picture = Artwork.butterflyWing(colour: colour)
            let size = Artwork.butterflyWingSize
            var made: [CALayer] = []
            for side in [CGFloat(1), -1] {
                // Each wing hangs from a hinge along the body and closes towards it.
                let hinge = CALayer()
                hinge.actions = CALayer.noImplicitAnimations
                hinge.setAffineTransform(CGAffineTransform(scaleX: side, y: 1))
                let wing = CALayer()
                wing.actions = CALayer.noImplicitAnimations
                wing.contents = picture
                wing.bounds = CGRect(origin: .zero, size: size)
                wing.anchorPoint = CGPoint(x: 0, y: 0.5)
                wing.position = CGPoint(x: 0.5, y: 0)
                hinge.addSublayer(wing)
                tilt.addSublayer(hinge)
                made.append(wing)
            }
            wings = made
            let body = CALayer()
            body.actions = CALayer.noImplicitAnimations
            body.contents = Artwork.butterflyBody()
            body.bounds = CGRect(origin: .zero, size: Artwork.butterflyBodySize)
            body.position = CGPoint(x: 0, y: 0.6)
            tilt.addSublayer(body)
            holder.actions = CALayer.noImplicitAnimations
            tilt.actions = CALayer.noImplicitAnimations
            // A little larger than drawn, so that they can be seen across a big screen.
            tilt.setAffineTransform(CGAffineTransform(scaleX: 1.2, y: 1.2))
            holder.addSublayer(tilt)
        }

        var shownPosition: CGPoint { holder.presentation()?.position ?? holder.position }

        /// Beats its wings: quickly in the air, slowly and not so far when it has settled.
        func flap(resting: Bool) {
            for wing in wings {
                let beat = CABasicAnimation(keyPath: "transform.scale.x")
                beat.fromValue = 1
                beat.toValue = resting ? 0.42 : 0.16
                beat.duration = resting ? .random(in: 0.55...0.8) : .random(in: 0.085...0.115)
                beat.autoreverses = true
                beat.repeatCount = .infinity
                beat.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                wing.add(beat, forKey: "beat")
            }
        }

        /// Leans the way it is going.
        func lean(_ angle: CGFloat) {
            let from = (tilt.presentation() ?? tilt).value(forKeyPath: "transform.rotation.z") as? CGFloat ?? 0
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = from
            turn.toValue = angle
            turn.duration = 0.35
            CALayer.withoutAnimation { tilt.setValue(angle, forKeyPath: "transform.rotation.z") }
            tilt.add(turn, forKey: "lean")
        }

        func remove() {
            holder.removeAllAnimations()
            holder.removeFromSuperlayer()
        }
    }

    private unowned let show: Sideshow
    private var butterflies: [Butterfly] = []
    private var wanted: Int
    private var rest = PointerRest()
    /// Where the pointer was resting when one of them set off to settle on it.
    private var pointerSpot: CGPoint?
    /// A resting place of the pointer that has had its visit. Nobody goes back to it until the
    /// pointer has moved, so a pointer left lying does not have a butterfly on it for ever.
    private var visitedSpot: CGPoint?
    private var generator = SystemRandomNumberGenerator()
    private var isRetiring = false
    /// How far above an edge a settled butterfly's middle is.
    private static let sittingHeight: CGFloat = 9
    private static let shyDistance: CGFloat = 46

    init(show: Sideshow, intensity: Double) {
        self.show = show
        wanted = Animal.butterflies.count(intensity: intensity)
    }

    func setIntensity(_ intensity: Double) {
        wanted = Animal.butterflies.count(intensity: intensity)
    }

    var updatesPerSecond: Int { butterflies.isEmpty && (isRetiring || wanted == 0) ? 0 : 6 }
    var isFinished: Bool { isRetiring && butterflies.isEmpty }
    var debugSummary: String {
        let resting = butterflies.filter { if case .resting = $0.state { return true } else { return false } }.count
        let onPointer = butterflies.contains { if case .onPointer = $0.state { return true } else { return false } }
        return "butterflies=\(butterflies.count) resting=\(resting)" + (onPointer ? " one-on-the-pointer" : "")
    }

    /// Where they may fly: the screen, clear of its sides and of the menu bar.
    private var sky: CGRect {
        CGRect(x: 30, y: 60, width: max(show.size.width - 60, 10), height: max(show.size.height - show.topInset - 110, 10))
    }

    func advance(at now: CFTimeInterval) {
        if !isRetiring {
            while butterflies.count < wanted {
                let butterfly = Butterfly(
                    colour: butterflies.count % Artwork.butterflyColours,
                    state: .waiting(until: now + .random(in: 0.5...2) + Double(butterflies.count) * 1.4)
                )
                butterflies.append(butterfly)
            }
            if butterflies.count > wanted, let last = butterflies.last {
                if case .flying(_, .away) = last.state {} else { depart(last, at: now) }
            }
        }
        let resting = rest.update(show.pointer, at: now)
        if let visitedSpot, !isStill(at: visitedSpot) { self.visitedSpot = nil }
        let pointerIsTaken = butterflies.contains {
            switch $0.state {
            case .onPointer, .flying(_, .pointer): return true
            default: return false
            }
        }

        for butterfly in butterflies {
            switch butterfly.state {
            case .waiting(let until):
                if now >= until { enter(butterfly, at: now) }
            case .flying(let until, let purpose):
                if case .pointer = purpose, !isStill(at: pointerSpot) {
                    // The pointer has moved off before it got there.
                    pointerSpot = nil
                    wander(butterfly, at: now)
                } else if now >= until {
                    arrived(butterfly, purpose, at: now)
                }
            case .resting(let until, let owner):
                let here = show.origin(of: owner).map {
                    CGPoint(x: $0.x + butterfly.holder.position.x, y: $0.y + butterfly.holder.position.y)
                }
                let startled = here.map { spot in
                    show.pointer.map { hypot($0.x - spot.x, $0.y - spot.y) < Self.shyDistance } ?? false
                } ?? true
                let covered = show.stretch(on: owner, at: butterfly.holder.position.x, margin: 2) == nil
                if startled || covered || now >= until { takeOff(butterfly, from: here, at: now) }
            case .onPointer(let until):
                let moved = !isStill(at: pointerSpot)
                guard moved || now >= until else { continue }
                Narrator.say(moved ? "butterfly: the pointer moved, and it is off" : "butterfly: has sat on the pointer long enough")
                if !moved { visitedSpot = pointerSpot }
                pointerSpot = nil
                resumeFlight(butterfly)
                wander(butterfly, at: now)
            }
        }
        butterflies.removeAll { butterfly in
            guard case .flying(let until, .away) = butterfly.state, now >= until else { return false }
            butterfly.remove()
            return true
        }

        // One of those in the air goes to the pointer once it has come to rest.
        if !isRetiring, !pointerIsTaken, visitedSpot == nil, let spot = resting {
            let flying = butterflies.filter { if case .flying(_, .wander) = $0.state { return true } else { return false } }
            let nearest = flying.min {
                hypot($0.shownPosition.x - spot.x, $0.shownPosition.y - spot.y)
                    < hypot($1.shownPosition.x - spot.x, $1.shownPosition.y - spot.y)
            }
            if let nearest {
                Narrator.say("butterfly: makes for the pointer, resting at \(Int(spot.x)),\(Int(spot.y))")
                pointerSpot = spot
                fly(nearest, to: CGPoint(x: spot.x + 2, y: spot.y + 7), purpose: .pointer, at: now)
            }
        }
    }

    /// Whether the pointer is still lying where it was, at `spot`.
    private func isStill(at spot: CGPoint?) -> Bool {
        guard let spot, let pointer = show.pointer else { return false }
        return hypot(pointer.x - spot.x, pointer.y - spot.y) <= rest.slack
    }

    /// Comes in from beyond the edge of the screen.
    private func enter(_ butterfly: Butterfly, at now: CFTimeInterval) {
        let fromLeft = Bool.random()
        let start = CGPoint(
            x: fromLeft ? -30 : show.size.width + 30, y: .random(in: sky.minY...sky.maxY, using: &generator)
        )
        CALayer.withoutAnimation {
            butterfly.holder.position = start
            butterfly.holder.opacity = 1
            show.layer.addSublayer(butterfly.holder)
        }
        butterfly.flap(resting: false)
        // A small bob all the time it is in the air.
        let bob = CAKeyframeAnimation(keyPath: "position.y")
        bob.values = [0, 2.6, 0, -2.6, 0]
        bob.duration = .random(in: 0.42...0.6)
        bob.repeatCount = .infinity
        butterfly.tilt.add(bob, forKey: "bob")
        wander(butterfly, at: now)
    }

    private func wander(_ butterfly: Butterfly, at now: CFTimeInterval) {
        let goal = CGPoint(
            x: .random(in: sky.minX...sky.maxX, using: &generator), y: .random(in: sky.minY...sky.maxY, using: &generator)
        )
        fly(butterfly, to: goal, purpose: .wander, at: now)
    }

    /// Sets it flying from where it is being shown to `goal`, by a wandering way.
    private func fly(_ butterfly: Butterfly, to goal: CGPoint, purpose: Purpose, at now: CFTimeInterval) {
        let start = butterfly.shownPosition
        var area = sky.insetBy(dx: -60, dy: -80)
        if case .away = purpose { area = area.insetBy(dx: -400, dy: -400) }
        // To the pointer it goes more nearly straight, and briskly, before the pointer is off again.
        var isDirect = false
        if case .pointer = purpose { isDirect = true }
        let points = ButterflyFlight.waypoints(from: start, to: goal, in: area, sway: isDirect ? 13 : 26, using: &generator)
        let path = CGMutablePath()
        path.move(to: start)
        // Through the middle of each leg, bending at each point, so that the way is one smooth line.
        for index in 1..<points.count {
            let previous = points[index - 1]
            let point = points[index]
            let middle = CGPoint(x: (previous.x + point.x) / 2, y: (previous.y + point.y) / 2)
            if index == 1 { path.addLine(to: middle) } else { path.addQuadCurve(to: middle, control: previous) }
        }
        path.addLine(to: goal)

        let speed = isDirect ? CGFloat.random(in: 120...150, using: &generator) : CGFloat.random(in: 58...86, using: &generator)
        let duration = CFTimeInterval(max(ButterflyFlight.length(of: points), 12) / speed)
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.calculationMode = .paced
        move.duration = duration
        CALayer.withoutAnimation { butterfly.holder.position = goal }
        butterfly.holder.add(move, forKey: "move")

        let across = goal.x - start.x
        let distance = max(hypot(across, goal.y - start.y), 1)
        butterfly.lean(-0.55 * across / distance)
        butterfly.state = .flying(until: now + duration, purpose: purpose)
    }

    private func arrived(_ butterfly: Butterfly, _ purpose: Purpose, at now: CFTimeInterval) {
        switch purpose {
        case .wander:
            // Now and then it settles on the top of a window.
            if Double.random(in: 0..<1) < 0.3,
               let perch = AnimalPerches.choose(
                   from: show.perches(atLeast: 40, margin: 12), prefers: { show.debugLikes($0) }, using: &generator
               ),
               let surface = show.surface(of: perch.owner) {
                fly(
                    butterfly, to: CGPoint(x: perch.x, y: perch.y + Self.sittingHeight),
                    purpose: .alight(owner: perch.owner, offset: perch.x - surface.originX), at: now
                )
            } else {
                wander(butterfly, at: now)
            }
        case .alight(let owner, let offset):
            // The window may have moved while it was on its way.
            guard let spot = show.point(on: owner, at: offset), let anchor = show.anchor(for: owner),
                  show.stretch(on: owner, at: offset, margin: 2) != nil,
                  hypot(spot.x - butterfly.holder.position.x, spot.y + Self.sittingHeight - butterfly.holder.position.y) < 14
            else {
                wander(butterfly, at: now)
                return
            }
            butterfly.holder.removeAnimation(forKey: "move")
            CALayer.withoutAnimation {
                butterfly.holder.removeFromSuperlayer()
                butterfly.holder.position = CGPoint(x: offset, y: Self.sittingHeight)
                anchor.addSublayer(butterfly.holder)
            }
            butterfly.lean(0)
            butterfly.flap(resting: true)
            butterfly.tilt.removeAnimation(forKey: "bob")
            butterfly.state = .resting(until: now + .random(in: 4...9), owner: owner)
            Narrator.say("butterfly: settles on \(owner) at \(Int(spot.x)),\(Int(spot.y))")
        case .pointer:
            butterfly.lean(0)
            butterfly.flap(resting: true)
            butterfly.tilt.removeAnimation(forKey: "bob")
            butterfly.state = .onPointer(until: now + .random(in: 14...30))
            Narrator.say("butterfly: settles on the pointer at \(Int(butterfly.holder.position.x)),\(Int(butterfly.holder.position.y))")
        case .away:
            break
        }
    }

    /// Up from where it had settled and off again.
    private func takeOff(_ butterfly: Butterfly, from spot: CGPoint?, at now: CFTimeInterval) {
        Narrator.say("butterfly: takes off")
        let start = spot ?? butterfly.shownPosition
        CALayer.withoutAnimation {
            butterfly.holder.removeFromSuperlayer()
            butterfly.holder.position = start
            show.layer.addSublayer(butterfly.holder)
        }
        resumeFlight(butterfly)
        wander(butterfly, at: now)
    }

    private func resumeFlight(_ butterfly: Butterfly) {
        butterfly.flap(resting: false)
        if butterfly.tilt.animation(forKey: "bob") == nil {
            let bob = CAKeyframeAnimation(keyPath: "position.y")
            bob.values = [0, 2.6, 0, -2.6, 0]
            bob.duration = .random(in: 0.42...0.6)
            bob.repeatCount = .infinity
            butterfly.tilt.add(bob, forKey: "bob")
        }
    }

    /// Off the screen for good.
    private func depart(_ butterfly: Butterfly, at now: CFTimeInterval) {
        switch butterfly.state {
        case .waiting:
            butterfly.state = .flying(until: now, purpose: .away)
            return
        case .resting(_, let owner):
            let here = show.origin(of: owner).map {
                CGPoint(x: $0.x + butterfly.holder.position.x, y: $0.y + butterfly.holder.position.y)
            }
            CALayer.withoutAnimation {
                butterfly.holder.removeFromSuperlayer()
                butterfly.holder.position = here ?? butterfly.holder.position
                show.layer.addSublayer(butterfly.holder)
            }
            resumeFlight(butterfly)
        case .onPointer:
            pointerSpot = nil
            resumeFlight(butterfly)
        case .flying:
            break
        }
        let start = butterfly.shownPosition
        let goal = CGPoint(
            x: start.x + .random(in: -260...260, using: &generator), y: show.size.height + 60
        )
        fly(butterfly, to: goal, purpose: .away, at: now)
    }

    func forget(_ owner: Surface.Owner) {
        let now = show.now
        for butterfly in butterflies {
            guard case .resting(_, owner) = butterfly.state else { continue }
            // The layer it was sitting in has gone; it is in the air again where it was last seen.
            takeOff(butterfly, from: butterfly.holder.superlayer.map { layer in
                CGPoint(x: layer.position.x + butterfly.holder.position.x, y: layer.position.y + butterfly.holder.position.y)
            }, at: now)
        }
    }

    func jolt(_ owner: Surface.Owner, by step: RestingLoad.Step) {
        let now = show.now
        for butterfly in butterflies {
            guard case .resting(_, owner) = butterfly.state,
                  max(step.slipSpeed, step.separation) > butterfly.nerve else { continue }
            let here = show.origin(of: owner).map {
                CGPoint(x: $0.x + butterfly.holder.position.x, y: $0.y + butterfly.holder.position.y)
            }
            takeOff(butterfly, from: here, at: now)
        }
    }

    func retire() {
        isRetiring = true
        let now = show.now
        for butterfly in butterflies { depart(butterfly, at: now) }
    }

    var debugSpot: CGPoint? {
        for butterfly in butterflies {
            guard case .resting(_, let owner) = butterfly.state, let origin = show.origin(of: owner) else { continue }
            return CGPoint(x: origin.x + butterfly.holder.position.x, y: origin.y + butterfly.holder.position.y)
        }
        return nil
    }

    func clear() {
        for butterfly in butterflies { butterfly.remove() }
        butterflies.removeAll()
        rest = PointerRest()
        pointerSpot = nil
        visitedSpot = nil
    }

    func debugTrigger(_ name: String) -> Bool {
        guard name == "butterfly" else { return false }
        // The next one to arrive anywhere settles, if there is anywhere to settle.
        let now = show.now
        for butterfly in butterflies {
            guard case .flying(_, .wander) = butterfly.state,
                  let perch = AnimalPerches.choose(
                      from: show.perches(atLeast: 40, margin: 12), prefers: { show.debugLikes($0) }, using: &generator
                  ),
                  let surface = show.surface(of: perch.owner) else { continue }
            fly(
                butterfly, to: CGPoint(x: perch.x, y: perch.y + Self.sittingHeight),
                purpose: .alight(owner: perch.owner, offset: perch.x - surface.originX), at: now
            )
            return true
        }
        return true
    }
}

// MARK: - Owl

/// An owl comes out on starry nights. It sits on a window top and watches the pointer, blinks,
/// and flies off if the pointer comes too close or its window is jerked; in a while it is back.
@MainActor
final class OwlAct: SideAct {
    private enum State {
        case away(until: CFTimeInterval)
        case flyingIn(until: CFTimeInterval, owner: Surface.Owner, offset: CGFloat)
        case perched(blink: CFTimeInterval, glance: CFTimeInterval)
        case flyingOff(until: CFTimeInterval)
    }

    private unowned let show: Sideshow
    /// Sitting: its feet, inside the layer that rides its edge.
    private let critter = Critter(image: Artwork.owl(), size: Artwork.owlSize)
    private let pupils = CALayer()
    private let eyelids = CALayer()
    /// In the air: a picture of its own, on the screen.
    private let flier = CALayer()
    private var owner: Surface.Owner?
    private var offset: CGFloat = 0
    private var state: State = .away(until: 0)
    private var gaze = CGVector.zero
    private var generator = SystemRandomNumberGenerator()
    private var isRetiring = false
    private var hasStarted = false
    private(set) var isFinished = false
    private static let shyDistance: CGFloat = 44
    private static let margin: CGFloat = 24
    /// How hard its window has to be jerked before it flies off, as the speed its footing slips at.
    private static let nerve: CGFloat = 160

    init(show: Sideshow) {
        self.show = show
        for layer in [pupils, eyelids, flier] { layer.actions = CALayer.noImplicitAnimations }
        let frame = CGRect(origin: .zero, size: Artwork.owlSize)
        pupils.contents = Artwork.owlPupils()
        pupils.frame = frame
        eyelids.contents = Artwork.owlEyelids()
        eyelids.frame = frame
        eyelids.opacity = 0
        critter.picture.addSublayer(pupils)
        critter.picture.addSublayer(eyelids)
        flier.contents = Artwork.owlFlying(wingsUp: true)
        flier.bounds = CGRect(origin: .zero, size: Artwork.owlFlyingSize)
    }

    var updatesPerSecond: Int { isFinished ? 0 : 6 }
    var debugSummary: String {
        switch state {
        case .away: return "owl=away"
        case .flyingIn: return "owl=flying-in"
        case .perched: return "owl=perched"
        case .flyingOff: return "owl=flying-off"
        }
    }

    /// The middle of the owl on the screen, while it is sitting.
    private var here: CGPoint? {
        guard let owner, let spot = show.point(on: owner, at: offset) else { return nil }
        return CGPoint(x: spot.x, y: spot.y + Artwork.owlSize.height / 2)
    }

    func advance(at now: CFTimeInterval) {
        if !hasStarted {
            hasStarted = true
            state = .away(until: now + .random(in: 2...5))
        }
        switch state {
        case .away(let until):
            if isRetiring {
                isFinished = true
            } else if now >= until {
                flyIn(at: now)
            }
        case .flyingIn(let until, let owner, let offset):
            if now >= until { land(on: owner, at: offset, at: now) }
        case .perched(let blink, let glance):
            guard let owner, let here, show.stretch(on: owner, at: offset, margin: 6) != nil else {
                flyOff(at: now)
                return
            }
            if let pointer = show.pointer, hypot(pointer.x - here.x, pointer.y - here.y) < Self.shyDistance {
                flyOff(at: now)
                return
            }
            var nextBlink = blink
            var nextGlance = glance
            if now >= blink {
                self.blink()
                nextBlink = now + .random(in: 2.5...7)
            }
            // It watches the pointer if there is one to watch, and otherwise looks about.
            let eyes = CGPoint(x: here.x, y: here.y + 7)
            if let pointer = show.pointer {
                look(OwlGaze.offset(toward: pointer, from: eyes))
            } else if now >= glance {
                look(CGVector(dx: .random(in: -1.4...1.4), dy: .random(in: -0.8...0.6)))
                nextGlance = now + .random(in: 1.5...4)
            }
            state = .perched(blink: nextBlink, glance: nextGlance)
        case .flyingOff(let until):
            guard now >= until else { return }
            flier.removeAllAnimations()
            flier.removeFromSuperlayer()
            if isRetiring {
                isFinished = true
            } else {
                state = .away(until: now + .random(in: 10...22))
            }
        }
    }

    private func blink() {
        let shut = CAKeyframeAnimation(keyPath: "opacity")
        shut.values = [0, 1, 1, 0]
        shut.keyTimes = [0, 0.2, 0.75, 1]
        shut.duration = 0.24
        eyelids.add(shut, forKey: "blink")
    }

    private func look(_ offset: CGVector) {
        guard abs(offset.dx - gaze.dx) > 0.15 || abs(offset.dy - gaze.dy) > 0.15 else { return }
        let size = Artwork.owlSize
        let from = (pupils.presentation() ?? pupils).position
        let to = CGPoint(x: size.width / 2 + offset.dx, y: size.height / 2 + offset.dy)
        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: from)
        move.toValue = NSValue(point: to)
        move.duration = 0.16
        CALayer.withoutAnimation { pupils.position = to }
        pupils.add(move, forKey: "look")
        gaze = offset
    }

    /// Wings beating, by showing them up and down in turn.
    private func beatWings() {
        let beat = CAKeyframeAnimation(keyPath: "contents")
        beat.values = [Artwork.owlFlying(wingsUp: true) as Any, Artwork.owlFlying(wingsUp: false) as Any]
        beat.calculationMode = .discrete
        beat.duration = 0.34
        beat.repeatCount = .infinity
        flier.add(beat, forKey: "beat")
    }

    private func flyIn(at now: CFTimeInterval) {
        guard let perch = AnimalPerches.choose(
            from: show.perches(atLeast: 60, margin: Self.margin),
            // A window top if there is one: it likes to be up high.
            prefers: { if case .window = $0.owner { return true } else { return false } }, using: &generator
        ), let surface = show.surface(of: perch.owner) else {
            state = .away(until: now + 5)
            return
        }
        let goal = CGPoint(x: perch.x, y: perch.y + Artwork.owlSize.height / 2)
        let fromLeft = perch.x > show.size.width / 2
        let start = CGPoint(x: goal.x + (fromLeft ? -420 : 420), y: show.size.height + 50)
        let path = CGMutablePath()
        path.move(to: start)
        path.addQuadCurve(to: goal, control: CGPoint(x: (start.x + goal.x) / 2, y: goal.y + 40))
        let duration: CFTimeInterval = 1.9
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.duration = duration
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)
        CALayer.withoutAnimation {
            flier.opacity = 1
            flier.position = goal
            show.layer.addSublayer(flier)
        }
        flier.add(move, forKey: "move")
        beatWings()
        state = .flyingIn(until: now + duration, owner: perch.owner, offset: perch.x - surface.originX)
    }

    private func land(on owner: Surface.Owner, at offset: CGFloat, at now: CFTimeInterval) {
        flier.removeAllAnimations()
        // The window may have moved or been covered while it was on its way.
        guard let spot = show.point(on: owner, at: offset), let anchor = show.anchor(for: owner),
              show.stretch(on: owner, at: offset, margin: 6) != nil,
              hypot(spot.x - flier.position.x, spot.y + Artwork.owlSize.height / 2 - flier.position.y) < 16 else {
            flyOff(at: now, from: flier.position)
            return
        }
        flier.removeFromSuperlayer()
        self.owner = owner
        self.offset = offset
        critter.remove()
        CALayer.withoutAnimation {
            critter.holder.opacity = 1
            critter.holder.position = CGPoint(x: offset, y: 0)
            anchor.addSublayer(critter.holder)
        }
        let settle = CAKeyframeAnimation(keyPath: "transform.scale.y")
        settle.values = [0.84, 1.05, 1]
        settle.keyTimes = [0, 0.6, 1]
        settle.duration = 0.26
        critter.picture.add(settle, forKey: "settle")
        state = .perched(blink: now + .random(in: 1...3), glance: now + 1)
        Narrator.say("owl: lands on \(owner) at \(Int(spot.x)),\(Int(spot.y))")
    }

    var debugSpot: CGPoint? {
        guard case .perched = state else { return nil }
        return here
    }

    /// Up and away over the top of the screen.
    private func flyOff(at now: CFTimeInterval, from spot: CGPoint? = nil) {
        Narrator.say("owl: flies off")
        let start = spot ?? here ?? flier.position
        critter.remove()
        owner = nil
        let side: CGFloat = start.x > show.size.width / 2 ? -1 : 1
        let goal = CGPoint(x: start.x + side * .random(in: 280...460), y: show.size.height + 60)
        let path = CGMutablePath()
        path.move(to: start)
        path.addQuadCurve(to: goal, control: CGPoint(x: start.x + side * 60, y: start.y + 130))
        let duration: CFTimeInterval = 1.7
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.duration = duration
        move.timingFunction = CAMediaTimingFunction(name: .easeIn)
        CALayer.withoutAnimation {
            flier.opacity = 1
            flier.position = goal
            if flier.superlayer == nil { show.layer.addSublayer(flier) }
        }
        flier.removeAnimation(forKey: "move")
        flier.add(move, forKey: "move")
        beatWings()
        state = .flyingOff(until: now + duration)
    }

    func forget(_ owner: Surface.Owner) {
        guard self.owner == owner, case .perched = state else { return }
        // The window has closed under it. It takes off from where it was last seen.
        let spot = critter.holder.superlayer.map { layer in
            CGPoint(x: layer.position.x + offset, y: layer.position.y + Artwork.owlSize.height / 2)
        }
        flyOff(at: show.now, from: spot)
    }

    func jolt(_ owner: Surface.Owner, by step: RestingLoad.Step) {
        guard self.owner == owner, case .perched = state,
              max(step.slipSpeed, step.separation) > Self.nerve else { return }
        flyOff(at: show.now)
    }

    func retire() {
        isRetiring = true
        switch state {
        case .perched: flyOff(at: show.now)
        case .flyingIn: flyOff(at: show.now, from: (flier.presentation() ?? flier).position)
        case .away: isFinished = true
        case .flyingOff: break
        }
    }

    func clear() {
        critter.remove()
        flier.removeAllAnimations()
        flier.removeFromSuperlayer()
        owner = nil
        hasStarted = false
        state = .away(until: 0)
        if isRetiring { isFinished = true }
    }

    func debugTrigger(_ name: String) -> Bool {
        guard name == "owl" else { return false }
        if case .away = state { state = .away(until: show.now) }
        return true
    }
}
