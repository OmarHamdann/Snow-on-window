import AppKit
import QuartzCore
import SnowCore

/// Draws a `DriftSimulation`: leaves or petals that tumble down, lie where they land, and fade.
///
/// As with snow, each falling item is given its whole path once and the system animates it. The
/// tumbling is two short animations that repeat on their own. Settled items are simply placed.
@MainActor
final class DriftEffect: EffectEngine {
    /// How one kind of drifting thing is drawn and tumbled.
    struct Look {
        var images: [CGImage]
        /// How far it rocks from side to side, in radians.
        var rock: ClosedRange<CGFloat>
        /// Seconds for one rock.
        var rockPeriod: ClosedRange<CGFloat>
        /// How thin it gets as it turns edge-on (1 never turns, 0 vanishes edge-on).
        var edgeOn: CGFloat
        /// Seconds for one turn.
        var turnPeriod: ClosedRange<CGFloat>
        /// Sideways speed a full wind setting gives it, in points per second.
        var fullWind: CGFloat

        static func leaves() -> Look {
            Look(images: Artwork.leaves(), rock: 0.5...1.3, rockPeriod: 1.3...2.6, edgeOn: 0.22, turnPeriod: 1.6...3.4, fullWind: 110)
        }

        static func sakura() -> Look {
            Look(images: Artwork.petals(), rock: 0.6...1.5, rockPeriod: 0.9...1.9, edgeOn: 0.3, turnPeriod: 1.1...2.3, fullWind: 100)
        }
    }

    private enum Shown { case nothing, falling, resting }

    let layer = CALayer()

