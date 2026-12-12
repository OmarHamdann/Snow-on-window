import AppKit
import SnowCore

/// The layers that make up one penguin, and the ways they move.
///
/// From the outside in: where it is on the screen, how far along its edge it has walked or slid
/// from there, which way it faces, and then the bird itself, which leans as it waddles and lies
/// down flat when it goes onto its belly. Each of those is a layer of its own, so that riding a
/// dragged window, walking and falling over can all go on at once without knowing of each other.
@MainActor
final class PenguinFigure {
    /// Where it is on the screen. Everything else is inside this.
    let carrier = CALayer()
    /// How far along its edge it has gone from there.
    private let slider = CALayer()
    /// How big it is: a chick is a grown penguin's layers at a smaller size.
    private let sizer = CALayer()
    /// Which way it faces. The picture faces right, and this turns it round.
    private let facer = CALayer()
    private let shadow = CALayer()
    /// Leans as it waddles, squashes as it lands, and lies flat when it is on its belly.
    private let tilt = CALayer()
    private let body = CALayer()
    private let flippers: [CALayer]
    /// The snow that settles on its head while it is out in it.
    private let cap: CALayer
    /// Its eyes shut, laid over its open ones while it sleeps.
    private let eyelids = CALayer()
    /// The letter that rises from it while it sleeps.
    private let snore = CALayer()

    /// How far it is turned when it lies on its belly, head first, and how far it is shifted so
    /// that its belly is on the ground and its middle stays about where it was.
    private static let flatAngle: CGFloat = -.pi / 2 + 0.07
    private static let flatShift = CGPoint(x: -22, y: 15)
    /// How the two flippers hang: at rest, held out a little for balance, and spread wide.
    private static let restAngles: [CGFloat] = [-0.10, 0.10]
    private static let walkAngles: [CGFloat] = [-0.44, 0.44]
    private static let wideAngles: [CGFloat] = [-1.25, 1.25]
    /// On its belly: the flipper that is uppermost trails in the air, and the one underneath is
    /// tucked in against its front, so that it does not hang down below what it is lying on.
    private static let flatAngles: [CGFloat] = [-1.0, -0.3]

    /// - Parameter isChick: Small, in grey down, and with no clothes to tell it from the others.
    init(variant: Int, isChick: Bool = false) {
        let size = Artwork.penguinSize
        let feet = Artwork.penguinFeet
        let footing = CGPoint(x: feet.x / size.width, y: feet.y / size.height)

        shadow.bounds = CGRect(origin: .zero, size: Artwork.penguinShadowSize)
        shadow.position = CGPoint(x: 0, y: 0.5)
        shadow.contents = Artwork.penguinShadow()

        // Everything turns and squashes about the feet.
        tilt.bounds = CGRect(origin: .zero, size: size)
        tilt.anchorPoint = footing
        tilt.position = .zero
        body.bounds = tilt.bounds
        body.anchorPoint = footing
        body.position = feet
        body.contents = isChick ? Artwork.penguinChick() : Artwork.penguin(variant: variant)

        let flipperPicture = isChick ? Artwork.penguinChickFlipper() : Artwork.penguinFlipper()
        flippers = zip(Artwork.penguinShoulders, Self.restAngles).map { shoulder, angle in
            let flipper = CALayer()
            flipper.bounds = CGRect(origin: .zero, size: Artwork.penguinFlipperSize)
            // It hangs from the shoulder, which is at the top of its picture.
            flipper.anchorPoint = CGPoint(x: 0.5, y: 20.5 / Artwork.penguinFlipperSize.height)
            flipper.position = shoulder
            flipper.contents = flipperPicture
            flipper.setAffineTransform(CGAffineTransform(rotationAngle: angle))
            return flipper
        }

        // The snow on its head is part of the body, so that it rises and falls as it breathes.
        let seat = isChick ? Artwork.penguinChickHeadTop : Artwork.penguinHeadTops[abs(variant) % Artwork.penguinVariants]
        cap = SnowCapLayer.make(width: seat.width)
        cap.position = CGPoint(x: seat.x, y: seat.y)
        body.addSublayer(cap)

        eyelids.actions = CALayer.noImplicitAnimations
        eyelids.contents = Artwork.penguinEyelids(chick: isChick)
        eyelids.frame = body.bounds
        eyelids.opacity = 0
        body.addSublayer(eyelids)

        snore.actions = CALayer.noImplicitAnimations
        snore.contents = Artwork.snoreMark()
        snore.bounds = CGRect(origin: .zero, size: Artwork.snoreSize)
        snore.opacity = 0

        sizer.actions = CALayer.noImplicitAnimations
        if isChick {
            sizer.setAffineTransform(CGAffineTransform(scaleX: PenguinColony.chickScale, y: PenguinColony.chickScale))
        }
        carrier.addSublayer(slider)
        slider.addSublayer(sizer)
        sizer.addSublayer(facer)
        // Outside the layer that turns it round, so the letter reads the right way whichever way it faces.
        sizer.addSublayer(snore)
        facer.addSublayer(shadow)
        facer.addSublayer(tilt)
        tilt.addSublayer(body)
        flippers.forEach(tilt.addSublayer)

        // It breathes, all the time.
        let breath = CABasicAnimation(keyPath: "transform.scale.y")
        breath.fromValue = 1
        breath.toValue = 1.028
        breath.duration = 1.5 + Double(abs(variant) % 3) * 0.17
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        body.add(breath, forKey: "breath")
    }

