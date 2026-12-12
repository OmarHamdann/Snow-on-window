import AppKit
import QuartzCore
import SnowCore

/// Weather made of a handful of pictures that drift and breathe: fog, the northern lights, a
/// clear sky.
///
/// Everything is set going once and left to the system to animate. The app looks in once a
/// second, and does something only when what the pictures go by has changed. Nothing here lands
/// on anything, so nothing is left lying about when the weather moves on: it simply fades.
@MainActor
class SceneryEffect: EffectEngine {
    let layer = CALayer()
    let clock: LayerClock
    private(set) var size: CGSize
    private var needsBuild = true

    /// These are things that take half a minute to do anything, and need not be drawn often.
    static let slowRate = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)

    init(size: CGSize) {
        self.size = size
        clock = LayerClock(layer: layer)
        layer.actions = CALayer.noImplicitAnimations
        layer.frame = CGRect(origin: .zero, size: size)
    }

    // MARK: - EffectEngine

    var intensity: Double = 1 {
        didSet { if intensity != oldValue { intensityDidChange() } }
    }

    var particleLimit = 600

    var wind: Double = 0 {
        didSet { if wind != oldValue { needsBuild = true } }
    }

    let updatesPerSecond = 1
    var framesPerSecond = 60
    var contentsScale: CGFloat = 2

    var options = EffectOptions() {
        didSet { if options != oldValue { optionsDidChange(from: oldValue) } }
    }

    func resize(to newSize: CGSize) {
        size = newSize
        CALayer.withoutAnimation { layer.frame = CGRect(origin: .zero, size: newSize) }
        needsBuild = true
    }

    func surfacesDidChange(_ surfaces: [Surface], velocities: [Surface.Owner: CGVector]) {}

    func advance() {
        if needsBuild { rebuild() }
        tick(at: clock.now)
    }

    func setPaused(_ paused: Bool) {
        clock.setPaused(paused)
    }

    func reset() {
        CALayer.withoutAnimation { clear() }
        needsBuild = true
    }

    func prewarm() {
        if needsBuild { rebuild() }
    }

    func debugTrigger(_ name: String) -> Bool { false }

    var debugSummary: String { "pictures=\(layer.sublayers?.count ?? 0)" }
    var debugDeviation: CGFloat { 0 }

    func debugDraw(in context: CGContext) {
        // Not the root itself: how far that has faded is the caller's business.
        let pictures = (layer.sublayers ?? []).enumerated().sorted {
            ($0.element.zPosition, $0.offset) < ($1.element.zPosition, $1.offset)
        }
        for picture in pictures { LayerPainter.draw(picture.element, in: context) }
    }

    // MARK: - For the weather built on this

    /// Asks for everything to be taken down and put up afresh, the next time the app looks in.
    func setNeedsBuild() {
        needsBuild = true
    }

    private func rebuild() {
        needsBuild = false
        CALayer.withoutAnimation {
            clear()
            build()
        }
    }

    /// Takes everything down.
    func clear() {
        for sublayer in layer.sublayers ?? [] {
            sublayer.removeAllAnimations()
            sublayer.removeFromSuperlayer()
        }
    }

    /// Puts everything up and sets it going, for the size, wind and strength of the moment.
    func build() {}

    /// Once a second, for anything that happens now and then.
    func tick(at now: CFTimeInterval) {}

    /// The strength changed. Unless something better can be done, everything is put up afresh.
    func intensityDidChange() {
        needsBuild = true
    }

    func optionsDidChange(from old: EffectOptions) {}

    /// A picture layer, ready to be given its place.
    func picture(_ image: CGImage?) -> CALayer {
        let made = CALayer()
        made.actions = CALayer.noImplicitAnimations
        made.contents = image
        return made
    }

    /// Sets a slow change going round for ever, somewhere in its round so that no two things keep time.
    /// The first and last values should be the same, for it to come round without a jump.
    func loop(_ keyPath: String, through values: [CGFloat], seconds: Double, on target: CALayer) {
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = values
        animation.calculationMode = .cubic
        animation.duration = seconds
        animation.repeatCount = .infinity
        animation.beginTime = clock.now - seconds * Double.random(in: 0..<1)
        animation.preferredFrameRateRange = Self.slowRate
        target.add(animation, forKey: keyPath)
    }

    /// Stars that twinkle, mostly high up. Once made they need no further work.
    func addStars(_ count: Int, image: CGImage?) {
        for _ in 0..<count {
            let star = picture(image)
            let side = CGFloat.random(in: 7...15)
            star.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            let height = 1 - pow(CGFloat.random(in: 0...1), 1.6) * 0.8
            star.position = CGPoint(x: .random(in: 0...size.width), y: height * size.height)
            star.opacity = 0.2
            layer.addSublayer(star)
            let seconds = Double.random(in: 2.6...6.5)
            loop("opacity", through: [0.12, 0.85, 0.3, 0.6, 0.12], seconds: seconds, on: star)
            loop("transform.scale", through: [0.7, 1.15, 0.85, 1, 0.7], seconds: seconds, on: star)
        }
    }
}

