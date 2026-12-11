import AppKit
import QuartzCore
import SnowCore

/// Whatever is crossing the sky of one screen: a sleigh in the snow, geese in autumn, a kite
/// that has got away in spring, a hot-air balloon on a summer evening, a comet on a starry night.
///
/// One at a time. Each is set going along its way once, and Core Animation carries it there;
/// nothing is worked out while it flies.
@MainActor
final class FlyByAct: SideAct {
    private unowned let show: Sideshow
    private var flier: (kind: FlyBy, layer: CALayer, ends: CFTimeInterval)?
    private var generator = SystemRandomNumberGenerator()
    private(set) var flown = 0

    init(show: Sideshow) {
        self.show = show
    }

    var isFlying: Bool { flier != nil }
    /// What is in the air, if anything is.
    var flying: FlyBy? { flier?.kind }
    var isFinished: Bool { flier == nil }
    /// It only has to be taken away once it has gone.
    var updatesPerSecond: Int { flier == nil ? 0 : 1 }
    var debugSummary: String { flier.map { "flying=\($0.kind.rawValue)" } ?? "" }
    var debugSpot: CGPoint? { flier.map { ($0.layer.presentation() ?? $0.layer).position } }

    func advance(at now: CFTimeInterval) {
        if let flier, now >= flier.ends { land() }
    }

    func clear() { land() }

    /// What is in the air fades where it is.
    func retire() {
        guard let flier else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = flier.layer.presentation()?.opacity ?? 1
        fade.toValue = 0
        fade.duration = 0.8
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        flier.layer.add(fade, forKey: "leave")
        self.flier?.ends = min(flier.ends, show.now + 0.8)
    }

    private func land() {
        guard let flier else { return }
        CALayer.withoutAnimation { flier.layer.removeFromSuperlayer() }
        self.flier = nil
    }

    /// Sends one across. Returns false if something is already on its way.
    /// - Parameter isNight: Whether it is dark, which is when a balloon's burner lights it up.
    @discardableResult
    func fly(_ kind: FlyBy, isNight: Bool) -> Bool {
        guard flier == nil, show.size.width > 100 else { return false }
        let now = show.now
        let heading = kind.heading(wind: show.wind, using: &generator)
        let duration = Double.random(in: kind.crossing, using: &generator)

        // What is carried along the way, and whatever of it faces the way it is going.
        let carrier = CALayer()
        let facer = CALayer()
        for layer in [carrier, facer] { layer.actions = CALayer.noImplicitAnimations }
        carrier.addSublayer(facer)
        // The pictures face right; going left they are turned round.
        facer.setAffineTransform(CGAffineTransform(scaleX: heading, y: 1))
        let span: CGFloat
        switch kind {
        case .sleigh: span = dressSleigh(facer)
        case .geese: span = dressGeese(facer)
        case .kite: span = dressKite(facer)
        case .balloon: span = dressBalloon(facer, isNight: isNight)
        case .comet: span = dressComet(facer)
        }

        let route = kind.route(in: show.size, span: span, heading: heading, using: &generator)
        let path = CGMutablePath()
        path.move(to: route.start)
        path.addQuadCurve(to: route.end, control: route.control)
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.calculationMode = .paced
        move.duration = duration
        move.beginTime = now
        CALayer.withoutAnimation {
            carrier.position = route.end
            // Behind whatever stands on the edges of the screen.
            show.layer.insertSublayer(carrier, at: 0)
        }
        carrier.add(move, forKey: "fly")

        if kind == .comet {
            // It is seen all at once nowhere: it brightens, crosses, and fades.
            let glow = CAKeyframeAnimation(keyPath: "opacity")
            glow.values = [0, 1, 1, 0]
            glow.keyTimes = [0, 0.2, 0.72, 1]
            glow.duration = duration
            glow.beginTime = now
            CALayer.withoutAnimation { carrier.opacity = 0 }
            carrier.add(glow, forKey: "glow")
            // Its tails stream back along the way it has come: the picture is turned to lie
            // along the way, which sinks a little as it goes.
            let slope = atan2(route.end.y - route.start.y, abs(route.end.x - route.start.x))
            CALayer.withoutAnimation {
                facer.setAffineTransform(
                    CGAffineTransform(scaleX: heading, y: 1).rotated(by: slope)
                )
            }
        }
        flier = (kind, carrier, now + duration + 0.2)
        flown += 1
        Narrator.say("fly-by: \(kind.rawValue) going \(heading > 0 ? "right" : "left") for \(Int(duration)) s"
            + " from \(Int(route.start.x)),\(Int(route.start.y)) to \(Int(route.end.x)),\(Int(route.end.y))")
        return true
    }

    // MARK: - What each one is made of

    private func slow(_ animation: CAAnimation) {
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
    }

