import AppKit
import QuartzCore
import SnowCore

/// Draws a `SnowSimulation` with Core Animation.
///
/// All of the behaviour lives in `SnowSimulation`. A particle's whole path is known the moment it
/// appears, so each one becomes a small layer that is given its path once; the system then moves it
/// at the display's refresh rate with no further work from this app. This class only has to start a
/// layer when a particle appears, hide it when the simulation says it landed, and redraw a pile's
/// outline when the pile changes shape.
@MainActor
final class SnowEffect: EffectEngine, WinterExtras {
    let layer = CALayer()

    private var simulation: SnowSimulation
    private let pileLayer = CALayer()
    private let dotLayer = CALayer()
    /// Marks left by snowballs, and the snowplough, drawn in front of the falling snow.
    private let extrasLayer = CALayer()
    private let dotImage: CGImage?
    private let snowballImage = Artwork.snowball()
    private let splatImage = Artwork.splat()
    private let ploughImage = Artwork.snowplough()

    /// A mark a snowball left, and when (in simulation time) it has finished fading.
    private var splats: [(layer: CALayer, gone: CGFloat)] = []
    private var ploughLayer: CALayer?
    /// The run of the snowplough the layer is showing.
    private var shownPloughRun = 0
    private var ploughLayerGone: CGFloat = 0
    private var lastPloughTime: CGFloat = -1000
    var ploughsAutomatically = true
    /// Which slots currently hold a snowball, which is drawn with a different picture.
    private var dotIsSnowball: [Bool]

    /// The layer for each particle slot, created the first time the slot is used.
    private var dots: [CALayer?]
    /// The particle generation each layer was last started for.
    private var dotGenerations: [UInt32]
    /// Whether each slot's layer is currently on its way down the screen.
    private var dotIsShowing: [Bool]

    private struct PileShape {
        let container: CALayer
        let snow: CAShapeLayer
        let rim: CAShapeLayer
        /// Where the pile was last placed; kept here so an unchanged pile is not re-sent to the compositor.
        var position = CGPoint(x: CGFloat.infinity, y: CGFloat.infinity)
        var revision = -1
        var disturbance = -1
        var lastBuild: CGFloat = -1
    }

    private var pileShapes: [Surface.Owner: PileShape] = [:]

