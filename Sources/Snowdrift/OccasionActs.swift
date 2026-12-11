import AppKit
import QuartzCore
import SnowCore

// What the screen puts on for an occasion: fireworks, a string of lanterns, balloons.
// `OccasionCalendar` says which, and when.

/// Slow, looping movement is drawn at this rate: nothing here needs more.
private let slowFrames = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)

/// Fireworks: a rocket climbs, bursts, and the sparks fall away.
///
/// Each firework is handed to the system whole, as a set of animations, when it is let off.
/// After that the app does nothing about it but take its layers away when it has burned out.
@MainActor
final class FireworksAct: SideAct {
    private enum Style: CaseIterable {
        /// A round ball of one colour.
        case peony
        /// A thin ring.
        case ring
        /// Gold, slow, and falling a long way.
        case willow
        /// One colour inside another.
        case double
    }

    private unowned let show: Sideshow
    private var pace: OccasionProgramme.Pace?
    /// When the next one goes up of its own accord.
    private var next: CFTimeInterval?
    /// Those asked for by hand, by when each is to go up.
    private var queued: [CFTimeInterval] = []
    /// Those in the air, and when each has burned out.
    private var burning: [(layer: CALayer, goes: CFTimeInterval)] = []
    /// Bursts that have yet to be heard.
    private var bangs: [CFTimeInterval] = []
    private var sparks: [Artwork.FireworkHue: CGImage] = [:]
    private var flashes: [Artwork.FireworkHue: CGImage] = [:]
    private(set) var letOff = 0

    init(show: Sideshow) {
        self.show = show
    }

    var updatesPerSecond: Int { pace != nil || !queued.isEmpty || !burning.isEmpty || !bangs.isEmpty ? 4 : 0 }
    var debugSummary: String {
        pace == nil && burning.isEmpty && queued.isEmpty ? "" : "fireworks=\(burning.count) let-off=\(letOff)"
    }

    /// How thick and fast they are to come by themselves. Nil for none.
    func setPace(_ newPace: OccasionProgramme.Pace?) {
        guard newPace != pace else { return }
        // A change of pace is felt at once, not after the old, longer wait.
        if let newPace, let old = pace, newPace > old { next = nil }
        pace = newPace
        if newPace == nil { next = nil }
    }

    /// Lets off several, one after another, starting now.
    func volley(_ count: Int) {
        let now = show.now
        var at = now
        for _ in 0..<count {
            queued.append(at)
            at += .random(in: 0.35...1.1)
        }
    }

