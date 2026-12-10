import AppKit
import QuartzCore
import SnowCore

/// Draws a `RainField`.
///
/// Every drop falls the same lane over and over, so each is one layer with one repeating animation,
/// and a second layer for the ring it leaves where it lands. Once started they need nothing more
/// from the app. Work is only done when a window moves, the wind changes, or a few drops are
/// given new lanes to keep the rain from looking fixed.
@MainActor
final class RainEffect: EffectEngine {
    let layer = CALayer()

    private var field: RainField
    private let clock: LayerClock
    private let streakLayer = CALayer()
    private let rippleLayer = CALayer()
    private let streakImage = Artwork.rainStreak()
    private let rippleImage = Artwork.ripple()
    private var streaks: [CALayer] = []
    private var ripples: [CALayer] = []
    /// The revision of each drop's lane that its layers are currently animating.
    private var revisions: [Int] = []
    /// Surfaces that arrived since the last wake-up. Rain follows window changes a few times a
    /// second rather than instantly, so dragging a window does not restart hundreds of drops per frame.
    private var pendingSurfaces: [Surface]?
    private var frameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
    /// A pale wash over the whole screen that lifts for an instant when lightning strikes, and the bolt itself.
    private let sheetLayer = CALayer()
    private let boltLayer = CAShapeLayer()
    /// When the next lightning is due, on the layer's clock.
    private var nextLightning: CFTimeInterval?
    private var strikes = 0
    /// When the rain started, on the layer's clock: squalls keep time from here.
    private var startedAt: CFTimeInterval?
    /// The squall's push as it was last applied, in points per second.
    private var gust: CGFloat = 0

    /// Sideways speed a full wind setting gives the rain, in points per second.
    private static let fullWind: CGFloat = 420
    private static let splashDuration: Double = 0.28
    private static let streakWidth: CGFloat = 1.6
    private static let fallKey = "fall"
    private static let splashKey = "splash"

    init(size: CGSize) {
        field = RainField(size: size)
        clock = LayerClock(layer: layer)
        for sublayer in [layer, rippleLayer, streakLayer] {
            sublayer.actions = CALayer.noImplicitAnimations
            sublayer.frame = CGRect(origin: .zero, size: size)
        }
        layer.addSublayer(rippleLayer)
        layer.addSublayer(streakLayer)

        sheetLayer.actions = CALayer.noImplicitAnimations
        sheetLayer.frame = CGRect(origin: .zero, size: size)
        sheetLayer.backgroundColor = CGColor(srgbRed: 0.84, green: 0.90, blue: 1, alpha: 1)
        sheetLayer.opacity = 0
        boltLayer.actions = CALayer.noImplicitAnimations
        boltLayer.frame = CGRect(origin: .zero, size: size)
        boltLayer.fillColor = nil
        boltLayer.strokeColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        boltLayer.lineWidth = 2.4
        boltLayer.lineJoin = .round
        boltLayer.lineCap = .round
        boltLayer.shadowColor = CGColor(srgbRed: 0.62, green: 0.76, blue: 1, alpha: 1)
        boltLayer.shadowRadius = 9
        boltLayer.shadowOpacity = 0.95
        boltLayer.shadowOffset = .zero
        boltLayer.opacity = 0
        layer.addSublayer(sheetLayer)
        layer.addSublayer(boltLayer)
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
        get { field.dropLimit }
        set {
            field.dropLimit = newValue
            sync()
        }
    }

    var wind: Double = 0.1 {
        didSet { applyWind() }
    }

    /// The steady wind and the squall of the moment. The squall is followed in steps, because
    /// every change of wind means laying every lane out afresh.
    private func applyWind() {
        let base = CGFloat(wind) * Self.fullWind
        var pushed: CGFloat = 0
        if options.gusts {
            let now = clock.now
            if startedAt == nil { startedAt = now }
            let squall = Self.fullWind * CGFloat(0.25 + 0.35 * abs(wind))
            pushed = Wind(base: base, gustiness: 0, squall: squall)
                .steppedSquallSpeed(at: CGFloat(now - (startedAt ?? now)))
        }
        gust = pushed
        field.setSlant(base + pushed)
        sync()
    }

    /// Rain runs itself; this is only how often it notices that windows have moved.
    let updatesPerSecond = 5

