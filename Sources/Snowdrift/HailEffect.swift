import AppKit
import QuartzCore
import SnowCore

/// Draws a `HailField`.
///
/// A stone's whole flight is known when it sets off: the fall, each bounce, and where it stops.
/// So each stone is two layers, a streak for the fall and the stone itself for what follows, and
/// each is given its flight once as an animation the system plays. The app is only woken a few
/// times a second, to send off new stones in place of those that have melted and to notice that
/// a window has moved.
@MainActor
final class HailEffect: EffectEngine {
    let layer = CALayer()

    private var field: HailField
    private let clock: LayerClock
    private let streakLayer = CALayer()
    private let stoneLayer = CALayer()
    private let streakImage = Artwork.hailStreak()
    private let stoneImage = Artwork.hailstone()
    private var streaks: [CALayer] = []
    private var stones: [CALayer] = []
    /// The revision of each stone's flight that its layers are currently playing.
    private var revisions: [Int] = []
    /// When each stone's flight began, or is to begin, on the layer's clock.
    private var begins: [CFTimeInterval] = []
    /// Surfaces that arrived since the last wake-up. Like rain, hail follows window changes a few
    /// times a second rather than instantly.
    private var pendingSurfaces: [Surface]?
    private var frameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
    /// When the hail started, on the layer's clock: squalls keep time from here.
    private var startedAt: CFTimeInterval?
    /// The squall's push as it was last applied, in points per second.
    private var gust: CGFloat = 0
    private var recasts = 0

    /// Sideways speed a full wind setting gives the hail, in points per second. Less than rain:
    /// a stone is heavier than a drop.
    private static let fullWind: CGFloat = 260
    private static let fallKey = "fall"
    private static let bounceKey = "bounce"
    /// A stone going up slows the way a thrown ball does, and one coming down gathers speed the
    /// same way. These two curves are exactly that, so a bounce needs no more than its ends.
    private static let rising = CAMediaTimingFunction(controlPoints: 1.0 / 3, 2.0 / 3, 2.0 / 3, 1)
    private static let dropping = CAMediaTimingFunction(controlPoints: 1.0 / 3, 0, 2.0 / 3, 1.0 / 3)
    private static let steady = CAMediaTimingFunction(name: .linear)

    init(size: CGSize) {
        field = HailField(size: size)
        clock = LayerClock(layer: layer)
        for sublayer in [layer, stoneLayer, streakLayer] {
            sublayer.actions = CALayer.noImplicitAnimations
            sublayer.frame = CGRect(origin: .zero, size: size)
        }
        layer.addSublayer(streakLayer)
        layer.addSublayer(stoneLayer)
        applyWind()
    }

    // MARK: - EffectEngine

    var intensity: Double {
        get { Double(field.intensity) }
        set {
            field.intensity = CGFloat(newValue)
            sync()
        }
    }

    var particleLimit: Int {
        get { field.stoneLimit }
        set {
            field.stoneLimit = newValue
            sync()
        }
    }

    var wind: Double = 0.1 {
        didSet { applyWind() }
    }

    /// Hail plays itself; this is how often spent stones are replaced and window moves are noticed.
    let updatesPerSecond = 5

    var options = EffectOptions() {
        didSet { if options.gusts != oldValue.gusts { applyWind() } }
    }

    var framesPerSecond = 60 {
        didSet {
            let rate = Float(framesPerSecond)
            frameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
        }
    }

    var contentsScale: CGFloat = 2

    func resize(to size: CGSize) {
        field.resize(to: size)
        CALayer.withoutAnimation {
            for sublayer in [layer, stoneLayer, streakLayer] {
                sublayer.frame = CGRect(origin: .zero, size: size)
            }
        }
        sync()
    }

    func surfacesDidChange(_ surfaces: [Surface], velocities: [Surface.Owner: CGVector]) {
        pendingSurfaces = surfaces
    }

    func advance() {
        if let surfaces = pendingSurfaces {
            pendingSurfaces = nil
            field.setSurfaces(surfaces)
        }
        applyWind()

        // A stone that has melted, or gone off the screen, is replaced by a new one somewhere else.
        let now = clock.now
        for index in field.stones.indices where index < begins.count {
            guard now >= begins[index] + Double(field.stones[index].lifetime) else { continue }
            field.recast(index)
            recasts += 1
            // Not all on the same beat as the wake-ups that send them off.
            begins[index] = now + Double(field.stones[index].pause) + .random(in: 0...0.2)
        }
        sync()
    }

    /// The steady wind and the squall of the moment. The squall is followed in steps, because
    /// every change of wind means working every flight out afresh.
    private func applyWind() {
        let base = CGFloat(wind) * Self.fullWind
        var pushed: CGFloat = 0
        if options.gusts {
            let now = clock.now
            if startedAt == nil { startedAt = now }
            let squall = Self.fullWind * CGFloat(0.3 + 0.4 * abs(wind))
            pushed = Wind(base: base, gustiness: 0, squall: squall)
                .steppedSquallSpeed(at: CGFloat(now - (startedAt ?? now)))
        }
        gust = pushed
        field.setSlant(base + pushed)
        sync()
    }