    /// Keeps the simulation in step with the layer's clock, so pausing the layer pauses the snow exactly.
    private let clock: LayerClock
    private var frameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)

    /// Outlines of growing piles are redrawn at most this often; growth is slow, so more would be wasted work.
    /// A pile that was just disturbed is redrawn straight away.
    private static let pileInterval: CGFloat = 0.5
    /// The dot's bright core is about half the width of its image.
    private static let dotScale: CGFloat = 1.9
    /// How finely paths are sampled, in seconds. Flakes drift gently; clumps curve quickly.
    private static let flakeSampling: CGFloat = 0.25
    private static let clumpSampling: CGFloat = 1.0 / 30.0
    private static let snowballSampling: CGFloat = 1.0 / 60.0
    private static let pathKey = "path"

    /// Sideways speed a full wind setting gives the snow, in points per second.
    private static let fullWind: CGFloat = 90

    init(size: CGSize) {
        var configuration = SnowSimulation.Configuration()
        // Testing aid: SNOWDRIFT_ACCUMULATION=5 makes piles build five times faster.
        if let boost = ProcessInfo.processInfo.environment["SNOWDRIFT_ACCUMULATION"].flatMap(Double.init), boost > 0 {
            configuration.flakeArea *= CGFloat(boost)
        }
        simulation = SnowSimulation(size: size, configuration: configuration)
        clock = LayerClock(layer: layer)
        dotImage = Artwork.snowDot()
        dots = Array(repeating: nil, count: simulation.particles.count)
        dotGenerations = Array(repeating: 0, count: simulation.particles.count)
        dotIsShowing = Array(repeating: false, count: simulation.particles.count)
        dotIsSnowball = Array(repeating: false, count: simulation.particles.count)

        for sublayer in [layer, pileLayer, dotLayer, extrasLayer] {
            sublayer.actions = CALayer.noImplicitAnimations
            sublayer.frame = CGRect(origin: .zero, size: size)
        }
        // Piles first, so falling snow passes in front of them.
        layer.addSublayer(pileLayer)
        layer.addSublayer(dotLayer)
        layer.addSublayer(extrasLayer)
    }

    // MARK: - WinterExtras

    func throwSnowball(at point: CGPoint) {
        simulation.throwSnowball(to: point)
        sync()
    }

    @discardableResult
    func sendSnowplough() -> Bool {
        let sent = simulation.sendPlough()
        if sent {
            lastPloughTime = simulation.time
            syncExtras()
        }
        return sent
    }

    /// The Dock is cleared when the snow on it is this deep, but not more often than every so many seconds.
    private static let ploughWhenFullness: CGFloat = 0.7
    private static let ploughRestTime: CGFloat = 90

    // MARK: - EffectEngine

    var intensity: Double {
        get { Double(simulation.configuration.intensity) }
        set { simulation.configuration.intensity = CGFloat(newValue) }
    }

    var particleLimit: Int {
        get { simulation.configuration.flakeLimit }
        set { simulation.configuration.flakeLimit = newValue }
    }

    var wind: Double = 0.1 {
        didSet {
            simulation.setWind(CGFloat(wind) * Self.fullWind)
            // Flakes already in the air were given a new course; hand the system their new paths.
            sync()
        }
    }

    let updatesPerSecond = 30

    var framesPerSecond = 60 {
        didSet {
            // Applies to particles started from now on; the rest finish within seconds.
            let rate = Float(framesPerSecond)
            frameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
        }
    }

    var contentsScale: CGFloat = 2 {
        didSet {
            for shape in pileShapes.values {
                shape.snow.contentsScale = contentsScale
                shape.rim.contentsScale = contentsScale
            }
        }
    }

    func resize(to size: CGSize) {
        simulation.resize(to: size)
        withoutAnimation {
            for sublayer in [layer, pileLayer, dotLayer, extrasLayer] {
                sublayer.frame = CGRect(origin: .zero, size: size)
            }
        }
    }

    func surfacesDidChange(_ surfaces: [Surface], velocities: [Surface.Owner: CGVector]) {
        simulation.setSurfaces(surfaces, velocities: velocities)
        // Snow knocked off a pile should be seen falling at once, not at the next wake-up.
        sync()
    }

    func advance() {
        var behind = clock.lag(behind: simulation.time)
        if behind > 1 || behind < -0.1 {
            // The app was held up for a long moment. Carry on from here rather than racing to catch up,
            // and give every particle its path again so layers and simulation agree.
            clock.realign(to: simulation.time)
            restartPaths()
            return
        }
        while behind > 0.0005 {
            let step = min(behind, 0.05)
            simulation.step(deltaTime: CGFloat(step))
            behind -= step
        }
        if ploughsAutomatically, simulation.plough == nil,
           simulation.time - lastPloughTime > Self.ploughRestTime,
           simulation.fullness(of: .dock) > Self.ploughWhenFullness {
            sendSnowplough()
        }
        sync()
        syncExtras()
    }

    func setPaused(_ paused: Bool) {
        clock.setPaused(paused)
    }

    func reset() {
        simulation.reset()
        sync()
        withoutAnimation {
            splats.forEach { $0.layer.removeFromSuperlayer() }
            splats.removeAll()
            ploughLayer?.removeFromSuperlayer()
            ploughLayer = nil
        }
    }

    func prewarm() {
        simulation.prewarm()
        sync()
    }

    var debugSummary: String {
        let area = Int(simulation.totalPileArea)
        return "particles=\(simulation.liveCount) flakes=\(simulation.flakeCount)/\(simulation.targetFlakeCount) "
            + "surfaces=\(simulation.surfaces.count) piles=\(simulation.piles.count) pileArea=\(area)"
    }

    var debugDeviation: CGFloat {
        var worst: CGFloat = 0
        for (slot, particle) in simulation.particles.enumerated() where particle.isAlive {
            guard let shown = dots[slot]?.presentation()?.position else { continue }
            worst = max(worst, hypot(shown.x - particle.position.x, shown.y - particle.position.y))
        }
        return worst
    }

    /// Draws each layer where the system is currently showing it. Asking Core Animation to render the
    /// whole tree in software takes seconds and blocks the app, so this draws the same things directly.
    func debugDraw(in context: CGContext) {
        for shape in pileShapes.values {
            let origin = shape.container.position
            for part in [shape.rim, shape.snow] {
                guard let path = part.path, let color = part.fillColor else { continue }
                context.saveGState()
                context.translateBy(x: origin.x + part.position.x, y: origin.y + part.position.y)
                context.addPath(path)
                context.setFillColor(color)
                context.fillPath()
                context.restoreGState()
            }
        }

        for slot in dots.indices where dotIsShowing[slot] {
            guard let dot = dots[slot], let image = dotIsSnowball[slot] ? snowballImage : dotImage else { continue }
            let shown = dot.presentation() ?? dot
            let side = shown.bounds.width * abs(shown.affineTransform().a)
            context.setAlpha(CGFloat(shown.opacity))
            context.draw(image, in: CGRect(
                x: shown.position.x - side / 2, y: shown.position.y - side / 2, width: side, height: side
            ))
        }
        for splat in splats {
            guard let splatImage else { continue }
            let shown = splat.layer.presentation() ?? splat.layer
            context.setAlpha(CGFloat(shown.opacity))
            context.draw(splatImage, in: CGRect(x: shown.position.x - 23, y: shown.position.y - 23, width: 46, height: 46))
        }
        if let ploughLayer, let ploughImage {
            let shown = ploughLayer.presentation() ?? ploughLayer
            let size = Artwork.snowploughSize
            let mirrored = ploughLayer.affineTransform().a < 0
            context.saveGState()
            context.setAlpha(CGFloat(shown.opacity))
            context.translateBy(x: shown.position.x, y: shown.position.y)
            if mirrored { context.scaleBy(x: -1, y: 1) }
            context.draw(ploughImage, in: CGRect(x: -size.width, y: 0, width: size.width, height: size.height))
            context.restoreGState()
        }
        context.setAlpha(1)
    }

    // MARK: - Keeping layers in step with the simulation

    private func withoutAnimation(_ changes: () -> Void) {
        CALayer.withoutAnimation(changes)
    }

    /// Every change to a layer is a message to the system's compositor, and sending one costs far more
    /// than deciding whether it is needed. So the cheap check comes first, and on most wake-ups
    /// only a handful of layers are touched.
    private func sync() {
        _ = clock.lag(behind: simulation.time) // Lines the clocks up on first use.
        let started = slotsToStart()
        let finished = slotsToHide()
        let pilesChanged = pilesNeedSync()
        guard !started.isEmpty || !finished.isEmpty || pilesChanged else { return }

        withoutAnimation {
            for slot in finished {
                dots[slot]?.isHidden = true
                dots[slot]?.removeAnimation(forKey: Self.pathKey)
                dotIsShowing[slot] = false
            }
            for slot in started { startDot(slot) }
            if pilesChanged { syncPiles() }
        }
    }

    /// Particles that have appeared since the last look.
    private func slotsToStart() -> [Int] {
        var slots: [Int] = []
        simulation.particles.withUnsafeBufferPointer { particles in
            for slot in particles.indices where particles[slot].isAlive {
                if !dotIsShowing[slot] || dotGenerations[slot] != particles[slot].generation {
                    slots.append(slot)
                }
            }
        }
        return slots
    }

    /// Particles that have landed or left the screen since the last look.
    private func slotsToHide() -> [Int] {
        var slots: [Int] = []
        simulation.particles.withUnsafeBufferPointer { particles in
            for slot in particles.indices where dotIsShowing[slot] && !particles[slot].isAlive {
                slots.append(slot)
            }
        }
        return slots
    }

    private func startDot(_ slot: Int) {
        let particle = simulation.particles[slot]

        let dot: CALayer
        if let existing = dots[slot] {
            dot = existing
        } else {
            dot = CALayer()
            dot.actions = CALayer.noImplicitAnimations
            dot.contents = dotImage
            dotLayer.addSublayer(dot)
            dots[slot] = dot
        }

        // A snowball has its own picture, drawn at its true size; flakes use the soft dot.
        let isSnowball = particle.kind == .snowball
        if isSnowball != dotIsSnowball[slot] || dot.contents == nil {
            dot.contents = isSnowball ? snowballImage : dotImage
            dotIsSnowball[slot] = isSnowball
        }
        let side = particle.diameter * (isSnowball ? 1 : Self.dotScale)
        dot.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        dot.opacity = Float(particle.opacity)
        dot.isHidden = false
        dotGenerations[slot] = particle.generation
        dotIsShowing[slot] = true
        startPath(for: dot, slot: slot, kind: particle.kind)

        dot.removeAnimation(forKey: Self.shrinkKey)
        if isSnowball {
            // Thrown from in front of the screen, it shrinks as it flies away from the viewer.
            let shrink = CABasicAnimation(keyPath: "transform.scale")
            shrink.fromValue = 1.9
            shrink.toValue = 0.8
            shrink.duration = Double(particle.lifetime)
            shrink.beginTime = clock.layerTime(for: particle.birthTime)
            shrink.preferredFrameRateRange = frameRateRange
            dot.add(shrink, forKey: Self.shrinkKey)
        }
    }

    // MARK: - Snowballs and the snowplough

    private static let shrinkKey = "shrink"
    private static let splatDuration: CGFloat = 2.4

    /// Shows what snowballs and the snowplough have been up to since the last look.
    private func syncExtras() {
        let impacts = simulation.drainImpacts()
        let expired = splats.contains { $0.gone <= simulation.time }
        let ploughChanged = (simulation.plough?.id ?? shownPloughRun) != shownPloughRun
        let ploughDone = ploughLayer != nil && simulation.plough == nil && simulation.time >= ploughLayerGone
        guard !impacts.isEmpty || expired || ploughChanged || ploughDone else { return }

        withoutAnimation {
            if expired {
                for splat in splats where splat.gone <= simulation.time { splat.layer.removeFromSuperlayer() }
                splats.removeAll { $0.gone <= simulation.time }
            }
            for point in impacts { addSplat(at: point) }
            if ploughDone {
                ploughLayer?.removeFromSuperlayer()
                ploughLayer = nil
            }
            if ploughChanged, let plough = simulation.plough { showPlough(plough) }
        }
    }

    /// A white mark where a snowball burst, which spreads quickly and then fades.
    private func addSplat(at point: CGPoint) {
        let splat = CALayer()
        splat.actions = CALayer.noImplicitAnimations
        splat.contents = splatImage
        splat.bounds = CGRect(x: 0, y: 0, width: 46, height: 46)
        splat.position = point
        splat.opacity = 0
        splat.setAffineTransform(CGAffineTransform(rotationAngle: .random(in: 0...(2 * .pi))))
        extrasLayer.addSublayer(splat)

        let now = clock.now
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0.95, 0.9, 0]
        fade.keyTimes = [0, 0.35, 1]
        fade.duration = Double(Self.splatDuration)
        fade.beginTime = now
        splat.add(fade, forKey: "fade")

        let spread = CABasicAnimation(keyPath: "transform.scale")
        spread.fromValue = 0.45
        spread.toValue = 1
        spread.duration = 0.12
        spread.beginTime = now
        splat.add(spread, forKey: "spread")

        splats.append((splat, simulation.time + Self.splatDuration))
    }

    /// Puts the snowplough on screen and sets it driving in step with the simulation's blade.
    private func showPlough(_ plough: SnowSimulation.Plough) {
        shownPloughRun = plough.id
        ploughLayer?.removeFromSuperlayer()
        guard let surface = simulation.surfaces.first(where: { $0.owner == plough.owner }) else { return }

        let truck = CALayer()
        truck.actions = CALayer.noImplicitAnimations
        truck.contents = ploughImage
        truck.bounds = CGRect(origin: .zero, size: Artwork.snowploughSize)
        // The picture faces right with its blade at the right-hand edge. Anchoring it there keeps the
        // blade exactly where the simulation is clearing; driving left, the picture is mirrored.
        let drivesRight = plough.toX > plough.fromX
        truck.anchorPoint = CGPoint(x: 1, y: 0)
        if !drivesRight { truck.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1)) }
        // It carries on a truck's length past the end, so it is seen driving off rather than vanishing.
        let overrun = Artwork.snowploughSize.width * (drivesRight ? 1 : -1)
        let start = CGPoint(x: plough.fromX, y: surface.y - 1)
        let end = CGPoint(x: plough.toX + overrun, y: surface.y - 1)
        let duration = Double(plough.duration) + Double(Artwork.snowploughSize.width / plough.speed)
        truck.position = end
        truck.opacity = 0
        extrasLayer.addSublayer(truck)

        let begin = clock.layerTime(for: plough.startTime)
        let drive = CABasicAnimation(keyPath: "position")
        drive.fromValue = NSValue(point: start)
        drive.toValue = NSValue(point: end)
        drive.duration = duration
        drive.beginTime = begin
        drive.preferredFrameRateRange = frameRateRange
        truck.add(drive, forKey: "drive")

        // Fades in as it sets off and out as it leaves.
        let appear = CAKeyframeAnimation(keyPath: "opacity")
        appear.values = [0, 1, 1, 0]
        appear.keyTimes = [0, NSNumber(value: min(0.35 / duration, 0.3)), NSNumber(value: max(1 - 0.35 / duration, 0.7)), 1]
        appear.duration = duration
        appear.beginTime = begin
        truck.add(appear, forKey: "appear")

        // A little bounce, as if over the icons.
        let bounce = CABasicAnimation(keyPath: "transform.translation.y")
        bounce.fromValue = 0
        bounce.toValue = 1.2
        bounce.duration = 0.16
        bounce.autoreverses = true
        bounce.repeatCount = .infinity
        truck.add(bounce, forKey: "bounce")

        ploughLayer = truck
        ploughLayerGone = plough.startTime + CGFloat(duration)
    }

    /// Hands the system the particle's whole remaining path, to animate without further help.
    private func startPath(for dot: CALayer, slot: Int, kind: SnowParticle.Kind) {
        let sampling = kind == .flake ? Self.flakeSampling : (kind == .snowball ? Self.snowballSampling : Self.clumpSampling)
        let path = simulation.futurePath(ofSlot: slot, interval: sampling)
        dot.removeAnimation(forKey: Self.pathKey)
        dot.removeAnimation(forKey: Self.shrinkKey)

        guard path.count >= 2 else {
            dot.position = path.first ?? simulation.particles[slot].position
            return
        }

        let animation = CAKeyframeAnimation(keyPath: "position")
        animation.values = path.map { NSValue(point: $0) }
        animation.calculationMode = .linear
        animation.duration = Double(path.count - 1) * Double(sampling)
        // Start from the simulation's own time, so the layer is exactly where the simulation says.
        animation.beginTime = clock.layerTime(for: simulation.time)
        animation.preferredFrameRateRange = frameRateRange

        // Once the path is finished the layer rests at its end, which is off the screen.
        dot.position = path[path.count - 1]
        dot.add(animation, forKey: Self.pathKey)
    }

    private func restartPaths() {
        withoutAnimation {
            for slot in simulation.particles.indices where simulation.particles[slot].isAlive && dotIsShowing[slot] {
                guard let dot = dots[slot] else { continue }
                startPath(for: dot, slot: slot, kind: simulation.particles[slot].kind)
            }
        }
        sync()
    }

    // MARK: - Piles

    /// Whether any pile has moved, changed shape enough to redraw, appeared or gone.
    private func pilesNeedSync() -> Bool {
        if pileShapes.count != simulation.piles.count { return true }
        for (owner, state) in simulation.piles {
            guard let shape = pileShapes[owner] else { return true }
            let position = CGPoint(x: state.surface.originX, y: state.surface.y)
            if shape.position != position || shape.disturbance != state.disturbance { return true }
            if shape.revision != state.revision, simulation.time - shape.lastBuild >= Self.pileInterval { return true }
        }
        return false
    }

    private func syncPiles() {
        for (owner, shape) in pileShapes where simulation.piles[owner] == nil {
            shape.container.removeFromSuperlayer()
            pileShapes[owner] = nil
        }

        for (owner, state) in simulation.piles {
            var shape = pileShapes[owner] ?? makePileShape()
            // A pile follows its window at once; only its outline waits for the next redraw.
            let position = CGPoint(x: state.surface.originX, y: state.surface.y)
            if shape.position != position {
                shape.container.position = position
                shape.position = position
            }

            let disturbed = shape.disturbance != state.disturbance
            let due = simulation.time - shape.lastBuild >= Self.pileInterval
            if disturbed || (shape.revision != state.revision && due) {
                let outline = Self.outline(of: state.pile, on: state.surface)
                shape.snow.path = outline
                shape.rim.path = outline
                shape.revision = state.revision
                shape.disturbance = state.disturbance
                shape.lastBuild = simulation.time
            }
            pileShapes[owner] = shape
        }
    }

    /// A pile is two filled shapes sharing one outline: white snow, and a cool rim peeking out above it.
    /// The rim keeps the snow readable where it sits against a white window.
    private func makePileShape() -> PileShape {
        func filledShape(_ color: NSColor) -> CAShapeLayer {
            let shape = CAShapeLayer()
            shape.actions = CALayer.noImplicitAnimations
            shape.fillColor = color.cgColor
            shape.strokeColor = nil
            shape.lineWidth = 0
            shape.contentsScale = contentsScale
            return shape
        }

        let rim = filledShape(NSColor(srgbRed: 0.72, green: 0.8, blue: 0.92, alpha: 0.9))
        rim.position = CGPoint(x: 0, y: 1.25)
        let snow = filledShape(NSColor(srgbRed: 0.985, green: 0.99, blue: 1, alpha: 0.97))

        let container = CALayer()
        container.actions = CALayer.noImplicitAnimations
        container.addSublayer(rim)
        container.addSublayer(snow)
        pileLayer.addSublayer(container)
        return PileShape(container: container, snow: snow, rim: rim)
    }

    /// Smooth outline of the visible parts of a pile, relative to the pile's column 0 on the edge.
    private static func outline(of pile: SnowPile, on surface: Surface) -> CGPath? {
        let path = CGMutablePath()
        let width = pile.configuration.columnWidth
        let heights = pile.heights
        let threshold: CGFloat = 0.4
        let base: CGFloat = -1 // Tuck slightly under the edge so no gap shows.

        // Averaging with the neighbours rounds off the bump each landed flake leaves.
        func smoothedHeight(_ index: Int) -> CGFloat {
            let left = index > 0 ? heights[index - 1] : 0
            let right = index + 1 < heights.count ? heights[index + 1] : 0
            return (left + 2 * heights[index] + right) / 4
        }

        func addRun(_ run: Range<Int>) {
            let left = CGFloat(run.lowerBound) * width
            let right = CGFloat(run.upperBound) * width

            path.move(to: CGPoint(x: left, y: base))
            path.addLine(to: CGPoint(x: left, y: 0))
            var previous = CGPoint(x: left, y: 0)
            for index in run {
                let point = CGPoint(x: (CGFloat(index) + 0.5) * width, y: smoothedHeight(index))
                path.addQuadCurve(
                    to: CGPoint(x: (previous.x + point.x) / 2, y: (previous.y + point.y) / 2),
                    control: previous
                )
                previous = point
            }
            let end = CGPoint(x: right, y: 0)
            path.addQuadCurve(to: CGPoint(x: (previous.x + end.x) / 2, y: previous.y / 2), control: previous)
            path.addLine(to: end)
            path.addLine(to: CGPoint(x: right, y: base))
            path.closeSubpath()
        }

        for stretch in surface.exposed {
            let columns = pile.columnRange(
                forLocalRange: (stretch.lowerBound - surface.originX)...(stretch.upperBound - surface.originX)
            )
            var runStart: Int?
            for index in columns {
                if heights[index] > threshold {
                    if runStart == nil { runStart = index }
                } else if let start = runStart {
                    addRun(start..<index)
                    runStart = nil
                }
            }
            if let start = runStart { addRun(start..<columns.upperBound) }
        }

        return path.isEmpty ? nil : path
    }
}
