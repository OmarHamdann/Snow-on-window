import AppKit
import QuartzCore
import SnowCore

/// A fox comes out in the snow. It trots along leaving its prints, stops to listen, dives
/// head-first into snow that is deep enough, and curls up to sleep: beside a fire, if one is
/// burning. It moves off when the pointer comes close.
@MainActor
final class FoxAct: SideAct {
    private enum State {
        case away(until: CFTimeInterval)
        /// - Parameters:
        ///   - flees: Something drove it off, and it takes no more notice of the pointer till it gets there.
        ///   - leaves: It is on its way out, and is gone when it gets there.
        case trotting(from: CGFloat, to: CGFloat, started: CFTimeInterval, until: CFTimeInterval, flees: Bool, leaves: Bool)
        case listening(until: CFTimeInterval)
        case pouncing(until: CFTimeInterval, spot: CGFloat)
        /// Head-first in the snow.
        case buried(until: CFTimeInterval)
        case sitting(until: CFTimeInterval)
        case sleeping(until: CFTimeInterval)
        case leaving(until: CFTimeInterval)
    }

    private unowned let show: Sideshow
    private let critter = Critter(image: Artwork.fox(.sitting), size: Artwork.foxShownSize(.sitting))
    private var owner: Surface.Owner?
    /// How far along its edge it is, from the edge's left end.
    private var offset: CGFloat = 0
    private var state: State
    private var hasListened = false
    /// When it came out or last woke, and how long after that it is ready to sleep.
    private var freshAt: CFTimeInterval = 0
    private var staysAwake: CFTimeInterval = 60
    /// How far along its edge its prints have been left.
    private var printedTo: CGFloat = 0
    /// How hard its window has to be jerked before it jumps off, as the speed its footing slips at.
    private let nerve = CGFloat.random(in: 90...360)
    private var generator = SystemRandomNumberGenerator()
    private var isRetiring = false
    private var isGone = false
    private static let margin: CGFloat = 26

    init(show: Sideshow) {
        self.show = show
        state = .away(until: show.now + .random(in: 4...9))
    }

    var updatesPerSecond: Int {
        switch state {
        case .away: return isGone ? 0 : 1
        case .trotting, .pouncing: return 8
        default: return 4
        }
    }

    var isFinished: Bool { isGone }

    var debugSummary: String {
        switch state {
        case .away: return "fox=away"
        case .trotting: return "fox=trotting"
        case .listening: return "fox=listening"
        case .pouncing: return "fox=pouncing"
        case .buried: return "fox=buried"
        case .sitting: return "fox=sitting"
        case .sleeping: return "fox=sleeping"
        case .leaving: return "fox=leaving"
        }
    }

    /// How far the pointer is from the fox, if it is on this screen.
    private func pointerDistance() -> (distance: CGFloat, x: CGFloat)? {
        guard let pointer = show.pointer, let owner, let here = show.point(on: owner, at: offset) else { return nil }
        return (hypot(pointer.x - here.x, pointer.y - (here.y + 14)), pointer.x)
    }