    private func picture(_ image: CGImage?, size: CGSize) -> CALayer {
        let layer = CALayer()
        layer.actions = CALayer.noImplicitAnimations
        layer.contents = image
        layer.bounds = CGRect(origin: .zero, size: size)
        return layer
    }

    /// Up and down a little, all the time.
    private func bob(_ layer: CALayer, by height: CGFloat, every period: CFTimeInterval) {
        let bob = CABasicAnimation(keyPath: "transform.translation.y")
        bob.fromValue = -height
        bob.toValue = height
        bob.duration = period / 2
        bob.autoreverses = true
        bob.repeatCount = .infinity
        bob.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        slow(bob)
        layer.add(bob, forKey: "bob")
    }

    private func dressSleigh(_ facer: CALayer) -> CGFloat {
        let sleigh = picture(Artwork.sleigh(), size: Artwork.sleighSize)
        facer.addSublayer(sleigh)
        bob(sleigh, by: 3, every: 1.4)
        return Artwork.sleighSize.width
    }

    private func dressGeese(_ facer: CALayer) -> CGFloat {
        let count = Int.random(in: 5...9, using: &generator)
        let places = FlyBy.skein(of: count)
        let up = Artwork.goose(wingsUp: true)
        let down = Artwork.goose(wingsUp: false)
        for place in places {
            let goose = picture(up, size: Artwork.gooseSize)
            goose.position = place
            facer.addSublayer(goose)
            // Each beats its wings at its own pace, and none in time with another.
            let beat = CAKeyframeAnimation(keyPath: "contents")
            beat.values = [up as Any, down as Any]
            beat.calculationMode = .discrete
            beat.duration = .random(in: 0.42...0.56, using: &generator)
            beat.timeOffset = .random(in: 0...0.5, using: &generator)
            beat.repeatCount = .infinity
            slow(beat)
            goose.add(beat, forKey: "wings")
            bob(goose, by: 1.6, every: beat.duration * 2)
        }
        let back = places.map(\.x).min() ?? 0
        return -back + Artwork.gooseSize.width
    }

    private func dressKite(_ facer: CALayer) -> CGFloat {
        let size = Artwork.runawayKiteSize
        let kite = picture(Artwork.runawayKite(), size: size)
        // It turns about the middle of the kite itself, with its tail swinging under it.
        kite.anchorPoint = CGPoint(x: Artwork.runawayKiteHeart.x / size.width, y: Artwork.runawayKiteHeart.y / size.height)
        facer.addSublayer(kite)
        // Leaning into the way it is blown, and lurching about as it goes.
        let lurch = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        lurch.values = [-0.55, -0.2, -0.7, -0.32, -0.55]
        lurch.keyTimes = [0, 0.3, 0.55, 0.8, 1]
        lurch.duration = 3.4
        lurch.repeatCount = .infinity
        lurch.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 4)
        slow(lurch)
        kite.add(lurch, forKey: "lurch")
        bob(kite, by: 16, every: 2.9)
        return size.height
    }

    private func dressBalloon(_ facer: CALayer, isNight: Bool) -> CGFloat {
        let size = Artwork.hotAirBalloonSize
        let balloon = picture(Artwork.hotAirBalloon(), size: size)
        let flame = picture(Artwork.hotAirBalloonFlame(atNight: isNight), size: size)
        flame.position = CGPoint(x: size.width / 2, y: size.height / 2)
        flame.opacity = 0
        balloon.addSublayer(flame)
        facer.addSublayer(balloon)
        // The burner is lit for a few seconds at a time, and flickers while it is.
        let burn = CAKeyframeAnimation(keyPath: "opacity")
        burn.values = [0, 0, 1, 0.8, 1, 0.85, 1, 0, 0]
        burn.keyTimes = [0, 0.3, 0.34, 0.42, 0.5, 0.58, 0.66, 0.72, 1]
        burn.duration = .random(in: 6...8, using: &generator)
        burn.timeOffset = .random(in: 0...3, using: &generator)
        burn.repeatCount = .infinity
        slow(burn)
        flame.add(burn, forKey: "burn")
        // The basket swings under it, a very little.
        let sway = CABasicAnimation(keyPath: "transform.rotation.z")
        sway.fromValue = -0.035
        sway.toValue = 0.035
        sway.duration = 2.6
        sway.autoreverses = true
        sway.repeatCount = .infinity
        sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        slow(sway)
        balloon.add(sway, forKey: "sway")
        bob(balloon, by: 4, every: 7)
        return size.width
    }

    private func dressComet(_ facer: CALayer) -> CGFloat {
        let size = Artwork.cometSize
        let comet = picture(Artwork.comet(), size: size)
        // Carried by its head.
        comet.anchorPoint = CGPoint(x: Artwork.cometHead.x / size.width, y: Artwork.cometHead.y / size.height)
        facer.addSublayer(comet)
        return size.width
    }
}