/// A cloudy sky: nothing falls from it and nothing lands. The clouds themselves belong to the
/// screen and not to this, so that they can carry on into whatever weather comes next: see
/// `CloudDeck`. This is the weather there is when there is nothing but them.
@MainActor
final class CloudyEffect: SceneryEffect {
    override var debugSummary: String { "nothing falling" }
}

/// Fog: banks of it drifting slowly across the screen, and lying thicker towards the ground.
///
/// The wind setting says which way it drifts and how fast. How thick it is, the Intensity
/// setting, is how see-through the whole of it is, so that can change without anything jumping.
@MainActor
final class FogEffect: SceneryEffect {
    private let banks = (0..<3).map { Artwork.fogBank(seed: UInt64($0) * 7 + 11) }
    private let groundImage = Artwork.groundMist()
    /// Everything is in here, and how thick the fog is is how solid this is.
    private var veil = CALayer()

    private static let bankCount = 10

    private var density: Float {
        Float(min(0.3 + 0.22 * intensity, 0.85))
    }

    override func build() {
        veil = CALayer()
        veil.actions = CALayer.noImplicitAnimations
        veil.frame = CGRect(origin: .zero, size: size)
        veil.opacity = density
        layer.addSublayer(veil)

        // Along the ground it lies thicker, and stays where it is.
        let ground = picture(groundImage)
        ground.frame = CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.42)
        veil.addSublayer(ground)
        loop("opacity", through: [0.75, 1, 0.8, 0.95, 0.75], seconds: 48, on: ground)

        let rightward = wind >= 0
        let pace = 7 + 26 * CGFloat(abs(wind))
        for index in 0..<Self.bankCount {
            let bank = picture(banks[index % banks.count])
            let width = size.width * .random(in: 0.65...1.25)
            bank.bounds = CGRect(x: 0, y: 0, width: width, height: size.height * .random(in: 0.26...0.46))
            // More of them low down, where fog lies.
            let level = pow(CGFloat.random(in: 0...1), 1.7)
            let from = rightward ? -width / 2 : size.width + width / 2
            let to = rightward ? size.width + width / 2 : -width / 2
            bank.position = CGPoint(x: from, y: size.height * (0.1 + 0.78 * level))
            veil.addSublayer(bank)

            // Off one side of the screen and on from the other: it is out of sight when it starts again.
            let seconds = Double((size.width + width) / (pace * .random(in: 0.7...1.3)))
            let drift = CABasicAnimation(keyPath: "position.x")
            drift.fromValue = from
            drift.toValue = to
            drift.duration = seconds
            drift.repeatCount = .infinity
            drift.beginTime = clock.now - seconds * (Double(index) + .random(in: 0..<1)) / Double(Self.bankCount)
            drift.preferredFrameRateRange = Self.slowRate
            bank.add(drift, forKey: "drift")
            loop("opacity", through: [0.55, 1, 0.7, 0.9, 0.55], seconds: .random(in: 28...55), on: bank)
        }
    }

    override func intensityDidChange() {
        CALayer.withoutAnimation { veil.opacity = density }
    }

    override var debugSummary: String { "fog banks=\(Self.bankCount) density=\(String(format: "%.2f", density))" }
}