    func advance(at now: CFTimeInterval) {
        if let first = burning.first, first.goes <= now {
            CALayer.withoutAnimation {
                for item in burning where item.goes <= now { item.layer.removeFromSuperlayer() }
            }
            burning.removeAll { $0.goes <= now }
        }
        for _ in bangs.filter({ $0 <= now }) { show.cue(.firework) }
        bangs.removeAll { $0 <= now }

        // Left out for anyone who has asked macOS to reduce motion.
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            queued.removeAll()
            next = nil
            return
        }
        for _ in queued.filter({ $0 <= now }) { launch(at: now) }
        queued.removeAll { $0 <= now }
        guard let pace else { return }
        guard let due = next else {
            // The first goes up soon after it has got dark, whatever the pace.
            next = now + .random(in: 1.5...4)
            return
        }
        if now >= due {
            launch(at: now)
            next = now + .random(in: pace.pause)
        }
    }

    func clear() {
        CALayer.withoutAnimation {
            for item in burning { item.layer.removeFromSuperlayer() }
        }
        burning.removeAll()
        queued.removeAll()
        bangs.removeAll()
        next = nil
    }

    private func spark(_ hue: Artwork.FireworkHue) -> CGImage? {
        if let made = sparks[hue] { return made }
        let made = Artwork.fireworkSpark(hue)
        sparks[hue] = made
        return made
    }

    private func flash(_ hue: Artwork.FireworkHue) -> CGImage? {
        if let made = flashes[hue] { return made }
        let made = Artwork.fireworkFlash(hue)
        flashes[hue] = made
        return made
    }

    /// One spark: a picture that flies along a path, head first, and fades.
    private func addSpark(
        to parent: CALayer, image: CGImage?, along path: CGPath, from begin: CFTimeInterval, lasting duration: CFTimeInterval,
        length: CGFloat, timing: CAMediaTimingFunction, fadeFrom: Double
    ) {
        let layer = CALayer()
        layer.actions = CALayer.noImplicitAnimations
        layer.contents = image
        layer.bounds = CGRect(x: 0, y: 0, width: length, height: Artwork.fireworkSparkHeight)
        // The head is what follows the path, the tail trailing behind.
        layer.anchorPoint = CGPoint(x: 0.9, y: 0.5)
        layer.opacity = 0
        let flight = CAKeyframeAnimation(keyPath: "position")
        flight.path = path
        flight.calculationMode = .paced
        flight.rotationMode = .rotateAuto
        flight.timingFunction = timing
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 1, 0]
        fade.keyTimes = [0, NSNumber(value: fadeFrom), 1]
        let group = CAAnimationGroup()
        group.animations = [flight, fade]
        group.beginTime = begin
        group.duration = duration
        layer.add(group, forKey: "flight")
        parent.addSublayer(layer)
    }

    private func launch(at now: CFTimeInterval) {
        let size = show.size
        guard size.width > 200, size.height > 200 else { return }
        letOff += 1
        let reachScale = min(size.width, size.height) / 956
        let style = Style.allCases.randomElement() ?? .peony
        let hue: Artwork.FireworkHue = style == .willow ? .gold : (Artwork.FireworkHue.allCases.randomElement() ?? .gold)
        let from = CGPoint(x: size.width * .random(in: 0.1...0.9), y: -6)
        let ceiling = size.height - show.topInset - 110 * reachScale
        let heart = CGPoint(
            x: min(max(from.x + .random(in: -70...70), 80), size.width - 80),
            y: min(size.height * .random(in: 0.56...0.86), ceiling)
        )
        let climb = CFTimeInterval.random(in: 0.8...1.2)

        let firework = CALayer()
        firework.actions = CALayer.noImplicitAnimations
        firework.frame = CGRect(origin: .zero, size: size)
        CALayer.withoutAnimation {
            // Behind whatever else is out: they are far off in the sky.
            show.layer.insertSublayer(firework, at: 0)
        }

        // The rocket: a pale spark that climbs, slowing, on a line that leans a little.
        let way = CGMutablePath()
        way.move(to: from)
        way.addQuadCurve(to: heart, control: CGPoint(x: from.x + (heart.x - from.x) * 0.2, y: heart.y * 0.6))
        addSpark(
            to: firework, image: spark(.white), along: way, from: now, lasting: climb, length: 30,
            timing: CAMediaTimingFunction(controlPoints: 0.2, 0.6, 0.4, 1), fadeFrom: 0.85
        )

        // The flash at its heart.
        let burstAt = now + climb
        let glow = CALayer()
        glow.actions = CALayer.noImplicitAnimations
        glow.contents = flash(hue)
        let reach = CGFloat.random(in: 90...160) * reachScale
        glow.bounds = CGRect(x: 0, y: 0, width: reach * 1.5, height: reach * 1.5)
        glow.position = heart
        glow.opacity = 0
        let swell = CABasicAnimation(keyPath: "transform.scale")
        swell.fromValue = 0.2
        swell.toValue = 1
        let dim = CAKeyframeAnimation(keyPath: "opacity")
        dim.values = [0.85, 0.5, 0]
        dim.keyTimes = [0, 0.3, 1]
        let flare = CAAnimationGroup()
        flare.animations = [swell, dim]
        flare.beginTime = burstAt
        flare.duration = 0.5
        glow.add(flare, forKey: "flare")
        firework.addSublayer(glow)

        // The sparks.
        let lasting: CFTimeInterval = style == .willow ? .random(in: 2.2...2.8) : .random(in: 1.3...1.8)
        let slowing = CAMediaTimingFunction(controlPoints: 0.08, 0.62, 0.25, 1)
        func ring(_ count: Int, hue: Artwork.FireworkHue, reach: CGFloat, spread: ClosedRange<CGFloat>, droop: CGFloat, length: CGFloat) {
            let turn = CGFloat.random(in: 0...(2 * .pi))
            for index in 0..<count {
                let angle = turn + 2 * .pi * (CGFloat(index) + .random(in: -0.25...0.25)) / CGFloat(count)
                let far = reach * .random(in: spread)
                let out = CGVector(dx: cos(angle) * far, dy: sin(angle) * far)
                let path = CGMutablePath()
                path.move(to: heart)
                // Straight out at first, and then it falls.
                path.addQuadCurve(
                    to: CGPoint(x: heart.x + out.dx, y: heart.y + out.dy - droop * reach),
                    control: CGPoint(x: heart.x + out.dx * 0.8, y: heart.y + out.dy * 0.8 + droop * reach * 0.15)
                )
                addSpark(
                    to: firework, image: spark(hue), along: path, from: burstAt, lasting: lasting * .random(in: 0.85...1),
                    length: length, timing: slowing, fadeFrom: style == .willow ? 0.35 : 0.5
                )
            }
        }
        switch style {
        case .peony:
            ring(34, hue: hue, reach: reach, spread: 0.5...1, droop: 0.26, length: 26)
        case .ring:
            ring(26, hue: hue, reach: reach, spread: 0.96...1, droop: 0.18, length: 22)
        case .willow:
            ring(30, hue: hue, reach: reach * 0.85, spread: 0.5...1, droop: 0.85, length: 36)
        case .double:
            let inner = Artwork.FireworkHue.allCases.filter { $0 != hue }.randomElement() ?? .white
            ring(24, hue: hue, reach: reach, spread: 0.9...1, droop: 0.22, length: 26)
            ring(14, hue: inner, reach: reach * 0.5, spread: 0.8...1, droop: 0.3, length: 18)
        }

        burning.append((firework, burstAt + lasting + 0.3))
        bangs.append(burstAt)
    }
}