    func advance(at now: CFTimeInterval) {
        if case .away(let until) = state {
            if isRetiring {
                isGone = true
            } else if now >= until {
                arrive(at: now)
            }
            return
        }
        if case .leaving(let until) = state {
            guard now >= until else { return }
            critter.remove()
            owner = nil
            if isRetiring {
                isGone = true
            } else {
                state = .away(until: now + .random(in: 25...60))
            }
            return
        }
        guard let owner, let surface = show.surface(of: owner) else {
            vanish(at: now)
            return
        }
        if case .trotting(let from, let to, let started, let until, let flees, let leaves) = state {
            let share = min(max((now - started) / max(until - started, 0.01), 0), 1)
            let here = from + (to - from) * CGFloat(share)
            leavePrints(upTo: here, on: surface)
            offset = here
            if now >= until {
                if leaves {
                    state = .leaving(until: now)
                } else {
                    decide(at: now)
                }
            } else if !flees, !leaves, let pointer = pointerDistance(), pointer.distance < FoxMind.shyDistance {
                flee(from: pointer.x, at: now)
            }
            return
        }
        guard show.stretch(on: owner, at: offset, margin: Self.margin) != nil else {
            // Its spot has been covered.
            vanish(at: now)
            return
        }
        switch state {
        case .listening(let until):
            if let pointer = pointerDistance(), pointer.distance < FoxMind.shyDistance {
                flee(from: pointer.x, at: now)
            } else if now >= until {
                hasListened = true
                decide(at: now)
            }
        case .pouncing(let until, let spot):
            if now >= until { bury(at: spot, on: surface, at: now) }
        case .buried(let until):
            guard now >= until else { return }
            // Out it comes, and shakes the snow off.
            pose(.sitting)
            settle(on: surface)
            critter.appear()
            let shake = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            shake.values = [0, 0.14, -0.14, 0.11, -0.09, 0]
            shake.duration = 0.5
            shake.beginTime = critter.picture.convertTime(CACurrentMediaTime(), from: nil) + 0.25
            critter.picture.add(shake, forKey: "shake")
            state = .sitting(until: now + .random(in: 1.8...3.2))
        case .sitting(let until):
            if let pointer = pointerDistance(), pointer.distance < FoxMind.shyDistance {
                flee(from: pointer.x, at: now)
            } else if now >= until {
                decide(at: now)
            }
        case .sleeping(let until):
            let disturbed = pointerDistance().map { $0.distance < FoxMind.wakeDistance } ?? false
            guard disturbed || now >= until else { return }
            Narrator.say(disturbed ? "fox: woken by the pointer" : "fox: wakes")
            critter.picture.removeAnimation(forKey: "breathe")
            freshAt = now
            staysAwake = .random(in: 45...80)
            pose(.sitting)
            state = .sitting(until: now + (disturbed ? 0.6 : .random(in: 1.5...3)))
        default:
            break
        }
    }

    // MARK: - Coming and going

    /// It trots in from one end of a stretch of ground: the one with a fire on it, if there is one.
    private func arrive(at now: CFTimeInterval) {
        let places = show.perches(atLeast: FoxMind.room, margin: Self.margin)
        let fire = show.fire
        let perch = AnimalPerches.choose(
            from: places,
            prefers: { place in
                if show.debugKeepsToWindows { return show.debugLikes(place) }
                if let fire { return place.owner == fire.owner && place.stretch.contains(fire.x) }
                // It keeps to the ground while there is any.
                if case .window = place.owner { return false }
                return true
            },
            using: &generator
        )
        guard let perch, let surface = show.surface(of: perch.owner), let anchor = show.anchor(for: perch.owner) else {
            state = .away(until: now + 6)
            return
        }
        owner = perch.owner
        let fromLeft = Bool.random()
        let start = (fromLeft ? perch.stretch.lowerBound : perch.stretch.upperBound) - surface.originX
        let reach = min(CGFloat.random(in: 90...220), perch.stretch.upperBound - perch.stretch.lowerBound - 20)
        offset = start
        printedTo = start
        hasListened = false
        freshAt = now
        staysAwake = .random(in: 45...80)
        critter.remove()
        CALayer.withoutAnimation {
            critter.holder.opacity = 1
            critter.holder.position = CGPoint(x: start, y: show.snowDepth(perch.owner, surface.originX + start))
            anchor.addSublayer(critter.holder)
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.5
        critter.holder.add(fade, forKey: "fade")
        trot(to: start + (fromLeft ? reach : -reach), speed: FoxMind.trotSpeed, flees: false, leaves: false, at: now)
        Narrator.say("fox: comes out on \(perch.owner) at \(Int(surface.originX + start)),\(Int(surface.y))")
    }

    /// It makes off, the other way from what came too close; off altogether, if it is cornered.
    private func flee(from danger: CGFloat, at now: CFTimeInterval) {
        guard let owner, let surface = show.surface(of: owner),
              let stretch = show.stretch(on: owner, at: offset, margin: Self.margin) else { return }
        freeze()
        if let spot = FoxMind.flight(from: offset, within: stretch, awayFrom: danger - surface.originX) {
            Narrator.say("fox: makes off from the pointer to \(Int(surface.originX + spot))")
            trot(to: spot, speed: FoxMind.fleeSpeed, flees: true, leaves: false, at: now)
        } else {
            Narrator.say("fox: cornered, and leaves")
            leave(at: now)
        }
    }

    /// One leap off its edge and out of sight.
    private func leave(at now: CFTimeInterval) {
        guard owner != nil, critter.holder.superlayer != nil else {
            state = .leaving(until: now)
            return
        }
        freeze()
        let from = critter.holder.position
        let side: CGFloat = Bool.random() ? 1 : -1
        critter.face(side)
        pose(.leaping)
        let path = CGMutablePath()
        path.move(to: from)
        path.addQuadCurve(to: CGPoint(x: from.x + side * 110, y: from.y - 30), control: CGPoint(x: from.x + side * 50, y: from.y + 70))
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.duration = 0.6
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 1, 0]
        fade.keyTimes = [0, 0.5, 1]
        fade.duration = 0.6
        for animation in [move, fade] as [CAAnimation] {
            animation.fillMode = .forwards
            animation.isRemovedOnCompletion = false
        }
        critter.holder.add(move, forKey: "move")
        critter.holder.add(fade, forKey: "fade")
        state = .leaving(until: now + 0.6)
    }

