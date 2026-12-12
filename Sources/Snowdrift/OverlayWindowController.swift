import AppKit
import QuartzCore
import SnowCore

/// A window that can never take focus or be dragged by the system onto another screen.
private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Passes on each frame of the display, for as long as something needs to be kept up with.
private final class FrameTicker: NSObject {
    /// Called with how long one frame lasts, in seconds.
    var onFrame: ((CFTimeInterval) -> Void)?

    @objc func tick(_ link: CADisplayLink) {
        onFrame?(link.targetTimestamp - link.timestamp)
    }
}

/// Owns the transparent, click-through window that covers one screen, and the weather drawn in it.
@MainActor
final class OverlayWindowController {
    let geometry: ScreenGeometry
    /// Called when this overlay starts or stops running.
    var onRenderingChange: (() -> Void)?
    /// True while the weather is moving: the plan says run, and the overlay can be seen.
    private(set) var isRendering = false

    private let screen: NSScreen
    private let window: OverlayWindow
    private let view: NSView
    private let host = CALayer()
    /// Where the Dock is on this screen, as far as that can be worked out.
    private var dock: DockGeometry?
    private var ploughsAutomatically = true
    private var options = EffectOptions()
    private var sideOptions = SideOptions()
    /// Called when something happens on this screen that is worth remembering having seen.
    var onSighting: ((Sighting) -> Void)?
    /// Called when a snowman has been built on this screen, with where its feet are in AppKit
    /// screen coordinates and which hat and scarf it wears.
    var onSnowmanBuilt: ((CGPoint, Int) -> Void)?
    /// Called when a thrown snowball arrives on this screen, with where in AppKit screen
    /// coordinates, how fast it was going (y pointing up) and how big it was.
    var onSnowballStrike: ((CGPoint, CGVector, CGFloat) -> Void)?
    /// Called as a squall in the snow reaches its height on this screen, with how hard it is
    /// blowing (towards +x when positive) and the screen's frame in AppKit screen coordinates.
    var onSquall: ((CGFloat, CGRect) -> Void)?
    /// Called when lightning strikes on this screen.
    var onLightning: (() -> Void)?
    /// Called when something on this screen makes a noise.
    var onCue: ((SoundCue) -> Void)?
    /// Called in every frame while a window is being moved, with where the left end of its top
    /// edge is at that instant in AppKit screen coordinates, and with `nil` once it has stopped.
    var onFollow: ((Surface.Owner, CGPoint?) -> Void)?
    /// The edges things can land on, in global display coordinates, as last worked out.
    private(set) var displaySurfaces: [Surface] = []
    /// Developer aid: stands in for the real pointer, in scene coordinates.
    var debugPointer: CGPoint?
    /// Everything on this screen that is not the weather itself, and takes no clicks either.
    let sideshow: Sideshow
    /// The clouds over this screen. They are behind the weather and outlast a change of it.
    private let clouds: CloudDeck
    /// When the clouds are next looked in on.
    private var cloudsDue: CFTimeInterval = 0
    private var rinkSweepDue: CFTimeInterval = 0
    /// The glass of this screen: drops that land on it, and mist. It is in front of the weather.
    private let glass: GlassPane
    private var glassDue: CFTimeInterval = 0
    private var effect: EffectEngine
    private(set) var kind: EffectKind

    /// Weather that has stopped, but whose leavings are not all gone: snow thawing under rain,
    /// puddles drying, the last leaves lying about. It is kept going underneath the new weather
    /// until it has nothing left to show.
    private struct Lingering {
        let kind: EffectKind
        let effect: EffectEngine
        /// When it is next due to be woken.
        var due: CFTimeInterval = 0
        /// Set once it has nothing left to show: it fades for a moment, and is let go at this time.
        var goesAt: CFTimeInterval?
    }

    private var lingering: [Lingering] = []
    /// When the current weather is next due to be woken.
    private var effectDue: CFTimeInterval = 0
    /// Seconds weather with nothing left to show takes to fade from the sky.
    private static let farewell: CFTimeInterval = 1.2
    private static let farewellKey = "farewell"
    private var plan = RunPlan(pauseReason: .switchedOff)
    private var userIntensity = 1.0
    private var particleLimit = 700
    private var lastWindows: [WindowInfo] = []
    private var isOrderedIn = false
    private var skyIsEmpty = true
    private var occlusionObserver: NSObjectProtocol?
    private var profileObserver: NSObjectProtocol?
    /// Wakes the effect a few times a second. The motion in between is animated by the system.
    private var timer: Timer?
    private var updateRate = 0
    private var updates = 0
    private var rainbow: CALayer?
    private var rainbowTimer: Timer?

    /// The windows being moved right now: where each was in the last frame and when that was,
    /// and when it last moved.
    private var followed: [WindowID: (bounds: CGRect, seen: CFTimeInterval, lastMoved: CFTimeInterval)] = [:]
    /// Runs only while a window is being moved.
    private var followLink: CADisplayLink?
    private let followTicker = FrameTicker()
    private let windowReader = CGWindowListProvider()
    /// A window that has stayed put for this long is no longer asked about in every frame.
    private static let followLinger: CFTimeInterval = 0.25
    /// The windows changed while the weather could not be seen, and the effect has yet to be told.
    private var windowsAreStale = false

    /// macOS reports whether any part of a window can be seen. That report is how the overlay knows
    /// it is behind a full-screen app, on a locked screen, or on a sleeping display. It is trusted only
    /// after it has said "visible" once, so a system that never reports visibility cannot stop the weather.
    private var hasBeenSeen = false
    /// Testing aid: keep running even when the overlay cannot be seen.
    private let ignoresVisibility: Bool
    /// Developer aid: carry on as if the overlay could not be seen.
    var debugHidden = false {
        didSet { updateRendering() }
    }

    private static let rainbowDuration: TimeInterval = 18

    init(screen: NSScreen, kind: EffectKind, hidesFromScreenCapture: Bool, ignoresVisibility: Bool = false) {
        self.ignoresVisibility = ignoresVisibility
        self.kind = kind
        self.screen = screen
        geometry = ScreenGeometry(screen: screen)
        let size = screen.frame.size
        effect = EffectFactory.make(kind, size: size)
        sideshow = Sideshow(size: size)
        clouds = CloudDeck(size: size)
        glass = GlassPane(size: size)

        window = OverlayWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.setFrame(screen.frame, display: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.animationBehavior = .none
        window.isExcludedFromWindowsMenu = true
        window.hidesOnDeactivate = false

        // Every click, scroll and drag goes straight through to whatever is underneath.
        window.ignoresMouseEvents = true

        // Just above the Dock, so the weather can cover windows and the Dock, but below the
        // menu bar and pop-up menus, which stay clear.
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)

        // On every Space; hidden while Mission Control is showing; never in the window cycle.
        // Leaving out .fullScreenAuxiliary keeps it off full-screen apps.
        window.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]

        window.sharingType = hidesFromScreenCapture ? .none : .readOnly

        // A plain view whose only content is the weather's layers. Nothing is drawn behind them,
        // so everything else stays see-through.
        view = NSView(frame: NSRect(origin: .zero, size: size))
        view.autoresizingMask = [.width, .height]
        host.isOpaque = false
        host.actions = CALayer.noImplicitAnimations
        view.layer = host
        view.wantsLayer = true
        window.contentView = view