/// A string of lanterns along the top of the screen, lit after dark.
@MainActor
final class LanternAct: SideAct {
    private unowned let show: Sideshow
    /// The whole string, which fades when the pointer comes up to it so that it is never in the way.
    private let string = CALayer()
    private let glowPicture = Artwork.lanternGlow()
    private var glows: [CALayer] = []
    private var flames: [CALayer] = []
    private var hangers: [CALayer] = []
    private var builtFor = CGSize.zero
    private var builtWind = 0.0
    private var isLit = false
    private var isFaint = false
    private var isRetiring = false
    private var goes: CFTimeInterval?
    private(set) var isFinished = false
    /// How far the string sags between its hooks, in points.
    private static let sag: CGFloat = 20

    init(show: Sideshow, lit: Bool) {
        self.show = show
        isLit = lit
        string.actions = CALayer.noImplicitAnimations
    }

    var updatesPerSecond: Int { isFinished ? 0 : 4 }
    var debugSummary: String { isFinished ? "" : "lanterns=\(hangers.count)\(isLit ? " lit" : "")\(isFaint ? " faint" : "")" }
    var debugSpot: CGPoint? { nil }

    func setLit(_ lit: Bool) {
        guard lit != isLit else { return }
        isLit = lit
        for layer in glows + flames { fade(layer, to: lit ? 1 : 0, over: 2.5) }
    }

    func advance(at now: CFTimeInterval) {
        if let goes {
            guard now >= goes else { return }
            clear()
            isFinished = true
            return
        }
        if builtFor != show.size || abs(builtWind - show.wind) > 0.15 { build() }
        // It hangs over the tops of windows, where there are things to click: it fades when
        // the pointer comes up to it.
        let band = show.size.height - show.topInset - Self.sag - Artwork.lanternSize.height - 26
        let near = show.nearPointer.map { $0.y > band } ?? false
        if near != isFaint {
            isFaint = near
            fade(string, to: near ? 0.16 : 1, over: 0.25)
        }
    }

    func retire() {
        guard !isRetiring else { return }
        isRetiring = true
        goes = show.now + 1.5
        fade(string, to: 0, over: 1.4)
    }

    func clear() {
        CALayer.withoutAnimation { string.removeFromSuperlayer() }
        string.sublayers = nil
        glows.removeAll()
        flames.removeAll()
        hangers.removeAll()
        builtFor = .zero
    }

    /// Moves a layer's opacity to a new value from wherever it is showing now.
    private func fade(_ layer: CALayer, to value: Float, over seconds: CFTimeInterval) {
        let from = layer.presentation()?.opacity ?? layer.opacity
        CALayer.withoutAnimation { layer.opacity = value }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = from
        animation.toValue = value
        animation.duration = seconds
        layer.add(animation, forKey: "fade")
    }

