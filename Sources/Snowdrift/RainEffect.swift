import AppKit
import QuartzCore
import SnowCore

/// Draws a `RainField`, and the water the rain leaves lying about: a `RainWater`.
///
/// Every drop falls the same lane over and over, so each is one layer with one repeating animation,
/// and a second layer for the ring it leaves where it lands. Once started they need nothing more
/// from the app. Work is only done when a window moves, the wind changes, or a few drops are
/// given new lanes to keep the rain from looking fixed.
///
/// The water is a thin film on each window top and the Dock, drawn as one shape an edge and
/// redrawn a couple of times a second as it deepens, and a few puddles along the bottom of the
/// screen. Drips from the end of an edge are layers handed their fall once.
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
    /// Called as each stroke of lightning is shown, for the thunder that follows it.
    var onLightning: (() -> Void)?
    private var strikes = 0
    /// When the rain started, on the layer's clock: squalls keep time from here.
    private var startedAt: CFTimeInterval?
    /// The squall's push as it was last applied, in points per second.
    private var gust: CGFloat = 0

    // The water the rain leaves.
    private var water: RainWater
    private let puddleLayer = CALayer()
    private let filmLayer = CALayer()
    private let drips = Drips()

    private struct FilmShape {
        let container: CALayer
        let body: CAShapeLayer
        let shine: CAShapeLayer
        /// Where the film was last placed, and how far it was last drawn slid along its edge.
        var position = CGPoint(x: CGFloat.infinity, y: CGFloat.infinity)
        var slide: CGFloat = 0
        var revision = -1
        var disturbance = -1
        var lastBuild: CGFloat = -1
    }

    private var filmShapes: [Surface.Owner: FilmShape] = [:]
    /// Where the top edge of each window being moved right now really is, frame by frame.
    private var followed: [Surface.Owner: CGPoint] = [:]
    private var puddleShapes: [CALayer] = []
    private var shownPuddles = -1
    private var lastPuddleBuild: CGFloat = -1
    private let puddleImage = Artwork.puddle()
    private let frozenPuddleImage = Artwork.puddle(frozen: true)

    /// A paper boat on a puddle.
    private struct Boat {
        /// Where it floats: this is what sails.
        let carrier: CALayer
        /// Its picture, which rocks on the water.
        let hull: CALayer
        /// The middle of its puddle, by which the puddle is known again.
        let center: CGFloat
        /// Where it is bound for, from the middle of its puddle.
        var x: CGFloat
        var legEnds: CFTimeInterval
        var nextDrift: CFTimeInterval
        var nudgedAt: CFTimeInterval = -10
        /// Held fast in ice.
        var isStuck = false
        /// When it will have gone, once it has run aground.
        var goneAt: CFTimeInterval?
    }

    /// Inside the puddles' own layer, so that whatever fades them fades the boats too.
    private let boatLayer = CALayer()
    private var boats: [Int: Boat] = [:]
    private let boatImage = Artwork.paperBoat()
    private var boatPointer: CGPoint?
    private var boatGenerator = SystemRandomNumberGenerator()
    private(set) var boatsLaunched = 0
    /// No more than this many on one screen.
    private static let boatLimit = 3

    /// A duck and her ducklings, paddling to and fro on one puddle.
    private struct DuckLine {
        /// Which puddle, and where its middle is, by which it is known again.
        let index: Int
        let center: CGFloat
        /// How far from the middle of the puddle they go.
        var room: CGFloat
        /// When the duck was last at the left bank setting out, on the layer's clock.
        var setOut: CFTimeInterval
        /// The duck first, then each duckling: where each floats, and its picture inside.
        let carriers: [CALayer]
        /// When they will have gone, once the water has let them down.
        var goneAt: CFTimeInterval?
    }

    private var ducks: DuckLine?
    private let duckImage = Artwork.duck()
    private let ducklingImage = Artwork.duckling()
    var onSighting: ((Sighting) -> Void)?
    /// Whether the water is drawn as ice.
    private var looksFrozen = false
    /// Where each lane of rain ends, on which edge, and how many drops a second come down it.
    private var lanes: [(owner: Surface.Owner, x: CGFloat, rate: CGFloat)] = []

    /// What the weather that took over is doing to the water: nil while it is still raining.
    private var aftermath: Aftermath?
    /// When the last of the rain has faded from the sky, on the layer's clock.
    private var rainGoneAt: CFTimeInterval?
    /// When water that has turned to ice starts to go, and when it has gone, in the water's time.
    private var iceGoesAt: CGFloat?
    private var iceGoneAt: CGFloat?

    /// What is drawn on a rink: the dark of thin ice, the cracks in it, and a hole.
    private struct RinkMarks {
        let thin = CAShapeLayer()
        let cracks = CAShapeLayer()
        let hole = CAShapeLayer()
        var all: [CAShapeLayer] { [thin, cracks, hole] }
    }

    /// The frozen puddles that are wide enough to skate on, by which hollow each is.
    private var rinks: [Int: IceRink] = [:]
    private var rinkMarks: [Int: RinkMarks] = [:]
    /// The water's time up to which the rinks have been brought.
    private var rinkTime: CGFloat = 0
    /// Told when a rink has come or gone, or changed in what it will carry.
    var onRinksChanged: (() -> Void)?

    /// A film is drawn this much deeper than it is, to be seen at all: it is a few points of water.
    private static let filmLift: CGFloat = 1.5
    /// Films and puddles that are only deepening are redrawn at most this often.
    private static let waterInterval: CGFloat = 0.5
    /// Seconds the rain takes to thin out and stop when the weather changes.
    private static let stopDuration: CFTimeInterval = 1.4
    /// Seconds ice takes to fade once its time is up.
    private static let iceFade: CGFloat = 4

    /// Sideways speed a full wind setting gives the rain, in points per second.
    private static let fullWind: CGFloat = 420
    private static let splashDuration: Double = 0.28
    private static let streakWidth: CGFloat = 1.6
    private static let fallKey = "fall"
    private static let splashKey = "splash"

    init(size: CGSize) {
        field = RainField(size: size)
        water = RainWater(size: size)
        clock = LayerClock(layer: layer)
        for sublayer in [layer, puddleLayer, filmLayer, rippleLayer, streakLayer, drips.layer] {
            sublayer.actions = CALayer.noImplicitAnimations
            sublayer.frame = CGRect(origin: .zero, size: size)
        }
        boatLayer.actions = CALayer.noImplicitAnimations
        boatLayer.frame = CGRect(origin: .zero, size: size)
        // Above the puddles themselves, which are added under it as they form.
        boatLayer.zPosition = 1
        puddleLayer.addSublayer(boatLayer)
        // Water lies under the rain that is falling on it; drips fall in front of both.
        layer.addSublayer(puddleLayer)
        layer.addSublayer(filmLayer)
        layer.addSublayer(rippleLayer)
        layer.addSublayer(streakLayer)
        layer.addSublayer(drips.layer)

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

    /// Rain runs itself; this is only how often it notices that windows have moved, and how often
    /// the water it leaves is looked at. Water sliding along a window that was jerked from under
    /// it is the one thing that has to be kept up with.
    var updatesPerSecond: Int {
        if water.hasMotion { return 30 }
        // Nothing is left of it but the rinks, which change by the second at most.
        return aftermath != nil && !rinks.isEmpty && iceGoesAt == nil && iceGoneAt == nil && rainGoneAt == nil ? 1 : 5
    }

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

    var contentsScale: CGFloat = 2 {
        didSet {
            drips.contentsScale = contentsScale
            for shape in filmShapes.values {
                shape.body.contentsScale = contentsScale
                shape.shine.contentsScale = contentsScale
            }
        }
    }

    func resize(to size: CGSize) {
        field.resize(to: size)
        water.resize(to: size)
        CALayer.withoutAnimation {
            for sublayer in [layer, puddleLayer, filmLayer, rippleLayer, streakLayer, drips.layer, sheetLayer, boltLayer] {
                sublayer.frame = CGRect(origin: .zero, size: size)
            }
        }
        removeBoats()
        CALayer.withoutAnimation { boatLayer.frame = CGRect(origin: .zero, size: size) }
        sync()
        shownPuddles = -1
        syncWater()
    }

    func surfacesDidChange(_ surfaces: [Surface], velocities: [Surface.Owner: CGVector]) {
        // The falling rain takes the change in at its next wake-up. The water lying on a window
        // is told now: how hard the window was jerked is worked out from when its readings came.
        pendingSurfaces = surfaces
        catchUpWater()
        water.setSurfaces(surfaces, velocities: velocities)
        syncWater()
    }

    func follow(_ owner: Surface.Owner, to origin: CGPoint?) {
        guard followed[owner] != origin else { return }
        followed[owner] = origin
        guard var shape = filmShapes[owner], let state = water.films[owner] else { return }
        let position = origin ?? CGPoint(x: state.surface.originX, y: state.surface.y)
        guard shape.position != position else { return }
        shape.container.position = position
        shape.position = position
        filmShapes[owner] = shape
    }

    func advance() {
        if aftermath != nil {
            advanceAftermath()
            return
        }
        if let surfaces = pendingSurfaces {
            pendingSurfaces = nil
            field.setSurfaces(surfaces)
        }
        if options.gusts { applyWind() }
        // A few new lanes each time, so the whole pattern turns over every ten seconds or so.
        field.reseed(max(1, field.drops.count / 50))
        sync()
        refreshLanes()
        catchUpWater()
        syncWater()
        syncBoats()
        syncDucks()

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
        onLightning?()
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
        if name == "ice-thicken" {
            // Half a minute and more of cold, all at once.
            guard !rinks.isEmpty else { return false }
            var carries = false
            for (index, before) in rinks {
                var rink = before
                rink.advance(by: IceRink.thinFor)
                rinks[index] = rink
                drawRink(index)
                if rink.bears != before.bears { carries = true }
            }
            if carries { onRinksChanged?() }
            return true
        }
        if name == "ice-hit" {
            // A snowball on the middle of the widest rink.
            guard let rink = rinks.values.max(by: { $0.halfWidth < $1.halfWidth }) else { return false }
            strikeIce(at: CGPoint(x: rink.center + 6, y: groundLevel + 10), radius: 11)
            return true
        }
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
        removeRain()
        water.reset()
        drips.reset()
        removeBoats()
        CALayer.withoutAnimation {
            for shape in filmShapes.values { shape.container.removeFromSuperlayer() }
            for shape in puddleShapes { shape.removeFromSuperlayer() }
            for sublayer in [streakLayer, rippleLayer, filmLayer, puddleLayer] {
                sublayer.removeAllAnimations()
                sublayer.opacity = 1
            }
        }
        filmShapes.removeAll()
        puddleShapes.removeAll()
        removeRinks()
        shownPuddles = -1
        aftermath = nil
        rainGoneAt = nil
        iceGoesAt = nil
        iceGoneAt = nil
        looksFrozen = false
        water.isFrozen = false
        water.isDrying = false
    }

    /// Takes every falling drop out of the sky.
    private func removeRain() {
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
        var state = ""
        if aftermath != nil { state += streaks.isEmpty ? " stopped" : " stopping" }
        if water.isFrozen { state += " frozen" }
        if water.isDrying { state += " drying" }
        return "drops=\(streaks.count)/\(field.targetCount) splashing=\(splashing) surfaces=\(field.surfaces.count) "
            + "lightning=\(strikes) slant=\(Int(field.slant)) gust=\(Int(gust)) "
            + "water=\(Int(water.totalFilmArea)) puddles=\(Int(water.puddles.totalVolume)) "
            + (boats.isEmpty ? "" : "boats=\(boats.count) ")
            + (ducks.map { "ducks=\($0.carriers.count)@\(Int($0.center)) " } ?? "")
            + (rinks.isEmpty ? "" : "rinks=" + rinks.sorted { $0.key < $1.key }.map { _, rink in
                "\(Int(rink.center))±\(Int(rink.halfWidth))" + (rink.isBroken ? "(hole)" : (rink.isThin ? "(thin\(rink.cracks.isEmpty ? "" : ",cracked"))" : "(thick)"))
            }.joined(separator: ",") + " ")
            + "drips=\(drips.count(at: clock.now))" + state
    }

    func debugLayDown(depth: CGFloat) {
        catchUpWater()
        // A full film is three points deep; anything asked for beyond that runs off as it would.
        water.layDown(depth: depth)
        syncWater()
    }

    func debugLines() -> [String] {
        var lines = water.films.map { owner, state -> String in
            let surface = state.surface
            return "water \(owner): x=\(Int(surface.originX)) y=\(Int(surface.y)) width=\(Int(surface.width)) "
                + String(format: "area=%.0f visible=%.0f", Double(state.film.totalArea), Double(state.visibleArea))
                + (state.isInMotion ? " moving" : "")
        }.sorted()
        let showing = water.puddles.hollows.filter { $0.shownHalfWidth > 0 }
        if !showing.isEmpty {
            let widths = showing.map { "\(Int($0.center))±\(Int($0.shownHalfWidth))" }.joined(separator: " ")
            lines.append("puddles: \(widths)")
        }
        if !boats.isEmpty {
            let places = boats.sorted { $0.key < $1.key }.map { _, boat -> String in
                let shown = (boat.carrier.presentation() ?? boat.carrier).position
                let state = boat.goneAt != nil ? " aground" : (boat.isStuck ? " stuck" : "")
                return "\(Int(shown.x)),\(Int(shown.y)) bound for \(Int(boat.center + boat.x))\(state)"
            }
            lines.append("boats: " + places.joined(separator: " | "))
        }
        return lines
    }

    func debugWatch(_ owner: Surface.Owner) -> String? {
        guard let state = water.films[owner], let shape = filmShapes[owner] else { return nil }
        let drawn = (shape.container.presentation() ?? shape.container).position
        return String(
            format: "x=%.1f y=%.1f edgeX=%.1f edgeY=%.1f area=%.0f visible=%.0f drips=%d moving=%d",
            Double(drawn.x), Double(drawn.y), Double(state.surface.originX), Double(state.surface.y),
            Double(state.film.totalArea), Double(state.visibleArea), drips.count(at: clock.now), state.isInMotion ? 1 : 0
        )
    }

    /// Rain has no step-by-step simulation to drift from, so there is nothing to compare.
    var debugDeviation: CGFloat { 0 }

    func debugDraw(in context: CGContext) {
        drawWater(in: context)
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
        let rainShown = (streakLayer.presentation() ?? streakLayer).opacity
        for (index, streak) in streaks.enumerated() where index < field.drops.count {
            let presented = streak.presentation() ?? streak
            guard presented.opacity * rainShown > 0.01 else { continue }
            let drop = field.drops[index]
            let dx = drop.end.x - drop.start.x
            let dy = drop.end.y - drop.start.y
            let length = max(hypot(dx, dy), 1)
            let tail = CGPoint(
                x: presented.position.x - dx / length * drop.length,
                y: presented.position.y - dy / length * drop.length
            )
            context.setStrokeColor(CGColor(srgbRed: 0.8, green: 0.88, blue: 1, alpha: CGFloat(presented.opacity * rainShown)))
            context.setLineWidth(Self.streakWidth)
            context.move(to: tail)
            context.addLine(to: presented.position)
            context.strokePath()
        }
        for ripple in ripples {
            let presented = ripple.presentation() ?? ripple
            guard !ripple.isHidden, presented.opacity * rainShown > 0.01, let rippleImage else { continue }
            let scale = presented.affineTransform().a
            let width = presented.bounds.width * scale
            let height = presented.bounds.height * scale
            context.setAlpha(CGFloat(presented.opacity * rainShown))
            context.draw(rippleImage, in: CGRect(
                x: presented.position.x - width / 2, y: presented.position.y - height / 2, width: width, height: height
            ))
        }
        context.setAlpha(1)
        drips.debugDraw(in: context, at: clock.now)
    }

    // MARK: - Water

    /// Brings the water up to the present: the rain that has fallen since it was last looked at
    /// lands, and everything lying about settles, drips and dries.
    private func catchUpWater() {
        var behind = clock.lag(behind: water.time)
        guard behind <= 1, behind >= -0.1 else {
            // The app was held up for a long moment. Carry on from here.
            clock.realign(to: water.time)
            return
        }
        guard behind > 0.0005 else { return }
        if aftermath == nil { water.rain(lanes, for: CGFloat(behind)) }
        while behind > 0.0005 {
            let step = min(behind, 0.05)
            water.step(deltaTime: CGFloat(step))
            behind -= step
        }
    }

    /// Notes where every lane of rain ends, for the water to be told how much lands where.
    private func refreshLanes() {
        lanes.removeAll(keepingCapacity: true)
        for drop in field.drops {
            guard let owner = drop.landsOn else { continue }
            let cycle = drop.fallDuration + CGFloat(Self.splashDuration) + drop.pause
            guard cycle > 0.05 else { continue }
            lanes.append((owner, drop.end.x, 1 / cycle))
        }
    }

    /// Shows what the water has been up to since the last look: drips set off, films that have
    /// deepened or slid, puddles that have spread.
    private func syncWater() {
        let drops = water.drainDrops()
        let filmsChanged = filmsNeedSync()
        let puddlesChanged = shownPuddles != water.puddles.revision
            && (shownPuddles < 0 || water.time - lastPuddleBuild >= Self.waterInterval)
        guard !drops.isEmpty || filmsChanged || puddlesChanged else { return }

        CALayer.withoutAnimation {
            if filmsChanged { syncFilms() }
            if puddlesChanged { syncPuddles() }
        }
        let now = clock.now
        for drop in drops {
            drips.fall(
                from: drop.start, velocity: drop.velocity, gravity: water.configuration.gravity,
                duration: drop.duration, size: min(max((drop.area / 12).squareRoot(), 0.75), 1.9),
                lands: drop.lands, at: now, frameRate: frameRateRange
            )
        }
    }

    private func filmsNeedSync() -> Bool {
        if filmShapes.count != water.films.count { return true }
        for (owner, state) in water.films {
            guard let shape = filmShapes[owner] else { return true }
            let position = followed[owner] ?? CGPoint(x: state.surface.originX, y: state.surface.y)
            if shape.position != position || shape.disturbance != state.disturbance || shape.slide != state.offset {
                return true
            }
            if shape.revision != state.revision, water.time - shape.lastBuild >= Self.waterInterval { return true }
        }
        return false
    }

    private func syncFilms() {
        for (owner, shape) in filmShapes where water.films[owner] == nil {
            shape.container.removeFromSuperlayer()
            filmShapes[owner] = nil
        }
        for (owner, state) in water.films {
            var shape = filmShapes[owner] ?? makeFilmShape()
            // A film follows its window at once; only its outline waits for the next redraw.
            let position = followed[owner] ?? CGPoint(x: state.surface.originX, y: state.surface.y)
            if shape.position != position {
                shape.container.position = position
                shape.position = position
            }
            // Water sliding along its edge moves smoothly, not a column at a time.
            if shape.slide != state.offset {
                shape.body.position = CGPoint(x: state.offset, y: 0)
                shape.shine.position = CGPoint(x: state.offset, y: 0)
                shape.slide = state.offset
            }
            let disturbed = shape.disturbance != state.disturbance
            let due = water.time - shape.lastBuild >= Self.waterInterval
            if disturbed || (shape.revision != state.revision && due) {
                let outline = Self.outline(of: state.film, on: state.surface)
                shape.body.path = outline.body
                shape.shine.path = outline.shine
                shape.revision = state.revision
                shape.disturbance = state.disturbance
                shape.lastBuild = water.time
            }
            filmShapes[owner] = shape
        }
    }

    /// A film is a filled shape, and a line of light lying along the top of it.
    private func makeFilmShape() -> FilmShape {
        let body = CAShapeLayer()
        let shine = CAShapeLayer()
        for part in [body, shine] {
            part.actions = CALayer.noImplicitAnimations
            part.contentsScale = contentsScale
        }
        body.strokeColor = nil
        body.lineWidth = 0
        shine.fillColor = nil
        shine.lineWidth = 0.9
        shine.lineCap = .round
        shine.lineJoin = .round
        Self.style(body: body, shine: shine, frozen: looksFrozen)

        let container = CALayer()
        container.actions = CALayer.noImplicitAnimations
        container.addSublayer(body)
        container.addSublayer(shine)
        filmLayer.addSublayer(container)
        return FilmShape(container: container, body: body, shine: shine)
    }

    private static func style(body: CAShapeLayer, shine: CAShapeLayer, frozen: Bool) {
        if frozen {
            body.fillColor = CGColor(srgbRed: 0.87, green: 0.93, blue: 1, alpha: 0.93)
            shine.strokeColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.95)
        } else {
            body.fillColor = CGColor(srgbRed: 0.46, green: 0.66, blue: 0.95, alpha: 0.62)
            shine.strokeColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.85)
        }
    }

    /// Draws the water as ice, or as water again.
    private func setLooksFrozen(_ frozen: Bool) {
        guard frozen != looksFrozen else { return }
        looksFrozen = frozen
        CALayer.withoutAnimation {
            for shape in filmShapes.values { Self.style(body: shape.body, shine: shape.shine, frozen: frozen) }
            for shape in puddleShapes { shape.contents = frozen ? frozenPuddleImage : puddleImage }
        }
    }

    /// The outline of the visible parts of a film, and the line of light along it, relative to
    /// the film's column 0 on the edge.
    private static func outline(of film: WaterFilm, on surface: Surface) -> (body: CGPath?, shine: CGPath?) {
        let body = CGMutablePath()
        let shine = CGMutablePath()
        let width = film.configuration.columnWidth
        let depths = film.depths
        let threshold: CGFloat = 0.12
        let base: CGFloat = -0.75 // Tucked slightly under the edge so no gap shows.

        // Averaging with the neighbours rounds off the bead each drop leaves.
        func height(_ index: Int) -> CGFloat {
            let left = index > 0 ? depths[index - 1] : 0
            let right = index + 1 < depths.count ? depths[index + 1] : 0
            return (left + 2 * depths[index] + right) / 4 * filmLift
        }

        func addRun(_ run: Range<Int>) {
            let left = CGFloat(run.lowerBound) * width
            let right = CGFloat(run.upperBound) * width
            body.move(to: CGPoint(x: left, y: base))
            body.addLine(to: CGPoint(x: left, y: 0))
            var previous = CGPoint(x: left, y: 0)
            var lit = false
            for index in run {
                let point = CGPoint(x: (CGFloat(index) + 0.5) * width, y: height(index))
                body.addQuadCurve(
                    to: CGPoint(x: (previous.x + point.x) / 2, y: (previous.y + point.y) / 2),
                    control: previous
                )
                previous = point
                // The light lies on water deep enough to have a top to it, and stops short of the ends.
                if point.y > 1.1, index > run.lowerBound, index < run.upperBound - 1 {
                    let glint = CGPoint(x: point.x, y: point.y * 0.68)
                    if lit { shine.addLine(to: glint) } else { shine.move(to: glint) }
                    lit = true
                } else {
                    lit = false
                }
            }
            let end = CGPoint(x: right, y: 0)
            body.addQuadCurve(to: CGPoint(x: (previous.x + end.x) / 2, y: previous.y / 2), control: previous)
            body.addLine(to: end)
            body.addLine(to: CGPoint(x: right, y: base))
            body.closeSubpath()
        }

        for stretch in surface.exposed {
            let columns = film.columnRange(
                forLocalRange: (stretch.lowerBound - surface.originX)...(stretch.upperBound - surface.originX)
            )
            var runStart: Int?
            for index in columns {
                if depths[index] > threshold {
                    if runStart == nil { runStart = index }
                } else if let start = runStart {
                    addRun(start..<index)
                    runStart = nil
                }
            }
            if let start = runStart { addRun(start..<columns.upperBound) }
        }
        return (body.isEmpty ? nil : body, shine.isEmpty ? nil : shine)
    }

    /// Puddles lie along the bottom of the screen, seen from a little above: each a flat oval
    /// that fades in as the first rain gathers and widens as its hollow fills.
    private func syncPuddles() {
        let hollows = water.puddles.hollows
        let ground = water.surfaces.first { $0.owner == .ground }?.y ?? 0
        while puddleShapes.count > hollows.count { puddleShapes.removeLast().removeFromSuperlayer() }
        while puddleShapes.count < hollows.count {
            let shape = CALayer()
            shape.actions = CALayer.noImplicitAnimations
            shape.contents = looksFrozen ? frozenPuddleImage : puddleImage
            shape.contentsScale = contentsScale
            shape.isHidden = true
            puddleLayer.addSublayer(shape)
            puddleShapes.append(shape)
        }
        for (index, hollow) in hollows.enumerated() {
            let shape = puddleShapes[index]
            let frame = Self.puddleFrame(of: hollow, ground: ground)
            let shown = frame != nil
            if shape.isHidden == shown { shape.isHidden = !shown }
            guard shown, let frame else { continue }
            if shape.frame != frame { shape.frame = frame }
            let opacity = Float(min(1, hollow.fill * 8))
            if shape.opacity != opacity { shape.opacity = opacity }
        }
        shownPuddles = water.puddles.revision
        lastPuddleBuild = water.time
    }

    /// Where a puddle is drawn: nil while its hollow is as good as dry.
    private static func puddleFrame(of hollow: GroundPuddles.Hollow, ground: CGFloat) -> CGRect? {
        let half = hollow.shownHalfWidth
        guard half > 0 else { return nil }
        let height = min(max(half * 0.2, 3), 13)
        return CGRect(x: hollow.center - half, y: ground + 0.5, width: half * 2, height: height)
    }

    /// Debugging: draws the water where it is shown at this instant.
    private func drawWater(in context: CGContext) {
        let puddlesShown = CGFloat((puddleLayer.presentation() ?? puddleLayer).opacity)
        if let image = looksFrozen ? frozenPuddleImage : puddleImage {
            for shape in puddleShapes where !shape.isHidden {
                context.setAlpha(CGFloat(shape.opacity) * puddlesShown)
                context.draw(image, in: shape.frame)
            }
        }
        context.setAlpha(1)
        for marks in rinkMarks.values {
            for shape in marks.all where shape.path != nil { LayerPainter.draw(shape, in: context, fade: puddlesShown) }
        }
        LayerPainter.draw(boatLayer, in: context, fade: puddlesShown)
        let filmsShown = CGFloat((filmLayer.presentation() ?? filmLayer).opacity)
        context.setAlpha(filmsShown)
        for shape in filmShapes.values {
            let origin = shape.container.position
            context.saveGState()
            context.translateBy(x: origin.x + shape.body.position.x, y: origin.y + shape.body.position.y)
            if let path = shape.body.path, let color = shape.body.fillColor {
                context.addPath(path)
                context.setFillColor(color)
                context.fillPath()
            }
            if let path = shape.shine.path, let color = shape.shine.strokeColor {
                context.addPath(path)
                context.setStrokeColor(color)
                context.setLineWidth(shape.shine.lineWidth)
                context.setLineCap(.round)
                context.strokePath()
            }
            context.restoreGState()
        }
        context.setAlpha(1)
    }

    // MARK: - When the weather changes

    func windDown(under kind: EffectKind) {
        guard kind != .rain else { return }
        catchUpWater()
        if aftermath == nil {
            // The rain thins out and stops. The sky is cleared once the last of it has faded.
            let now = clock.now
            for sublayer in [streakLayer, rippleLayer] {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 1
                fade.toValue = 0
                fade.duration = Self.stopDuration
                fade.beginTime = now
                fade.fillMode = .forwards
                fade.isRemovedOnCompletion = false
                sublayer.add(fade, forKey: "stop")
            }
            rainGoneAt = now + Self.stopDuration
            nextLightning = nil
        }

        let fate = Handover.water(under: kind)
        aftermath = fate
        switch fate {
        case .keeps:
            water.isFrozen = false
            water.isDrying = false
            iceGoesAt = nil
        case .freezes(let seconds):
            // The water turns to ice where it lies, and in time the snow buries it.
            water.isFrozen = true
            water.isDrying = false
            if iceGoesAt == nil, iceGoneAt == nil { iceGoesAt = water.time + seconds }
        case .goes(let seconds):
            water.isFrozen = false
            water.isDrying = true
            water.configuration.dryTime = seconds
            iceGoesAt = nil
            if iceGoneAt != nil { restoreWaterLayers() }
        }
        setLooksFrozen(water.isFrozen)
        syncWater()
        if water.isFrozen { makeRinks() } else { removeRinks() }
    }

    func revive() {
        guard aftermath != nil else { return }
        aftermath = nil
        rainGoneAt = nil
        iceGoesAt = nil
        removeRinks()
        water.isFrozen = false
        water.isDrying = false
        CALayer.withoutAnimation {
            for sublayer in [streakLayer, rippleLayer] { sublayer.removeAnimation(forKey: "stop") }
        }
        restoreWaterLayers()
        setLooksFrozen(false)
        // The windows may have moved while it was not raining.
        if let surfaces = pendingSurfaces {
            pendingSurfaces = nil
            field.setSurfaces(surfaces)
        }
        sync()
        syncWater()
    }

    var isSpent: Bool {
        // A boat left aground is still to be seen for a little while after its puddle has gone.
        aftermath != nil && streaks.isEmpty && water.isDry && drips.count(at: clock.now) == 0 && boats.isEmpty
    }

    /// Ice that was fading is in full view again.
    private func restoreWaterLayers() {
        iceGoneAt = nil
        CALayer.withoutAnimation {
            for sublayer in [filmLayer, puddleLayer] { sublayer.removeAnimation(forKey: "thaw") }
        }
    }

    /// A wake-up after the rain has stopped: only the water it left needs looking at.
    private func advanceAftermath() {
        if let gone = rainGoneAt, clock.now >= gone {
            rainGoneAt = nil
            removeRain()
        }
        catchUpWater()
        syncWater()
        syncBoats()
        syncDucks()

        advanceRinks()

        if let goes = iceGoesAt, water.time >= goes {
            // Its time is up: by now the snow has had a minute to cover it, and it fades. The
            // rinks stay, swept clear: only the ice on the windows goes, and the small puddles.
            iceGoesAt = nil
            iceGoneAt = water.time + Self.iceFade
            let now = clock.now
            let going: [CALayer] = rinks.isEmpty
                ? [filmLayer, puddleLayer]
                : [filmLayer] + puddleShapes.enumerated().filter { rinks[$0.offset] == nil }.map(\.element)
            for sublayer in going {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 1
                fade.toValue = 0
                fade.duration = Double(Self.iceFade)
                fade.beginTime = now
                fade.fillMode = .forwards
                fade.isRemovedOnCompletion = false
                sublayer.add(fade, forKey: "thaw")
            }
        }
        if let gone = iceGoneAt, water.time >= gone {
            if rinks.isEmpty { water.reset() } else { water.reset(keepingPuddles: Set(rinks.keys)) }
            CALayer.withoutAnimation {
                for shape in filmShapes.values { shape.container.removeFromSuperlayer() }
                for (index, shape) in puddleShapes.enumerated() where rinks[index] == nil {
                    shape.isHidden = true
                    shape.removeAnimation(forKey: "thaw")
                }
            }
            filmShapes.removeAll()
            removeBoats()
            shownPuddles = water.puddles.revision
            restoreWaterLayers()
        }
    }

    // MARK: - Ice rinks

    /// Every rink there is, as a stretch of the ground in scene coordinates.
    var rinkStretches: [ClosedRange<CGFloat>] { rinks.values.map(\.stretch) }
    /// Those that will carry a penguin.
    var bearingRinks: [ClosedRange<CGFloat>] { rinks.values.filter(\.bears).map(\.stretch) }

    private var groundLevel: CGFloat { water.surfaces.first { $0.owner == .ground }?.y ?? 0 }

    /// The puddles have frozen: each one wide enough is a rink from now on.
    private func makeRinks() {
        guard rinks.isEmpty else { return }
        for (index, hollow) in water.puddles.hollows.enumerated() where hollow.shownHalfWidth >= IceRink.leastHalfWidth {
            rinks[index] = IceRink(center: hollow.center, halfWidth: hollow.shownHalfWidth)
        }
        rinkTime = water.time
        guard !rinks.isEmpty else { return }
        for index in rinks.keys { drawRink(index) }
        onRinksChanged?()
    }

    private func removeRinks() {
        guard !rinks.isEmpty || !rinkMarks.isEmpty else { return }
        CALayer.withoutAnimation {
            for marks in rinkMarks.values { marks.all.forEach { $0.removeFromSuperlayer() } }
        }
        rinkMarks.removeAll()
        let hadAny = !rinks.isEmpty
        rinks.removeAll()
        if hadAny { onRinksChanged?() }
    }

    /// Lets the cold work on the rinks: thin ice thickens, and a hole freezes over.
    private func advanceRinks() {
        guard !rinks.isEmpty else { return }
        let hollows = water.puddles.hollows
        if rinks.contains(where: { $0.key >= hollows.count || abs(hollows[$0.key].center - $0.value.center) > 0.5 }) {
            // The Dock has moved, and the ground is laid out afresh: so are the rinks.
            removeRinks()
            makeRinks()
            return
        }
        let dt = Double(water.time - rinkTime)
        rinkTime = water.time
        guard dt > 0 else { return }
        var carries = false
        for (index, before) in rinks {
            var rink = before
            rink.advance(by: dt)
            rinks[index] = rink
            if rink.isThin != before.isThin || rink.isBroken != before.isBroken || rink.cracks != before.cracks {
                drawRink(index)
            }
            if rink.bears != before.bears { carries = true }
        }
        if carries { onRinksChanged?() }
    }

    /// A snowball has come down at `point`, in scene coordinates. Thin ice under it cracks, and
    /// cracked ice breaks.
    @discardableResult
    func strikeIce(at point: CGPoint, radius: CGFloat) -> IceRink.Strike {
        // Only one that has come right down to the ground.
        guard !rinks.isEmpty, point.y - radius <= groundLevel + 16 else { return .missed }
        for (index, var rink) in rinks {
            let strike = rink.strike(at: point.x, radius: radius)
            guard strike != .missed else { continue }
            let carried = rink.bears != rinks[index]?.bears
            rinks[index] = rink
            if strike != .held {
                drawRink(index)
                Narrator.say("rink at \(Int(rink.center)): \(strike == .cracked ? "cracked" : "broken through") at \(Int(point.x))")
            }
            if carried { onRinksChanged?() }
            return strike
        }
        return .missed
    }

    /// Draws what has been done to a rink over the ice of its puddle.
    private func drawRink(_ index: Int) {
        guard let rink = rinks[index] else { return }
        let height = min(max(rink.halfWidth * 0.2, 3), 13)
        let oval = CGRect(x: rink.center - rink.halfWidth, y: groundLevel + 0.5, width: rink.halfWidth * 2, height: height)
        let marks: RinkMarks
        if let made = rinkMarks[index] {
            marks = made
        } else {
            marks = RinkMarks()
            marks.thin.fillColor = Artwork.color(0.20, 0.34, 0.58, 0.32)
            marks.cracks.fillColor = nil
            marks.cracks.strokeColor = Artwork.color(0.27, 0.42, 0.68, 0.95)
            marks.cracks.lineWidth = 0.7
            marks.cracks.lineJoin = .round
            marks.hole.fillColor = Artwork.color(0.12, 0.21, 0.40, 0.94)
            marks.hole.strokeColor = Artwork.color(0.93, 0.97, 1, 0.95)
            marks.hole.lineWidth = 0.7
            CALayer.withoutAnimation {
                for (order, shape) in marks.all.enumerated() {
                    shape.actions = CALayer.noImplicitAnimations
                    shape.contentsScale = contentsScale
                    // Over the ice, and under anything that stands or floats on it.
                    shape.zPosition = 0.3 + CGFloat(order) * 0.1
                    puddleLayer.addSublayer(shape)
                }
            }
            rinkMarks[index] = marks
        }
        let half = CGSize(width: oval.width / 2, height: oval.height / 2)
        let middle = CGPoint(x: oval.midX, y: oval.midY)
        let cracks = CGMutablePath()
        for offset in rink.cracks { Self.addCrack(to: cracks, at: offset, middle: middle, half: half, reach: 1) }
        if let hole = rink.hole { Self.addCrack(to: cracks, at: hole, middle: middle, half: half, reach: 1.7) }
        CALayer.withoutAnimation {
            // Thin ice is dark: the water shows through it.
            marks.thin.path = rink.isThin ? CGPath(ellipseIn: oval.insetBy(dx: 1.2, dy: 0.7), transform: nil) : nil
            marks.cracks.path = cracks.isEmpty ? nil : cracks
            marks.hole.path = rink.hole.map { hole in
                let wide = IceRink.holeHalfWidth
                return CGPath(ellipseIn: CGRect(
                    x: middle.x + hole - wide, y: middle.y - half.height * 0.6,
                    width: wide * 2, height: half.height * 1.2
                ), transform: nil)
            }
        }
    }

    /// A crack: a few crooked lines out from where the ice was struck, the same every time for
    /// the same place, and kept inside the oval the ice is drawn as.
    private static func addCrack(to path: CGMutablePath, at offset: CGFloat, middle: CGPoint, half: CGSize, reach: CGFloat) {
        var seed = UInt64(abs(Int(offset * 13)) + 7) &* 2_654_435_761
        func next() -> CGFloat {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return CGFloat((seed >> 33) % 1000) / 1000
        }
        let origin = CGPoint(x: middle.x + offset, y: middle.y)
        let rays = 6
        for ray in 0..<rays {
            let angle = (CGFloat(ray) + next() * 0.7) / CGFloat(rays) * 2 * .pi
            let length = (7 + next() * 9) * reach
            path.move(to: origin)
            for step in 1...2 {
                let bend = angle + (next() - 0.5) * 0.9
                let far = length * CGFloat(step) / 2
                var x = origin.x + cos(bend) * far
                // Seen from a little above, like the puddle itself.
                var y = origin.y + sin(bend) * far * 0.42
                let across = (x - middle.x) / max(half.width, 1)
                let up = (y - middle.y) / max(half.height, 1)
                let out = (across * across + up * up).squareRoot()
                if out > 0.9 {
                    x = middle.x + (x - middle.x) * 0.9 / out
                    y = middle.y + (y - middle.y) * 0.9 / out
                }
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
    }

    // MARK: - Paper boats

    func pointerMoved(to point: CGPoint?) {
        boatPointer = point
    }

    /// How high on the screen a boat floats on a puddle: the middle of the oval the puddle is drawn as.
    private static func waterline(of hollow: GroundPuddles.Hollow, ground: CGFloat) -> CGFloat {
        guard let frame = puddleFrame(of: hollow, ground: ground) else { return ground + 2 }
        return frame.midY - 0.5
    }

    /// Brings the boats in line with the water: sets one on a puddle that has grown wide enough
    /// to float it, sends each on its next leg when it has finished the last, and leaves it
    /// aground when its puddle dries from under it.
    private func syncBoats() {
        let hollows = water.puddles.hollows
        guard !boats.isEmpty || (options.paperBoats && aftermath == nil && !hollows.isEmpty) else { return }
        let now = clock.now
        let ground = water.surfaces.first { $0.owner == .ground }?.y ?? 0
        let blowing = wind + Double(gust / Self.fullWind)
        // The widest puddle always has one, and of the others about every second one.
        let widest = hollows.indices.max { hollows[$0].halfWidth < hollows[$1].halfWidth }

        // A boat whose puddle is no longer where it was goes with it.
        for (index, boat) in boats where index >= hollows.count || abs(hollows[index].center - boat.center) > 0.5 {
            CALayer.withoutAnimation { boat.carrier.removeFromSuperlayer() }
            boats[index] = nil
        }
        for (index, hollow) in hollows.enumerated() {
            let half = hollow.shownHalfWidth
            let room = options.paperBoats ? PaperBoat.room(onWaterOfHalfWidth: half) : nil
            guard var boat = boats[index] else {
                let isChosen = index == widest || Int(hollow.center) % 2 == 0
                // Not onto water the ducks have taken.
                if isChosen, let room, aftermath == nil, !looksFrozen, boats.count < Self.boatLimit,
                   half >= PaperBoat.leastWater + 3, ducks?.index != index {
                    boats[index] = launchBoat(on: hollow, room: room, ground: ground, at: now)
                }
                continue
            }
            if let gone = boat.goneAt {
                if now >= gone {
                    CALayer.withoutAnimation { boat.carrier.removeFromSuperlayer() }
                    boats[index] = nil
                }
                continue
            }
            guard let room else {
                beach(&boat, quickly: !options.paperBoats, at: now)
                boats[index] = boat
                continue
            }
            let waterline = Self.waterline(of: hollow, ground: ground)
            if abs(boat.carrier.position.y - waterline) > 0.2 {
                CALayer.withoutAnimation { boat.carrier.position.y = waterline }
            }
            if looksFrozen != boat.isStuck { setStuck(&boat, looksFrozen, at: now) }
            if !boat.isStuck {
                let x = currentPlace(of: boat)
                var leg: PaperBoat.Leg?
                if let pointer = boatPointer, pointer.y < ground + 46, now >= boat.nudgedAt + 0.5,
                   let push = PaperBoat.nudge(from: x, pointerAt: pointer.x - hollow.center, room: room) {
                    leg = push
                    boat.nudgedAt = now
                } else if abs(boat.x) > room + 0.5 {
                    // The water has drawn in, and takes the boat with it.
                    leg = PaperBoat.Leg(to: boat.x > 0 ? room : -room, duration: 0.8)
                } else if now >= boat.legEnds {
                    if abs(blowing) >= 0.05 {
                        leg = PaperBoat.leg(from: x, room: room, wind: blowing, using: &boatGenerator)
                    } else if now >= boat.nextDrift {
                        leg = PaperBoat.leg(from: x, room: room, wind: 0, using: &boatGenerator)
                        boat.nextDrift = now + (leg?.duration ?? 0) + .random(in: 1.5...5)
                    }
                }
                if let leg { sail(&boat, from: x, along: leg, at: now) }
            }
            boats[index] = boat
        }
    }

    /// Where a boat is at this instant, from the middle of its puddle.
    private func currentPlace(of boat: Boat) -> CGFloat {
        (boat.carrier.presentation() ?? boat.carrier).position.x - boat.center
    }

    private func launchBoat(
        on hollow: GroundPuddles.Hollow, room: CGFloat, ground: CGFloat, at now: CFTimeInterval
    ) -> Boat {
        let size = Artwork.paperBoatSize
        let carrier = CALayer()
        let hull = CALayer()
        for sublayer in [carrier, hull] { sublayer.actions = CALayer.noImplicitAnimations }
        hull.contents = boatImage
        hull.bounds = CGRect(origin: .zero, size: size)
        // It rocks about the line the water comes up to.
        hull.anchorPoint = CGPoint(x: 0.5, y: Artwork.paperBoatWaterline / size.height)
        carrier.addSublayer(hull)
        let x = CGFloat.random(in: -room...room, using: &boatGenerator) * 0.5
        CALayer.withoutAnimation {
            carrier.position = CGPoint(x: hollow.center + x, y: Self.waterline(of: hollow, ground: ground))
            boatLayer.addSublayer(carrier)
        }
        // Set down on the water from just above it.
        let lower = CABasicAnimation(keyPath: "transform.translation.y")
        lower.fromValue = 22
        lower.toValue = 0
        lower.duration = 0.45
        lower.beginTime = now
        lower.timingFunction = CAMediaTimingFunction(name: .easeIn)
        carrier.add(lower, forKey: "launch")
        let appear = CABasicAnimation(keyPath: "opacity")
        appear.fromValue = 0
        appear.toValue = 1
        appear.duration = 0.3
        appear.beginTime = now
        carrier.add(appear, forKey: "appear")
        rock(hull)
        boatsLaunched += 1
        return Boat(
            carrier: carrier, hull: hull, center: hollow.center, x: x,
            legEnds: now + 1.2, nextDrift: now + .random(in: 1.5...4)
        )
    }

    /// A boat on water is never quite still.
    private func rock(_ hull: CALayer) {
        let slow = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
        let roll = CABasicAnimation(keyPath: "transform.rotation.z")
        roll.fromValue = -0.07
        roll.toValue = 0.07
        roll.duration = 1.3
        roll.autoreverses = true
        roll.repeatCount = .infinity
        roll.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        roll.preferredFrameRateRange = slow
        hull.add(roll, forKey: "roll")
        let heave = CABasicAnimation(keyPath: "transform.translation.y")
        heave.fromValue = -0.6
        heave.toValue = 0.6
        heave.duration = 0.85
        heave.autoreverses = true
        heave.repeatCount = .infinity
        heave.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        heave.preferredFrameRateRange = slow
        hull.add(heave, forKey: "heave")
    }

    /// Sends a boat on one leg, from where it is at this instant.
    private func sail(_ boat: inout Boat, from x: CGFloat, along leg: PaperBoat.Leg, at now: CFTimeInterval) {
        let move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = boat.center + x
        move.toValue = boat.center + leg.to
        move.duration = leg.duration
        move.beginTime = now
        move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        move.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        CALayer.withoutAnimation { boat.carrier.position.x = boat.center + leg.to }
        boat.carrier.add(move, forKey: "sail")
        boat.x = leg.to
        boat.legEnds = now + leg.duration
    }

    /// Stops a boat where it is at this instant.
    private func halt(_ boat: inout Boat) {
        let x = currentPlace(of: boat)
        CALayer.withoutAnimation {
            boat.carrier.removeAnimation(forKey: "sail")
            boat.carrier.position.x = boat.center + x
            boat.hull.removeAllAnimations()
        }
        boat.x = x
    }

    /// Ice holds a boat fast; when it is water again the boat floats as before.
    private func setStuck(_ boat: inout Boat, _ stuck: Bool, at now: CFTimeInterval) {
        boat.isStuck = stuck
        if stuck {
            halt(&boat)
        } else {
            rock(boat.hull)
            boat.legEnds = now
        }
    }

    /// There is too little water left to float in: the boat settles on the ground, leaning
    /// over, and after a little while it is gone.
    /// - Parameter quickly: It is simply taken away, because boats have been switched off.
    private func beach(_ boat: inout Boat, quickly: Bool, at now: CFTimeInterval) {
        guard boat.goneAt == nil else { return }
        halt(&boat)
        let lasts: CFTimeInterval = quickly ? 0.4 : 4.5
        if !quickly {
            let lean = CABasicAnimation(keyPath: "transform.rotation.z")
            lean.fromValue = 0
            lean.toValue = Bool.random(using: &boatGenerator) ? 0.3 : -0.3
            lean.duration = 0.7
            lean.beginTime = now
            lean.timingFunction = CAMediaTimingFunction(name: .easeOut)
            lean.fillMode = .forwards
            lean.isRemovedOnCompletion = false
            boat.hull.add(lean, forKey: "aground")
        }
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = quickly ? [1, 0] : [1, 1, 0]
        fade.keyTimes = quickly ? [0, 1] : [0, 0.67, 1]
        fade.duration = lasts
        fade.beginTime = now
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        boat.carrier.add(fade, forKey: "leave")
        boat.goneAt = now + lasts
    }

    private func removeBoats() {
        removeDucks()
        guard !boats.isEmpty else { return }
        CALayer.withoutAnimation {
            for boat in boats.values { boat.carrier.removeFromSuperlayer() }
        }
        boats.removeAll()
    }

    // MARK: - Ducks

    /// Brings the ducks in line with the water: a duck brings her brood to a puddle that has
    /// grown wide enough, they keep to the water as it spreads and draws in, and they are off
    /// when there is too little of it left, or it has frozen over.
    private func syncDucks() {
        guard ducks != nil || (options.ducks && aftermath == nil && !looksFrozen) else { return }
        let hollows = water.puddles.hollows
        let now = clock.now
        let ground = water.surfaces.first { $0.owner == .ground }?.y ?? 0
        guard var line = ducks else {
            // The widest water that is wide enough: with no boat on it, if there is any such.
            let wide = hollows.indices.filter { hollows[$0].shownHalfWidth >= DuckFamily.leastWater }
            let free = wide.filter { boats[$0] == nil }
            guard let index = (free.isEmpty ? wide : free)
                .max(by: { hollows[$0].shownHalfWidth < hollows[$1].shownHalfWidth }),
                  let room = DuckFamily.room(onWaterOfHalfWidth: hollows[index].shownHalfWidth) else { return }
            ducks = bringDucks(to: hollows[index], index: index, room: room, ground: ground, at: now)
            onSighting?(.ducks)
            return
        }
        if let gone = line.goneAt {
            if now >= gone { removeDucks() }
            return
        }
        let hollow = line.index < hollows.count && abs(hollows[line.index].center - line.center) <= 0.5
            ? hollows[line.index] : nil
        guard options.ducks, !looksFrozen, let hollow,
              let room = DuckFamily.room(onWaterOfHalfWidth: hollow.shownHalfWidth) else {
            // Up and off, all together.
            for carrier in line.carriers {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 1
                fade.toValue = 0
                fade.duration = 0.9
                fade.beginTime = now
                fade.fillMode = .forwards
                fade.isRemovedOnCompletion = false
                carrier.add(fade, forKey: "leave")
            }
            line.goneAt = now + 0.9
            ducks = line
            return
        }
        let waterline = Self.waterline(of: hollow, ground: ground) + 1.2
        if abs((line.carriers.first?.position.y ?? waterline) - waterline) > 0.2 {
            CALayer.withoutAnimation {
                for (number, carrier) in line.carriers.enumerated() {
                    carrier.position.y = waterline - Self.nearness(ofDuck: number)
                }
            }
        }
        if abs(room - line.room) > 1.5 {
            // The water has spread or drawn in: they carry on from the same share of the way round.
            let share = (now - line.setOut) / (2 * DuckFamily.crossing(room: line.room))
            line.room = room
            line.setOut = now - DuckFamily.time(atShare: share, room: room)
            paddle(line)
        }
        ducks = line
    }

    /// How much lower on the screen than the duck one of the line floats: she is number 0.
    private static func nearness(ofDuck number: Int) -> CGFloat {
        number == 0 ? 0 : (number % 2 == 0 ? 1.9 : 1.1)
    }

    private func bringDucks(
        to hollow: GroundPuddles.Hollow, index: Int, room: CGFloat, ground: CGFloat, at now: CFTimeInterval
    ) -> DuckLine {
        let brood = DuckFamily.ducklings(onWaterOfHalfWidth: hollow.shownHalfWidth)
        let waterline = Self.waterline(of: hollow, ground: ground) + 1.2
        var carriers: [CALayer] = []
        CALayer.withoutAnimation {
            for number in 0...brood {
                let isDuck = number == 0
                let size = isDuck ? Artwork.duckSize : Artwork.ducklingSize
                let carrier = CALayer()
                let facer = CALayer()
                let body = CALayer()
                for sublayer in [carrier, facer, body] { sublayer.actions = CALayer.noImplicitAnimations }
                body.contents = isDuck ? duckImage : ducklingImage
                body.bounds = CGRect(origin: .zero, size: size)
                // It bobs about the line the water comes up to.
                body.anchorPoint = CGPoint(x: 0.5, y: (isDuck ? Artwork.duckWaterline : Artwork.ducklingWaterline) / size.height)
                facer.addSublayer(body)
                carrier.addSublayer(facer)
                // The ducklings are a little nearer than she is, so that where the line doubles
                // back on itself at the bank they pass in front of her.
                carrier.position = CGPoint(x: hollow.center, y: waterline - Self.nearness(ofDuck: number))
                carrier.zPosition = CGFloat(number) - 20
                // Behind any boat that is on the same water.
                boatLayer.insertSublayer(carrier, at: 0)
                let appear = CABasicAnimation(keyPath: "opacity")
                appear.fromValue = 0
                appear.toValue = 1
                appear.duration = 0.8
                appear.beginTime = now
                carrier.add(appear, forKey: "appear")
                let slow = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
                let bob = CABasicAnimation(keyPath: "transform.rotation.z")
                bob.fromValue = -0.05
                bob.toValue = 0.05
                bob.duration = isDuck ? 1.1 : 0.7 + Double(number) * 0.06
                bob.autoreverses = true
                bob.repeatCount = .infinity
                bob.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                bob.preferredFrameRateRange = slow
                body.add(bob, forKey: "bob")
                carriers.append(carrier)
            }
        }
        // They set out from somewhere along the way, not all from one bank.
        let whole = 2 * DuckFamily.crossing(room: room)
        let line = DuckLine(
            index: index, center: hollow.center, room: room,
            setOut: now - .random(in: 0..<whole), carriers: carriers
        )
        paddle(line)
        return line
    }

    /// Hands the whole of their paddling over to be drawn: to one bank and back, for ever, each
    /// duckling the same as the duck but a little behind her.
    private func paddle(_ line: DuckLine) {
        let leg = DuckFamily.crossing(room: line.room)
        let whole = 2 * leg
        let steps = 40
        let slow = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        for (number, carrier) in line.carriers.enumerated() {
            let gap = number == 0 ? 0 : DuckFamily.gap(ofDuckling: number - 1)
            // One round trip from the left bank, and each of them starts it where it now is.
            let move = CAKeyframeAnimation(keyPath: "position.x")
            move.values = (0...steps).map { step in
                line.center + DuckFamily.place(at: whole * Double(step) / Double(steps), room: line.room).x
            }
            move.duration = whole
            move.repeatCount = .infinity
            // Begun a round or two ago, so that none of them is still waiting to start.
            move.beginTime = line.setOut + Double(gap / DuckFamily.speed) - 3 * whole
            move.preferredFrameRateRange = slow
            carrier.add(move, forKey: "paddle")
            let turn = CAKeyframeAnimation(keyPath: "transform.scale.x")
            turn.values = [1, -1]
            turn.keyTimes = [0, 0.5, 1]
            turn.calculationMode = .discrete
            turn.duration = whole
            turn.repeatCount = .infinity
            turn.beginTime = move.beginTime
            carrier.sublayers?.first?.add(turn, forKey: "turn")
        }
    }

    private func removeDucks() {
        guard let line = ducks else { return }
        CALayer.withoutAnimation {
            for carrier in line.carriers { carrier.removeFromSuperlayer() }
        }
        ducks = nil
    }

    // MARK: - Layers

    private func sync() {
        // Once the rain has stopped there is nothing to start.
        guard aftermath == nil else { return }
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
