import AppKit
import QuartzCore
import SnowCore

/// Calls back on every frame of the display, for as long as something has to be kept up with.
@MainActor
final class FrameClock {
    private final class Ticker: NSObject {
        var onFrame: (() -> Void)?

        @objc func tick(_ link: CADisplayLink) {
            onFrame?()
        }
    }

    private let ticker = Ticker()
    private var link: CADisplayLink?
    private var timer: Timer?

    var isRunning: Bool { link != nil || timer != nil }

    /// - Parameters:
    ///   - view: The view whose display sets the pace. Without one, a timer stands in.
    ///   - framesPerSecond: The most often it is wanted.
    func start(in view: NSView?, framesPerSecond: Int, onFrame: @escaping @MainActor () -> Void) {
        guard !isRunning else { return }
        ticker.onFrame = { MainActor.assumeIsolated { onFrame() } }
        let rate = max(framesPerSecond, 10)
        if let view {
            let link = view.displayLink(target: ticker, selector: #selector(Ticker.tick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(
                minimum: Float(rate) / 2, maximum: Float(rate), preferred: Float(rate)
            )
            // .common keeps it going while a menu is open.
            link.add(to: .main, forMode: .common)
            self.link = link
        } else {
            let timer = Timer(timeInterval: 1 / Double(rate), repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.ticker.onFrame?() }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    func stop() {
        link?.invalidate()
        link = nil
        timer?.invalidate()
        timer = nil
    }
}

/// A kite on a string, held by the pointer.
///
/// This is the one thing in the sideshow that is worked out frame by frame, because the hand
/// that holds it is the pointer and the string has to stay in it. It is worked out only while
/// something is moving: once the pointer is still and the kite has found its place in the wind,
/// it hangs there untouched, and is looked at a few times a second to see whether the pointer
/// has moved again.
@MainActor
final class KiteAct: SideAct {
    private unowned let show: Sideshow
    private var flight: KiteFlight?
    private let string = CAShapeLayer()
    private let carrier = CALayer()
    private let picture = CALayer()
    private let frames = FrameClock()
    /// Which way the breeze blows while the wind setting is calm: the way it last blew.
    private var facing: CGFloat = 1
    private var lastFrame: CFTimeInterval = 0
    private var lastAir: CGFloat = 0
    private var stillFor: CFTimeInterval = 0
    private var missingSince: CFTimeInterval?
    /// Kites that have got away, or been let go of, and are on their way off the screen.
    private var leaving: [(layer: CALayer, ends: CFTimeInterval)] = []
    private var isRetiring = false
    private(set) var launches = 0
    private(set) var framesDrawn = 0

    /// The kite cannot go below this: just above the bottom of the screen.
    private static let floor: CGFloat = 6

    init(show: Sideshow) {
        self.show = show
        for layer in [string, carrier, picture] { layer.actions = CALayer.noImplicitAnimations }
        string.fillColor = nil
        string.strokeColor = Artwork.color(0.96, 0.96, 0.92, 0.85)
        string.lineWidth = 0.9
        string.lineCap = .round
        let size = Artwork.runawayKiteSize
        picture.contents = Artwork.heldKite()
        picture.bounds = CGRect(origin: .zero, size: size)
        // It hangs from where its string is tied, and rocks about that point.
        picture.anchorPoint = CGPoint(x: Artwork.kiteBridle.x / size.width, y: Artwork.kiteBridle.y / size.height)
        carrier.addSublayer(picture)
    }

    var isFinished: Bool { isRetiring && flight == nil && leaving.isEmpty }

    var updatesPerSecond: Int {
        if isRetiring { return leaving.isEmpty ? 0 : 2 }
        // In flight the frames do the work, and this only keeps an eye on things. At rest it
        // watches for the pointer to move; with no kite up, for the pointer to come here.
        guard flight != nil else { return 5 }
        return frames.isRunning ? 2 : 10
    }

    var debugSummary: String {
        guard let flight else { return isRetiring ? "" : "kite=waiting" }
        let degrees = Int((flight.elevation * 180 / .pi).rounded())
        return "kite=\(Int(flight.kite.x)),\(Int(flight.kite.y)) hand=\(Int(flight.hand.x)),\(Int(flight.hand.y))"
            + " up=\(degrees) \(flight.isTaut ? "taut" : "slack")\(flight.isDown ? " down" : "")"
            + " \(frames.isRunning ? "moving" : "at rest") frames=\(framesDrawn)"
    }

    var debugSpot: CGPoint? { flight?.kite }

    /// Developer aid: `kite-away` lets go of the string, as when the pointer leaves the screen.
    func debugTrigger(_ name: String) -> Bool {
        guard name == "kite-away", flight != nil else { return false }
        letGo(at: show.now)
        return true
    }

    // MARK: - Being woken

    func advance(at now: CFTimeInterval) {
        leaving.removeAll { item in
            guard now >= item.ends else { return false }
            CALayer.withoutAnimation { item.layer.removeFromSuperlayer() }
            return true
        }
        guard !isRetiring else { return }
        let pointer = show.pointerNow()
        guard let flight else {
            if let pointer { launch(from: pointer) }
            return
        }
        guard let pointer else {
            // The pointer has gone to another screen, and the string with it.
            if let since = missingSince {
                if now - since > 0.4 { letGo(at: now) }
            } else {
                missingSince = now
            }
            return
        }
        missingSince = nil
        if !frames.isRunning, pointer != flight.hand || air != lastAir || !flight.isAtRest {
            startFrames()
        }
    }

    func setPaused(_ paused: Bool) {
        if paused {
            frames.stop()
        } else if flight != nil, !isRetiring {
            startFrames()
        }
    }

    func clear() {
        frames.stop()
        flight = nil
        CALayer.withoutAnimation {
            string.removeFromSuperlayer()
            carrier.removeFromSuperlayer()
            for item in leaving { item.layer.removeFromSuperlayer() }
        }
        leaving.removeAll()
    }

    /// The kite is no longer wanted: it and its string fade where they are.
    func retire() {
        isRetiring = true
        frames.stop()
        guard flight != nil else { return }
        flight = nil
        let now = show.now
        for layer in [string, carrier] as [CALayer] {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = 0.45
            fade.beginTime = now
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false
            layer.add(fade, forKey: "leave")
            leaving.append((layer, now + 0.45))
        }
    }

    // MARK: - Flying

    /// How fast the air is moving just now, in points per second: to the right when positive.
    private var air: CGFloat {
        if abs(show.wind) >= 0.05 { facing = show.wind > 0 ? 1 : -1 }
        return KiteFlight.air(wind: show.wind, facing: facing)
    }

    private func launch(from hand: CGPoint) {
        let flight = KiteFlight(hand: hand)
        self.flight = flight
        launches += 1
        missingSince = nil
        stillFor = 0
        CALayer.withoutAnimation {
            for layer in [string, carrier] as [CALayer] {
                layer.removeAllAnimations()
                layer.opacity = 1
                // In front of everything else here.
                show.layer.addSublayer(layer)
            }
            string.frame = show.layer.bounds
        }
        let now = show.now
        for layer in [string, carrier] as [CALayer] {
            let appear = CABasicAnimation(keyPath: "opacity")
            appear.fromValue = 0
            appear.toValue = 1
            appear.duration = 0.3
            appear.beginTime = now
            layer.add(appear, forKey: "appear")
        }
        // It is never quite still on its string.
        let rock = CABasicAnimation(keyPath: "transform.rotation.z")
        rock.fromValue = -0.06
        rock.toValue = 0.06
        rock.duration = 1.15
        rock.autoreverses = true
        rock.repeatCount = .infinity
        rock.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        rock.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
        picture.add(rock, forKey: "rock")
        place(flight)
        startFrames()
        Narrator.say("kite: up from \(Int(hand.x)),\(Int(hand.y))")
    }

    private func startFrames() {
        guard !frames.isRunning, !show.isPaused else { return }
        lastFrame = CACurrentMediaTime()
        stillFor = 0
        frames.start(in: show.hostView, framesPerSecond: show.framesPerSecond) { [weak self] in
            self?.frame()
        }
    }

    /// One frame of the display: the kite is moved on by however long it is since the last.
    private func frame() {
        guard var flight, !isRetiring else {
            frames.stop()
            return
        }
        let now = CACurrentMediaTime()
        let elapsed = min(max(now - lastFrame, 0), 0.1)
        lastFrame = now
        guard elapsed > 0 else { return }
        // With the pointer on another screen the hand stays where it was until the string goes.
        let hand = show.pointerNow() ?? flight.hand
        let air = air
        lastAir = air
        flight.step(CGFloat(elapsed), hand: hand, air: air, floor: Self.floor)
        self.flight = flight
        framesDrawn += 1
        place(flight)
        if flight.isAtRest {
            stillFor += elapsed
            // It has found its place: nothing more to work out until something changes.
            if stillFor > 0.5 { frames.stop() }
        } else {
            stillFor = 0
        }
    }

    /// Puts the kite and its string where the flight has them.
    private func place(_ flight: KiteFlight) {
        let hand = flight.hand
        let kite = flight.kite
        let path = CGMutablePath()
        path.move(to: hand)
        // A curve through a point the sag below the middle of the straight line has its
        // control point twice as far down.
        path.addQuadCurve(
            to: kite,
            control: CGPoint(x: (hand.x + kite.x) / 2, y: (hand.y + kite.y) / 2 - 2 * flight.sag)
        )
        CALayer.withoutAnimation {
            string.path = path
            carrier.position = kite
            // Leaning to the right is a turn clockwise.
            carrier.setAffineTransform(CGAffineTransform(rotationAngle: -flight.lean))
        }
    }

    /// The string has gone from the hand: the kite is carried off downwind, climbing, and is
    /// not seen again. The next time the pointer is here there is a new one.
    private func letGo(at now: CFTimeInterval) {
        guard let flight else { return }
        frames.stop()
        self.flight = nil
        missingSince = nil
        let size = Artwork.runawayKiteSize
        let runaway = CALayer()
        let body = CALayer()
        for layer in [runaway, body] { layer.actions = CALayer.noImplicitAnimations }
        body.contents = Artwork.runawayKite()
        body.bounds = CGRect(origin: .zero, size: size)
        body.anchorPoint = picture.anchorPoint
        runaway.addSublayer(body)
        let way: CGFloat = lastAir < 0 ? -1 : 1
        let end = CGPoint(
            x: way > 0 ? show.size.width + size.height : -size.height,
            y: min(flight.kite.y + 260, show.size.height + size.height)
        )
        let distance = abs(end.x - flight.kite.x)
        let duration = min(max(Double(distance) / 150, 2.5), 9)
        CALayer.withoutAnimation {
            runaway.position = end
            runaway.setAffineTransform(CGAffineTransform(rotationAngle: -way * 0.5))
            show.layer.addSublayer(runaway)
            string.removeFromSuperlayer()
            carrier.removeFromSuperlayer()
        }
        let path = CGMutablePath()
        path.move(to: flight.kite)
        path.addQuadCurve(to: end, control: CGPoint(x: (flight.kite.x + end.x) / 2, y: flight.kite.y + 30))
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.calculationMode = .paced
        move.duration = duration
        move.beginTime = now
        runaway.add(move, forKey: "away")
        leaving.append((runaway, now + duration))
        Narrator.say("kite: got away from \(Int(flight.kite.x)),\(Int(flight.kite.y))")
    }
}