    /// Hangs one thing from the cord by its top.
    /// - Parameters:
    ///   - glow: Whether it throws light about itself when lit.
    ///   - lit: What it looks like lit, if that is different.
    private func hang(_ image: CGImage?, size: CGSize, at point: CGPoint, glow: Bool, lit: CGImage?) {
        // The wind leans them and swings them wider.
        let lean = CGFloat(show.wind) * 0.16
        let swing = 0.035 + 0.08 * CGFloat(abs(show.wind))
        let hanger = CALayer()
        hanger.actions = CALayer.noImplicitAnimations
        hanger.bounds = CGRect(origin: .zero, size: size)
        // It hangs by its top, and that is what it swings about.
        hanger.anchorPoint = CGPoint(x: 0.5, y: 1)
        hanger.position = point
        if glow {
            let light = CALayer()
            light.actions = CALayer.noImplicitAnimations
            light.contents = glowPicture
            light.bounds = CGRect(x: 0, y: 0, width: 74, height: 74)
            light.position = CGPoint(x: size.width / 2, y: size.height * 0.45)
            light.opacity = isLit ? 1 : 0
            // The candle is never quite steady.
            let flicker = CAKeyframeAnimation(keyPath: "transform.scale")
            flicker.values = [1, 0.9, 1.04, 0.94, 1]
            flicker.duration = .random(in: 2.6...4.2)
            flicker.repeatCount = .infinity
            flicker.timeOffset = .random(in: 0...2)
            flicker.preferredFrameRateRange = slowFrames
            light.add(flicker, forKey: "flicker")
            hanger.addSublayer(light)
            glows.append(light)
        }
        let picture = CALayer()
        picture.actions = CALayer.noImplicitAnimations
        picture.contents = image
        picture.frame = hanger.bounds
        hanger.addSublayer(picture)
        if let lit {
            let flame = CALayer()
            flame.actions = CALayer.noImplicitAnimations
            flame.contents = lit
            flame.frame = hanger.bounds
            flame.opacity = isLit ? 1 : 0
            hanger.addSublayer(flame)
            flames.append(flame)
        }
        let sway = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        sway.values = [lean - swing, lean + swing, lean - swing]
        sway.calculationMode = .cubic
        // A short thing swings quicker than a long one.
        sway.duration = .random(in: 3.4...5.2) * Double(size.height / 40).squareRoot()
        sway.repeatCount = .infinity
        sway.timeOffset = .random(in: 0...4)
        sway.preferredFrameRateRange = slowFrames
        hanger.add(sway, forKey: "sway")
        string.addSublayer(hanger)
        hangers.append(hanger)
    }

    private func build() {
        let size = show.size
        builtFor = size
        builtWind = show.wind
        CALayer.withoutAnimation {
            string.sublayers = nil
            glows.removeAll()
            flames.removeAll()
            hangers.removeAll()
            string.frame = CGRect(origin: .zero, size: size)
            if string.superlayer == nil { show.layer.addSublayer(string) }

            let top = size.height - show.topInset - 3
            let swags = max(3, Int((size.width / 245).rounded()))
            let span = size.width / CGFloat(swags)

            // The cord: it sags between one hook and the next.
            let cord = CAShapeLayer()
            cord.actions = CALayer.noImplicitAnimations
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: top))
            for index in 0..<swags {
                let left = CGFloat(index) * span
                path.addQuadCurve(to: CGPoint(x: left + span, y: top), control: CGPoint(x: left + span / 2, y: top - 2 * Self.sag))
            }
            cord.path = path
            cord.fillColor = nil
            cord.strokeColor = Artwork.color(0.2, 0.16, 0.12, 0.85)
            cord.lineWidth = 1
            string.addSublayer(cord)

            let glasses = Artwork.LanternGlass.allCases
            let first = Int.random(in: 0..<glasses.count)
            for index in 0..<swags {
                let glass = glasses[(first + index) % glasses.count]
                // A lantern at the lowest point of each sag.
                hang(
                    Artwork.lantern(glass, lit: false), size: Artwork.lanternSize,
                    at: CGPoint(x: (CGFloat(index) + 0.5) * span, y: top - Self.sag), glow: true, lit: Artwork.lantern(glass, lit: true)
                )
                // And between them, where the cord is hooked up, a crescent or a star.
                if index > 0 {
                    hang(
                        Artwork.ornament(crescent: index % 2 == 1), size: Artwork.ornamentSize,
                        at: CGPoint(x: CGFloat(index) * span, y: top), glow: false, lit: nil
                    )
                }
            }
            string.opacity = isFaint ? 0.16 : 1
        }
    }
}