    // MARK: - Facing

    /// Turns it to face right (1) or left (-1).
    func setFacing(_ facing: CGFloat, animated: Bool) {
        let scale: CGFloat = facing < 0 ? -1 : 1
        if animated {
            Self.animate(facer, "transform.scale.x", to: scale, duration: 0.16)
        } else {
            CALayer.withoutAnimation { facer.setValue(scale, forKeyPath: "transform.scale.x") }
        }
    }

    // MARK: - Along its edge

    /// Takes it `distance` points along its edge in `duration` seconds.
    /// - Parameter startSlope: How fast it sets off next to its average speed: 1 for a steady
    ///   walk, 2 for a slide that slows to a stop.
    func travel(by distance: CGFloat, over duration: CFTimeInterval, startSlope: CGFloat = 1) {
        let animation = CABasicAnimation(keyPath: "position.x")
        animation.fromValue = 0
        animation.toValue = distance
        animation.duration = duration
        animation.timingFunction = Self.quadratic(startSlope: startSlope)
        // It stays where the walk took it until `stopTravel` says the walk is over.
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        // The layer itself starts where the walk starts, and `noteTravel` moves it along.
        CALayer.withoutAnimation { slider.position.x = 0 }
        slider.add(animation, forKey: "travel")
    }

    /// Says how far the walk or slide has taken it by now. It makes no difference to what is
    /// drawn, which is the animation's doing. It is where a click finds the penguin: macOS goes
    /// by where a layer is set to be, not by where an animation is showing it.
    func noteTravel(_ gone: CGFloat) {
        guard abs(slider.position.x - gone) > 0.5 else { return }
        CALayer.withoutAnimation { slider.position.x = gone }
    }

    /// Where its feet are set to be in its window, whatever an animation is showing.
    var setFeet: CGPoint {
        CGPoint(x: carrier.position.x + slider.position.x, y: carrier.position.y)
    }

    /// Ends a walk or a slide. Where it had got to is the caller's to keep.
    func stopTravel() {
        slider.removeAnimation(forKey: "travel")
        CALayer.withoutAnimation { slider.position.x = 0 }
    }

    /// Rocks from foot to foot for as long as a walk lasts, flippers held out for balance.
    func startWaddle(for duration: CFTimeInterval) {
        let sway = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        sway.values = [0, 0.115, 0, -0.115, 0]
        sway.keyTimes = [0, 0.25, 0.5, 0.75, 1]
        sway.calculationMode = .cubic
        sway.duration = 0.46
        sway.repeatDuration = max(duration, 0.46)
        tilt.add(sway, forKey: "waddle")
        pose(flippers: Self.walkAngles)
    }

    func stopWaddle() {
        tilt.removeAnimation(forKey: "waddle")
        pose(flippers: Self.restAngles)
    }

    // MARK: - Flippers