/// The northern lights: curtains of light high in the sky, swaying, brightening and fading,
/// with a few stars out. The top of the screen darkens a little for them to show against.
///
/// The lights take no notice of the wind.
@MainActor
final class AuroraEffect: SceneryEffect {
    private let curtains = [
        Artwork.auroraCurtain(seed: 3, hue: .green),
        Artwork.auroraCurtain(seed: 8, hue: .teal),
        Artwork.auroraCurtain(seed: 21, hue: .green),
        Artwork.auroraCurtain(seed: 34, hue: .violet),
    ]
    private let veilImage = Artwork.nightVeil()
    private let twinkleImage = Artwork.twinkle()
    private var curtainCount = 0

    override var wind: Double {
        get { 0 }
        set {}
    }

    override func build() {
        let strength = CGFloat(min(max(intensity, 0.2), 2))

        let veil = picture(veilImage)
        veil.frame = CGRect(x: 0, y: size.height * 0.4, width: size.width, height: size.height * 0.6)
        veil.opacity = Float(min(0.5 + 0.25 * strength, 1))
        layer.addSublayer(veil)

        addStars(min(Int(26 * strength), 50), image: twinkleImage)

        curtainCount = min(max(Int((2 + 1.6 * strength).rounded()), 2), 6)
        let glow = min(0.34 + 0.3 * strength, 0.95)
        for index in 0..<curtainCount {
            let curtain = picture(curtains[index % curtains.count])
            let width = size.width * .random(in: 0.75...1.2)
            curtain.bounds = CGRect(x: 0, y: 0, width: width, height: size.height * .random(in: 0.26...0.4))
            // It stands on its lower edge and reaches up from there.
            curtain.anchorPoint = CGPoint(x: 0.5, y: 0)
            let x = size.width * (CGFloat(index) + .random(in: 0.2...0.8)) / CGFloat(curtainCount)
            curtain.position = CGPoint(x: x, y: size.height * .random(in: 0.5...0.66))
            curtain.opacity = Float(0.5 * glow)
            layer.addSublayer(curtain)

            let sway = size.width * .random(in: 0.05...0.12)
            loop("position.x", through: [x - sway, x + sway * 0.4, x + sway, x - sway * 0.3, x - sway],
                 seconds: .random(in: 38...70), on: curtain)
            loop("opacity", through: [0.25, 1, 0.5, 0.85, 0.15, 0.7, 0.25].map { $0 * glow },
                 seconds: .random(in: 14...26), on: curtain)
            loop("transform.scale.y", through: [0.8, 1.15, 0.95, 1.25, 0.8], seconds: .random(in: 17...31), on: curtain)
            loop("transform.scale.x", through: [1, 1.08, 0.96, 1], seconds: .random(in: 23...41), on: curtain)
        }
    }

    override var debugSummary: String { "aurora curtains=\(curtainCount)" }
}

/// A clear sky. Nothing falls. By day a few swallows cross it every so often, the way the wind
/// is blowing; at night the stars are out.
@MainActor
final class ClearSkyEffect: SceneryEffect {
    private let birdImage = Artwork.swallow()
    private let twinkleImage = Artwork.twinkle()
    /// When the next swallows come, on the layer's clock.
    private var nextFlock: CFTimeInterval = 0
    /// Swallows on their way across, and when each is gone.
    private var flying: [(layer: CALayer, gone: CFTimeInterval)] = []
    private var flocks = 0