/// Balloons that drift up the screen, one after another. One pops if the pointer touches it.
@MainActor
final class BalloonAct: SideAct {
    private struct Balloon {
        let layer: CALayer
        let goes: CFTimeInterval
        let colour: Int
        /// Where along the bottom of the screen it came up.
        let from: CGFloat
    }

    private unowned let show: Sideshow
    private var balloons: [Balloon] = []
    /// Scraps of a popped balloon, and when they have fallen.
    private var scraps: [(layer: CALayer, goes: CFTimeInterval)] = []
    private var next: CFTimeInterval?
    private var isRetiring = false
    private(set) var released = 0
    private(set) var popped = 0
    private static let limit = 10

    init(show: Sideshow) {
        self.show = show
    }

    var isFinished: Bool { isRetiring && balloons.isEmpty && scraps.isEmpty }
    var updatesPerSecond: Int { isFinished ? 0 : (balloons.isEmpty && scraps.isEmpty ? 1 : 8) }
    var debugSummary: String { isFinished ? "" : "balloons=\(balloons.count) released=\(released) popped=\(popped)" }

    /// The middle of the first balloon that is on the screen, for a trial to point at.
    var debugSpot: CGPoint? {
        balloons.lazy.compactMap { self.heart(of: $0) }.first { $0.y > 40 && $0.y < self.show.size.height - 40 }
    }

