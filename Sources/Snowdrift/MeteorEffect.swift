import AppKit
import QuartzCore
import SnowCore

/// Draws a `MeteorShower`: shooting stars streaking down a sky of faint, twinkling stars, bursting
/// into sparks where they land on a window, the Dock or the bottom of the screen.
///
/// Each star's whole flight, and its sparks, are handed to the system the moment it appears. The
/// app wakes a few times a second only to launch new ones and clear away the finished.
@MainActor
final class MeteorEffect: EffectEngine {
    let layer = CALayer()

    private var shower: MeteorShower
    private let clock: LayerClock
    private let skyLayer = CALayer()
    private let trailLayer = CALayer()
    private let meteorImage = Artwork.meteor()
    private let sparkImage = Artwork.spark()
    private let twinkleImage = Artwork.twinkle()
    private var twinkles: [CALayer] = []
    /// Layers that have finished their part, and the shower time at which each can go.
    private var finishing: [(layer: CALayer, gone: CGFloat)] = []
    private var launched = 0
    private var size: CGSize
    private var frameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)

    /// Twinkling stars per square point of screen at normal intensity.
    private static let twinkleDensity: CGFloat = 1.0 / 52000

    init(size: CGSize) {
        self.size = size
        shower = MeteorShower(size: size)
        clock = LayerClock(layer: layer)
        for sublayer in [layer, skyLayer, trailLayer] {
            sublayer.actions = CALayer.noImplicitAnimations
            sublayer.frame = CGRect(origin: .zero, size: size)
        }
        layer.addSublayer(skyLayer)
        layer.addSublayer(trailLayer)
        shower.setDrift(CGFloat(wind))
    }

    // MARK: - EffectEngine

    var intensity: Double {
        get { Double(shower.intensity) }
        set {
            shower.intensity = CGFloat(newValue)
            syncTwinkles()
        }
    }

    var particleLimit = 700 {
        didSet { shower.limit = max(3, particleLimit / 60) }
    }

    /// For shooting stars the wind setting chooses which way they fly and how flat.
    var wind: Double = 0.1 {
        didSet { shower.setDrift(CGFloat(wind)) }
    }

    var options = EffectOptions()
    let updatesPerSecond = 6

    var framesPerSecond = 60 {
        didSet {
            let rate = Float(framesPerSecond)
            frameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
        }
    }

    var contentsScale: CGFloat = 2

    func resize(to newSize: CGSize) {
        size = newSize
        shower.resize(to: newSize)
        CALayer.withoutAnimation {
            for sublayer in [layer, skyLayer, trailLayer] { sublayer.frame = CGRect(origin: .zero, size: newSize) }
            twinkles.forEach { $0.removeFromSuperlayer() }
        }
        twinkles.removeAll()
        syncTwinkles()
    }

    func surfacesDidChange(_ surfaces: [Surface], velocities: [Surface.Owner: CGVector]) {
        shower.setSurfaces(surfaces)
    }

    func advance() {
        var behind = clock.lag(behind: shower.time)
        if behind > 1 || behind < -0.1 {
            // Held up for a long moment: carry on from here rather than launching a backlog at once.
            clock.realign(to: shower.time)
            behind = 0
        }
        var appeared: [Meteor] = []
        while behind > 0.0005 {
            let step = min(behind, 0.25)
            appeared += shower.step(deltaTime: CGFloat(step))
            behind -= step
        }

        let expired = finishing.contains { $0.gone <= shower.time }
        guard !appeared.isEmpty || expired else { return }
        CALayer.withoutAnimation {
            if expired {
                for item in finishing where item.gone <= shower.time { item.layer.removeFromSuperlayer() }
                finishing.removeAll { $0.gone <= shower.time }
            }
            appeared.forEach(launch)
        }
    }

    func setPaused(_ paused: Bool) {
        clock.setPaused(paused)
    }

    func reset() {
        CALayer.withoutAnimation {
            for sublayer in twinkles + finishing.map(\.layer) {
                sublayer.removeAllAnimations()
                sublayer.removeFromSuperlayer()
            }
        }
        twinkles.removeAll()
        finishing.removeAll()
        shower.reset()
        clock.realign(to: shower.time)
    }

    func prewarm() {
        syncTwinkles()
    }

    func debugTrigger(_ name: String) -> Bool {
        guard name == "meteor" else { return false }
        // One bright star aimed at the middle of the widest edge on screen, to see a burst on demand.
        var widest: (owner: Surface.Owner, point: CGPoint, width: CGFloat)?
        for surface in shower.surfaces {
            for stretch in surface.exposed {
                let width = stretch.upperBound - stretch.lowerBound
                guard width > (widest?.width ?? 0) else { continue }
                widest = (surface.owner, CGPoint(x: (stretch.lowerBound + stretch.upperBound) / 2, y: surface.y), width)
            }
        }
        let end = widest?.point ?? CGPoint(x: size.width / 2, y: size.height / 3)
        var sparks: [Meteor.Spark] = []
        if widest != nil {
            for index in 0..<10 {
                let velocity = CGVector(dx: CGFloat(index - 4) * 45, dy: 120 + CGFloat(index % 4) * 45)
                sparks.append(Meteor.Spark(velocity: velocity, life: 0.8, size: 6))
            }
        }
        let star = Meteor(
            id: -1, start: CGPoint(x: end.x - 420, y: end.y + 420), end: end, startTime: shower.time,
            speed: 800, length: 180, brightness: 1, struck: widest?.owner, sparks: sparks
        )
        CALayer.withoutAnimation { launch(star) }
        return true
    }

    var debugSummary: String {
        "stars=\(twinkles.count) launched=\(launched) onScreen=\(finishing.count) surfaces=\(shower.surfaces.count)"
    }

    var debugDeviation: CGFloat { 0 }

    func debugDraw(in context: CGContext) {
        func draw(_ image: CGImage?, _ shown: CALayer) {
            guard let image else { return }
            let presented = shown.presentation() ?? shown
            guard presented.opacity > 0.01 else { return }
            context.saveGState()
            context.translateBy(x: presented.position.x, y: presented.position.y)
            context.concatenate(presented.affineTransform())
            context.setAlpha(CGFloat(presented.opacity))
            let bounds = presented.bounds
            context.draw(image, in: CGRect(
                x: -bounds.width * presented.anchorPoint.x, y: -bounds.height * presented.anchorPoint.y,
                width: bounds.width, height: bounds.height
            ))
            context.restoreGState()
        }
        twinkles.forEach { draw(twinkleImage, $0) }
        for item in finishing {
            draw(item.layer.name == "meteor" ? meteorImage : sparkImage, item.layer)
        }
    }

    // MARK: - The sky

    /// Keeps the number of twinkling stars in step with the intensity. Once made, they need no further work.
    private func syncTwinkles() {
        let wanted = min(70, Int(size.width * size.height * Self.twinkleDensity * CGFloat(max(intensity, 0))))
        guard wanted != twinkles.count else { return }
        CALayer.withoutAnimation {
            while twinkles.count > wanted { twinkles.removeLast().removeFromSuperlayer() }
            while twinkles.count < wanted {
                let star = makeTwinkle()
                skyLayer.addSublayer(star)
                twinkles.append(star)
            }
        }
    }

    private func makeTwinkle() -> CALayer {
        let star = CALayer()
        star.actions = CALayer.noImplicitAnimations
        star.contents = twinkleImage
        let side = CGFloat.random(in: 7...15)
        star.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        // Mostly high up, where the sky would be.
        let height = 1 - pow(CGFloat.random(in: 0...1), 1.6) * 0.8
        star.position = CGPoint(x: .random(in: 0...size.width), y: height * size.height)
        star.opacity = 0.2

        let period = Double.random(in: 2.6...6.5)
        let glint = CAKeyframeAnimation(keyPath: "opacity")
        glint.values = [0.12, 0.85, 0.3, 0.6, 0.12]
        glint.keyTimes = [0, 0.2, 0.5, 0.7, 1]
        let swell = CAKeyframeAnimation(keyPath: "transform.scale")
        swell.values = [0.7, 1.15, 0.85, 1, 0.7]
        swell.keyTimes = glint.keyTimes
        let twinkle = CAAnimationGroup()
        twinkle.animations = [glint, swell]
        twinkle.duration = period
        twinkle.repeatCount = .infinity
        twinkle.beginTime = clock.now - period * Double.random(in: 0..<1)
        twinkle.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
        star.add(twinkle, forKey: "twinkle")
        return star
    }

    // MARK: - Shooting stars

    private func launch(_ meteor: Meteor) {
        launched += 1
        let begin = clock.layerTime(for: meteor.startTime)
        let duration = Double(meteor.duration)

        let streak = CALayer()
        streak.name = "meteor"
        streak.actions = CALayer.noImplicitAnimations
        streak.contents = meteorImage
        streak.contentsScale = contentsScale
        let thickness = Artwork.meteorSize.height * (0.7 + 0.6 * meteor.brightness)
        streak.bounds = CGRect(x: 0, y: 0, width: meteor.length, height: thickness)
        // The picture's head is the part that follows the path; the tail trails behind it.
        streak.anchorPoint = CGPoint(x: Artwork.meteorHead / Artwork.meteorSize.width, y: 0.5)
        streak.position = meteor.start
        streak.setAffineTransform(CGAffineTransform(rotationAngle: meteor.heading))
        streak.opacity = 0

        let flight = CABasicAnimation(keyPath: "position")
        flight.fromValue = NSValue(point: meteor.start)
        flight.toValue = NSValue(point: meteor.end)

        let glow = CAKeyframeAnimation(keyPath: "opacity")
        let peak = 0.55 + 0.45 * Double(meteor.brightness)
        if meteor.struck != nil {
            // Bright all the way down to the edge it hits.
            glow.values = [0, peak, peak, 0]
            glow.keyTimes = [0, 0.12, 0.96, 1]
        } else {
            // Burning out in the air: it dims over the last stretch.
            glow.values = [0, peak, peak * 0.8, 0]
            glow.keyTimes = [0, 0.15, 0.55, 1]
        }

        let whole = CAAnimationGroup()
        whole.animations = [flight, glow]
        whole.duration = duration
        whole.beginTime = begin
        whole.fillMode = .forwards
        whole.isRemovedOnCompletion = false
        whole.preferredFrameRateRange = frameRateRange
        streak.add(whole, forKey: "flight")
        trailLayer.addSublayer(streak)
        finishing.append((streak, meteor.endTime + 0.1))

        guard meteor.struck != nil else { return }
        let arrival = begin + duration

        // A flash where it lands.
        let flash = makeSpark(side: 46 * (0.6 + 0.6 * meteor.brightness), at: meteor.end)
        let burst = CAAnimationGroup()
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0.95, 0.6, 0]
        fade.keyTimes = [0, 0.3, 1]
        let spread = CABasicAnimation(keyPath: "transform.scale")
        spread.fromValue = 0.3
        spread.toValue = 1.35
        burst.animations = [fade, spread]
        burst.duration = 0.3
        burst.beginTime = arrival
        burst.fillMode = .forwards
        burst.isRemovedOnCompletion = false
        flash.add(burst, forKey: "burst")
        finishing.append((flash, meteor.endTime + 0.4))

        // Sparks thrown up off the edge, falling back as they fade.
        for spark in meteor.sparks {
            let dot = makeSpark(side: spark.size * 2.6, at: meteor.end)
            let samples = 10
            let path = CAKeyframeAnimation(keyPath: "position")
            path.values = (0...samples).map { index in
                NSValue(point: Meteor.sparkPosition(
                    spark, from: meteor.end, age: spark.life * CGFloat(index) / CGFloat(samples),
                    gravity: MeteorShower.sparkGravity
                ))
            }
            let dim = CAKeyframeAnimation(keyPath: "opacity")
            dim.values = [1, 0.9, 0]
            dim.keyTimes = [0, 0.45, 1]
            let shrink = CABasicAnimation(keyPath: "transform.scale")
            shrink.fromValue = 1
            shrink.toValue = 0.35
            let flight = CAAnimationGroup()
            flight.animations = [path, dim, shrink]
            flight.duration = Double(spark.life)
            flight.beginTime = arrival
            flight.fillMode = .forwards
            flight.isRemovedOnCompletion = false
            flight.preferredFrameRateRange = frameRateRange
            dot.add(flight, forKey: "spark")
            finishing.append((dot, meteor.endTime + spark.life + 0.1))
        }
    }

    /// A glowing dot, invisible until its animation begins.
    private func makeSpark(side: CGFloat, at point: CGPoint) -> CALayer {
        let dot = CALayer()
        dot.name = "spark"
        dot.actions = CALayer.noImplicitAnimations
        dot.contents = sparkImage
        dot.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        dot.position = point
        dot.opacity = 0
        trailLayer.addSublayer(dot)
        return dot
    }
}