    var options = EffectOptions() {
        didSet {
            if !options.lightning { nextLightning = nil }
            if options.gusts != oldValue.gusts { applyWind() }
        }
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
            for sublayer in [layer, rippleLayer, streakLayer, sheetLayer, boltLayer] {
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
        if options.gusts { applyWind() }
        // A few new lanes each time, so the whole pattern turns over every ten seconds or so.
        field.reseed(max(1, field.drops.count / 50))
        sync()

        if options.lightning {
            let now = clock.now
            if let due = nextLightning, now >= due {
                strike()
                nextLightning = nil
            }
            if nextLightning == nil {
                // Every half minute to a minute or so, sooner in heavier rain, never on a fixed beat.
                nextLightning = now + .random(in: 28...75) / max(intensity, 0.5)
            }
        }
    }

    // MARK: - Lightning

    /// One stroke of lightning: a bolt that flickers twice, and the faintest lift of light across the screen.
    private func strike() {
        // Left out for anyone who has asked macOS to reduce motion; sudden flashes are what that is for.
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        strikes += 1
        let now = clock.now
        let flicker: [NSNumber] = [0, 0.06, 0.3, 0.42, 1]

        CALayer.withoutAnimation { boltLayer.path = Self.boltPath(in: layer.bounds.size) }
        let bolt = CAKeyframeAnimation(keyPath: "opacity")
        bolt.values = [0, 1, 0.2, 0.85, 0]
        bolt.keyTimes = flicker
        bolt.duration = 0.55
        bolt.beginTime = now
        boltLayer.add(bolt, forKey: "strike")

        // Kept faint on purpose: enough to notice at the edge of sight, not enough to startle.
        let sheet = CAKeyframeAnimation(keyPath: "opacity")
        sheet.values = [0, 0.12, 0.025, 0.08, 0]
        sheet.keyTimes = flicker
        sheet.duration = 0.7
        sheet.beginTime = now
        sheetLayer.add(sheet, forKey: "strike")
    }

    /// A jagged line from above the top of the screen part of the way down, with a fork or two.
    private static func boltPath(in size: CGSize) -> CGPath {
        let path = CGMutablePath()
        var point = CGPoint(x: .random(in: 0.15...0.85) * size.width, y: size.height + 10)
        let lowest = CGFloat.random(in: 0.38...0.62) * size.height
        var lean = CGFloat.random(in: -14...14)
        var corners: [CGPoint] = [point]
        path.move(to: point)
        while point.y > lowest {
            lean = min(max(lean + .random(in: -16...16), -26), 26)
            point = CGPoint(x: point.x + lean + .random(in: -26...26), y: point.y - .random(in: 34...68))
            path.addLine(to: point)
            corners.append(point)
        }
        // Forks leave partway down and die out quickly.
        for _ in 0..<Int.random(in: 1...2) where corners.count > 4 {
            var fork = corners[Int.random(in: 2..<(corners.count - 1))]
            let side: CGFloat = Bool.random() ? 1 : -1
            path.move(to: fork)
            for _ in 0..<Int.random(in: 2...4) {
                fork = CGPoint(x: fork.x + side * .random(in: 18...46), y: fork.y - .random(in: 22...48))
                path.addLine(to: fork)
            }
        }
        return path
    }

    func debugTrigger(_ name: String) -> Bool {
        if name == "squall" {
            // Brings the next squall on now, by setting the clock it keeps time from.
            startedAt = clock.now - 19
            return true
        }
        guard name == "lightning" else { return false }
        strike()
        return true
    }

    func setPaused(_ paused: Bool) {
        clock.setPaused(paused)
    }

    func reset() {
        CALayer.withoutAnimation {
            for sublayer in streaks + ripples {
                sublayer.removeAllAnimations()
                sublayer.removeFromSuperlayer()
            }
        }
        streaks.removeAll()
        ripples.removeAll()
        revisions.removeAll()
    }

    func prewarm() {
        if let surfaces = pendingSurfaces {
            pendingSurfaces = nil
            field.setSurfaces(surfaces)
        }
        sync()
    }

    var debugSummary: String {
        let splashing = field.drops.filter(\.splashes).count
        return "drops=\(field.drops.count)/\(field.targetCount) splashing=\(splashing) surfaces=\(field.surfaces.count) "
            + "lightning=\(strikes) slant=\(Int(field.slant)) gust=\(Int(gust))"
    }

    /// Rain has no step-by-step simulation to drift from, so there is nothing to compare.
    var debugDeviation: CGFloat { 0 }

    func debugDraw(in context: CGContext) {
        let sheetShown = CGFloat((sheetLayer.presentation() ?? sheetLayer).opacity)
        if sheetShown > 0.001, let tint = sheetLayer.backgroundColor {
            context.setAlpha(sheetShown)
            context.setFillColor(tint)
            context.fill(layer.bounds)
            context.setAlpha(1)
        }
        let boltShown = CGFloat((boltLayer.presentation() ?? boltLayer).opacity)
        if boltShown > 0.01, let path = boltLayer.path {
            context.saveGState()
            context.setAlpha(boltShown)
            context.addPath(path)
            context.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            context.setLineWidth(boltLayer.lineWidth)
            context.setLineJoin(.round)
            context.strokePath()
            context.restoreGState()
        }
        context.setLineCap(.round)
        for (index, streak) in streaks.enumerated() where index < field.drops.count {
            let presented = streak.presentation() ?? streak
            guard presented.opacity > 0.01 else { continue }
            let drop = field.drops[index]
            let dx = drop.end.x - drop.start.x
            let dy = drop.end.y - drop.start.y
            let length = max(hypot(dx, dy), 1)
            let tail = CGPoint(
                x: presented.position.x - dx / length * drop.length,
                y: presented.position.y - dy / length * drop.length
            )
            context.setStrokeColor(CGColor(srgbRed: 0.8, green: 0.88, blue: 1, alpha: CGFloat(presented.opacity)))
            context.setLineWidth(Self.streakWidth)
            context.move(to: tail)
            context.addLine(to: presented.position)
            context.strokePath()
        }
        for ripple in ripples {
            let presented = ripple.presentation() ?? ripple
            guard !ripple.isHidden, presented.opacity > 0.01, let rippleImage else { continue }
            let scale = presented.affineTransform().a
            let width = presented.bounds.width * scale
            let height = presented.bounds.height * scale
            context.setAlpha(CGFloat(presented.opacity))
            context.draw(rippleImage, in: CGRect(
                x: presented.position.x - width / 2, y: presented.position.y - height / 2, width: width, height: height
            ))
        }
        context.setAlpha(1)
    }

    // MARK: - Layers

    private func sync() {
        let count = field.drops.count
        let needsLayers = streaks.count != count
        let stale = (0..<min(count, revisions.count)).filter { revisions[$0] != field.drops[$0].revision }
        guard needsLayers || !stale.isEmpty else { return }

        CALayer.withoutAnimation {
            while streaks.count > count {
                streaks.removeLast().removeFromSuperlayer()
                ripples.removeLast().removeFromSuperlayer()
                revisions.removeLast()
            }
            for index in stale { start(index) }
            while streaks.count < count {
                let streak = CALayer()
                streak.actions = CALayer.noImplicitAnimations
                streak.contents = streakImage
                streak.opacity = 0 // Shown only by its animation.
                streakLayer.addSublayer(streak)
                streaks.append(streak)

                let ripple = CALayer()
                ripple.actions = CALayer.noImplicitAnimations
                ripple.contents = rippleImage
                ripple.bounds = CGRect(x: 0, y: 0, width: 14, height: 6)
                ripple.opacity = 0
                rippleLayer.addSublayer(ripple)
                ripples.append(ripple)

                revisions.append(-1)
                start(streaks.count - 1)
            }
        }
    }

    /// Starts (or restarts) one drop's endless cycle: fall, splash, wait.
    private func start(_ index: Int) {
        let drop = field.drops[index]
        let streak = streaks[index]
        let ripple = ripples[index]
        revisions[index] = drop.revision

        let fall = Double(drop.fallDuration)
        let cycle = fall + Self.splashDuration + Double(drop.pause)
        let fallEnd = NSNumber(value: fall / cycle)
        let justAfter = NSNumber(value: min(fall / cycle + 0.002, 1))
        let splashEnd = NSNumber(value: (fall + Self.splashDuration) / cycle)
        // Each drop begins partway through its cycle, so they never fall in step.
        let begin = clock.now - Double(drop.phase) * cycle

        // The streak lies along its direction of travel.
        let dx = drop.end.x - drop.start.x
        let dy = drop.end.y - drop.start.y
        streak.bounds = CGRect(x: 0, y: 0, width: Self.streakWidth, height: drop.length)
        streak.setAffineTransform(CGAffineTransform(rotationAngle: atan2(dx, -dy)))
        streak.position = drop.end

        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: drop.start)
        move.toValue = NSValue(point: drop.end)
        move.duration = fall
        move.fillMode = .forwards

        let visible = CAKeyframeAnimation(keyPath: "opacity")
        visible.values = [0.85, 0.85, 0, 0]
        visible.keyTimes = [0, fallEnd, justAfter, 1]
        visible.duration = cycle

        let falling = CAAnimationGroup()
        falling.animations = [move, visible]
        falling.duration = cycle
        falling.repeatCount = .infinity
        falling.beginTime = begin
        falling.preferredFrameRateRange = frameRateRange
        streak.add(falling, forKey: Self.fallKey)

        ripple.removeAnimation(forKey: Self.splashKey)
        ripple.isHidden = !drop.splashes
        guard drop.splashes else { return }
        ripple.position = CGPoint(x: drop.end.x, y: drop.end.y + 1.5)

        let flash = CAKeyframeAnimation(keyPath: "opacity")
        flash.values = [0, 0, 0.8, 0, 0]
        flash.keyTimes = [0, fallEnd, justAfter, splashEnd, 1]
        flash.duration = cycle

        let spread = CAKeyframeAnimation(keyPath: "transform.scale")
        spread.values = [0.3, 0.3, 1.3, 1.3]
        spread.keyTimes = [0, fallEnd, splashEnd, 1]
        spread.duration = cycle

        let splash = CAAnimationGroup()
        splash.animations = [flash, spread]
        splash.duration = cycle
        splash.repeatCount = .infinity
        splash.beginTime = begin
        splash.preferredFrameRateRange = frameRateRange
        ripple.add(splash, forKey: Self.splashKey)
    }
}