    func advance(at now: CFTimeInterval) {
        sweep(at: now)
        // The pointer bursts one it touches.
        if let pointer = show.pointer {
            for balloon in balloons {
                guard let heart = heart(of: balloon) else { continue }
                let dx = (pointer.x - heart.x) / 14
                let dy = (pointer.y - heart.y) / 18
                if dx * dx + dy * dy < 1 {
                    pop(balloon, at: heart, now: now)
                    break
                }
            }
        }
        guard !isRetiring else { return }
        guard let due = next else {
            next = now + .random(in: 0.5...2.5)
            return
        }
        if now >= due {
            if balloons.count < Self.limit, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                release(at: now)
                // Now and then two go up together.
                if Int.random(in: 0..<3) == 0, let first = balloons.last {
                    release(at: now, beside: first.from)
                }
            }
            next = now + .random(in: 3...7)
        }
    }

    func retire() {
        // Those in the air go on up; no more follow.
        isRetiring = true
    }

    func clear() {
        CALayer.withoutAnimation {
            for balloon in balloons { balloon.layer.removeFromSuperlayer() }
            for scrap in scraps { scrap.layer.removeFromSuperlayer() }
        }
        balloons.removeAll()
        scraps.removeAll()
        next = nil
    }

    func debugTrigger(_ name: String) -> Bool {
        guard name == "balloon" else { return false }
        release(at: show.now)
        return true
    }

    /// Where the middle of a balloon is at this instant, the string apart.
    private func heart(of balloon: Balloon) -> CGPoint? {
        guard let shown = balloon.layer.presentation() else { return nil }
        // Its layer is placed by where the balloon itself is, so that is its position.
        return shown.position
    }

    private func sweep(at now: CFTimeInterval) {
        if balloons.contains(where: { $0.goes <= now }) {
            CALayer.withoutAnimation {
                for balloon in balloons where balloon.goes <= now { balloon.layer.removeFromSuperlayer() }
            }
            balloons.removeAll { $0.goes <= now }
        }
        if scraps.contains(where: { $0.goes <= now }) {
            CALayer.withoutAnimation {
                for scrap in scraps where scrap.goes <= now { scrap.layer.removeFromSuperlayer() }
            }
            scraps.removeAll { $0.goes <= now }
        }
    }

    /// - Parameter neighbour: Where another came up that this one is to keep company with.
    private func release(at now: CFTimeInterval, beside neighbour: CGFloat? = nil) {
        let size = show.size
        guard size.width > 200 else { return }
        released += 1
        let colour = Int.random(in: 0..<Artwork.balloonColours.count)
        let picture = Artwork.balloonSize
        let heart = Artwork.balloonHeart
        let layer = CALayer()
        layer.actions = CALayer.noImplicitAnimations
        layer.contents = Artwork.balloon(colour)
        layer.bounds = CGRect(origin: .zero, size: picture)
        // Placed, and turned, by the middle of the balloon itself; the string hangs below.
        layer.anchorPoint = CGPoint(x: heart.x / picture.width, y: heart.y / picture.height)
        let scale = CGFloat.random(in: 1...1.35)

        // Up the screen in a lazy S, carried along by the wind.
        let from = CGPoint(
            x: neighbour.map { $0 + .random(in: 26...44) * (Bool.random() ? 1 : -1) } ?? size.width * .random(in: 0.06...0.94),
            y: neighbour == nil ? -40 : -40 - .random(in: 10...40)
        )
        let drift = CGFloat(show.wind) * 300 + .random(in: -70...70)
        let to = CGPoint(x: from.x + drift, y: size.height + picture.height)
        let wander = CGFloat.random(in: 40...100) * (Bool.random() ? 1 : -1)
        let path = CGMutablePath()
        path.move(to: from)
        path.addCurve(
            to: to,
            control1: CGPoint(x: from.x + drift * 0.33 + wander, y: size.height * 0.33),
            control2: CGPoint(x: from.x + drift * 0.66 - wander, y: size.height * 0.66)
        )
        let lasting = CFTimeInterval.random(in: 15...22)
        layer.position = to
        let rise = CAKeyframeAnimation(keyPath: "position")
        rise.path = path
        rise.calculationMode = .paced
        rise.beginTime = now
        rise.duration = lasting
        rise.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)
        layer.add(rise, forKey: "rise")
        let lean = CGFloat(show.wind) * -0.2
        let sway = CAKeyframeAnimation(keyPath: "transform")
        sway.values = [lean - 0.09, lean + 0.09, lean - 0.09].map {
            NSValue(caTransform3D: CATransform3DScale(CATransform3DMakeRotation($0, 0, 0, 1), scale, scale, 1))
        }
        sway.calculationMode = .cubic
        sway.duration = .random(in: 2.6...3.8)
        sway.repeatCount = .infinity
        sway.timeOffset = .random(in: 0...3)
        sway.preferredFrameRateRange = slowFrames
        layer.add(sway, forKey: "sway")
        CALayer.withoutAnimation { show.layer.addSublayer(layer) }
        balloons.append(Balloon(layer: layer, goes: now + lasting, colour: colour, from: from.x))
    }

    private func pop(_ balloon: Balloon, at heart: CGPoint, now: CFTimeInterval) {
        popped += 1
        show.cue(.pop)
        CALayer.withoutAnimation { balloon.layer.removeFromSuperlayer() }
        balloons.removeAll { $0.layer === balloon.layer }
        let (red, green, blue) = Artwork.balloonColours[balloon.colour]
        CALayer.withoutAnimation {
            for index in 0..<10 {
                let scrap = CALayer()
                scrap.actions = CALayer.noImplicitAnimations
                scrap.backgroundColor = Artwork.color(red, green, blue)
                scrap.bounds = CGRect(x: 0, y: 0, width: .random(in: 2.5...4.5), height: .random(in: 2...3.5))
                scrap.position = heart
                scrap.opacity = 0
                let angle = 2 * CGFloat.pi * (CGFloat(index) + .random(in: -0.3...0.3)) / 10
                let reach = CGFloat.random(in: 18...46)
                let path = CGMutablePath()
                path.move(to: heart)
                // Thrown outwards, and then they flutter down.
                path.addQuadCurve(
                    to: CGPoint(x: heart.x + cos(angle) * reach * 1.3, y: heart.y + sin(angle) * reach - 70),
                    control: CGPoint(x: heart.x + cos(angle) * reach, y: heart.y + sin(angle) * reach + 14)
                )
                let fall = CAKeyframeAnimation(keyPath: "position")
                fall.path = path
                fall.calculationMode = .paced
                fall.timingFunction = CAMediaTimingFunction(controlPoints: 0.15, 0.7, 0.6, 1)
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [1, 1, 0]
                fade.keyTimes = [0, 0.6, 1]
                let spin = CABasicAnimation(keyPath: "transform.rotation.z")
                spin.fromValue = CGFloat.random(in: 0...3)
                spin.toValue = CGFloat.random(in: 5...12) * (Bool.random() ? 1 : -1)
                let group = CAAnimationGroup()
                group.animations = [fall, fade, spin]
                group.beginTime = now
                group.duration = .random(in: 0.8...1.2)
                scrap.add(group, forKey: "fall")
                show.layer.addSublayer(scrap)
                scraps.append((scrap, now + 1.25))
            }
        }
    }
}
