import AppKit
import QuartzCore
import SnowCore

/// Draws a `FireflySwarm`: soft lights wandering in slow loops, glowing and dimming.
///
/// Each firefly is one layer with a looping path and a looping glow. Once they are started the app
/// does no further work at all.
@MainActor
final class FireflyEffect: EffectEngine {
    let layer = CALayer()

    private var swarm: FireflySwarm
    private let clock: LayerClock
    private let glowImage = Artwork.fireflyGlow()
    private var lights: [CALayer] = []
    private var size: CGSize
    private var frameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)

    /// Points sampled along each loop; the system smooths between them.
    private static let loopSamples = 160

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
    let updatesPerSecond = 1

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

    func advance() {}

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
        swarm.setCount(0)
    }

    func prewarm() {
        sync()
    }

    var debugSummary: String { "fireflies=\(lights.count)" }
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
            }
            while lights.count < count {
                let light = makeLight(for: swarm.fireflies[lights.count])
                layer.addSublayer(light)
                lights.append(light)
            }
        }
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