    private var simulation: DriftSimulation
    private let look: Look
    /// Which of the two kinds of weather this is: what becomes of its leavings depends on it.
    private let kind: EffectKind
    /// The weather has changed, and nothing more falls.
    private var hasStopped = false
    /// When the last of what was lying about went, on the layer's clock.
    private var emptySince: CFTimeInterval?
    private let clock: LayerClock
    private var sprites: [CALayer?]
    private var generations: [UInt32]
    private var shown: [Shown]
    private var restPositions: [CGPoint]
    /// Where the top edge of each window being moved right now really is, frame by frame.
    private var followed: [Surface.Owner: CGPoint] = [:]
    private var frameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)

    private static let pathSampling: CGFloat = 0.25
    private static let pathKey = "path"
    private static let rockKey = "rock"
    private static let turnKey = "turn"
    private static let fadeKey = "fade"
    private static let fadeDuration: CFTimeInterval = 1.4

    init(size: CGSize, kind: EffectKind, style: DriftStyle, look: Look) {
        simulation = DriftSimulation(size: size, style: style)
        self.look = look
        self.kind = kind
        clock = LayerClock(layer: layer)
        let count = simulation.items.count
        sprites = Array(repeating: nil, count: count)
        generations = Array(repeating: 0, count: count)
        shown = Array(repeating: .nothing, count: count)
        restPositions = Array(repeating: .zero, count: count)

        layer.actions = CALayer.noImplicitAnimations
        layer.frame = CGRect(origin: .zero, size: size)
    }

    // MARK: - EffectEngine

    var intensity: Double {
        get { Double(simulation.intensity) }
        set { simulation.intensity = CGFloat(newValue) }
    }

    var particleLimit: Int {
        get { simulation.itemLimit }
        set { simulation.itemLimit = newValue }
    }

    var wind: Double = 0.1 {
        didSet { applyWind() }
    }

    /// Hands the simulation the steady wind and, if the wind is gusty, how hard its squalls blow.
    private func applyWind() {
        let squall = options.gusts ? look.fullWind * CGFloat(0.55 + 0.6 * abs(wind)) : 0
        simulation.setWind(CGFloat(wind) * look.fullWind, squall: squall)
        sync()
    }

    let updatesPerSecond = 20

    var options = EffectOptions() {
        didSet { if options.gusts != oldValue.gusts { applyWind() } }
    }
    private var pointer: CGPoint?
    private var watch = PointerWatch()
    /// Slower than this, in points per second, and the pointer is not sweeping anything.
    private static let sweepingSpeed: CGFloat = 70

    func pointerMoved(to point: CGPoint?) {
        pointer = point
    }

    /// A whirlwind takes up the leaves or petals lying where its foot is, and they flutter
    /// down again further along.
    func whirl(over owner: Surface.Owner, stretch: ClosedRange<CGFloat>, at point: CGPoint, toward direction: CGFloat) {
        let reach = (stretch.upperBound - stretch.lowerBound) / 2 + 6
        catchUp()
        simulation.sweep(
            at: CGPoint(x: point.x, y: point.y + 4),
            velocity: CGVector(dx: direction * 260, dy: 140),
            radius: reach
        )
    }

    /// Flicks away whatever the pointer brushed past since the last look.
    private func sweep() {
        let before = watch.position
        watch.update(position: options.reactsToPointer ? pointer : nil, at: simulation.time)
        guard let now = watch.position, let before, watch.speed > Self.sweepingSpeed else { return }
        // The pointer can travel a long way between looks, so sweep along the line it took.
        let distance = hypot(now.x - before.x, now.y - before.y)
        let stops = min(6, max(1, Int((distance / 28).rounded(.up))))
        for stop in 1...stops {
            let along = CGFloat(stop) / CGFloat(stops)
            simulation.sweep(
                at: CGPoint(x: before.x + (now.x - before.x) * along, y: before.y + (now.y - before.y) * along),
                velocity: watch.velocity
            )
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
        simulation.resize(to: size)
        CALayer.withoutAnimation { layer.frame = CGRect(origin: .zero, size: size) }
    }

    func surfacesDidChange(_ surfaces: [Surface], velocities: [Surface.Owner: CGVector]) {
        // Where the windows are is true of this moment, not of the last wake-up, and how hard a
        // window was jerked is worked out from when its readings came.
        catchUp()
        simulation.setSurfaces(surfaces, velocities: velocities)
        sync()
    }

    func follow(_ owner: Surface.Owner, to origin: CGPoint?) {
        guard followed[owner] != origin else { return }
        followed[owner] = origin
        // Only what lies on that window has anywhere new to be. The sprites animate nothing by
        // themselves, so these are plain changes.
        for slot in simulation.items.indices where shown[slot] == .resting {
            let item = simulation.items[slot]
            guard item.isAlive, case .resting(owner, _) = item.state else { continue }
            let position = drawnPosition(of: item)
            guard restPositions[slot] != position else { continue }
            sprites[slot]?.position = position
            restPositions[slot] = position
        }
    }

    /// Where a settled item is drawn: where it lies, carried on to where its window is in this
    /// frame if the window is being moved.
    private func drawnPosition(of item: DriftItem) -> CGPoint {
        guard !followed.isEmpty, case .resting(let owner, _) = item.state, let origin = followed[owner],
              let surface = simulation.surfaces.first(where: { $0.owner == owner }) else { return item.position }
        return CGPoint(x: item.position.x + origin.x - surface.originX, y: item.position.y + origin.y - surface.y)
    }

    /// Steps the simulation up to the present.
    /// - Returns: False if it is too far out of step with the clock for that, and has been left as it is.
    @discardableResult
    private func catchUp() -> Bool {
        var behind = clock.lag(behind: simulation.time)
        guard behind <= 1, behind >= -0.1 else { return false }
        while behind > 0.0005 {
            let step = min(behind, 0.05)
            simulation.step(deltaTime: CGFloat(step))
            behind -= step
        }
        return true
    }

    func advance() {
        guard catchUp() else {
            clock.realign(to: simulation.time)
            restartPaths()
            return
        }
        sweep()
        sync()
        if hasStopped {
            if simulation.liveCount == 0 {
                if emptySince == nil { emptySince = clock.now }
            } else {
                emptySince = nil
            }
        }
    }

    // MARK: - When the weather changes

    func windDown(under newKind: EffectKind) {
        guard newKind != kind else { return }
        catchUp()
        hasStopped = true
        // Nothing more falls. What is in the air comes down and lies with the rest.
        simulation.intensity = 0
        if let seconds = Handover.litter(kind, under: newKind).lifetime {
            // Rain and hail beat it off the edges, and anything else lets the wind have it.
            simulation.hurryRests(within: seconds)
        } else {
            // The first snow lets it lie, and covers it.
            simulation.restDeadline = nil
        }
        sync()
    }

    func revive() {
        hasStopped = false
        emptySince = nil
        simulation.restDeadline = nil
    }

    var isSpent: Bool {
        // The last to go is given time to fade.
        guard hasStopped, let emptySince else { return false }
        return clock.now - emptySince > Self.fadeDuration + 0.2
    }

    func setPaused(_ paused: Bool) {
        clock.setPaused(paused)
    }

    func reset() {
        hasStopped = false
        emptySince = nil
        simulation.restDeadline = nil
        simulation.reset()
        // Nothing fades when the whole effect is cleared.
        CALayer.withoutAnimation {
            for slot in sprites.indices where shown[slot] != .nothing {
                sprites[slot]?.removeAllAnimations()
                sprites[slot]?.isHidden = true
                shown[slot] = .nothing
            }
        }
    }

    func prewarm() {
        simulation.prewarm()
        sync()
    }

    var debugSummary: String {
        "falling=\(simulation.fallingCount)/\(simulation.targetCount) resting=\(simulation.restingCount) "
            + "surfaces=\(simulation.surfaces.count)" + (hasStopped ? " stopped" : "")
    }

    var debugDeviation: CGFloat {
        var worst: CGFloat = 0
        for (slot, item) in simulation.items.enumerated() where item.isAlive {
            guard let position = sprites[slot]?.presentation()?.position else { continue }
            worst = max(worst, hypot(position.x - item.position.x, position.y - item.position.y))
        }
        return worst
    }

    func debugLayDown(depth: CGFloat) {
        simulation.layDown(count: Int(depth))
        sync()
    }

    /// One line on what lies on a window top: where the edge is drawn (going by one thing lying
    /// on it) and where it is known to be, how many lie on it, and how many of those show.
    func debugWatch(_ owner: Surface.Owner) -> String? {
        guard let surface = simulation.surfaces.first(where: { $0.owner == owner }) else { return nil }
        var lying = 0
        var showing = 0
        var drawn: CGPoint?
        for slot in simulation.items.indices {
            let item = simulation.items[slot]
            guard item.isAlive, case .resting(owner, _) = item.state else { continue }
            lying += 1
            if !item.isCovered { showing += 1 }
            if drawn == nil, shown[slot] == .resting, let sprite = sprites[slot] {
                drawn = CGPoint(
                    x: surface.originX + sprite.position.x - item.position.x,
                    y: surface.y + sprite.position.y - item.position.y
                )
            }
        }
        let origin = drawn ?? followed[owner] ?? CGPoint(x: surface.originX, y: surface.y)
        return String(
            format: "x=%.1f y=%.1f edgeX=%.1f edgeY=%.1f area=%d visible=%d clumps=%d slipping=0",
            origin.x, origin.y, surface.originX, surface.y, lying, showing, simulation.fallingCount
        )
    }

    func debugDraw(in context: CGContext) {
        guard !look.images.isEmpty else { return }
        for slot in sprites.indices where shown[slot] != .nothing {
            guard let sprite = sprites[slot], !sprite.isHidden else { continue }
            let image = look.images[simulation.items[slot].variant % look.images.count]
            let presented = sprite.presentation() ?? sprite
            let side = presented.bounds.width
            context.saveGState()
            context.translateBy(x: presented.position.x, y: presented.position.y)
            context.concatenate(presented.affineTransform())
            context.setAlpha(CGFloat(presented.opacity))
            context.draw(image, in: CGRect(x: -side / 2, y: -side / 2, width: side, height: side))
            context.restoreGState()
        }
    }

    // MARK: - Keeping layers in step with the simulation

    private func sync() {
        _ = clock.lag(behind: simulation.time)

        // Decide what needs doing before touching any layer; most wake-ups need very little.
        var toStart: [Int] = []
        var toSettle: [Int] = []
        var toMove: [Int] = []
        var toFade: [Int] = []
        var toHide: [Int] = []

        for slot in simulation.items.indices {
            let item = simulation.items[slot]
            guard item.isAlive else {
                switch shown[slot] {
                case .resting: toFade.append(slot)
                case .falling: toHide.append(slot)
                case .nothing: break
                }
                continue
            }
            switch item.state {
            case .falling:
                if shown[slot] != .falling || generations[slot] != item.generation { toStart.append(slot) }
            case .resting:
                if shown[slot] != .resting {
                    toSettle.append(slot)
                } else if restPositions[slot] != drawnPosition(of: item) || sprites[slot]?.isHidden != item.isCovered {
                    toMove.append(slot)
                }
            }
        }
        guard !(toStart.isEmpty && toSettle.isEmpty && toMove.isEmpty && toFade.isEmpty && toHide.isEmpty) else { return }

        CALayer.withoutAnimation {
            for slot in toHide {
                sprites[slot]?.removeAllAnimations()
                sprites[slot]?.isHidden = true
                shown[slot] = .nothing
            }
            for slot in toFade { fade(slot) }
            for slot in toStart { startFalling(slot) }
            for slot in toSettle { settle(slot) }
            for slot in toMove {
                let item = simulation.items[slot]
                let position = drawnPosition(of: item)
                sprites[slot]?.position = position
                // Out of sight while another window covers the spot it lies on.
                sprites[slot]?.isHidden = item.isCovered
                restPositions[slot] = position
            }
        }
    }

    private func sprite(for slot: Int) -> CALayer {
        if let existing = sprites[slot] { return existing }
        let sprite = CALayer()
        sprite.actions = CALayer.noImplicitAnimations
        layer.addSublayer(sprite)
        sprites[slot] = sprite
        return sprite
    }

    private func startFalling(_ slot: Int) {
        let item = simulation.items[slot]
        let sprite = sprite(for: slot)
        sprite.removeAllAnimations()
        if !look.images.isEmpty { sprite.contents = look.images[item.variant % look.images.count] }
        sprite.bounds = CGRect(x: 0, y: 0, width: item.size, height: item.size)
        sprite.opacity = 1
        sprite.isHidden = false
        sprite.setAffineTransform(.identity)
        generations[slot] = item.generation
        shown[slot] = .falling

        startPath(for: sprite, slot: slot)
        startTumbling(sprite, character: item.character)
    }

    private func startPath(for sprite: CALayer, slot: Int) {
        let path = simulation.futurePath(ofSlot: slot, interval: Self.pathSampling)
        sprite.removeAnimation(forKey: Self.pathKey)
        guard path.count >= 2 else {
            sprite.position = path.first ?? simulation.items[slot].position
            return
        }
        let animation = CAKeyframeAnimation(keyPath: "position")
        animation.values = path.map { NSValue(point: $0) }
        animation.calculationMode = .linear
        animation.duration = Double(path.count - 1) * Double(Self.pathSampling)
        animation.beginTime = clock.layerTime(for: simulation.time)
        animation.preferredFrameRateRange = frameRateRange
        sprite.position = path[path.count - 1]
        sprite.add(animation, forKey: Self.pathKey)
    }

    /// Two repeating motions: rocking from side to side, and turning edge-on and back.
    /// `character` is the item's own number from 0 to 1, so no two tumble quite alike.
    private func startTumbling(_ sprite: CALayer, character: CGFloat) {
        func pick(_ range: ClosedRange<CGFloat>, _ t: CGFloat) -> CGFloat {
            range.lowerBound + (range.upperBound - range.lowerBound) * t
        }
        let other = (character * 7.3).truncatingRemainder(dividingBy: 1)
        let now = clock.now

        let angle = pick(look.rock, character)
        let lean = (other - 0.5) * 1.2
        let rock = CABasicAnimation(keyPath: "transform.rotation.z")
        rock.fromValue = lean - angle
        rock.toValue = lean + angle
        rock.duration = Double(pick(look.rockPeriod, other))
        rock.autoreverses = true
        rock.repeatCount = .infinity
        rock.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        rock.beginTime = now - rock.duration * Double(character)
        rock.preferredFrameRateRange = frameRateRange
        sprite.add(rock, forKey: Self.rockKey)

        let turn = CABasicAnimation(keyPath: "transform.scale.x")
        turn.fromValue = 1
        turn.toValue = look.edgeOn
        turn.duration = Double(pick(look.turnPeriod, character))
        turn.autoreverses = true
        turn.repeatCount = .infinity
        turn.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        turn.beginTime = now - turn.duration * Double(other)
        turn.preferredFrameRateRange = frameRateRange
        sprite.add(turn, forKey: Self.turnKey)
    }

    /// Lays an item down where it landed: flat-on, at its own slight angle.
    private func settle(_ slot: Int) {
        let item = simulation.items[slot]
        let sprite = sprite(for: slot)
        sprite.removeAllAnimations()
        let position = drawnPosition(of: item)
        sprite.isHidden = item.isCovered
        sprite.opacity = 1
        sprite.position = position
        // Lying down: seen nearly edge-on from the side, so squashed, and tilted a little.
        sprite.setAffineTransform(
            CGAffineTransform(rotationAngle: .pi / 2 + item.restAngle).scaledBy(x: 0.42, y: 1)
        )
        shown[slot] = .resting
        restPositions[slot] = position
    }

    /// A settled item that has had its time fades away rather than vanishing.
    private func fade(_ slot: Int) {
        guard let sprite = sprites[slot] else { return }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = 1
        animation.toValue = 0
        animation.duration = Self.fadeDuration
        animation.beginTime = clock.now
        sprite.opacity = 0
        sprite.add(animation, forKey: Self.fadeKey)
        shown[slot] = .nothing
    }

    private func restartPaths() {
        CALayer.withoutAnimation {
            for slot in simulation.items.indices where shown[slot] == .falling {
                guard let sprite = sprites[slot], simulation.items[slot].isAlive else { continue }
                startPath(for: sprite, slot: slot)
            }
        }
        sync()
    }
}