    func setPaused(_ paused: Bool) {
        clock.setPaused(paused)
    }

    func reset() {
        CALayer.withoutAnimation {
            for sublayer in streaks + stones {
                sublayer.removeAllAnimations()
                sublayer.removeFromSuperlayer()
            }
        }
        streaks.removeAll()
        stones.removeAll()
        revisions.removeAll()
        begins.removeAll()
    }

    func prewarm() {
        if let surfaces = pendingSurfaces {
            pendingSurfaces = nil
            field.setSurfaces(surfaces)
        }
        sync()
    }

    func debugTrigger(_ name: String) -> Bool {
        // "squall" brings the next squall on now, by setting the clock it keeps time from.
        guard name == "squall" else { return false }
        startedAt = clock.now - 19
        return true
    }

    var debugSummary: String {
        let now = clock.now
        var falling = 0
        var bouncing = 0
        var lying = 0
        for (index, stone) in field.stones.enumerated() where index < begins.count {
            let age = CGFloat(now - begins[index])
            guard age >= 0, age < stone.lifetime, let fall = stone.legs.first else { continue }
            if age < fall.duration {
                falling += 1
            } else if age < stone.flightDuration {
                bouncing += 1
            } else {
                lying += 1
            }
        }
        return "stones=\(field.stones.count)/\(field.targetCount) falling=\(falling) bouncing=\(bouncing) "
            + "lying=\(lying) surfaces=\(field.surfaces.count) slant=\(Int(field.slant)) gust=\(Int(gust)) recast=\(recasts)"
    }

    /// Hail has no step-by-step simulation to drift from, so there is nothing to compare.
    var debugDeviation: CGFloat { 0 }

    /// Draws every stone where its flight has it at this moment. Worked out from the flights
    /// themselves, so it shows what the animations are playing whether or not the screen is on.
    func debugDraw(in context: CGContext) {
        let now = clock.now
        context.setLineCap(.round)
        for (index, stone) in field.stones.enumerated() where index < begins.count {
            let age = CGFloat(now - begins[index])
            guard age >= 0, age < stone.lifetime, let fall = stone.legs.first else { continue }

            if age < fall.duration {
                // Still coming down: a streak along its line of travel, head first.
                let part = age / fall.duration
                let dx = fall.end.x - stone.start.x
                let dy = fall.end.y - stone.start.y
                let length = max(hypot(dx, dy), 1)
                let head = CGPoint(x: stone.start.x + dx * part, y: stone.start.y + dy * part)
                let reach = stone.diameter * 3.4
                context.setAlpha(1)
                context.setStrokeColor(CGColor(srgbRed: 0.93, green: 0.97, blue: 1, alpha: 0.92))
                context.setLineWidth(stone.diameter * 0.8)
                context.move(to: CGPoint(x: head.x - dx / length * reach, y: head.y - dy / length * reach))
                context.addLine(to: head)
                context.strokePath()
                continue
            }
            guard stone.hitsSomething, let stoneImage else { continue }

            // Landed: somewhere along a bounce, or lying where it stopped and melting.
            var point = fall.end
            var left = age - fall.duration
            for leg in stone.legs.dropFirst() {
                guard left < leg.duration else {
                    left -= leg.duration
                    point = leg.end
                    continue
                }
                let part = left / leg.duration
                // Up, slowing to a stop; down, from a stop.
                let eased = leg.kind == .rise ? part * (2 - part) : part * part
                point = CGPoint(x: point.x + (leg.end.x - point.x) * part, y: point.y + (leg.end.y - point.y) * eased)
                left = 0
                break
            }
            var shown: CGFloat = 1
            if age > stone.flightDuration, stone.rest > 0 {
                shown = max(1 - (age - stone.flightDuration) / stone.rest, 0)
            }
            context.setAlpha(shown)
            context.draw(stoneImage, in: CGRect(
                x: point.x - stone.diameter / 2, y: point.y, width: stone.diameter, height: stone.diameter
            ))
        }
        context.setAlpha(1)
    }

    // MARK: - Layers

