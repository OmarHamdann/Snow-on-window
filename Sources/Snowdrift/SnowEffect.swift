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
    var options = EffectOptions() {
        didSet {
            if options.gusts != oldValue.gusts { applyWind() }
            simulation.configuration.icicles = options.ice
        }
    }

    // Ice: icicles under the windows, and frost in the corners of the screen.
    private let iceLayer = CALayer()
    private let frostLayer = CALayer()
    private let drips = Drips()
    private let powderImage = Artwork.powder()

    private struct IceShape {
        let container: CALayer
        let shape: CAShapeLayer
        var position = CGPoint(x: CGFloat.infinity, y: CGFloat.infinity)
        var revision = -1
        var disturbance = -1
    }

    private var iceShapes: [Surface.Owner: IceShape] = [:]
    /// Things in the air for a moment that are not snow: pieces of broken icicle, puffs of
    /// powder. Each is taken away once the simulation's clock passes `gone`.
    private var passing: [(layer: CALayer, gone: CGFloat)] = []

    private struct FrostCorner {
        let container: CALayer
        /// One layer for each step of its growth, nearest the corner first.
        let bands: [CALayer]
        var shown: [Float]
    }

    private var frostCorners: [FrostCorner] = []
    /// How much of the frost has grown, from 0 to 1, and when it was last looked at.
    private var frostCover: CGFloat = 0
    private var frostSeenAt: CGFloat = 0
    /// Frost grows out of each corner in this many steps.
    private static let frostBands = 10

    var topInset: CGFloat = 0 {
        didSet { if topInset != oldValue { rebuildFrost() } }
    }

    /// What the weather that took over is doing to the snow: nil while it is still snowing.
    private var aftermath: Aftermath?

    /// A snowman being put together: the plan, and the layers showing its three snowballs.
    private struct Building {
        var plan: SnowmanBuild
        /// The edge it is being built on: the bottom of the screen, or the Dock.
        var owner: Surface.Owner
        var variant: Int
        var balls: [CALayer]
    }
    private var buildings: [Building] = []
    private let snowballMarks = Artwork.snowballMarks()
    var onSnowmanBuilt: ((CGPoint, Int) -> Void)?
    var onSnowballStrike: ((CGPoint, CGVector, CGFloat) -> Void)?
    var onSquall: ((CGFloat) -> Void)?
    /// Whether the squall that is blowing now has been reported.
    private var squallReported = false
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
        /// How far the snow was last drawn slid along its edge.
        var slide: CGFloat = 0
        var revision = -1
        var disturbance = -1
        var lastBuild: CGFloat = -1
    }

    private var pileShapes: [Surface.Owner: PileShape] = [:]
    /// Where the top edge of each window being moved right now really is, frame by frame.
    private var followed: [Surface.Owner: CGPoint] = [:]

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

        for sublayer in [layer, frostLayer, pileLayer, iceLayer, dotLayer, extrasLayer, drips.layer] {
            sublayer.actions = CALayer.noImplicitAnimations
            sublayer.frame = CGRect(origin: .zero, size: size)
        }
        // Frost is on the glass, behind everything. Piles and icicles next, so falling snow
        // passes in front of them.
        layer.addSublayer(frostLayer)
        layer.addSublayer(pileLayer)
        layer.addSublayer(iceLayer)
        layer.addSublayer(dotLayer)
        layer.addSublayer(extrasLayer)
        layer.addSublayer(drips.layer)
    }

    // MARK: - WinterExtras

    func throwSnowball(at point: CGPoint) {
        simulation.throwSnowball(to: point)
        sync()
    }

    @discardableResult
    func clearSnow() -> Bool {
        guard simulation.totalPileArea > 1 else { return false }
        catchUp()
        simulation.thawSettled()
        sync()
        return true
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

    func gatherSnow(from owner: Surface.Owner, stretch: ClosedRange<CGFloat>) -> CGFloat {
        // The pile is redrawn at the next wake-up, a thirtieth of a second away at most.
        simulation.scoop(from: owner, stretch: stretch)
    }

    func snowDepth(on owner: Surface.Owner, at x: CGFloat) -> CGFloat {
        guard let state = simulation.piles[owner] else { return 0 }
        return state.pile.height(atLocalX: x - state.surface.originX)
    }

    /// How big a mark the pointer makes in the snow: about a fingertip.
    private static let fingerRadius: CGFloat = 4.5

    @discardableResult
    func pressSnow(from: CGPoint, to: CGPoint) -> CGFloat {
        let dx = to.x - from.x
        let dy = to.y - from.y
        // The pointer is only looked at now and then, so the mark is made all along the way it came.
        let steps = min(max(Int((hypot(dx, dy) / 3).rounded(.up)), 1), 160)
        // Going mostly along the edge it ploughs the snow ahead of it; going down it just presses.
        let push: CGFloat = abs(dx) > abs(dy) * 0.4 ? (dx > 0 ? 1 : -1) : 0
        var pressed: CGFloat = 0
        for step in 1...steps {
            let along = CGFloat(step) / CGFloat(steps)
            // The tip of the pointer is the lowest point of what is pressed in.
            pressed += simulation.press(
                at: CGPoint(x: from.x + dx * along, y: from.y + dy * along + Self.fingerRadius),
                radius: Self.fingerRadius, push: push
            )
        }
        // The pile is redrawn at the next wake-up, a thirtieth of a second away at most.
        return pressed
    }

    func puff(at point: CGPoint) {
        _ = clock.lag(behind: simulation.time)
        withoutAnimation { addSplat(at: point) }
    }

    func scatterSnow(ofBallWithRadius radius: CGFloat, at point: CGPoint, velocity: CGVector, onAnEdge: Bool) {
        // It breaks now, not at the last wake-up.
        catchUp()
        var chance = SystemRandomNumberGenerator()
        let pieces = SnowballBurst.pieces(radius: radius, velocity: velocity, onAnEdge: onAnEdge, using: &chance)
        // Everything the ball was made of comes back out of it.
        simulation.scatter(area: SnowballBurst.snow(inBallOfRadius: radius), at: point, pieces: pieces, mark: false)
        sync()
        // A bigger ball leaves a bigger mark.
        withoutAnimation { addSplat(at: point, size: min(max(radius * 3.6, 36), 110)) }
    }

    func kickUpSnow(from owner: Surface.Owner, stretch: ClosedRange<CGFloat>, share: CGFloat, speed: CGFloat) {
        catchUp()
        guard simulation.kickUp(from: owner, stretch: stretch, share: share, speed: speed) > 0 else { return }
        sync()
    }

    // MARK: - Building a snowman

    /// Room a snowman needs to be built, in points along an edge.
    private static let buildingRoom: CGFloat = 170

    /// How far apart snowmen are built, in points, when there is room to choose.
    private static let buildingGap: CGFloat = 84

    @discardableResult
    func buildSnowman(variant: Int, near x: CGFloat?, avoiding taken: [CGFloat]) -> Bool {
        // Along the bottom of the screen: on the bare ground, or on top of the Dock where the Dock
        // takes up most of it.
        var places: [(surface: Surface, stretch: ClosedRange<CGFloat>)] = []
        for surface in simulation.surfaces where surface.owner == .ground || surface.owner == .dock {
            for stretch in surface.exposed where stretch.upperBound - stretch.lowerBound >= Self.buildingRoom {
                places.append((surface, stretch))
            }
        }
        // The snowballs keep to the stretch, so on the Dock they never roll off its end.
        let edge: CGFloat = 16
        let margin = Self.buildingRoom / 2 - 10
        // Not where one stands already, nor where one is being built.
        let occupied = taken + buildings.map(\.plan.site.x)

        var chosen: (surface: Surface, stretch: ClosedRange<CGFloat>, x: CGFloat)?
        if let x {
            // As near to where it was asked for as there is room, stepping aside from other snowmen.
            var best: CGFloat = .infinity
            for step in 0...8 {
                for side: CGFloat in step == 0 ? [1] : [1, -1] {
                    let wanted = x + side * CGFloat(step) * Self.buildingGap
                    for place in places {
                        let spot = min(max(wanted, place.stretch.lowerBound + margin), place.stretch.upperBound - margin)
                        guard !occupied.contains(where: { abs($0 - spot) < Self.buildingGap - 4 }) else { continue }
                        let distance = abs(spot - x)
                        if distance < best {
                            best = distance
                            chosen = (place.surface, place.stretch, spot)
                        }
                    }
                }
                // Stepping further away can only find places further away.
                if chosen != nil { break }
            }
        }
        if chosen == nil {
            // Anywhere: wider stretches are likelier to be picked.
            let total = places.reduce(0) { $0 + ($1.stretch.upperBound - $1.stretch.lowerBound) }
            guard total > 0 else { return false }
            var pick = CGFloat.random(in: 0..<total)
            guard let place = places.first(where: { candidate in
                pick -= candidate.stretch.upperBound - candidate.stretch.lowerBound
                return pick < 0
            }) ?? places.last else { return false }
            // A few tries at a spot clear of the others; failing that, it shares.
            var spot = CGFloat.random(in: (place.stretch.lowerBound + margin)...(place.stretch.upperBound - margin))
            for _ in 0..<12 where occupied.contains(where: { abs($0 - spot) < Self.buildingGap - 4 }) {
                spot = .random(in: (place.stretch.lowerBound + margin)...(place.stretch.upperBound - margin))
            }
            chosen = (place.surface, place.stretch, spot)
        }
        guard let place = chosen else { return false }
        let site = CGPoint(x: place.x, y: place.surface.y)

        _ = clock.lag(behind: simulation.time)
        let plan = SnowmanBuild(
            site: site, startTime: simulation.time,
            within: (place.stretch.lowerBound + edge)...(place.stretch.upperBound - edge),
            startsFromLeft: Bool.random()
        )
        var balls: [CALayer] = []
        withoutAnimation {
            for index in plan.balls.indices { balls.append(makeRollingBall(index, of: plan)) }
        }
        buildings.append(Building(plan: plan, owner: place.surface.owner, variant: variant, balls: balls))
        return true
    }

    /// One snowball of a snowman in the making, with its whole roll and hop handed to the system.
    private func makeRollingBall(_ index: Int, of plan: SnowmanBuild) -> CALayer {
        let ball = plan.balls[index]
        let side = ball.finalRadius * 2 * (24.0 / 22.0)   // The picture has a little clear space around the ball.
        let holder = CALayer()
        holder.actions = CALayer.noImplicitAnimations
        holder.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        holder.contents = snowballImage
        holder.opacity = 0
        // The flecks turn; the light on the ball does not.
        let marks = CALayer()
        marks.actions = CALayer.noImplicitAnimations
        marks.frame = holder.bounds
        marks.contents = snowballMarks
        holder.addSublayer(marks)

        let duration = ball.settledAt - ball.rollStart
        let samples = max(2, Int((duration * 30).rounded(.up)))
        var places: [NSValue] = []
        var sizes: [NSNumber] = []
        var turns: [NSNumber] = []
        for sample in 0...samples {
            let state = plan.state(of: index, at: ball.rollStart + duration * CGFloat(sample) / CGFloat(samples))
            places.append(NSValue(point: state.center))
            sizes.append(NSNumber(value: Double(state.radius / ball.finalRadius)))
            turns.append(NSNumber(value: Double(state.angle)))
        }
        let first = plan.state(of: index, at: ball.rollStart)
        holder.position = first.center

        let travel = CAKeyframeAnimation(keyPath: "position")
        travel.values = places
        let growth = CAKeyframeAnimation(keyPath: "transform.scale")
        growth.values = sizes
        let appear = CAKeyframeAnimation(keyPath: "opacity")
        appear.values = [0, 1, 1]
        appear.keyTimes = [0, 0.06, 1]
        let whole = CAAnimationGroup()
        whole.animations = [travel, growth, appear]
        whole.duration = Double(duration)
        whole.beginTime = clock.layerTime(for: ball.rollStart)
        whole.fillMode = .forwards
        whole.isRemovedOnCompletion = false
        whole.preferredFrameRateRange = frameRateRange
        holder.add(whole, forKey: "roll")

        let spin = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        spin.values = turns
        spin.duration = Double(duration)
        spin.beginTime = whole.beginTime
        spin.fillMode = .forwards
        spin.isRemovedOnCompletion = false
        spin.preferredFrameRateRange = frameRateRange
        marks.add(spin, forKey: "spin")

        extrasLayer.addSublayer(holder)
        return holder
    }

    /// Moves the snowmen being built along: rolling balls gather the snow under them, and a finished
    /// one is handed over to stand on the desktop.
    private func advanceBuildings() {
        guard !buildings.isEmpty else { return }
        var finished: [Building] = []
        for building in buildings {
            for stretch in building.plan.rollingStretches(at: simulation.time) {
                simulation.scoop(from: building.owner, stretch: stretch)
            }
            if simulation.time >= building.plan.finishTime { finished.append(building) }
        }
        guard !finished.isEmpty else { return }
        buildings.removeAll { $0.plan.finishTime <= simulation.time }
        withoutAnimation {
            for building in finished {
                building.balls.forEach { $0.removeFromSuperlayer() }
                // A puff of snow as it is patted into shape.
                let site = building.plan.site
                addSplat(at: CGPoint(x: site.x, y: site.y + 58))
            }
        }
        for building in finished { onSnowmanBuilt?(building.plan.site, building.variant) }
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
        didSet { applyWind() }
    }

    /// Hands the simulation the steady wind and, if the wind is gusty, how hard its squalls blow:
    /// harder the windier it is, and enough to notice even when it is calm.
    private func applyWind() {
        let squall = options.gusts ? Self.fullWind * CGFloat(0.55 + 0.6 * abs(wind)) : 0
        simulation.setWind(CGFloat(wind) * Self.fullWind, squall: squall)
        // Flakes already in the air were given a new course; hand the system their new paths.
        sync()
    }

    /// Snow in the air and snow on the move are looked at thirty times a second. Once the snow
    /// has stopped and what is left only lies there, thawing or not, far less often will do.
    var updatesPerSecond: Int {
        guard aftermath != nil, simulation.liveCount == 0, buildings.isEmpty, passing.isEmpty else { return 30 }
        return simulation.hasMotion ? 30 : 6
    }

    var framesPerSecond = 60 {
        didSet {
            // Applies to particles started from now on; the rest finish within seconds.
            let rate = Float(framesPerSecond)
            frameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
        }
    }

    var contentsScale: CGFloat = 2 {
        didSet {
            drips.contentsScale = contentsScale
            for shape in pileShapes.values {
                shape.snow.contentsScale = contentsScale
                shape.rim.contentsScale = contentsScale
            }
            for shape in iceShapes.values { shape.shape.contentsScale = contentsScale }
            for corner in frostCorners {
                for band in corner.bands {
                    band.sublayers?.forEach { $0.contentsScale = contentsScale }
                }
            }
        }
    }

    func resize(to size: CGSize) {
        simulation.resize(to: size)
        withoutAnimation {
            for sublayer in [layer, frostLayer, pileLayer, iceLayer, dotLayer, extrasLayer, drips.layer] {
                sublayer.frame = CGRect(origin: .zero, size: size)
            }
        }
        rebuildFrost()
    }

    func surfacesDidChange(_ surfaces: [Surface], velocities: [Surface.Owner: CGVector]) {
        // Where the windows are is true of this moment, not of the last wake-up. How hard a window
        // was jerked is worked out from when its readings came, so the simulation is brought up
        // to the present before it is told.
        catchUp()
        simulation.setSurfaces(surfaces, velocities: velocities)
        // Snow knocked off a pile should be seen falling at once, not at the next wake-up.
        sync()
    }

    func follow(_ owner: Surface.Owner, to origin: CGPoint?) {
        guard followed[owner] != origin else { return }
        followed[owner] = origin
        // What hangs under the window goes where the window goes, as what lies on top of it does.
        if var ice = iceShapes[owner], let row = simulation.ice.rows[owner] {
            let position = icePosition(of: row, owner: owner)
            if ice.position != position {
                ice.container.position = position
                ice.position = position
                iceShapes[owner] = ice
            }
        }
        guard var shape = pileShapes[owner], let state = simulation.piles[owner] else { return }
        let position = origin ?? CGPoint(x: state.surface.originX, y: state.surface.y)
        guard shape.position != position else { return }
        // The container animates nothing by itself, so this is one plain change per frame.
        shape.container.position = position
        shape.position = position
        pileShapes[owner] = shape
    }

    func eavesDidChange(_ eaves: [Eave], velocities: [Surface.Owner: CGVector]) {
        // Told straight after the surfaces, so the simulation is already at the present.
        simulation.setEaves(eaves, velocities: velocities)
        sync()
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
            // The app was held up for a long moment. Carry on from here rather than racing to catch up,
            // and give every particle its path again so layers and simulation agree.
            clock.realign(to: simulation.time)
            restartPaths()
            return
        }
        if ploughsAutomatically, simulation.plough == nil,
           simulation.time - lastPloughTime > Self.ploughRestTime,
           simulation.fullness(of: .dock) > Self.ploughWhenFullness {
            sendSnowplough()
        }
        advanceBuildings()
        advanceFrost()
        reportSquall()
        sync()
        syncExtras()
    }

    /// Tells whoever is listening when a squall reaches its height: once for each squall.
    private func reportSquall() {
        let peak = simulation.configuration.squall
        guard peak > 0 else {
            squallReported = false
            return
        }
        let blowing = simulation.squallNow
        if abs(blowing) >= peak * 0.7 {
            guard !squallReported else { return }
            squallReported = true
            Narrator.say("snow: a squall at its height, blowing at \(Int(blowing))")
            onSquall?(blowing)
        } else if abs(blowing) < peak * 0.3 {
            squallReported = false
        }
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
            // A snowman only half built when the snow is cleared is abandoned.
            buildings.forEach { $0.balls.forEach { $0.removeFromSuperlayer() } }
            buildings.removeAll()
            passing.forEach { $0.layer.removeFromSuperlayer() }
            passing.removeAll()
        }
        drips.reset()
        frostCover = 0
        showFrost()
        aftermath = nil
        simulation.thawRate = 0
        simulation.iceMeltRate = 0
    }

    func prewarm() {
        simulation.prewarm()
        sync()
    }

    var debugSummary: String {
        let area = Int(simulation.totalPileArea)
        return "particles=\(simulation.liveCount) flakes=\(simulation.flakeCount)/\(simulation.targetFlakeCount) "
            + "surfaces=\(simulation.surfaces.count) piles=\(simulation.piles.count) pileArea=\(area)"
            + (simulation.configuration.squall > 0 ? " gust=\(Int(simulation.squallNow))" : "")
            + (simulation.isThawing ? " thawing" : "")
            + (buildings.isEmpty ? "" : " building=\(buildings.count)")
            + " icicles=\(Int(simulation.ice.totalLength)) frost=\(Int((frostCover * 100).rounded()))"
            + " drips=\(drips.count(at: clock.now))"
            + (aftermath == nil ? "" : " stopped" + (simulation.thawRate > 0 ? " melting" : ""))
    }

    func debugTrigger(_ name: String) -> Bool {
        switch name {
        case "avalanche":
            catchUp()
            let started = simulation.startDeepestAvalanche()
            sync()
            return started
        case "icicles", "icicles-half":
            catchUp()
            simulation.layDownIce(share: name == "icicles" ? 1 : 0.5)
            sync()
            return true
        case "frost":
            frostCover = 1
            frostSeenAt = simulation.time
            showFrost()
            return true
        case "squall":
            // Says a squall is blowing now, the way the wind is set, without changing the wind.
            let peak = max(simulation.configuration.squall, Self.fullWind * 0.55)
            onSquall?(simulation.configuration.baseWind < 0 ? -peak : peak)
            return true
        default:
            return false
        }
    }

    func debugLayDown(depth: CGFloat) {
        simulation.layDown(depth: depth)
        sync()
    }

    func debugLines() -> [String] {
        let piles = simulation.piles.map { owner, state -> String in
            let surface = state.surface
            let showing = surface.exposed.map { "\(Int($0.lowerBound))...\(Int($0.upperBound))" }.joined(separator: " ")
            return "pile \(owner): x=\(Int(surface.originX)) y=\(Int(surface.y)) width=\(Int(surface.width)) "
                + "showing=[\(showing)] area=\(Int(state.pile.totalArea)) visible=\(Int(state.visibleArea))"
                + " full=\(Int((state.fullness * 100).rounded()))%"
                + (state.isInMotion ? " moving" : "") + (state.isSliding ? " avalanche" : "")
        }.sorted()
        let ice = simulation.ice.rows.map { owner, state -> String in
            let hanging = state.row.icicles.filter { $0.length >= 1 }.count
            return "icicles \(owner): x=\(Int(state.eave.originX)) y=\(Int(state.eave.y)) count=\(hanging) "
                + String(format: "longest=%.1f", Double(state.row.longestNow))
                + (state.isInMotion ? " moving" : "")
        }.sorted()
        return piles + ice
    }

    func debugWatch(_ owner: Surface.Owner) -> String? {
        guard let state = simulation.piles[owner], let shape = pileShapes[owner] else { return nil }
        let drawn = (shape.container.presentation() ?? shape.container).position
        var clumps = 0
        for particle in simulation.particles where particle.isAlive && particle.kind == .clump { clumps += 1 }
        let row = simulation.ice.rows[owner]
        return String(
            format: "x=%.1f y=%.1f edgeX=%.1f edgeY=%.1f area=%.0f visible=%.0f clumps=%d slipping=%d icicles=%d longest=%.1f",
            Double(drawn.x), Double(drawn.y), Double(state.surface.originX), Double(state.surface.y),
            Double(state.pile.totalArea), Double(state.visibleArea), clumps, state.load.isSlipping ? 1 : 0,
            row?.row.icicles.filter { $0.length >= 1 }.count ?? 0, Double(row?.row.longestNow ?? 0)
        )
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
        drawFrost(in: context)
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
        for shape in iceShapes.values {
            guard let path = shape.shape.path else { continue }
            context.saveGState()
            context.translateBy(x: shape.container.position.x, y: shape.container.position.y)
            Self.drawIce(path, in: context)
            context.restoreGState()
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
        for building in buildings {
            for ball in building.balls {
                guard let snowballImage, let shown = ball.presentation(), shown.opacity > 0.01 else { continue }
                let side = shown.bounds.width * abs(shown.affineTransform().a)
                let box = CGRect(x: -side / 2, y: -side / 2, width: side, height: side)
                context.saveGState()
                context.setAlpha(CGFloat(shown.opacity))
                context.translateBy(x: shown.position.x, y: shown.position.y)
                context.draw(snowballImage, in: box)
                if let snowballMarks, let marks = ball.sublayers?.first?.presentation() {
                    context.concatenate(marks.affineTransform())
                    context.draw(snowballMarks, in: box)
                }
                context.restoreGState()
            }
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
        for item in passing {
            guard let shown = item.layer.presentation(), shown.opacity > 0.01 else { continue }
            context.saveGState()
            context.setAlpha(CGFloat(shown.opacity))
            context.translateBy(x: shown.position.x, y: shown.position.y)
            context.concatenate(shown.affineTransform())
            if let piece = item.layer as? CAShapeLayer, let path = piece.path {
                Self.drawIce(path, in: context)
            } else if let powderImage {
                let side = shown.bounds.width
                context.draw(powderImage, in: CGRect(x: -side / 2, y: -side / 2, width: side, height: side))
            }
            context.restoreGState()
        }
        context.setAlpha(1)
        drips.debugDraw(in: context, at: clock.now)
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
        let iceChanged = iceNeedsSync()
        guard !started.isEmpty || !finished.isEmpty || pilesChanged || iceChanged else { return }

        withoutAnimation {
            for slot in finished {
                dots[slot]?.isHidden = true
                dots[slot]?.removeAnimation(forKey: Self.pathKey)
                dotIsShowing[slot] = false
            }
            for slot in started { startDot(slot) }
            if pilesChanged { syncPiles() }
            if iceChanged { syncIce() }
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
        // Whatever a thrown snowball came down on is told last, once the layers are in order:
        // being hit may well send more snow flying.
        let strikes = simulation.drainStrikes()
        defer {
            for strike in strikes { onSnowballStrike?(strike.point, strike.velocity, strike.radius) }
        }
        let impacts = simulation.drainImpacts()
        syncPassing()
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
    private func addSplat(at point: CGPoint, size: CGFloat = 46) {
        let splat = CALayer()
        splat.actions = CALayer.noImplicitAnimations
        splat.contents = splatImage
        splat.bounds = CGRect(x: 0, y: 0, width: size, height: size)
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

    // MARK: - Icicles

    private static let iceFill = CGColor(srgbRed: 0.91, green: 0.96, blue: 1, alpha: 0.92)
    private static let iceEdge = CGColor(srgbRed: 0.56, green: 0.72, blue: 0.93, alpha: 0.9)
    private static let iceEdgeWidth: CGFloat = 0.6

    /// Where a row of icicles is drawn: under its window, wherever the window is in this frame.
    private func icePosition(of state: IceField.RowState, owner: Surface.Owner) -> CGPoint {
        let eave = state.eave
        if let origin = followed[owner], let surface = simulation.surfaces.first(where: { $0.owner == owner }) {
            // The top edge is what is followed; the underside is the window's height below it.
            return CGPoint(x: origin.x, y: origin.y - (surface.y - eave.y))
        }
        return CGPoint(x: eave.originX, y: eave.y)
    }

    private func iceNeedsSync() -> Bool {
        let rows = simulation.ice.rows
        if iceShapes.count != rows.count { return true }
        for (owner, state) in rows {
            guard let shape = iceShapes[owner] else { return true }
            if shape.revision != state.row.revision || shape.disturbance != state.disturbance { return true }
            if shape.position != icePosition(of: state, owner: owner) { return true }
        }
        return false
    }

    private func syncIce() {
        let rows = simulation.ice.rows
        for (owner, shape) in iceShapes where rows[owner] == nil {
            shape.container.removeFromSuperlayer()
            iceShapes[owner] = nil
        }
        for (owner, state) in rows {
            var shape = iceShapes[owner] ?? makeIceShape()
            let position = icePosition(of: state, owner: owner)
            if shape.position != position {
                shape.container.position = position
                shape.position = position
            }
            if shape.revision != state.row.revision || shape.disturbance != state.disturbance {
                shape.shape.path = Self.outline(of: state.row, under: state.eave)
                shape.revision = state.row.revision
                shape.disturbance = state.disturbance
            }
            iceShapes[owner] = shape
        }
    }

    private func makeIceShape() -> IceShape {
        let shape = CAShapeLayer()
        shape.actions = CALayer.noImplicitAnimations
        shape.fillColor = Self.iceFill
        shape.strokeColor = Self.iceEdge
        shape.lineWidth = Self.iceEdgeWidth
        shape.lineJoin = .round
        shape.contentsScale = contentsScale
        let container = CALayer()
        container.actions = CALayer.noImplicitAnimations
        container.addSublayer(shape)
        iceLayer.addSublayer(container)
        return IceShape(container: container, shape: shape)
    }

    /// Every icicle of a row that can be seen, hanging from y = 0 with the eave's left end at x = 0.
    private static func outline(of row: IcicleRow, under eave: Eave) -> CGPath? {
        let path = CGMutablePath()
        for icicle in row.icicles where icicle.length >= 1 {
            guard eave.exposed.contains(where: { $0.contains(eave.originX + icicle.x) }) else { continue }
            addIcicle(to: path, at: icicle.x, length: icicle.length, width: icicle.width, lean: icicle.lean)
        }
        return path.isEmpty ? nil : path
    }

    /// One icicle: wide at the root, drawn in to a point, its sides a little hollow.
    private static func addIcicle(to path: CGMutablePath, at x: CGFloat, length: CGFloat, width: CGFloat, lean: CGFloat) {
        let half = width / 2
        let tip = CGPoint(x: x + lean * length, y: -length)
        // Tucked slightly up behind the edge so no gap shows.
        path.move(to: CGPoint(x: x - half, y: 0.75))
        path.addLine(to: CGPoint(x: x + half, y: 0.75))
        path.addQuadCurve(to: tip, control: CGPoint(x: x + half * 0.4 + lean * length * 0.5, y: -length * 0.45))
        path.addQuadCurve(
            to: CGPoint(x: x - half, y: 0.75),
            control: CGPoint(x: x - half * 0.4 + lean * length * 0.5, y: -length * 0.45)
        )
        path.closeSubpath()
    }

    private static func drawIce(_ path: CGPath, in context: CGContext) {
        context.addPath(path)
        context.setFillColor(iceFill)
        context.fillPath()
        context.addPath(path)
        context.setStrokeColor(iceEdge)
        context.setLineWidth(iceEdgeWidth)
        context.strokePath()
    }

    // MARK: - Things in the air for a moment

    /// Shows what broke off, slid off or dripped since the last look, and takes away what has landed.
    private func syncPassing() {
        let powder = simulation.drainPowder()
        let shards = simulation.drainShards()
        let meltwater = simulation.drainMeltDrips()
        let iceDrips = simulation.drainIceDrips()
        let expired = passing.contains { $0.gone <= simulation.time }
        guard !powder.isEmpty || !shards.isEmpty || !meltwater.isEmpty || !iceDrips.isEmpty || expired else { return }

        withoutAnimation {
            if expired {
                for item in passing where item.gone <= simulation.time { item.layer.removeFromSuperlayer() }
                passing.removeAll { $0.gone <= simulation.time }
            }
            for burst in powder { addPowder(burst) }
            // A long row breaks into a great many pieces; past a point more would not be seen.
            for shard in shards.prefix(120) { launch(shard) }
        }
        let now = clock.now
        for drip in meltwater {
            drips.fall(
                from: drip.start, gravity: 1700, duration: drip.duration,
                lands: drip.lands, at: now, frameRate: frameRateRange
            )
        }
        for drip in iceDrips {
            drips.fall(
                from: drip.start, gravity: simulation.ice.configuration.gravity, duration: drip.duration,
                size: 0.85, lands: drip.lands, at: now, frameRate: frameRateRange
            )
        }
    }

    /// A piece of icicle on its way down. Its whole fall is known, so it is handed to the system once.
    private func launch(_ shard: IceField.Shard) {
        let piece = CAShapeLayer()
        piece.actions = CALayer.noImplicitAnimations
        piece.contentsScale = contentsScale
        piece.fillColor = Self.iceFill
        piece.strokeColor = Self.iceEdge
        piece.lineWidth = Self.iceEdgeWidth
        let path = CGMutablePath()
        Self.addIcicle(to: path, at: 0, length: shard.length, width: shard.width, lean: shard.lean)
        piece.path = path
        piece.opacity = 0 // Shown only by its animation.
        iceLayer.addSublayer(piece)

        let gravity = simulation.ice.configuration.gravity
        let duration = min(max(shard.duration, 0.05), 5)
        let samples = 8
        var places: [NSValue] = []
        for sample in 0...samples {
            let t = duration * CGFloat(sample) / CGFloat(samples)
            places.append(NSValue(point: CGPoint(
                x: shard.root.x + shard.velocity.dx * t,
                y: shard.root.y + shard.velocity.dy * t - gravity * t * t / 2
            )))
        }
        let fall = CAKeyframeAnimation(keyPath: "position")
        fall.values = places
        fall.calculationMode = .linear
        // Thrown sideways it turns over a little as it goes.
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = 0
        turn.toValue = Double(min(max(-shard.velocity.dx / 500, -1), 1) + .random(in: -0.15...0.15))
        let visible = CAKeyframeAnimation(keyPath: "opacity")
        visible.values = [1, 1]
        visible.keyTimes = [0, 1]
        let whole = CAAnimationGroup()
        whole.animations = [fall, turn, visible]
        whole.duration = Double(duration)
        whole.beginTime = clock.now
        whole.preferredFrameRateRange = frameRateRange
        piece.position = places[places.count - 1].pointValue
        piece.add(whole, forKey: "fall")
        passing.append((piece, simulation.time + duration + 0.05))

        // It breaks where it comes down.
        if shard.lands {
            addPuff(
                at: CGPoint(x: shard.landing.x, y: shard.landing.y + 3),
                size: min(max(shard.length * 0.9, 12), 26), drift: .zero, delay: duration, lasting: 0.45
            )
        }
    }

    /// Powder thrown up where a slide of snow is pouring over the end of an edge.
    private func addPowder(_ burst: SnowSimulation.Powder) {
        let count = 2 + Int((burst.weight * 2).rounded())
        for _ in 0..<count {
            addPuff(
                at: CGPoint(
                    x: burst.point.x + burst.direction * .random(in: 0...14),
                    y: burst.point.y + .random(in: -8...10)
                ),
                size: .random(in: 26...48) * (0.7 + 0.6 * burst.weight),
                drift: CGVector(dx: burst.direction * .random(in: 18...60), dy: .random(in: -34...12)),
                delay: 0, lasting: .random(in: 0.7...1.15)
            )
        }
    }

    /// One soft puff that swells, drifts and fades.
    private func addPuff(at point: CGPoint, size: CGFloat, drift: CGVector, delay: CGFloat, lasting: CGFloat) {
        let puff = CALayer()
        puff.actions = CALayer.noImplicitAnimations
        puff.contents = powderImage
        puff.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        let end = CGPoint(x: point.x + drift.dx, y: point.y + drift.dy)
        puff.position = end
        puff.opacity = 0
        extrasLayer.addSublayer(puff)

        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 0.9, 0]
        fade.keyTimes = [0, 0.22, 1]
        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: point)
        move.toValue = NSValue(point: end)
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)
        let swell = CABasicAnimation(keyPath: "transform.scale")
        swell.fromValue = 0.5
        swell.toValue = 1.25
        let whole = CAAnimationGroup()
        whole.animations = [fade, move, swell]
        whole.duration = Double(lasting)
        whole.beginTime = clock.now + Double(delay)
        whole.preferredFrameRateRange = frameRateRange
        puff.add(whole, forKey: "puff")
        passing.append((puff, simulation.time + delay + lasting + 0.05))
    }

    // MARK: - Frost

    private let frostSeed = UInt64.random(in: 1...UInt64.max)
    private static let frostCore = CGColor(srgbRed: 0.97, green: 0.99, blue: 1, alpha: 0.9)
    private static let frostRim = CGColor(srgbRed: 0.60, green: 0.75, blue: 0.94, alpha: 0.5)
    private static let frostRimWidth: CGFloat = 1.1
    private var frostPaths: [[CGPath]] = []

    /// How much frost the weather of the moment would grow, from 0 to 1.
    private var frostTarget: CGFloat {
        guard options.ice else { return 0 }
        if let aftermath { return aftermath == .keeps ? frostCover : 0 }
        if simulation.isThawing { return 0 }
        // By how heavy a fall was asked for, not by how much of it is drawn while saving power.
        return Frost.cover(forIntensity: options.strength)
    }

    /// Frost creeps: it is looked at twice a second, and that is plenty.
    private func advanceFrost() {
        let elapsed = simulation.time - frostSeenAt
        guard elapsed >= 0.5 else { return }
        frostSeenAt = simulation.time
        let before = frostCover
        let thawing = simulation.isThawing || simulation.thawRate > 0 || !options.ice
        // Switched off in the settings, it is gone in three seconds, not left to thaw for twelve.
        let hurry: CGFloat = options.ice ? 1 : 4
        frostCover = Frost.advance(frostCover, towards: frostTarget, by: min(elapsed, 2) * hurry, thawing: thawing)
        if frostCover != before { showFrost() }
    }

    /// Shows as much of the frost as has grown: the bands nearest each corner in full, the one
    /// it has reached in part, and nothing of those beyond.
    private func showFrost() {
        if frostCorners.isEmpty {
            guard frostCover > 0 else { return }
            buildFrost()
        }
        let count = CGFloat(Self.frostBands)
        withoutAnimation {
            for corner in frostCorners.indices {
                for band in frostCorners[corner].bands.indices {
                    let opacity = Float(min(max(frostCover * count - CGFloat(band), 0), 1))
                    guard abs(frostCorners[corner].shown[band] - opacity) > 0.004 else { continue }
                    frostCorners[corner].bands[band].opacity = opacity
                    frostCorners[corner].shown[band] = opacity
                }
            }
            if frostCover <= 0 {
                // All gone: nothing is kept for glass that is clear.
                frostCorners.forEach { $0.container.removeFromSuperlayer() }
                frostCorners.removeAll()
                frostPaths.removeAll()
            }
        }
    }

    /// The screen changed size, or the menu bar did: the frost is laid out afresh.
    private func rebuildFrost() {
        withoutAnimation {
            frostCorners.forEach { $0.container.removeFromSuperlayer() }
        }
        frostCorners.removeAll()
        frostPaths.removeAll()
        if frostCover > 0 { showFrost() }
    }

    /// Lays out the frost in all four corners, with nothing of it showing yet.
    private func buildFrost() {
        let size = layer.bounds.size
        guard size.width > 300, size.height > 300 else { return }
        let top = size.height - topInset
        let extent = CGSize(width: min(size.width * 0.21, 330), height: min(size.height * 0.27, 270))
        // The two upper corners, under the menu bar, are the larger. The lower ones are kept
        // small, clear of the Dock and of anything standing along the bottom.
        let corners: [(origin: CGPoint, flipX: CGFloat, flipY: CGFloat, scale: CGFloat)] = [
            (CGPoint(x: 0, y: top), 1, -1, 1), (CGPoint(x: size.width, y: top), -1, -1, 1),
            (CGPoint(x: 0, y: 0), 1, 1, 0.62), (CGPoint(x: size.width, y: 0), -1, 1, 0.62),
        ]
        withoutAnimation {
            for (index, corner) in corners.enumerated() {
                let pattern = FrostPattern(
                    extent: CGSize(width: extent.width * corner.scale, height: extent.height * corner.scale),
                    seed: frostSeed &+ UInt64(index) &* 7919
                )
                let container = CALayer()
                container.actions = CALayer.noImplicitAnimations
                container.position = corner.origin
                container.setAffineTransform(CGAffineTransform(scaleX: corner.flipX, y: corner.flipY))
                var bands: [CALayer] = []
                var paths: [CGPath] = []
                for strokes in pattern.bands(Self.frostBands) {
                    let path = Self.frostPath(strokes)
                    // White frost, on a cool rim so that it shows against a white window.
                    let rim = CAShapeLayer()
                    rim.fillColor = Self.frostRim
                    rim.strokeColor = Self.frostRim
                    rim.lineWidth = Self.frostRimWidth
                    rim.lineJoin = .round
                    let core = CAShapeLayer()
                    core.fillColor = Self.frostCore
                    core.strokeColor = nil
                    let band = CALayer()
                    band.actions = CALayer.noImplicitAnimations
                    band.opacity = 0
                    for part in [rim, core] {
                        part.actions = CALayer.noImplicitAnimations
                        part.contentsScale = contentsScale
                        part.path = path
                        band.addSublayer(part)
                    }
                    container.addSublayer(band)
                    bands.append(band)
                    paths.append(path)
                }
                frostLayer.addSublayer(container)
                frostCorners.append(FrostCorner(container: container, bands: bands, shown: Array(repeating: 0, count: bands.count)))
                frostPaths.append(paths)
            }
        }
    }

    /// The strokes of one band as shapes to fill: stems thickest, twigs finest.
    private static func frostPath(_ strokes: [FrostPattern.Stroke]) -> CGPath {
        let path = CGMutablePath()
        for stroke in strokes where stroke.points.count > 1 {
            let line = CGMutablePath()
            line.addLines(between: stroke.points)
            let width: CGFloat = stroke.order == 0 ? 1.7 : (stroke.order == 1 ? 1.15 : 0.8)
            path.addPath(line.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2))
        }
        return path
    }

    private func drawFrost(in context: CGContext) {
        for (index, corner) in frostCorners.enumerated() where index < frostPaths.count {
            context.saveGState()
            context.translateBy(x: corner.container.position.x, y: corner.container.position.y)
            context.concatenate(corner.container.affineTransform())
            for (band, path) in frostPaths[index].enumerated() where corner.shown[band] > 0.01 {
                context.setAlpha(CGFloat(corner.shown[band]))
                context.addPath(path)
                context.setFillColor(Self.frostRim)
                context.fillPath()
                context.addPath(path)
                context.setStrokeColor(Self.frostRim)
                context.setLineWidth(Self.frostRimWidth)
                context.strokePath()
                context.addPath(path)
                context.setFillColor(Self.frostCore)
                context.fillPath()
            }
            context.restoreGState()
        }
        context.setAlpha(1)
    }

    // MARK: - When the weather changes

    func windDown(under kind: EffectKind) {
        guard kind != .snow else { return }
        catchUp()
        let fate = Handover.snow(under: kind)
        aftermath = fate
        // No more falls. What is in the air comes down and settles like any other.
        simulation.configuration.intensity = 0
        if let seconds = fate.lifetime, seconds > 0 {
            // However deep it lies, the last of it goes in about that long.
            simulation.thawRate = max(simulation.deepestSnow, 3) / seconds
            let longest = simulation.ice.rows.values.map(\.row.longestNow).max() ?? 0
            simulation.iceMeltRate = max(longest, 6) / seconds
        } else {
            simulation.thawRate = 0
            simulation.iceMeltRate = 0
        }
        sync()
    }

    func revive() {
        guard aftermath != nil else { return }
        aftermath = nil
        simulation.thawRate = 0
        simulation.iceMeltRate = 0
    }

    var isSpent: Bool {
        guard let aftermath, aftermath != .keeps else { return false }
        return simulation.liveCount == 0 && simulation.totalPileArea < 1 && simulation.ice.isBare
            && frostCover <= 0 && buildings.isEmpty && passing.isEmpty && splats.isEmpty && ploughLayer == nil
            && drips.count(at: clock.now) == 0
    }

    // MARK: - Piles

    /// Whether any pile has moved, changed shape enough to redraw, appeared or gone.
    private func pilesNeedSync() -> Bool {
        if pileShapes.count != simulation.piles.count { return true }
        for (owner, state) in simulation.piles {
            guard let shape = pileShapes[owner] else { return true }
            let position = followed[owner] ?? CGPoint(x: state.surface.originX, y: state.surface.y)
            if shape.position != position || shape.disturbance != state.disturbance { return true }
            if shape.slide != state.offset { return true }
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
            // A pile follows its window at once; only its outline waits for the next redraw. While
            // the window is being moved it is where the window is in this frame, which is further
            // on than where the window was last read to be.
            let position = followed[owner] ?? CGPoint(x: state.surface.originX, y: state.surface.y)
            if shape.position != position {
                shape.container.position = position
                shape.position = position
            }
            // Snow sliding along its edge moves smoothly, not a column at a time.
            if shape.slide != state.offset {
                shape.snow.position = CGPoint(x: state.offset, y: 0)
                shape.rim.position = CGPoint(x: state.offset, y: Self.rimLift)
                shape.slide = state.offset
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

    /// How far the rim peeks out above the snow, in points.
    private static let rimLift: CGFloat = 1.25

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
        rim.position = CGPoint(x: 0, y: Self.rimLift)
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
