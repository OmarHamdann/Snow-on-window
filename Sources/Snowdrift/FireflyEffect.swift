import AppKit
import QuartzCore
import SnowCore

/// Draws a `FireflySwarm`: soft lights wandering in slow loops, glowing and dimming.
///
/// Each firefly is one layer with a looping path and a looping glow. Once they are started the app
/// does almost no further work: twice a second it looks at where the pointer is, and when the
/// pointer has rested somewhere for a moment the nearest fireflies drift over and circle it.
/// They go back to their wandering as soon as it moves on.
@MainActor
final class FireflyEffect: EffectEngine {
    let layer = CALayer()

    private var swarm: FireflySwarm
    private let clock: LayerClock
    private let glowImage = Artwork.fireflyGlow()
    private var lights: [CALayer] = []
    /// When each firefly's wander began, on the layer's clock: where it is in its loop follows from this.
    private var wanderBegins: [CFTimeInterval] = []
    private var pointer: CGPoint?
    private var watch = PointerWatch()
    /// Where the fireflies are gathered, while they are, and which ones.
    private var gatherPlace: CGPoint?
    private var gathered: [Int] = []
    private var size: CGSize
    private var frameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)

    /// Points sampled along each loop; the system smooths between them.
    private static let loopSamples = 160
    private static let gatherKey = "gather"
    /// How long the pointer must rest before fireflies come to it, and how many come.
    private static let restBeforeGathering: CGFloat = 1.4
    private static let gatherCount = 9

    init(size: CGSize) {
        self.size = size
        swarm = FireflySwarm(size: size)
        clock = LayerClock(layer: layer)
        layer.actions = CALayer.noImplicitAnimations
        layer.frame = CGRect(origin: .zero, size: size)
    }

    // MARK: - EffectEngine

    var intensity: Double = 1 { didSet { sync() } }
    var particleLimit = 80 { didSet { sync() } }
    /// Fireflies fly where they please; the wind does not move them.
    var wind: Double = 0
    let updatesPerSecond = 2

    var options = EffectOptions() {
        didSet { if !options.reactsToPointer { release() } }
    }

    func pointerMoved(to point: CGPoint?) {
        pointer = point
    }

    var framesPerSecond = 60 {
        didSet {
            let rate = Float(framesPerSecond)
            frameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
        }
    }

    var contentsScale: CGFloat = 2

    func resize(to newSize: CGSize) {
        size = newSize
        swarm.resize(to: newSize)
        CALayer.withoutAnimation { layer.frame = CGRect(origin: .zero, size: newSize) }
        reset()
        sync()
    }

    func surfacesDidChange(_ surfaces: [Surface], velocities: [Surface.Owner: CGVector]) {}

    func advance() {
        guard options.reactsToPointer, !lights.isEmpty else { return }
        watch.update(position: pointer, at: CGFloat(clock.now))

        if let place = gatherPlace {
            // They scatter as soon as the pointer moves on.
            let stillThere = pointer.map { hypot($0.x - place.x, $0.y - place.y) < 46 } ?? false
            if !stillThere { release() }
        } else if let place = watch.restingPlace(after: Self.restBeforeGathering) {
            gather(at: place)
        }
    }

    func setPaused(_ paused: Bool) {
        clock.setPaused(paused)
    }

    func reset() {
        CALayer.withoutAnimation {
            for light in lights {
                light.removeAllAnimations()
                light.removeFromSuperlayer()
            }
        }
        lights.removeAll()
        wanderBegins.removeAll()
        gathered.removeAll()
        gatherPlace = nil
        swarm.setCount(0)
    }

    func prewarm() {
        sync()
    }

    var debugSummary: String { "fireflies=\(lights.count) gathered=\(gathered.count)" }
    var debugDeviation: CGFloat { 0 }

    func debugDraw(in context: CGContext) {
        guard let glowImage else { return }
        for light in lights {
            let presented = light.presentation() ?? light
            let side = presented.bounds.width * presented.affineTransform().a
            context.setAlpha(CGFloat(presented.opacity))
            context.draw(glowImage, in: CGRect(
                x: presented.position.x - side / 2, y: presented.position.y - side / 2, width: side, height: side
            ))
        }
        context.setAlpha(1)
    }

    // MARK: - Layers

    private func sync() {
        let count = FireflySwarm.targetCount(for: size, intensity: CGFloat(intensity), limit: particleLimit)
        guard count != lights.count else { return }
        swarm.setCount(count)

        CALayer.withoutAnimation {
            while lights.count > count {
                lights.removeLast().removeFromSuperlayer()
                wanderBegins.removeLast()
            }
            while lights.count < count {
                let light = makeLight(for: swarm.fireflies[lights.count])
                layer.addSublayer(light)
                lights.append(light)
            }
        }
        gathered.removeAll { $0 >= count }
    }

    // MARK: - Gathering

    /// How far firefly `index` will be into its loop at `time` on the layer's clock.
    private func loopTime(of index: Int, at time: CFTimeInterval) -> CGFloat {
        let period = Double(swarm.fireflies[index].period)
        let elapsed = (time - wanderBegins[index]).truncatingRemainder(dividingBy: period)
        return CGFloat(elapsed < 0 ? elapsed + period : elapsed)
    }

    /// Sends the nearest fireflies over to circle `place`.
    private func gather(at place: CGPoint) {
        let now = clock.now
        let chosen = swarm.nearest(to: place, count: Self.gatherCount, within: 620) { loopTime(of: $0, at: now) }
        guard !chosen.isEmpty else { return }
        gatherPlace = place
        gathered = chosen

        CALayer.withoutAnimation {
            for (order, index) in chosen.enumerated() {
                let light = lights[index]
                let from = light.presentation()?.position ?? light.position
                // Each takes a small ring of its own around the pointer, some one way round and some the other.
                let reach = CGSize(width: .random(in: 16...44), height: .random(in: 12...34))
                let startAngle = CGFloat.random(in: 0...(2 * .pi))
                let turn: CGFloat = Bool.random() ? 1 : -1
                func ring(_ angle: CGFloat) -> CGPoint {
                    CGPoint(x: place.x + reach.width * cos(angle), y: place.y + reach.height * sin(angle))
                }

                // The nearest arrive first.
                let distance = hypot(from.x - place.x, from.y - place.y)
                let journey = 1.1 + Double(distance) / 420 + Double(order) * 0.12
                let approach = CABasicAnimation(keyPath: "position")
                approach.fromValue = NSValue(point: from)
                approach.toValue = NSValue(point: ring(startAngle))
                approach.duration = journey
                approach.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

                let circling = CAKeyframeAnimation(keyPath: "position")
                circling.values = (0...24).map { NSValue(point: ring(startAngle + turn * 2 * .pi * CGFloat($0) / 24)) }
                circling.calculationMode = .cubic
                circling.duration = .random(in: 3.2...5.6)
                circling.repeatCount = .infinity
                circling.beginTime = journey

                let visit = CAAnimationGroup()
                visit.animations = [approach, circling]
                // In effect for as long as the pointer stays; it is taken off when the pointer moves.
                visit.duration = 100_000
                visit.beginTime = now
                visit.preferredFrameRateRange = frameRateRange
                light.add(visit, forKey: Self.gatherKey)
            }
        }
    }

    /// Lets the gathered fireflies drift back into their own loops.
    private func release() {
        guard gatherPlace != nil else { return }
        let now = clock.now
        let rejoin = 2.2
        CALayer.withoutAnimation {
            for index in gathered where index < lights.count {
                let light = lights[index]
                let from = light.presentation()?.position ?? light.position
                // Its wander has been running underneath all along. Fly to where that will be shortly,
                // so the two meet without a jump.
                let meeting = swarm.fireflies[index].position(at: loopTime(of: index, at: now + rejoin))
                let back = CABasicAnimation(keyPath: "position")
                back.fromValue = NSValue(point: from)
                back.toValue = NSValue(point: meeting)
                back.duration = rejoin
                back.beginTime = now
                back.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                back.preferredFrameRateRange = frameRateRange
                light.removeAnimation(forKey: Self.gatherKey)
                light.add(back, forKey: "return")
            }
        }
        gathered.removeAll()
        gatherPlace = nil
    }

    private func makeLight(for firefly: Firefly) -> CALayer {
        let light = CALayer()
        light.actions = CALayer.noImplicitAnimations
        light.contents = glowImage
        light.bounds = CGRect(x: 0, y: 0, width: firefly.size, height: firefly.size)
        light.position = firefly.position(at: 0)
        light.opacity = 0.1
        let now = clock.now

        // The wander: a closed loop, flown for ever.
        let wander = CAKeyframeAnimation(keyPath: "position")
        wander.values = firefly.loop(samples: Self.loopSamples).map { NSValue(point: $0) }
        wander.calculationMode = .cubic
        wander.duration = Double(firefly.period)
        wander.repeatCount = .infinity
        wander.beginTime = now - Double(firefly.period) * Double(firefly.glowPhase)
        wanderBegins.append(wander.beginTime)
        wander.preferredFrameRateRange = frameRateRange
        light.add(wander, forKey: "wander")

        // The glow: a bright pulse, a dimmer one, then nearly dark.
        let glow = CAKeyframeAnimation(keyPath: "opacity")
        glow.values = [0.06, 1, 0.22, 0.85, 0.06]
        glow.keyTimes = [0, 0.16, 0.44, 0.6, 1]
        glow.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 4)

        let swell = CAKeyframeAnimation(keyPath: "transform.scale")
        swell.values = [0.65, 1.1, 0.8, 1.0, 0.65]
        swell.keyTimes = glow.keyTimes
        swell.timingFunctions = glow.timingFunctions

        let pulse = CAAnimationGroup()
        pulse.animations = [glow, swell]
        pulse.duration = Double(firefly.glowPeriod)
        pulse.repeatCount = .infinity
        pulse.beginTime = now - Double(firefly.glowPeriod) * Double(firefly.glowPhase)
        pulse.preferredFrameRateRange = frameRateRange
        light.add(pulse, forKey: "pulse")
        return light
    }
}