    private func sync() {
        let count = field.stones.count
        let needsLayers = streaks.count != count
        let stale = (0..<min(count, revisions.count)).filter { revisions[$0] != field.stones[$0].revision }
        guard needsLayers || !stale.isEmpty else { return }

        CALayer.withoutAnimation {
            while streaks.count > count {
                streaks.removeLast().removeFromSuperlayer()
                stones.removeLast().removeFromSuperlayer()
                revisions.removeLast()
                begins.removeLast()
            }
            for index in stale { start(index) }
            let now = clock.now
            while streaks.count < count {
                let streak = CALayer()
                streak.actions = CALayer.noImplicitAnimations
                streak.contents = streakImage
                // The bright end leads, and is where the layer is placed.
                streak.anchorPoint = CGPoint(x: 0.5, y: 0)
                streak.opacity = 0 // Shown only by its animation.
                streakLayer.addSublayer(streak)
                streaks.append(streak)

                let ball = CALayer()
                ball.actions = CALayer.noImplicitAnimations
                ball.contents = stoneImage
                // It rests on whatever it lands on.
                ball.anchorPoint = CGPoint(x: 0.5, y: 0)
                ball.opacity = 0
                stoneLayer.addSublayer(ball)
                stones.append(ball)

                revisions.append(-1)
                // The first stones are already on their way, each somewhere along its flight.
                let index = streaks.count - 1
                begins.append(now - Double(field.stones[index].lifetime) * .random(in: 0..<1))
                start(index)
            }
        }
    }

    /// Plays one stone's flight from when it began: the streak for the fall, then the stone for
    /// each bounce and for the moment it lies melting.
    private func start(_ index: Int) {
        let stone = field.stones[index]
        let streak = streaks[index]
        let ball = stones[index]
        revisions[index] = stone.revision
        streak.removeAnimation(forKey: Self.fallKey)
        ball.removeAnimation(forKey: Self.bounceKey)
        guard let fall = stone.legs.first else { return }
        let begin = begins[index]

        // The streak lies along its direction of travel, head first.
        let dx = fall.end.x - stone.start.x
        let dy = fall.end.y - stone.start.y
        streak.bounds = CGRect(x: 0, y: 0, width: stone.diameter * 0.8, height: stone.diameter * 3.4)
        streak.setAffineTransform(CGAffineTransform(rotationAngle: atan2(dx, -dy)))
        streak.position = fall.end

        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: stone.start)
        move.toValue = NSValue(point: fall.end)
        let shown = CABasicAnimation(keyPath: "opacity")
        shown.fromValue = 0.92
        shown.toValue = 0.92
        let falling = CAAnimationGroup()
        falling.animations = [move, shown]
        falling.duration = Double(fall.duration)
        falling.beginTime = begin
        falling.preferredFrameRateRange = frameRateRange
        streak.add(falling, forKey: Self.fallKey)

        ball.bounds = CGRect(x: 0, y: 0, width: stone.diameter, height: stone.diameter)
        ball.position = stone.legs.last?.end ?? fall.end
        guard stone.hitsSomething else { return }

        // From where it first lands: each leg of each bounce, and then lying still while it melts.
        let total = Double(stone.lifetime)
        var keyTimes: [NSNumber] = [0]
        var across: [CGFloat] = [fall.end.x]
        var up: [CGFloat] = [fall.end.y]
        var pacing: [CAMediaTimingFunction] = []
        var elapsed: CGFloat = 0
        for leg in stone.legs {
            elapsed += leg.duration
            keyTimes.append(NSNumber(value: min(Double(elapsed) / total, 1)))
            switch leg.kind {
            case .descent:
                // Until it lands the stone is not shown; it waits where it will come down.
                across.append(fall.end.x)
                up.append(fall.end.y)
                pacing.append(Self.steady)
            case .rise:
                across.append(leg.end.x)
                up.append(leg.end.y)
                pacing.append(Self.rising)
            case .drop:
                across.append(leg.end.x)
                up.append(leg.end.y)
                pacing.append(Self.dropping)
            }
        }
        let landed = NSNumber(value: Double(fall.duration) / total)
        let justBefore = NSNumber(value: max(Double(fall.duration) / total - 0.0005, 0))
        var opacities: [CGFloat] = [0, 0, 1, 1]
        var opacityTimes: [NSNumber] = [0, justBefore, landed, NSNumber(value: min(Double(elapsed) / total, 1))]
        if stone.comesToRest, let last = across.last, let lastUp = up.last {
            keyTimes.append(1)
            across.append(last)
            up.append(lastUp)
            pacing.append(Self.steady)
            opacities.append(0)
            opacityTimes.append(1)
        }

        let sideways = CAKeyframeAnimation(keyPath: "position.x")
        sideways.values = across
        sideways.keyTimes = keyTimes
        let height = CAKeyframeAnimation(keyPath: "position.y")
        height.values = up
        height.keyTimes = keyTimes
        height.timingFunctions = pacing
        let visible = CAKeyframeAnimation(keyPath: "opacity")
        visible.values = opacities
        visible.keyTimes = opacityTimes

        let bouncing = CAAnimationGroup()
        bouncing.animations = [sideways, height, visible]
        bouncing.duration = total
        bouncing.beginTime = begin
        bouncing.preferredFrameRateRange = frameRateRange
        ball.add(bouncing, forKey: Self.bounceKey)
    }
}