        dock = Self.findDock(on: screen, geometry: geometry)
        sideshow.topInset = geometry.topInset
        sideshow.onCue = { [weak self] cue in self?.onCue?(cue) }
        sideshow.hostView = view
        sideshow.pointerNow = { [weak self] in self?.pointerInScene() }
        sideshow.snowDepth = { [weak self] owner, x in self?.winter?.snowDepth(on: owner, at: x) ?? 0 }
        sideshow.kickUpSnow = { [weak self] owner, stretch, share, speed in
            self?.winter?.kickUpSnow(from: owner, stretch: stretch, share: share, speed: speed)
        }
        sideshow.gatherSnow = { [weak self] owner, stretch in
            self?.winter?.gatherSnow(from: owner, stretch: stretch) ?? 0
        }
        sideshow.scatterSnow = { [weak self] radius, point, velocity, onAnEdge in
            self?.winter?.crumbleSnow(ofBallWithRadius: radius, at: point, velocity: velocity, onAnEdge: onAnEdge)
        }
        sideshow.puff = { [weak self] point in self?.winter?.puff(at: point) }
        sideshow.onSighting = { [weak self] sighting in self?.onSighting?(sighting) }
        sideshow.onHeat = { [weak self] sources in self?.heatDidChange(sources) }
        sideshow.whirl = { [weak self] owner, stretch, point, direction in
            guard let self else { return }
            // Whatever is lying is lifted: what the weather of the moment has set down, and
            // what the weather before it left.
            self.effect.whirl(over: owner, stretch: stretch, at: point, toward: direction)
            for item in self.lingering where item.goesAt == nil {
                item.effect.whirl(over: owner, stretch: stretch, at: point, toward: direction)
            }
        }
        sideshow.setPaused(true)
        host.addSublayer(sideshow.layer)
        clouds.topInset = geometry.topInset
        clouds.setPaused(true)
        host.addSublayer(clouds.layer)
        glass.topInset = geometry.topInset
        glass.contentsScale = window.backingScaleFactor
        matchGlassToScreen()
        glass.setPaused(true)
        host.addSublayer(glass.layer)
        installEffect()
        updateCast()

        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateRendering() }
        }
        profileObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeScreenProfileNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.matchGlassToScreen() }
        }
    }

    /// Tells the glass which colours this screen shows, so that it can make its pictures in them.
    private func matchGlassToScreen() {
        // Only colours made of red, green and blue will do for a picture built pixel by pixel.
        guard let shown = (window.colorSpace ?? screen.colorSpace)?.cgColorSpace, shown.model == .rgb else { return }
        glass.colorSpace = shown
    }

    var debugSummary: String {
        let seen = window.occlusionState.contains(.visible)
        let dockNote = dock.map {
            "dock=\(Int($0.surface.lowerBound))...\(Int($0.surface.upperBound)) clear=\(Int($0.keepClear.lowerBound))...\(Int($0.keepClear.upperBound))"
        } ?? "dock=none"
        let left = lingering.map { " | still here, \($0.kind.rawValue): \($0.effect.debugSummary)" }.joined()
        let side = sideshow.debugSummary
        let sky = clouds.debugSummary
        let pane = glass.debugSummary
        return "\(kind.rawValue): \(effect.debugSummary) running=\(isRendering) seen=\(seen) trusted=\(hasBeenSeen) "
            + "updates=\(updates) at \(updateRate)/s \(dockNote)" + left + (side.isEmpty ? "" : " | \(side)")
            + (sky.isEmpty ? "" : " | \(sky)") + (pane.isEmpty ? "" : " | \(pane)")
    }

    /// Developer aids for the glass: what is on it, a stroke wiped through its mist, and a
    /// drop set running.
    func debugGlass() -> String { glass.debugSummary.isEmpty ? "glass: dry and clear" : glass.debugSummary }
    func debugWipeGlass() { glass.debugWipe() }
    func debugRunOnGlass() { glass.debugRun() }

    /// Developer aid: where each cloud is, one to a line.
    func debugClouds() -> [String] { clouds.debugLines }

    var debugDeviation: CGFloat { effect.debugDeviation }

    /// The kinds of weather that have stopped but still have something to show, oldest first.
    var lingeringKinds: [EffectKind] { lingering.map(\.kind) }

    /// Developer aids: see `EffectEngine`.
    func debugLayDown(depth: CGFloat) { effect.debugLayDown(depth: depth) }
    func debugLines() -> [String] {
        effect.debugLines() + lingering.flatMap { item in
            item.effect.debugLines().map { "(\(item.kind.rawValue), stopped) \($0)" }
        }
    }
    func debugWatch(_ window: WindowID) -> String? {
        if let line = effect.debugWatch(.window(window)) { return line }
        for item in lingering {
            if let line = item.effect.debugWatch(.window(window)) { return line }
        }
        return nil
    }

    // MARK: - Weather

    /// Sets which weather this screen shows and how much of it.
    func setWeather(kind newKind: EffectKind, intensity: Double, wind: Double) {
        userIntensity = intensity
        if newKind != kind, Handover.isSameFall(kind, newKind) {
            // Snow turning to sleet, or sleet to snow, is one fall carrying on, colder or
            // milder. Nothing stops and nothing starts: what is in the air comes down as it
            // was, and what lies takes on the ways of the snow that now falls on it.
            kind = newKind
            for item in lingering { item.effect.windDown(under: newKind) }
        } else if newKind != kind {
            changeWeather(to: newKind)
            skyIsEmpty = true
            if plan.isRunning, isOrderedIn {
                effect.prewarm()
                skyIsEmpty = false
            }
            if timer != nil { startTimer() }
        }
        // Setting these does real work in the effect, so only when they have changed.
        if effect.wind != wind { effect.wind = wind }
        let combined = plan.intensity * intensity
        if effect.intensity != combined { effect.intensity = combined }
        updateCast()
    }

    /// What the user has chosen to have of the things that are not the weather itself.
    func setSideOptions(_ newOptions: SideOptions) {
        guard newOptions != sideOptions else { return }
        sideOptions = newOptions
        updateCast()
    }

    /// Brings out whatever belongs to the weather of the moment, and sends off what does not.
    private func updateCast() {
        sideshow.setAnimal(sideOptions.animals ? Animal.of(kind) : nil, intensity: userIntensity)
        let hadEaves = sideshow.needsEaves
        let birds = sideOptions.animals && Birds.areOut(in: kind, isNight: sideOptions.isDark)
        sideshow.setBirds(
            birds ? Birds.count(in: kind) : 0,
            underCover: Birds.keepUnderCover(in: kind), fluffed: Birds.areFluffed(in: kind)
        )
        // What now needs to know where the undersides of the windows are is told at once.
        if sideshow.needsEaves, !hadEaves { pushWindows() }
        sideshow.setGarden(sideOptions.garden, weather: Garden.Weather.of(kind))
        sideshow.setWhirlwinds(sideOptions.whirlwinds && Whirlwinds.comeBy(in: kind), in: kind)
        sideshow.wind = Double(effect.wind)
        sideshow.toyWeather = ToyWeather(
            isWet: kind == .rain || kind == .sleet || kind == .hail,
            isFreezing: kind == .snow || kind == .sleet || kind == .hail || kind == .aurora,
            thawTime: SnowWorkPlan.thawTime(in: kind)
        )
        // A fire burns low in the wet.
        sideshow.setCampfire(
            sideOptions.campfire && hostsCampfire, low: kind == .rain || kind == .sleet || kind == .hail,
            isDark: sideOptions.isDark || kind.isOfTheNight
        )
        sideshow.setLamp(sideOptions.warmLamp)
        sideshow.isDark = sideOptions.isDark || kind.isOfTheNight
        glass.lampIsOn = sideOptions.warmLamp
        sideshow.setSky(sideOptions.sky, showsSky: SkyCalendar.showsSky(in: kind), snowLies: winter != nil)
        sideshow.setOccasion(sideOptions.programme)
        // What was crossing the sky of other weather, or of the other half of the day, fades.
        if let flying = sideshow.flyingNow,
           flying != FlyBy.of(kind, isNight: true), flying != FlyBy.of(kind, isNight: false) {
            sideshow.endFlyBy()
        }
        // The games are played with snowballs, and are out while there is snow to make them of.
        sideshow.setGames(kind == .snow ? sideOptions.games : [])
        sideshow.setKite(sideOptions.kite)
        updateClouds(animated: !skyIsEmpty)
        updateGlass(animated: !skyIsEmpty)
        if timer != nil, updateRate != desiredUpdateRate { startTimer() }
    }

    /// Wets the glass and mists it over as the weather of the moment does, so far as that is wanted.
    private func updateGlass(animated: Bool) {
        var weather = Glass.weather(for: kind, intensity: userIntensity)
        if !sideOptions.rainOnGlass {
            weather.beads = 0
            weather.runs = 0
        }
        if !sideOptions.mistedGlass { weather.mist = 0 }
        glass.framesPerSecond = plan.framesPerSecond
        glass.set(weather: weather, animated: animated)
    }

    /// Gives the sky the cloud that goes with the weather of the moment, if clouds are wanted.
    /// - Parameter animated: Whether the sky fills or clears a cloud at a time, as it does when
    ///   the weather changes in front of somebody. A sky nobody has seen yet is simply put up.
    private func updateClouds(animated: Bool) {
        let wanted = sideOptions.clouds || kind == .cloudy
        clouds.set(
            cover: wanted ? Clouds.cover(for: kind, intensity: userIntensity) : .none,
            wind: effect.wind, isNight: sideOptions.isDark || kind.isOfTheNight, animated: animated
        )
    }

    /// One kind of weather hands over to another.
    ///
    /// The old weather does not vanish. It stops falling, and what it has set down is left to
    /// the new weather, which may keep it, freeze it, or see it off: `Handover` has the rules.
    /// If the weather comes back to a kind that has not yet gone, that one carries on.
    private func changeWeather(to newKind: EffectKind) {
        let old = Lingering(kind: kind, effect: effect)
        kind = newKind

        if let index = lingering.firstIndex(where: { Handover.isSameFall($0.kind, newKind) }) {
            effect = lingering.remove(at: index).effect
            effect.layer.removeAnimation(forKey: Self.farewellKey)
            effect.revive()
            effect.particleLimit = particleLimit
            effect.framesPerSecond = plan.framesPerSecond
            effect.options = options
        } else {
            effect = EffectFactory.make(newKind, size: view.bounds.size)
            installEffect()
        }
        // The weather of the moment is drawn over what earlier weather left. Layers are never
        // taken out and put back to reorder them: that would stop everything moving in them.
        effect.layer.zPosition = 1
        old.effect.layer.zPosition = 0
        effectDue = 0

        if skyIsEmpty {
            // Nothing of it was ever on the screen, so there is nothing to leave behind.
            old.effect.layer.removeFromSuperlayer()
        } else {
            lingering.append(old)
        }
        // Everything on its way out hears what the weather is now.
        for item in lingering { item.effect.windDown(under: newKind) }
        dismissSpent(at: CACurrentMediaTime())
    }

    /// Weather that has nothing left to show fades from the sky and is let go.
    private func dismissSpent(at now: CFTimeInterval) {
        guard !lingering.isEmpty else { return }
        for index in lingering.indices where lingering[index].goesAt == nil && lingering[index].effect.isSpent {
            lingering[index].goesAt = now + Self.farewell
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = Self.farewell
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false
            lingering[index].effect.layer.add(fade, forKey: Self.farewellKey)
        }
        guard lingering.contains(where: { ($0.goesAt ?? .infinity) <= now }) else { return }
        for item in lingering where (item.goesAt ?? .infinity) <= now {
            item.effect.layer.removeFromSuperlayer()
        }
        lingering.removeAll { ($0.goesAt ?? .infinity) <= now }
    }

    /// Lets go of all weather that had stopped, at once.
    private func dropLingering() {
        for item in lingering { item.effect.layer.removeFromSuperlayer() }
        lingering.removeAll()
    }

    /// Whatever can do what only winter weather can: the snow that is falling, or failing that
    /// the snow still lying from before the weather changed.
    private var winter: WinterExtras? {
        // A sandstorm runs on the snow's engine, but sand is not snow: nothing is thrown,
        // rolled or built of it.
        if kind != .sandstorm, let winter = effect as? WinterExtras { return winter }
        for item in lingering where item.goesAt == nil && item.kind != .sandstorm {
            if let winter = item.effect as? WinterExtras { return winter }
        }
        return nil
    }

    /// Whatever is lying in heaps that a finger can be drawn through: snow, or failing that sand.
    private var lying: WinterExtras? {
        if let winter { return winter }
        if let sand = effect as? WinterExtras { return sand }
        for item in lingering where item.goesAt == nil {
            if let sand = item.effect as? WinterExtras { return sand }
        }
        return nil
    }

    /// Puts a newly made effect into the window and tells it what it needs to know.
    private func installEffect() {
        effect.contentsScale = window.backingScaleFactor
        effect.particleLimit = particleLimit
        effect.framesPerSecond = plan.framesPerSecond
        effect.intensity = plan.intensity * userIntensity
        effect.options = options
        effect.topInset = geometry.topInset
        effect.heat = sideshow.heat
        effect.onSighting = { [weak self] sighting in self?.onSighting?(sighting) }
        (effect as? RainEffect)?.onRinksChanged = { [weak self] in self?.onRinksChanged?() }
        if let winter = effect as? WinterExtras {
            winter.ploughsAutomatically = ploughsAutomatically
            winter.onSnowmanBuilt = { [weak self] feet, variant in
                guard let self else { return }
                let frame = self.geometry.frame
                self.onSnowmanBuilt?(CGPoint(x: frame.minX + feet.x, y: frame.minY + feet.y), variant)
            }
            winter.onSnowballStrike = { [weak self] point, velocity, radius in
                guard let self else { return }
                self.sideshow.strike(at: point, velocity: velocity)
                self.snowballCameDown(at: point, radius: radius)
                let frame = self.geometry.frame
                self.onSnowballStrike?(CGPoint(x: frame.minX + point.x, y: frame.minY + point.y), velocity, radius)
            }
            winter.onSquall = { [weak self] wind in
                guard let self else { return }
                self.onSquall?(wind, self.geometry.frame)
            }
        }
        if let rain = effect as? RainEffect {
            rain.onLightning = { [weak self] in
                self?.clouds.flash()
                self?.onLightning?()
            }
        }
        // Nothing moves unless the overlay is running.
        effect.setPaused(!isRendering)
        host.addSublayer(effect.layer)
        pushWindows()
    }

    func setParticleLimit(_ limit: Int) {
        particleLimit = limit
        effect.particleLimit = limit
    }

    // MARK: - The Dock

    private static func findDock(on screen: NSScreen, geometry: ScreenGeometry) -> DockGeometry? {
        DockReader.describe(on: screen).flatMap { DockEstimator.geometry(for: $0, screen: geometry.displayFrame) }
    }

    var hasDock: Bool { dock != nil }

    /// Looks again at where the Dock is. It grows and shrinks as apps open and close.
    func refreshDock() {
        let found = Self.findDock(on: screen, geometry: geometry)
        guard found != dock else { return }
        dock = found
        pushWindows()
    }

    // MARK: - Options and the pointer

    func setOptions(_ newOptions: EffectOptions) {
        guard newOptions != options else { return }
        options = newOptions
        effect.options = newOptions
        for item in lingering { item.effect.options = newOptions }
    }

    /// Where the pointer is on this screen, in scene coordinates, or nil if it is on another screen.
    /// This is its position and nothing more: no clicks, no keys, nothing about what it is over.
    private func pointerInScene() -> CGPoint? {
        if let debugPointer { return debugPointer }
        let pointer = NSEvent.mouseLocation
        let frame = geometry.frame
        guard frame.contains(pointer) else { return nil }
        return CGPoint(x: pointer.x - frame.minX, y: pointer.y - frame.minY)
    }

    /// Developer aid: makes an occasional event of the current weather happen now.
    func debugTrigger(_ name: String) -> Bool {
        guard isRendering else { return false }
        if name == "near" || name == "far" {
            // The stand-in pointer goes beside whatever animal is out, or well away from it.
            // With nothing out to be near, "far" still puts it in a corner out of the way.
            let spot = sideshow.debugSpot
            if spot == nil, name == "near" { return false }
            let from = spot ?? CGPoint(x: view.bounds.width, y: 0)
            debugPointer = name == "near"
                ? CGPoint(x: from.x + 26, y: from.y + 12)
                : CGPoint(x: from.x < view.bounds.width / 2 ? from.x + 420 : from.x - 420, y: from.y + 200)
            Narrator.say("pointer \(name): at \(Int(debugPointer?.x ?? 0)),\(Int(debugPointer?.y ?? 0))")
            return true
        }
        if name == "at" {
            // The stand-in pointer goes right onto whatever is out: a balloon, say.
            guard let spot = sideshow.debugSpot else { return false }
            debugPointer = spot
            Narrator.say("pointer at: \(Int(spot.x)),\(Int(spot.y))")
            return true
        }
        if effect.debugTrigger(name) { return true }
        if sideshow.debugTrigger(name) { return true }
        return lingering.contains { $0.effect.debugTrigger(name) }
    }

    // MARK: - Games

    /// Where the games' best scores are kept.
    var scores: ScoreBook {
        get { sideshow.scores }
        set { sideshow.scores = newValue }
    }

    /// What else stands on the edges of the desktop, in AppKit screen coordinates, that a game
    /// is not to be set up on top of.
    var obstacles: (() -> [(owner: Surface.Owner, stretch: ClosedRange<CGFloat>)])? {
        didSet {
            sideshow.obstacles = { [weak self] in
                guard let self, let obstacles = self.obstacles else { return [] }
                let left = self.geometry.frame.minX
                return obstacles().map { ($0.owner, ($0.stretch.lowerBound - left)...($0.stretch.upperBound - left)) }
            }
        }
    }

    /// A snowball rolled or thrown by hand is on this screen, at `point` in AppKit screen coordinates.
    /// - Returns: The share of its speed it keeps: all of it if no game was in its way.
    func meetGames(ball id: String, atScreenPoint point: CGPoint, radius: CGFloat, velocity: CGVector) -> CGFloat {
        guard isRendering else { return 1 }
        let frame = geometry.frame
        return sideshow.meet(
            ball: id, at: CGPoint(x: point.x - frame.minX, y: point.y - frame.minY), radius: radius, velocity: velocity
        )
    }

    /// Developer aid: where the middle of a piece of a game is, in AppKit screen coordinates.
    func debugGameSpot(_ kind: KnockGame.Kind, piece: Int?) -> CGPoint? {
        guard let spot = sideshow.debugGameSpot(kind, piece: piece) else { return nil }
        return CGPoint(x: geometry.frame.minX + spot.x, y: geometry.frame.minY + spot.y)
    }

    var debugGames: [String] { sideshow.debugGames }

    // MARK: - Winter extras

    /// Starts building a snowman on this screen. Returns false if it cannot be shown being built here.
    /// - Parameters:
    ///   - x: Where along the bottom of the screen it is wanted, in AppKit screen coordinates; `nil` for anywhere.
    ///   - taken: Where snowmen already stand along the bottom of this screen, in the same coordinates.
    @discardableResult
    func buildSnowman(variant: Int, nearScreenX x: CGFloat? = nil, avoiding taken: [CGFloat] = []) -> Bool {
        guard isRendering else { return false }
        let left = geometry.frame.minX
        return winter?.buildSnowman(
            variant: variant, near: x.map { $0 - left }, avoiding: taken.map { $0 - left }
        ) ?? false
    }

    /// A snowball has broken at a point on this screen (AppKit screen coordinates), and what it
    /// was made of flies out as loose snow.
    func scatterSnow(ofBallWithRadius radius: CGFloat, atScreenPoint point: CGPoint, velocity: CGVector, onAnEdge: Bool) {
        let spot = CGPoint(x: point.x - geometry.frame.minX, y: point.y - geometry.frame.minY)
        if onAnEdge { snowballCameDown(at: spot, radius: radius) }
        guard isRendering, let winter else { return }
        winter.scatterSnow(ofBallWithRadius: radius, at: spot, velocity: velocity, onAnEdge: onAnEdge)
    }

    // MARK: - Ice rinks

    /// The rain on this screen, falling or stopped: its puddles are what freeze into rinks.
    private var rain: RainEffect? {
        if let rain = effect as? RainEffect { return rain }
        for item in lingering {
            if let rain = item.effect as? RainEffect { return rain }
        }
        return nil
    }

    /// Told when a rink has come or gone, or changed in what it will carry.
    var onRinksChanged: (() -> Void)?

    /// The frozen puddles on this screen that will carry a penguin: stretches of the bottom of
    /// the screen, in AppKit screen coordinates.
    var bearingRinks: [ClosedRange<CGFloat>] {
        let left = geometry.frame.minX
        return (rain?.bearingRinks ?? []).map { ($0.lowerBound + left)...($0.upperBound + left) }
    }

    /// A snowball has come down at a point in the scene. Thin ice under it cracks.
    private func snowballCameDown(at point: CGPoint, radius: CGFloat) {
        guard let rain else { return }
        switch rain.strikeIce(at: point, radius: radius) {
        case .cracked, .brokeThrough: onCue?(.clack)
        case .missed, .held: break
        }
    }

    /// Smooth ice holds no snow: what falls on a rink is taken off it by the wind, so that it
    /// can be seen and skated on however long it snows.
    private func sweepRinks(at now: CFTimeInterval) {
        guard now >= rinkSweepDue else { return }
        rinkSweepDue = now + 1
        guard let rain, let winter else { return }
        for stretch in rain.rinkStretches {
            _ = winter.gatherSnow(from: .ground, stretch: stretch)
        }
    }

    /// Something has landed in the snow on a stretch of an edge on this screen, and knocks some of it into the air.
    /// - Parameter stretch: Along the edge, in AppKit screen coordinates.
    func kickUpSnow(from owner: Surface.Owner, stretch: ClosedRange<CGFloat>, share: CGFloat, speed: CGFloat) {
        guard isRendering, let winter else { return }
        let left = geometry.frame.minX
        winter.kickUpSnow(
            from: owner, stretch: (stretch.lowerBound - left)...(stretch.upperBound - left), share: share, speed: speed
        )
    }

    /// Takes the snow off a stretch of an edge on this screen, for a snowball being rolled over it.
    /// - Parameter stretch: Along the edge, in AppKit screen coordinates.
    /// - Returns: How much snow was there, in square points.
    func gatherSnow(from owner: Surface.Owner, stretch: ClosedRange<CGFloat>) -> CGFloat {
        guard isRendering, let winter else { return 0 }
        let left = geometry.frame.minX
        return winter.gatherSnow(from: owner, stretch: (stretch.lowerBound - left)...(stretch.upperBound - left))
    }

    /// The pointer has gone from one spot on this screen to another (AppKit screen coordinates),
    /// and leaves its mark in whatever settled snow that took it through.
    @discardableResult
    func pressSnow(fromScreenPoint from: CGPoint, to: CGPoint) -> CGFloat {
        guard isRendering, let lying else { return 0 }
        let origin = geometry.frame.origin
        return lying.pressSnow(
            from: CGPoint(x: from.x - origin.x, y: from.y - origin.y), to: CGPoint(x: to.x - origin.x, y: to.y - origin.y)
        )
    }

    /// How deep the snow lies on an edge at a spot on this screen (AppKit screen coordinates), in points.
    func snowDepth(on owner: Surface.Owner, atScreenX x: CGFloat) -> CGFloat {
        guard isRendering, let winter else { return 0 }
        return winter.snowDepth(on: owner, at: x - geometry.frame.minX)
    }

    /// A penguin has walked along an edge on this screen, and where there is snow enough its
    /// feet have left their marks in it.
    /// - Parameter spots: Where each foot came down along the edge, in AppKit screen coordinates.
    func addFootprints(on owner: Surface.Owner, atScreenX spots: [CGFloat], small: Bool) {
        guard isRendering, let winter, let surface = sideshow.surface(of: owner) else { return }
        let left = geometry.frame.minX
        let marks = spots.map { $0 - left }.filter { winter.snowDepth(on: owner, at: $0) >= 1.5 }
        // Low in the snow, where its feet were.
        sideshow.addFootprints(on: owner, at: marks.map { CGPoint(x: $0, y: surface.y + 2.6) }, small: small)
        if timer != nil, updateRate != desiredUpdateRate { startTimer() }
    }

    /// Shows a puff of snow where a snowball burst, at a point in AppKit screen coordinates.
    func puff(atScreenPoint point: CGPoint) {
        guard isRendering, let winter else { return }
        winter.puff(at: CGPoint(x: point.x - geometry.frame.minX, y: point.y - geometry.frame.minY))
    }

    func setPloughsAutomatically(_ automatic: Bool) {
        ploughsAutomatically = automatic
        winter?.ploughsAutomatically = automatic
    }

    @discardableResult
    func sendSnowplough() -> Bool {
        guard isRendering else { return false }
        return winter?.sendSnowplough() ?? false
    }

    /// Melts away the snow that has settled on this screen. Returns false if there was none.
    @discardableResult
    func clearSnow() -> Bool {
        guard isRendering else { return false }
        return winter?.clearSnow() ?? false
    }

    /// Throws a snowball at a spot on this screen.
    /// - Parameter point: The spot in AppKit screen coordinates, as a mouse position is reported.
    /// - Returns: Whether the spot is on this screen and a snowball was thrown.
    @discardableResult
    func throwSnowball(atScreenPoint point: CGPoint) -> Bool {
        guard isRendering, geometry.frame.contains(point), let winter else { return false }
        winter.throwSnowball(at: CGPoint(x: point.x - geometry.frame.minX, y: point.y - geometry.frame.minY))
        return true
    }

    /// Mists the glass of this screen over round a spot, as breathing on it does.
    /// - Parameter point: The spot in AppKit screen coordinates, as a mouse position is reported.
    /// - Returns: Whether the spot is on this screen and the weather is showing here.
    @discardableResult
    func breatheOnGlass(atScreenPoint point: CGPoint) -> Bool {
        guard isRendering, geometry.frame.contains(point) else { return false }
        glass.breathe(at: CGPoint(x: point.x - geometry.frame.minX, y: point.y - geometry.frame.minY))
        // It spreads at once, not at the weather's own pace.
        glassDue = 0
        if timer != nil, updateRate != desiredUpdateRate { startTimer() }
        return true
    }

    /// Scatters crumbs for the birds on whatever is below a spot on this screen.
    /// - Parameter point: The spot in AppKit screen coordinates, as a mouse position is reported.
    /// - Returns: Whether the spot is on this screen, and there are birds about to come for them.
    @discardableResult
    func scatterCrumbs(atScreenPoint point: CGPoint) -> Bool {
        guard isRendering, geometry.frame.contains(point) else { return false }
        let done = sideshow.scatterCrumbs(at: CGPoint(x: point.x - geometry.frame.minX, y: point.y - geometry.frame.minY))
        if timer != nil, updateRate != desiredUpdateRate { startTimer() }
        return done
    }

    /// Whether there are birds about on this screen.
    var hasBirds: Bool { isRendering && sideshow.hasBirds }

    /// Where the fox is sitting or lying on this screen, if it is: its edge and the stretch of
    /// that it takes up, in AppKit screen coordinates. Penguins stop short of it.
    var foxFootprint: (owner: Surface.Owner, stretch: ClosedRange<CGFloat>)? {
        guard isRendering, let rest = sideshow.foxRest else { return nil }
        let x = rest.x + geometry.frame.minX
        return (rest.owner, (x - 34)...(x + 34))
    }

    // MARK: - Keeping what lies

    /// Which screen this is, for writing down what lies on it: where it is and how big.
    var screenKey: String {
        let frame = geometry.frame
        return "\(Int(frame.minX)),\(Int(frame.minY)),\(Int(frame.width)),\(Int(frame.height))"
    }

    /// What is lying on this screen, for writing down. Nil when the weather is not of a kind
    /// that leaves anything lying.
    func keptScreen() -> KeptScreen? {
        guard SnowMemory.keeps(kind) else { return nil }
        return KeptScreen(screen: screenKey, piles: effect.keptPiles())
    }

    /// Puts back what was lying here when the app was last open, with what fell since on top.
    func restore(_ kept: KeptScreen, fallen: CGFloat) {
        guard SnowMemory.keeps(kind) else { return }
        effect.restore(kept.piles, fallen: fallen)
    }

    /// It went on falling while nobody was looking: everything is this much deeper.
    func addFall(depth: CGFloat) {
        guard SnowMemory.keeps(kind), depth > 0 else { return }
        effect.addFall(depth: depth)
    }

    /// How deep the snow is at its deepest on this screen. Sand is not snow.
    var deepestSnow: CGFloat {
        kind == .snow || kind == .sleet ? effect.deepestSnow : 0
    }

    // MARK: - Heat

    /// Whether the campfire, when one is lit, is laid on this screen: there is only the one.
    var hostsCampfire = true {
        didSet {
            if hostsCampfire != oldValue { updateCast() }
        }
    }

    /// Told when what is warm on this screen changes.
    var onHeat: (() -> Void)?

    /// What is warm on this screen just now, in AppKit screen coordinates.
    var heat: [HeatSource] {
        guard isRendering else { return [] }
        let offset = CGVector(dx: geometry.frame.minX, dy: geometry.frame.minY)
        return sideshow.heat.map { $0.moved(by: offset) }
    }

    /// Where the campfire is burning on this screen, if it is: its edge, and the stretch of
    /// that it takes up, in AppKit screen coordinates.
    var campfireFootprint: (owner: Surface.Owner, stretch: ClosedRange<CGFloat>)? {
        guard isRendering, let span = sideshow.campfireSpan else { return nil }
        let left = geometry.frame.minX
        return (span.owner, (span.across.lowerBound + left)...(span.across.upperBound + left))
    }

    private func heatDidChange(_ sources: [HeatSource]) {
        effect.heat = sources
        for item in lingering { item.effect.heat = sources }
        onHeat?()
        if timer != nil, updateRate != desiredUpdateRate { startTimer() }
    }

    /// Throws a paper plane from a spot on this screen.
    /// - Parameter point: The spot in AppKit screen coordinates, as a mouse position is reported.
    /// - Returns: Whether the spot is on this screen and the weather is showing here.
    @discardableResult
    func throwPaperPlane(fromScreenPoint point: CGPoint) -> Bool {
        guard isRendering, geometry.frame.contains(point) else { return false }
        let thrown = sideshow.throwPaperPlane(
            from: CGPoint(x: point.x - geometry.frame.minX, y: point.y - geometry.frame.minY)
        )
        if timer != nil, updateRate != desiredUpdateRate { startTimer() }
        return thrown
    }

    /// Blows soap bubbles, or a dandelion clock, from a spot on this screen.
    @discardableResult
    func blow(_ kind: Drifters.Kind, fromScreenPoint point: CGPoint) -> Bool {
        guard isRendering, geometry.frame.contains(point) else { return false }
        let blown = sideshow.blow(kind, from: CGPoint(x: point.x - geometry.frame.minX, y: point.y - geometry.frame.minY))
        if timer != nil, updateRate != desiredUpdateRate { startTimer() }
        return blown
    }

    /// Starts building a wall, an arch or a lantern of snowballs on this screen.
    /// - Parameter point: The spot it is wanted under, in AppKit screen coordinates; nil, or a
    ///   spot on another screen, for anywhere here that there is room.
    /// - Returns: Whether the weather is showing here and there was room for it.
    @discardableResult
    func buildWithSnowballs(_ kind: SnowWork, nearScreenPoint point: CGPoint?) -> Bool {
        guard isRendering, winter != nil else { return false }
        let frame = geometry.frame
        let spot = point.flatMap { frame.contains($0) ? CGPoint(x: $0.x - frame.minX, y: $0.y - frame.minY) : nil }
        let begun = sideshow.buildWithSnowballs(kind, near: spot)
        if timer != nil, updateRate != desiredUpdateRate { startTimer() }
        return begun
    }

    /// What is built of snowballs on this screen: each one's edge and the stretch of it that
    /// it takes up, in AppKit screen coordinates.
    /// - Parameter archesToo: An arch is walked under, and is in nobody's way on foot.
    func snowWorkFootprints(archesToo: Bool) -> [(owner: Surface.Owner, stretch: ClosedRange<CGFloat>)] {
        guard isRendering else { return [] }
        let left = geometry.frame.minX
        return sideshow.snowWorkSpans.filter { archesToo || $0.kind != .arch }.map {
            ($0.owner, ($0.across.lowerBound + left)...($0.across.upperBound + left))
        }
    }

    /// Sends a whirlwind along whatever is below a spot on this screen.
    /// - Parameter point: The spot in AppKit screen coordinates, as a mouse position is reported.
    /// - Returns: Whether the spot is on this screen and there was somewhere for one to run.
    @discardableResult
    func sendWhirlwind(nearScreenPoint point: CGPoint) -> Bool {
        guard isRendering, geometry.frame.contains(point) else { return false }
        let sent = sideshow.sendWhirlwind(
            near: CGPoint(x: point.x - geometry.frame.minX, y: point.y - geometry.frame.minY)
        )
        if timer != nil, updateRate != desiredUpdateRate { startTimer() }
        return sent
    }

    /// Lets off a few fireworks on this screen now. False if the weather is not showing here.
    @discardableResult
    func setOffFireworks(_ count: Int) -> Bool {
        guard isRendering else { return false }
        sideshow.fireworks.volley(count)
        if timer != nil, updateRate != desiredUpdateRate { startTimer() }
        return true
    }

    /// What flies past in the weather this screen is showing, at this time of day.
    var flyBy: FlyBy? {
        FlyBy.of(kind, isNight: sideOptions.isDark)
    }

    /// Sends whatever flies past in this weather across the sky. Returns false if nothing does,
    /// the weather is not showing here, or something is already on its way.
    @discardableResult
    func flyPast() -> Bool {
        guard isRendering, let flyBy else { return false }
        let sent = sideshow.fly(flyBy, isNight: sideOptions.isDark || kind.isOfTheNight)
        if sent, timer != nil, updateRate != desiredUpdateRate { startTimer() }
        return sent
    }

    /// Shows a rainbow for a little while, as the rain stops.
    func showRainbow() {
        guard isOrderedIn else { return }
        rainbow?.removeFromSuperlayer()
        rainbowTimer?.invalidate()

        let arc = CALayer()
        arc.actions = CALayer.noImplicitAnimations
        arc.contents = Artwork.rainbow()
        let width = view.bounds.width * 0.86
        arc.frame = CGRect(x: (view.bounds.width - width) / 2, y: 0, width: width, height: width / 2)
        arc.opacity = 0
        // Behind the weather, so whatever falls next passes in front of it.
        host.insertSublayer(arc, at: 0)

        let appear = CAKeyframeAnimation(keyPath: "opacity")
        appear.values = [0, 0.8, 0.8, 0]
        appear.keyTimes = [0, 0.17, 0.68, 1]
        appear.duration = Self.rainbowDuration
        arc.add(appear, forKey: "rainbow")
        rainbow = arc

        let timer = Timer(timeInterval: Self.rainbowDuration + 0.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.rainbow?.removeFromSuperlayer()
                self.rainbow = nil
                self.rainbowTimer = nil
                // If the weather was switched off meanwhile, the overlay can now go.
                self.apply(self.plan)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        rainbowTimer = timer
    }

    // MARK: - Run state

    /// Puts the plan into effect on this screen: show or hide the overlay, set its pace and density.
    func apply(_ newPlan: RunPlan) {
        plan = newPlan
        sideshow.framesPerSecond = newPlan.framesPerSecond
        effect.framesPerSecond = newPlan.framesPerSecond
        for item in lingering { item.effect.framesPerSecond = newPlan.framesPerSecond }
        let combined = newPlan.intensity * userIntensity
        if effect.intensity != combined { effect.intensity = combined }

        if newPlan.hidesOverlay {
            // A rainbow is allowed to finish before the overlay leaves the screen.
            if isOrderedIn, rainbow == nil {
                window.orderOut(nil)
                isOrderedIn = false
            }
            // Switching off clears the sky, so switching back on starts fresh.
            if newPlan.pauseReason == .switchedOff {
                if !skyIsEmpty {
                    effect.reset()
                    skyIsEmpty = true
                }
                dropLingering()
                sideshow.clear()
                clouds.clear()
                glass.clear()
            }
        } else {
            if newPlan.isRunning, skyIsEmpty {
                effect.prewarm()
                // The sky is found as the weather has it, not seen to fill.
                updateClouds(animated: false)
                updateGlass(animated: false)
                skyIsEmpty = false
            }
            if !isOrderedIn {
                window.orderFrontRegardless()
                isOrderedIn = true
            }
        }
        updateRendering()
        if timer != nil, updateRate != desiredUpdateRate { startTimer() }
    }

    /// How often one kind of weather is woken: as often as it asks, within what the plan allows.
    private func rate(of effect: EffectEngine) -> Int {
        max(1, min(plan.updatesPerSecond, effect.updatesPerSecond))
    }

    /// The timer runs as fast as the most demanding weather on the screen needs; the rest are
    /// woken on some of its ticks and not others.
    private var desiredUpdateRate: Int {
        let weather = lingering.reduce(rate(of: effect)) { max($0, rate(of: $1.effect)) }
        let side = max(sideshow.updatesPerSecond, glassRate)
        return side > 0 ? max(weather, min(plan.updatesPerSecond, side)) : weather
    }

    /// How often the glass is looked at. While the pointer is wiping the mist it asks for
    /// twenty times a second. That costs nothing in weather that wakes the screen as often
    /// anyway, such as snow, and little in quiet weather, such as fog. Rain and hail are woken
    /// five times a second and have hundreds of things on the move, and there every waking
    /// that touches the screen at all costs as much as the weather's own: the pointer is
    /// looked for ten times a second instead, and the glass draws the stroke as the curve
    /// through where it was seen.
    private var glassRate: Int {
        let asked = glass.updatesPerSecond
        guard asked > 10 else { return asked }
        let weather = lingering.reduce(rate(of: effect)) { max($0, rate(of: $1.effect)) }
        let busy = weather > 2 || !lingering.isEmpty
        return busy && weather < 20 ? 10 : asked
    }

    private func updateRendering() {
        let seen = window.occlusionState.contains(.visible)
        if seen { hasBeenSeen = true }
        let hidden = (hasBeenSeen && !seen && !ignoresVisibility) || debugHidden

        let shouldRender = plan.isRunning && isOrderedIn && !hidden
        guard shouldRender != isRendering else { return }
        isRendering = shouldRender

        // Pausing freezes everything where it is; resuming carries on from the same instant.
        effect.setPaused(!shouldRender)
        for item in lingering { item.effect.setPaused(!shouldRender) }
        sideshow.setPaused(!shouldRender)
        clouds.setPaused(!shouldRender)
        glass.setPaused(!shouldRender)
        if shouldRender {
            if windowsAreStale { pushWindows() }
            startTimer()
        } else {
            timer?.invalidate()
            timer = nil
            stopFollowing()
        }
        onRenderingChange?()
    }

    private func startTimer() {
        timer?.invalidate()
        updateRate = desiredUpdateRate
        let interval = 1.0 / Double(updateRate)
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.wake() }
        }
        timer.tolerance = interval * 0.1
        // .common keeps the weather going while a menu is open or a window is being dragged.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// One tick of the timer: every kind of weather that is due is brought up to the present.
    private func wake() {
        updates += 1
        let now = CACurrentMediaTime()
        // A tick that comes a little early still counts.
        let slack = 0.5 / Double(max(updateRate, 1))
        let weatherIsDue = now >= effectDue - slack
        let glassRate = self.glassRate
        let glassIsDue = glassRate > 0 && now >= glassDue - slack
        // The weather sends what it has changed to the screen in one go. When the glass is due
        // on the same tick, what it has changed goes in the same sending: every sending costs
        // the same again however little is in it, since each one looks through every layer
        // that is on the move. Nothing else is held back for it, and the rest of what is on
        // the screen is sent as it always was.
        let together = weatherIsDue && glassIsDue
        if together { CATransaction.begin() }
        if weatherIsDue {
            effectDue = now + 1.0 / Double(rate(of: effect))
            if options.reactsToPointer { effect.pointerMoved(to: pointerInScene()) }
            effect.advance()
        }
        if glassIsDue {
            glass.advance(pointer: pointerInScene(), busy: rate(of: effect) > 2 || !lingering.isEmpty)
            // By what it asks for after this look: a pointer that has just set off through the
            // mist is looked for again at once, not a fifth of a second later.
            glassDue = now + 1.0 / Double(max(self.glassRate, 1))
        }
        if together { CATransaction.commit() }
        if !lingering.isEmpty {
            for index in lingering.indices where now >= lingering[index].due - slack {
                lingering[index].due = now + 1.0 / Double(rate(of: lingering[index].effect))
                lingering[index].effect.advance()
            }
            dismissSpent(at: now)
            sweepRinks(at: now)
        }
        if clouds.isUp, now >= cloudsDue {
            cloudsDue = now + 1
            clouds.tick()
        }
        if sideshow.updatesPerSecond > 0 {
            let pointer = pointerInScene()
            sideshow.nearPointer = pointer
            sideshow.pointer = options.reactsToPointer ? pointer : nil
            sideshow.advance()
        }
        // Weather asks to be woken more often while something of its own is on the move.
        if updateRate != desiredUpdateRate { startTimer() }
    }

    func close() {
        if let profileObserver {
            NotificationCenter.default.removeObserver(profileObserver)
            self.profileObserver = nil
        }
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
            self.occlusionObserver = nil
        }
        onRenderingChange = nil
        timer?.invalidate()
        timer = nil
        rainbowTimer?.invalidate()
        rainbowTimer = nil
        postcardTimer?.invalidate()
        postcardTimer = nil
        stopFollowing()
        window.orderOut(nil)
        window.close()
    }

    func setHidesFromScreenCapture(_ hides: Bool) {
        window.sharingType = hides ? .none : .readOnly
    }

    // MARK: - Windows

    /// Recomputes this screen's surfaces from the tracked windows and hands them to the effect.
    ///
    /// - Parameter velocities: Window speeds in global display coordinates (y down), points per second.
    func windowsDidChange(_ windows: [WindowInfo], velocities: [WindowID: CGVector]) {
        lastWindows = windows
        guard isRendering || skyIsEmpty else {
            // The weather cannot be seen just now, so there is nothing to show sliding off, and
            // a clock that has stopped cannot say how hard a window was jerked. The windows are
            // taken in as they then are when the weather is back, with whatever lay on them.
            windowsAreStale = true
            return
        }
        pushWindows(velocities: velocities)
        follow(velocities.keys)
    }

    // MARK: - Keeping up with a window that is being moved

    /// Starts asking where these windows are in every frame of the display.
    ///
    /// The window list is read about thirty times a second while something moves, and each
    /// reading is already history when it arrives. Drawn at the readings, a pile of snow trails a
    /// window dragged at an everyday pace by fifty points or more and moves in jumps. So for as
    /// long as a window keeps moving, what lies on it is put where the window is in each frame.
    /// What happens to the snow is still decided from the readings; this is only where it is drawn.
    private func follow(_ windows: some Sequence<WindowID>) {
        guard isRendering else { return }
        let now = CACurrentMediaTime()
        for id in windows where displaySurfaces.contains(where: { $0.owner == .window(id) }) {
            followed[id] = (followed[id]?.bounds ?? .null, followed[id]?.seen ?? now, now)
        }
        guard !followed.isEmpty, followLink == nil else { return }
        followTicker.onFrame = { [weak self] frameDuration in
            MainActor.assumeIsolated { self?.followFrame(lasting: frameDuration) }
        }
        let link = view.displayLink(target: followTicker, selector: #selector(FrameTicker.tick(_:)))
        // No more often than the weather itself is drawn.
        let rate = Float(plan.framesPerSecond)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
        // .common keeps it going while a window is being dragged.
        link.add(to: .main, forMode: .common)
        followLink = link
    }

    /// What is put on the screen now is seen a frame from now, by when the window has moved on.
    /// So a window that is moving is taken to be most of a frame further along its way. Not a
    /// whole one: the system places a dragged window a little before the frame is shown, and
    /// snow that trails by a hair looks right where snow that leads does not.
    private static let followLead = 0.8

    private func followFrame(lasting frameDuration: CFTimeInterval) {
        let now = CACurrentMediaTime()
        let frame = geometry.displayFrame
        for (id, last) in followed {
            let owner = Surface.Owner.window(id)
            guard now - last.lastMoved <= Self.followLinger,
                  let bounds = windowReader.bounds(of: id),
                  let surface = displaySurfaces.first(where: { $0.owner == owner }) else {
                // It has stopped, closed, or left this screen. The readings have caught up by now.
                followed[id] = nil
                tellFollowers(owner, nil)
                continue
            }
            let moved = !last.bounds.isNull && bounds != last.bounds
            followed[id] = (bounds, now, moved ? now : last.lastMoved)
            // An edge that is changing length is left to the readings, which keep its snow where
            // it is on the screen while the edge moves under it.
            guard abs(bounds.width - surface.width) < 0.5 else {
                tellFollowers(owner, nil)
                continue
            }
            var origin = CGPoint(x: bounds.minX - frame.minX, y: frame.maxY - bounds.minY)
            let elapsed = now - last.seen
            if moved, elapsed > 0.004, elapsed < 0.05, frameDuration > 0, frameDuration < 0.05 {
                // Scene y points up, display y points down.
                let ahead = CGFloat(Self.followLead * frameDuration / elapsed)
                origin.x += (bounds.minX - last.bounds.minX) * ahead
                origin.y -= (bounds.minY - last.bounds.minY) * ahead
            }
            tellFollowers(owner, origin)
        }
        if followed.isEmpty { stopFollowing() }
    }

    /// Passes on where a window's top edge is in this frame, in scene coordinates: to the weather,
    /// for the snow lying on it, and to whoever else has something standing on it.
    private func tellFollowers(_ owner: Surface.Owner, _ origin: CGPoint?) {
        effect.follow(owner, to: origin)
        for item in lingering { item.effect.follow(owner, to: origin) }
        sideshow.follow(owner, to: origin)
        let frame = geometry.frame
        onFollow?(owner, origin.map { CGPoint(x: frame.minX + $0.x, y: frame.minY + $0.y) })
    }

    private func stopFollowing() {
        followLink?.invalidate()
        followLink = nil
        for id in followed.keys { tellFollowers(.window(id), nil) }
        followed.removeAll()
    }

    private func pushWindows(velocities: [WindowID: CGVector] = [:]) {
        windowsAreStale = false
        let surfaceOptions = SurfaceOptions(topInset: geometry.topInset, dock: dock)
        displaySurfaces = SurfaceComputer.surfaces(for: lastWindows, screen: geometry.displayFrame, options: surfaceOptions)
        let surfaces = displaySurfaces.map { $0.inScene(of: geometry.displayFrame) }

        var sceneVelocities: [Surface.Owner: CGVector] = [:]
        for (id, velocity) in velocities {
            // Scene y points up, display y points down.
            sceneVelocities[.window(id)] = CGVector(dx: velocity.dx, dy: -velocity.dy)
        }
        effect.surfacesDidChange(surfaces, velocities: sceneVelocities)
        for item in lingering { item.effect.surfacesDidChange(surfaces, velocities: sceneVelocities) }
        sideshow.surfacesDidChange(surfaces, velocities: sceneVelocities)

        // Icicles hang from the undersides of windows, and birds stand under them out of the
        // rain. Nothing else has any use for them.
        let snowy = kind == .snow || lingering.contains(where: { $0.kind == .snow })
        if snowy || sideshow.needsEaves {
            let eaveOptions = EaveOptions(topInset: geometry.topInset, dock: dock)
            let eaves = EaveComputer.eaves(for: lastWindows, screen: geometry.displayFrame, options: eaveOptions)
                .map { $0.inScene(of: geometry.displayFrame) }
            sideshow.eaves = eaves
            if snowy {
                effect.eavesDidChange(eaves, velocities: sceneVelocities)
                for item in lingering { item.effect.eavesDidChange(eaves, velocities: sceneVelocities) }
            }
        }
        if timer != nil, updateRate != desiredUpdateRate { startTimer() }
    }

    // MARK: - Postcards

    /// The windows on this screen as blank panes, the one furthest back first.
    var postcardPanes: [Postcard.Pane] {
        Postcard.panes(for: lastWindows, on: geometry.displayFrame)
    }

    /// The Dock as a pane, in points from the bottom-left corner of this screen.
    var postcardDock: CGRect? {
        guard let dock else { return nil }
        let frame = geometry.displayFrame
        let top = frame.maxY - dock.topY
        guard top > 12 else { return nil }
        // It stands a little clear of the bottom of the screen.
        return CGRect(
            x: dock.surface.lowerBound - frame.minX, y: 5,
            width: dock.surface.upperBound - dock.surface.lowerBound, height: top - 5
        )
    }

    var backingScale: CGFloat { window.backingScaleFactor }

    private var postcardThumbnail: CALayer?
    private var postcardTimer: Timer?

    /// Shows a postcard that has just been saved, small, in the corner of the screen, for a
    /// few seconds. It is part of the weather's own window, so like everything else in it a
    /// click goes straight through it.
    func showPostcard(_ card: CGImage) {
        postcardTimer?.invalidate()
        postcardThumbnail?.removeFromSuperlayer()
        guard isRendering else { return }
        let width: CGFloat = 230
        let size = CGSize(width: width, height: width * CGFloat(card.height) / CGFloat(max(card.width, 1)))
        let thumbnail = CALayer()
        thumbnail.actions = CALayer.noImplicitAnimations
        thumbnail.contents = card
        thumbnail.bounds = CGRect(origin: .zero, size: size)
        thumbnail.position = CGPoint(x: view.bounds.width - size.width / 2 - 28, y: 96 + size.height / 2)
        thumbnail.zPosition = 6
        thumbnail.shadowColor = CGColor(gray: 0, alpha: 1)
        thumbnail.shadowOpacity = 0.35
        thumbnail.shadowRadius = 10
        thumbnail.shadowOffset = CGSize(width: 0, height: -4)
        thumbnail.setAffineTransform(CGAffineTransform(rotationAngle: -0.035))
        host.addSublayer(thumbnail)
        postcardThumbnail = thumbnail

        let lasts: CFTimeInterval = 3.4
        let show = CAKeyframeAnimation(keyPath: "opacity")
        show.values = [0, 1, 1, 0]
        show.keyTimes = [0, 0.07, 0.85, 1]
        show.duration = lasts
        show.fillMode = .forwards
        show.isRemovedOnCompletion = false
        thumbnail.add(show, forKey: "show")
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            // It is set down: a little large at first, then its own size.
            let settle = CABasicAnimation(keyPath: "transform.scale")
            settle.fromValue = 1.18
            settle.toValue = 1
            settle.duration = 0.28
            settle.timingFunction = CAMediaTimingFunction(name: .easeOut)
            thumbnail.add(settle, forKey: "settle")
        }
        let timer = Timer(timeInterval: lasts, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.postcardThumbnail?.removeFromSuperlayer()
                self?.postcardThumbnail = nil
                self?.postcardTimer = nil
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        postcardTimer = timer
    }

    // MARK: - Debugging

    /// Debugging and postcards: draws the overlay's layers, where they are at this instant, into an image.
    /// It draws this app's own weather and nothing else; nothing is captured from the screen.
    /// - Parameters:
    ///   - adding: Draws whatever else belongs in the picture, over the weather. Its
    ///     context is in points, with its origin at the bottom-left corner of this screen.
    ///   - withNotices: Whether to draw what the app puts up for a moment to say it has done
    ///     something, such as the little picture of a postcard just saved. A postcard leaves
    ///     them out: they are not part of the weather.
    func renderSnapshot(adding: ((CGContext) -> Void)? = nil, withNotices: Bool = true) -> CGImage? {
        let scale = window.backingScaleFactor
        let width = Int(view.bounds.width * scale)
        let height = Int(view.bounds.height * scale)
        guard width > 0, height > 0, let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        context.scaleBy(x: scale, y: scale)
        CATransaction.flush()
        // The clouds are behind everything.
        clouds.debugDraw(in: context)
        if let rainbow, let image = Artwork.rainbow() {
            context.setAlpha(CGFloat((rainbow.presentation() ?? rainbow).opacity))
            context.draw(image, in: rainbow.frame)
            context.setAlpha(1)
        }
        // What earlier weather left lies under the weather of the moment.
        for item in lingering {
            let shown = CGFloat((item.effect.layer.presentation() ?? item.effect.layer).opacity)
            guard shown > 0.01 else { continue }
            context.saveGState()
            if shown < 0.99 {
                // On its way out: the whole of it is fading together.
                context.setAlpha(shown)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                item.effect.debugDraw(in: context)
                context.endTransparencyLayer()
            } else {
                item.effect.debugDraw(in: context)
            }
            context.restoreGState()
        }
        effect.debugDraw(in: context)
        sideshow.debugDraw(in: context)
        // The glass is in front of the weather and of everything out in it.
        glass.debugDraw(in: context)
        adding?(context)
        if withNotices, let postcardThumbnail { LayerPainter.draw(postcardThumbnail, in: context) }
        return context.makeImage()
    }
}