    /// Flaps its flippers for `seconds`, then lets them hang.
    /// - Parameter delay: Seconds from now until it starts.
    func flap(for seconds: CFTimeInterval, after delay: CFTimeInterval = 0) {
        let beats = max(2, Int((seconds / 0.2).rounded()))
        for (index, flipper) in flippers.enumerated() {
            let wide = Self.wideAngles[index]
            var values: [CGFloat] = [Self.restAngles[index]]
            for _ in 0..<beats {
                values.append(wide)
                values.append(wide * 0.3)
            }
            values.append(Self.restAngles[index])
            let animation = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            animation.values = values
            animation.calculationMode = .cubic
            animation.duration = seconds
            if delay > 0 { animation.beginTime = flipper.convertTime(CACurrentMediaTime(), from: nil) + delay }
            flipper.add(animation, forKey: "flap")
        }
    }

    /// Flaps for as long as it is in the air, or in the hand.
    func startFlapping() {
        for (index, flipper) in flippers.enumerated() {
            let wide = Self.wideAngles[index]
            let animation = CABasicAnimation(keyPath: "transform.rotation.z")
            animation.fromValue = wide * 0.35
            animation.toValue = wide
            animation.duration = 0.11
            animation.autoreverses = true
            animation.repeatCount = .infinity
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            flipper.add(animation, forKey: "flap")
        }
    }

    func stopFlapping() {
        flippers.forEach { $0.removeAnimation(forKey: "flap") }
    }

    private func pose(flippers angles: [CGFloat]) {
        for (flipper, angle) in zip(flippers, angles) {
            Self.animate(flipper, "transform.rotation.z", to: angle, duration: 0.15)
        }
    }

    // MARK: - Up and down