    /// Gone where it stands, with no way to walk off: what it stood on is no longer there.
    private func vanish(at now: CFTimeInterval) {
        critter.fade(over: 0.3)
        state = .leaving(until: now + 0.3)
    }

    // MARK: - What it does

    /// Chooses the next thing to do from where it has stopped, and starts on it.
    private func decide(at now: CFTimeInterval) {
        guard let owner, let surface = show.surface(of: owner),
              let stretch = show.stretch(on: owner, at: offset, margin: Self.margin) else {
            vanish(at: now)
            return
        }
        if isRetiring {
            leave(at: now)
            return
        }
        let left = surface.originX
        let fire = show.fire.flatMap { $0.owner == owner ? $0.x - left : nil }
        let listened = hasListened
        hasListened = false
        var move = FoxMind.next(
            at: offset, within: stretch, facing: critter.facing,
            depth: { [show] in show.snowDepth(owner, left + $0) },
            hasListened: listened, tiredness: (now - freshAt) / staysAwake, fire: fire, using: &generator
        )
        // Not into a snowman, nor to sleep under one.
        let taken = show.obstacles().filter { $0.owner == owner }.map(\.across)
        func isTaken(_ spot: CGFloat) -> Bool { taken.contains { $0.contains(left + spot) } }
        if case .pounce(let spot) = move, isTaken(spot) { move = .sit }
        if case .sleep = move, fire == nil, isTaken(offset) { move = .sit }

        freeze()
        switch move {
        case .trot(let spot):
            trot(to: spot, speed: FoxMind.trotSpeed, flees: false, leaves: false, at: now)
        case .listen:
            pose(.listening)
            settle(on: surface)
            // Its head goes over to one side, and back.
            let tilt = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            tilt.values = [0, 0.07, 0.07, -0.05, 0]
            tilt.keyTimes = [0, 0.2, 0.55, 0.8, 1]
            tilt.duration = 1.4
            critter.picture.add(tilt, forKey: "tilt")
            state = .listening(until: now + .random(in: 1.4...2.6))
        case .pounce(let spot):
            pounce(to: spot, on: surface, at: now)
        case .sit:
            pose(.sitting)
            settle(on: surface)
            state = .sitting(until: now + .random(in: 2...4.5))
        case .sleep:
            pose(.curled)
            settle(on: surface)
            let breath = CABasicAnimation(keyPath: "transform.scale.y")
            breath.fromValue = 1
            breath.toValue = 1.06
            breath.duration = 1.5
            breath.autoreverses = true
            breath.repeatCount = .infinity
            breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            critter.picture.add(breath, forKey: "breathe")
            // It sleeps on by a fire.
            state = .sleeping(until: now + (fire == nil ? .random(in: 22...45) : .random(in: 60...120)))
            Narrator.say("fox: curls up at \(Int(left + offset))" + (fire == nil ? "" : " by the fire"))
        }
    }

    private func pose(_ pose: Artwork.FoxPose) {
        critter.show(Artwork.fox(pose), size: Artwork.foxShownSize(pose))
    }