    override func optionsDidChange(from old: EffectOptions) {
        if options.isNight != old.isNight { setNeedsBuild() }
    }

    override func clear() {
        super.clear()
        flying.removeAll()
    }

    override func build() {
        if options.isNight {
            let count = Int(size.width * size.height / 26000 * CGFloat(max(intensity, 0)))
            addStars(min(count, 60), image: twinkleImage)
        } else {
            nextFlock = clock.now + .random(in: 3...9)
        }
    }

    override func tick(at now: CFTimeInterval) {
        if flying.contains(where: { $0.gone <= now }) {
            CALayer.withoutAnimation {
                for bird in flying where bird.gone <= now { bird.layer.removeFromSuperlayer() }
            }
            flying.removeAll { $0.gone <= now }
        }
        guard !options.isNight, now >= nextFlock else { return }
        CALayer.withoutAnimation { launchFlock(at: now) }
        nextFlock = now + .random(in: 24...60) / max(intensity, 0.3)
    }

    override func debugTrigger(_ name: String) -> Bool {
        guard name == "swallows", !options.isNight else { return false }
        CALayer.withoutAnimation { launchFlock(at: clock.now) }
        return true
    }

    /// A few swallows cross together, one behind another, each on its own swooping line.
    private func launchFlock(at now: CFTimeInterval) {
        flocks += 1
        let rightward = wind >= 0
        let level = size.height * .random(in: 0.45...0.88)
        let seconds = Double.random(in: 7...12)
        for index in 0..<Int.random(in: 2...5) {
            // One layer is carried along and turned to face the way it goes; the picture inside it flaps.
            let bird = picture(nil)
            let scale = CGFloat.random(in: 0.75...1.1)
            bird.bounds = CGRect(
                x: 0, y: 0, width: Artwork.swallowSize.width * scale, height: Artwork.swallowSize.height * scale
            )
            // The picture flies up the page: turned a quarter, it flies across.
            bird.setAffineTransform(CGAffineTransform(rotationAngle: rightward ? -.pi / 2 : .pi / 2))
            let wings = picture(birdImage)
            wings.frame = bird.bounds
            bird.addSublayer(wings)

            let lead = CGFloat(index) * .random(in: 26...44)
            let height = level + .random(in: -30...30)
            let startX = rightward ? -40 - lead : size.width + 40 + lead
            let endX = rightward ? size.width + 60 : -60
            let swoop = size.height * .random(in: -0.12...0.12)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: startX, y: height))
            path.addCurve(
                to: CGPoint(x: endX, y: height + .random(in: -70...70)),
                control1: CGPoint(x: startX + (endX - startX) * 0.4, y: height + swoop),
                control2: CGPoint(x: startX + (endX - startX) * 0.6, y: height - swoop)
            )
            bird.position = CGPoint(x: startX, y: height)
            layer.addSublayer(bird)

            let mine = seconds * .random(in: 0.94...1.06)
            let flight = CAKeyframeAnimation(keyPath: "position")
            flight.path = path
            flight.calculationMode = .paced
            flight.duration = mine
            flight.beginTime = now
            flight.fillMode = .forwards
            flight.isRemovedOnCompletion = false
            bird.add(flight, forKey: "flight")

            // Wings in and out.
            let flap = CAKeyframeAnimation(keyPath: "transform.scale.x")
            flap.values = [1, 0.3, 1]
            flap.duration = .random(in: 0.22...0.3)
            flap.repeatCount = .infinity
            wings.add(flap, forKey: "flap")
            flying.append((bird, now + mine + 0.5))
        }
    }

    override var debugSummary: String {
        options.isNight ? "clear night stars=\(layer.sublayers?.count ?? 0)" : "clear day flocks=\(flocks) flying=\(flying.count)"
    }
}