    /// A little jump on the spot.
    func hop(height: CGFloat = 11) {
        let jump = CAKeyframeAnimation(keyPath: "position.y")
        jump.values = [0, height, 0]
        jump.keyTimes = [0, 0.45, 1]
        jump.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeIn)]
        jump.duration = 0.34
        jump.isAdditive = true
        tilt.add(jump, forKey: "hop")
    }

    /// The squash and spring back of a landing on its feet.
    func squash(hard: Bool) {
        let depth: CGFloat = hard ? 0.2 : 0.1
        let down = CAKeyframeAnimation(keyPath: "transform.scale.y")
        down.values = [1, 1 - depth, 1 + depth * 0.45, 1 - depth * 0.2, 1]
        let out = CAKeyframeAnimation(keyPath: "transform.scale.x")
        out.values = [1, 1 + depth * 0.7, 1 - depth * 0.25, 1 + depth * 0.1, 1]
        let bounce = CAAnimationGroup()
        bounce.animations = [down, out]
        bounce.duration = hard ? 0.5 : 0.36
        bounce.timingFunction = CAMediaTimingFunction(name: .easeOut)
        tilt.add(bounce, forKey: "land")
    }

    /// The bump of landing flat on its belly.
    func thump() {
        let bump = CAKeyframeAnimation(keyPath: "position.y")
        bump.values = [0, 5, 0, 1.5, 0]
        bump.duration = 0.32
        bump.isAdditive = true
        tilt.add(bump, forKey: "hop")
    }

    /// Whether it is off the ground: in the air there is no shadow under it.
    func setAirborne(_ airborne: Bool) {
        Self.animate(shadow, "opacity", to: airborne ? 0 : 1, duration: 0.12)
    }

    // MARK: - On its belly

    /// Goes down onto its belly, head first.
    func lieDown() {
        tilt.removeAnimation(forKey: "waddle")
        tilt.removeAnimation(forKey: "land")
        tilt.removeAnimation(forKey: "shiver")
        Self.animate(tilt, "transform.rotation.z", to: Self.flatAngle, duration: 0.2, timing: .easeIn)
        Self.animate(tilt, "position.x", to: Self.flatShift.x, duration: 0.2, timing: .easeIn)
        Self.animate(tilt, "position.y", to: Self.flatShift.y, duration: 0.2, timing: .easeIn)
        Self.animate(shadow, "transform.scale.x", to: 1.7, duration: 0.2)
        pose(flippers: Self.flatAngles)
    }

    /// Gets back onto its feet, with a wobble.
    func standUp() {
        let from = (tilt.presentation() ?? tilt).value(forKeyPath: "transform.rotation.z") as? CGFloat ?? Self.flatAngle
        let rise = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        rise.values = [from, 0.17, -0.08, 0]
        rise.keyTimes = [0, 0.55, 0.8, 1]
        rise.calculationMode = .cubic
        rise.duration = 0.5
        CALayer.withoutAnimation { tilt.setValue(0, forKeyPath: "transform.rotation.z") }
        tilt.add(rise, forKey: "transform.rotation.z")
        Self.animate(tilt, "position.x", to: 0, duration: 0.3)
        Self.animate(tilt, "position.y", to: 0, duration: 0.3)
        Self.animate(shadow, "transform.scale.x", to: 1, duration: 0.3)
        pose(flippers: Self.restAngles)
    }

    // MARK: - On the ice

    /// Glides: leaning into it, with its flippers held out behind for balance.
    func startSkating() {
        tilt.removeAnimation(forKey: "waddle")
        Self.animate(tilt, "transform.rotation.z", to: -0.19, duration: 0.25, timing: .easeOut)
        pose(flippers: [-0.95, 0.62])
    }

    /// Straightens up again at the end of a glide.
    func stopSkating() {
        Self.animate(tilt, "transform.rotation.z", to: 0, duration: 0.3)
        pose(flippers: Self.restAngles)
    }

    // MARK: - In the hand

    /// Wriggles while it is held.
    func startStruggling() {
        let wriggle = CABasicAnimation(keyPath: "transform.rotation.z")
        wriggle.fromValue = -0.15
        wriggle.toValue = 0.15
        wriggle.duration = 0.17
        wriggle.autoreverses = true
        wriggle.repeatCount = .infinity
        wriggle.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        tilt.add(wriggle, forKey: "struggle")
        startFlapping()
    }

    func stopStruggling() {
        tilt.removeAnimation(forKey: "struggle")
        stopFlapping()
    }

    /// Stops everything it was in the middle of and stands it upright, at once.
    func straighten() {
        carrier.removeAnimation(forKey: "fall")
        slider.removeAllAnimations()
        tilt.removeAllAnimations()
        shadow.removeAllAnimations()
        flippers.forEach { $0.removeAllAnimations() }
        snore.removeAllAnimations()
        eyelids.removeAllAnimations()
        CALayer.withoutAnimation {
            slider.position = .zero
            eyelids.opacity = 0
            tilt.setValue(1, forKeyPath: "transform.scale.y")
            tilt.setValue(0, forKeyPath: "transform.rotation.z")
            tilt.position = .zero
            shadow.setValue(1, forKeyPath: "transform.scale.x")
            for (flipper, angle) in zip(flippers, Self.restAngles) {
                flipper.setValue(angle, forKeyPath: "transform.rotation.z")
            }
        }
    }

    // MARK: - Through the air

    /// Plays a fall: steadily sideways, and up and down as gravity has it.
    /// - Parameter origin: The corner of the window it is drawn in, in the coordinates the fall is in.
    func fall(_ flight: PenguinFall, in origin: CGPoint) {
        let start = CGPoint(x: flight.start.x - origin.x, y: flight.start.y - origin.y)
        let end = CGPoint(x: flight.landing.x - origin.x, y: flight.landing.y - origin.y)
        let duration = CFTimeInterval(flight.duration)

        let across = CABasicAnimation(keyPath: "position.x")
        across.fromValue = start.x
        across.toValue = end.x
        across.timingFunction = CAMediaTimingFunction(name: .linear)

        let down = CAKeyframeAnimation(keyPath: "position.y")
        let rise = flight.riseTime
        if rise > 0.001, rise < flight.duration - 0.001 {
            // Up, slowing to a stop, then down from rest.
            down.values = [start.y, flight.top.y - origin.y, end.y]
            down.keyTimes = [0, NSNumber(value: Double(rise / flight.duration)), 1]
            down.timingFunctions = [Self.quadratic(startSlope: 2), Self.quadratic(startSlope: 0)]
        } else {
            // Down all the way, perhaps thrown downward to begin with.
            let distance = start.y - end.y
            let slope = distance > 0.001 ? max(-flight.velocity.dy, 0) * flight.duration / distance : 1
            down.values = [start.y, end.y]
            down.timingFunctions = [Self.quadratic(startSlope: min(max(slope, 0), 2))]
        }

        let group = CAAnimationGroup()
        group.animations = [across, down]
        group.duration = duration
        across.duration = duration
        down.duration = duration
        CALayer.withoutAnimation { carrier.position = end }
        carrier.add(group, forKey: "fall")
    }

    func stopFalling() {
        carrier.removeAnimation(forKey: "fall")
    }

    /// It pops into being.
    func appear() {
        let pop = CAKeyframeAnimation(keyPath: "transform.scale")
        pop.values = [0.2, 1.12, 1]
        pop.keyTimes = [0, 0.7, 1]
        pop.duration = 0.22
        facer.add(pop, forKey: "appear")
    }

    // MARK: - Away, and back again

    /// A hop, and it is gone: off to wherever penguins go when it is not cold enough for them.
    /// - Parameter delay: Seconds from now until it goes. Until then it carries on as it was.
    func leave(after delay: CFTimeInterval) {
        let jump = CAKeyframeAnimation(keyPath: "transform.translation.y")
        jump.values = [0, 16, 22]
        jump.keyTimes = [0, 0.6, 1]
        let shrink = CAKeyframeAnimation(keyPath: "transform.scale")
        shrink.values = [1, 1.06, 0.1]
        shrink.keyTimes = [0, 0.5, 1]
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 1, 0]
        fade.keyTimes = [0, 0.6, 1]
        let going = CAAnimationGroup()
        going.animations = [jump, shrink, fade]
        going.duration = 0.4
        going.beginTime = slider.convertTime(CACurrentMediaTime(), from: nil) + delay
        // Once gone it stays gone, until it is taken away or called back.
        going.fillMode = .forwards
        going.isRemovedOnCompletion = false
        slider.add(going, forKey: "leave")
        flap(for: 0.5, after: max(delay - 0.25, 0))
    }

    /// Called back before it had gone, or after: it is there again.
    func cancelLeaving() {
        slider.removeAnimation(forKey: "leave")
    }

    /// It is back: nowhere to be seen until its moment comes, and then it pops into being.
    /// - Parameter delay: Seconds from now until it shows.
    func comeBack(after delay: CFTimeInterval) {
        let pop = CAKeyframeAnimation(keyPath: "transform.scale")
        pop.values = [0.2, 1.12, 1]
        pop.keyTimes = [0, 0.7, 1]
        let show = CAKeyframeAnimation(keyPath: "opacity")
        show.values = [0, 1, 1]
        show.keyTimes = [0, 0.3, 1]
        let coming = CAAnimationGroup()
        coming.animations = [pop, show]
        coming.duration = 0.24
        coming.beginTime = slider.convertTime(CACurrentMediaTime(), from: nil) + delay
        // Until it begins, it shows as the animation starts: not at all.
        coming.fillMode = .backwards
        slider.add(coming, forKey: "comeBack")
    }

    // MARK: - Indoors

    /// In at the door of the igloo: smaller as it goes, and then not to be seen.
    func goIndoors() {
        stopTravel()
        stopWaddle()
        slider.removeAnimation(forKey: "outdoors")
        let shrink = CAKeyframeAnimation(keyPath: "transform.scale")
        shrink.values = [1, 0.7]
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 1, 0]
        fade.keyTimes = [0, 0.4, 1]
        let going = CAAnimationGroup()
        going.animations = [shrink, fade]
        going.duration = 0.45
        // Once in it stays out of sight, until it comes out again.
        going.fillMode = .forwards
        going.isRemovedOnCompletion = false
        slider.add(going, forKey: "indoors")
    }

    /// Out at the door again.
    func comeOutdoors() {
        slider.removeAnimation(forKey: "indoors")
        let grow = CAKeyframeAnimation(keyPath: "transform.scale")
        grow.values = [0.7, 1.05, 1]
        grow.keyTimes = [0, 0.7, 1]
        let show = CAKeyframeAnimation(keyPath: "opacity")
        show.values = [0, 1, 1]
        show.keyTimes = [0, 0.4, 1]
        let coming = CAAnimationGroup()
        coming.animations = [grow, show]
        coming.duration = 0.32
        slider.add(coming, forKey: "outdoors")
    }

    // MARK: - Asleep, and cold

    /// Settles down to sleep where it stands: eyes shut, head nodding, and the letter of sleep
    /// rising from it over and over.
    /// - Parameter facing: Which way it faces, 1 right or -1 left: the letters rise on that side.
    func sleep(facing: CGFloat) {
        let side: CGFloat = facing < 0 ? -1 : 1
        Self.animate(eyelids, "opacity", to: 1, duration: 0.3)
        Self.animate(tilt, "transform.scale.y", to: 0.93, duration: 0.7)
        Self.animate(tilt, "transform.rotation.z", to: -0.07, duration: 0.7)

        let from = CGPoint(x: side * 13, y: 52)
        CALayer.withoutAnimation { snore.position = from }
        let rise = CABasicAnimation(keyPath: "position")
        rise.fromValue = NSValue(point: from)
        rise.toValue = NSValue(point: CGPoint(x: from.x + side * 9, y: from.y + 24))
        let show = CAKeyframeAnimation(keyPath: "opacity")
        show.values = [0, 0.95, 0.95, 0]
        show.keyTimes = [0, 0.2, 0.7, 1]
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.5
        grow.toValue = 1.1
        let breath = CAAnimationGroup()
        breath.animations = [rise, show, grow]
        breath.duration = 2.6
        breath.repeatCount = .infinity
        breath.beginTime = snore.convertTime(CACurrentMediaTime(), from: nil) + 0.8
        snore.add(breath, forKey: "snore")
    }

    /// Awake again: eyes open, head up.
    func wakeUp() {
        snore.removeAnimation(forKey: "snore")
        Self.animate(eyelids, "opacity", to: 0, duration: 0.12)
        Self.animate(tilt, "transform.scale.y", to: 1, duration: 0.25)
        Self.animate(tilt, "transform.rotation.z", to: 0, duration: 0.25)
    }

    /// Shivers for as long as it stands in the cold wind of a blizzard.
    func setShivering(_ shivering: Bool) {
        guard shivering else {
            tilt.removeAnimation(forKey: "shiver")
            return
        }
        guard tilt.animation(forKey: "shiver") == nil else { return }
        let shake = CABasicAnimation(keyPath: "transform.translation.x")
        shake.fromValue = -0.7
        shake.toValue = 0.7
        shake.duration = 0.07
        shake.autoreverses = true
        shake.repeatCount = .infinity
        // On top of however it is standing.
        shake.isAdditive = true
        tilt.add(shake, forKey: "shiver")
    }

    // MARK: - Snow on its head

    /// Draws the snow on its head as much as there is, and leaves the system to draw it gathering.
    func showCap(_ snow: Ramp, at now: CFTimeInterval) {
        SnowCapLayer.show(cap, snow, at: now)
    }

    /// The snow comes off its head in a lump, which falls where the penguin was and not along with it.
    /// - Parameter share: How much of a full cap there was.
    func shedCap(_ share: CGFloat) {
        guard let board = carrier.superlayer else { return }
        SnowCapLayer.shed(share, of: cap, into: board, at: board.convert(cap.position, from: body), drop: 26)
    }

    /// Shakes itself from side to side, the way it gets the snow off.
    func shake() {
        let wiggle = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        wiggle.values = [0, -0.17, 0.17, -0.14, 0.14, -0.08, 0]
        wiggle.duration = 0.55
        // On top of however it is standing.
        wiggle.isAdditive = true
        tilt.add(wiggle, forKey: "shake")
    }

    // MARK: - Helpers

    /// Something that speeds up or slows down steadily, as a timing curve: exact, not a likeness.
    /// - Parameter startSlope: Its speed at the start next to its average speed: 0 from rest,
    ///   1 steady, 2 slowing to a stop.
    static func quadratic(startSlope: CGFloat) -> CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: 1.0 / 3, Float(startSlope / 3), 2.0 / 3, Float((1 + startSlope) / 3))
    }

    /// Changes one number of a layer over a moment, from wherever it is showing now.
    private static func animate(
        _ layer: CALayer, _ keyPath: String, to value: CGFloat,
        duration: CFTimeInterval, timing: CAMediaTimingFunctionName = .easeInEaseOut
    ) {
        let from = (layer.presentation() ?? layer).value(forKeyPath: keyPath)
        CALayer.withoutAnimation { layer.setValue(value, forKeyPath: keyPath) }
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = from
        animation.toValue = value
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: timing)
        layer.add(animation, forKey: keyPath)
    }

    /// Developer aid: a picture of it as it stands, not counting anything it is in the middle of.
    func debugPicture(scale: CGFloat = 4) -> CGImage? {
        let size = CGSize(width: 130, height: 90)
        guard let context = CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.scaleBy(x: scale, y: scale)
        // A dark ground, so the pale outline shows.
        context.setFillColor(CGColor(red: 0.16, green: 0.22, blue: 0.32, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        context.translateBy(x: size.width / 2, y: 12)
        // As it looks at this moment, part of the way through whatever change it is making.
        LayerPainter.draw(sizer, in: context)
        return context.makeImage()
    }
}