    /// Stops whatever it was in the middle of, where it is.
    private func freeze() {
        critter.halt()
        critter.picture.removeAllAnimations()
    }

    /// Stands it on top of whatever snow lies where it is.
    private func settle(on surface: Surface) {
        guard let owner else { return }
        let top = show.snowDepth(owner, surface.originX + offset)
        CALayer.withoutAnimation { critter.holder.position = CGPoint(x: offset, y: top) }
    }

    /// Hands a whole trot over to be drawn: the way along the top of the snow, and its legs going.
    private func trot(to target: CGFloat, speed: CGFloat, flees: Bool, leaves: Bool, at now: CFTimeInterval) {
        guard let owner, let surface = show.surface(of: owner) else { return }
        let from = offset
        let distance = abs(target - from)
        guard distance >= 1 else {
            state = .sitting(until: now + 1)
            return
        }
        let duration = CFTimeInterval(distance / speed)
        critter.face(target - from)
        pose(.trotA)
        let left = surface.originX
        let path = CGMutablePath()
        let steps = max(Int(distance / 14), 1)
        for step in 0...steps {
            let x = from + (target - from) * CGFloat(step) / CGFloat(steps)
            let point = CGPoint(x: x, y: show.snowDepth(owner, left + x))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.duration = duration
        move.calculationMode = .paced
        CALayer.withoutAnimation {
            critter.holder.position = CGPoint(x: target, y: show.snowDepth(owner, left + target))
        }
        critter.holder.add(move, forKey: "move")

        // Two pictures turn and turn about, quicker when it is in a hurry.
        let beats = max(Int((duration * Double(speed) / 8).rounded()), 2)
        let legs = CAKeyframeAnimation(keyPath: "contents")
        legs.values = (0..<beats).map { ($0 % 2 == 0 ? Artwork.fox(.trotA) : Artwork.fox(.trotB)) as Any }
        legs.calculationMode = .discrete
        legs.duration = duration
        critter.picture.add(legs, forKey: "legs")
        if leaves {
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [1, 1, 0]
            fade.keyTimes = [0, NSNumber(value: max(1 - 0.5 / duration, 0)), 1]
            fade.duration = duration
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false
            critter.holder.add(fade, forKey: "fade")
        }
        printedTo = from
        state = .trotting(from: from, to: target, started: now, until: now + duration, flees: flees, leaves: leaves)
    }

    /// Its prints, where it has trotted since they were last left, wherever there is snow to take them.
    private func leavePrints(upTo here: CGFloat, on surface: Surface) {
        guard let owner else { return }
        let spots = FoxTracks.prints(from: printedTo, to: here)
        printedTo = here
        let marks = spots.compactMap { x -> CGPoint? in
            let depth = show.snowDepth(owner, surface.originX + x)
            // Just under the top of the snow, where its feet went in.
            return depth >= 1.5 ? CGPoint(x: surface.originX + x, y: surface.y + depth - 1.2) : nil
        }
        show.addFootprints(on: owner, at: marks, small: true)
    }

    /// Up, over, and down on its nose into the snow.
    private func pounce(to spot: CGFloat, on surface: Surface, at now: CFTimeInterval) {
        guard let owner else { return }
        let leap = FoxPounce(distance: spot - offset)
        let duration = CFTimeInterval(leap.duration)
        let from = CGPoint(x: offset, y: show.snowDepth(owner, surface.originX + offset))
        // It turns about its middle in the air, and comes down with its nose just at the snow.
        let to = CGPoint(x: spot, y: show.snowDepth(owner, surface.originX + spot) + 14)
        critter.face(leap.distance)
        critter.show(Artwork.fox(.leaping), size: Artwork.foxShownSize(.leaping), turnsAboutMiddle: true)
        let path = CGMutablePath()
        path.move(to: from)
        path.addQuadCurve(to: to, control: CGPoint(x: (from.x + to.x) / 2, y: max(from.y, to.y) + leap.height * 2))
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.duration = duration
        CALayer.withoutAnimation { critter.holder.position = to }
        critter.holder.add(move, forKey: "move")
        // Nose up as it leaves the ground, and straight down as it comes in.
        let pitch = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        pitch.values = stride(from: CGFloat(0), through: 1, by: 0.25).map { leap.pitch(at: $0 * leap.duration) }
        pitch.duration = duration
        pitch.fillMode = .forwards
        pitch.isRemovedOnCompletion = false
        critter.picture.add(pitch, forKey: "pitch")
        state = .pouncing(until: now + duration, spot: spot)
        Narrator.say("fox: dives into the snow at \(Int(surface.originX + spot))")
    }

    /// It has gone in head-first: its back legs and its tail are all that show, and the snow flies.
    private func bury(at spot: CGFloat, on surface: Surface, at now: CFTimeInterval) {
        guard let owner else { return }
        offset = spot
        critter.picture.removeAllAnimations()
        pose(.diving)
        let depth = show.snowDepth(owner, surface.originX + spot)
        CALayer.withoutAnimation { critter.holder.position = CGPoint(x: spot, y: max(depth - 4, 0)) }
        let wag = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        wag.values = [0, 0.09, -0.09, 0.07, -0.07, 0.04, 0]
        wag.duration = 1.2
        critter.picture.add(wag, forKey: "wag")
        show.kickUpSnow(owner, (surface.originX + spot - 11)...(surface.originX + spot + 11), 0.6, 130)
        show.note(.foxDive)
        state = .buried(until: now + .random(in: 1.3...1.9))
    }

    // MARK: - What happens to it

    func forget(_ owner: Surface.Owner) {
        guard self.owner == owner else { return }
        // The window has closed under it, and the layer it stood in has gone.
        critter.remove()
        self.owner = nil
        state = .leaving(until: 0)
    }

    func jolt(_ owner: Surface.Owner, by step: RestingLoad.Step) {
        guard self.owner == owner, max(step.slipSpeed, step.separation) > nerve else { return }
        switch state {
        case .away, .leaving: return
        default:
            Narrator.say("fox: shaken off, slip \(Int(step.slipSpeed)) drop \(Int(step.separation))")
            leave(at: show.now)
        }
    }

    /// Where it has settled down, if it has: sitting, or curled up asleep. In scene coordinates.
    var restingPlace: (owner: Surface.Owner, x: CGFloat)? {
        switch state {
        case .sitting, .sleeping:
            guard let owner, let spot = show.point(on: owner, at: offset) else { return nil }
            return (owner, spot.x)
        default:
            return nil
        }
    }

    var debugSpot: CGPoint? {
        switch state {
        case .away, .leaving: return nil
        default:
            guard let owner, let spot = show.point(on: owner, at: offset) else { return nil }
            return spot
        }
    }

    func retire() {
        isRetiring = true
        let now = show.now
        switch state {
        case .away: isGone = true
        case .leaving: break
        case .buried, .pouncing: break // It finishes what it is at, and goes when it next stops.
        default:
            // It trots off the way it is facing, and is gone at the end of its stretch.
            guard let owner, let stretch = show.stretch(on: owner, at: offset, margin: Self.margin) else {
                vanish(at: now)
                return
            }
            freeze()
            critter.picture.removeAnimation(forKey: "breathe")
            let target = critter.facing > 0 ? stretch.upperBound : stretch.lowerBound
            if abs(target - offset) < 12 {
                vanish(at: now)
            } else {
                trot(to: target, speed: FoxMind.fleeSpeed, flees: true, leaves: true, at: now)
            }
        }
    }

    func clear() {
        critter.remove()
        owner = nil
        isGone = isRetiring
        state = .away(until: show.now + 5)
    }

    func debugTrigger(_ name: String) -> Bool {
        let now = show.now
        switch name {
        case "fox":
            // Out now, or on with the next thing.
            switch state {
            case .away: state = .away(until: now)
            case .sitting: state = .sitting(until: now)
            case .listening: state = .listening(until: now)
            case .sleeping: state = .sleeping(until: now)
            default: break
            }
            return true
        case "fox-tired":
            freshAt = now - staysAwake
            return true
        case "fox-listen":
            // Listens where it stands, and so dives if the snow there is deep enough.
            guard let owner, let surface = show.surface(of: owner) else { return false }
            if case .away = state { return false }
            freeze()
            pose(.listening)
            settle(on: surface)
            state = .listening(until: now + 0.8)
            return true
        default:
            return false
        }
    }
}
