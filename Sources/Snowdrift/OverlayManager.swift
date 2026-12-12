import AppKit
import SnowCore

/// Keeps one overlay per screen, feeds them window changes from a single shared tracker,
/// and decides when the weather runs, runs lightly, or rests.
@MainActor
final class OverlayManager {
    /// What the app is doing right now, for the menu's status line.
    enum Status: Equatable {
        /// There is no screen to draw on: none connected, or all switched off.
        case unavailable
        case off
        case running(EffectKind)
        case runningLightly(EffectKind, onBattery: Bool)
        case pausedOnBattery
        case pausedWhileAsleep
        case pausedWhileHidden
    }

    /// Falling particles allowed across all screens together.
    static let particleBudget = 1200
    /// And the most any single screen may take of that.
    static let particlesPerScreen = 700

    /// Called when `status` may have changed.
    var onStatusChange: (() -> Void)?
    /// Developer aid: gets first refusal of each `SNOWDRIFT_SWITCH` command. Returns whether it dealt with it.
    var onDebugCommand: ((String) -> Bool)?

    private let settings: Settings
    private let tracker: WindowTracker
    private let powerMonitor = PowerMonitor()
    /// One overlay per screen that has the weather switched on, by the screen's identifier.
    private var controllers: [String: OverlayWindowController] = [:]
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var conditions = RunConditions()
    private var plan = RunPlan(pauseReason: .switchedOff)
    /// The weather as it was before the latest settings change, to notice the rain stopping.
    private var lastWeather: (kind: EffectKind, isOn: Bool)
    private var weatherTimer: Timer?
    private let snowmen: SnowmanStage
    private let penguins: PenguinStage
    /// Watches for mouse clicks, only while "Throw Snowballs on Click" is on and it is snowing.
    private var clickMonitor: Any?
    private var flyByTimer: Timer?
    private var dockTimer: Timer?
    /// Looks once a minute at whether it is time for the weather to change by itself.
    private var forecastTimer: Timer?
    private var lastRhythm: WeatherRhythm
    /// The scene the settings last made up, to tell when another is chosen by hand.
    private var lastScene: WeatherScene?
    /// True while the weather is being changed by the app itself, not by hand.
    private var isForecasting = false
    /// Asks what the weather really is at the town the user chose, while Automatic Weather is
    /// set to match it. Nothing else in the app goes on the internet.
    private(set) lazy var realWeather: RealWeatherService = {
        let service = RealWeatherService(settings: settings)
        service.onReport = { [weak self] report in self?.realWeatherDidReport(report) }
        service.onForget = { [weak self] in
            // Another town, or none: the weather on screen stays until the new one's is known,
            // but nothing more is owed to the old one.
            self?.realRecipe = nil
            self?.heldByHandUntil = nil
            self?.sunTimes = nil
        }
        return service
    }()
    /// What the latest report of real weather asks to be shown.
    private var realRecipe: WeatherScene.Recipe?
    /// The weather as the settings last had it, to tell when it is changed by hand.
    private var lastWeatherSet: WeatherScene.Recipe?
    /// While real weather is matched, weather chosen by hand stays until then.
    private var heldByHandUntil: Date?
    /// When the sun rises and sets at that town, by this Mac's clock. Nil while real weather
    /// is not being matched, and then the usual times for the season are gone by.
    private(set) var sunTimes: SunTimes? {
        didSet {
            guard sunTimes != oldValue else { return }
            onSunTimesChange?(sunTimes)
            minuteDidPass()
        }
    }
    /// Called when the real sunrise and sunset become known, change, or are let go of.
    var onSunTimesChange: ((SunTimes?) -> Void)?
    /// Developer aid: a month and an hour to go by in place of today's.
    private var debugCalendar: (month: Int, hour: Int)?
    /// Developer aid: night or day whatever the clock says.
    private var debugNight: Bool?
    /// Developer aid: the moment the sky's calendar is read at, in place of now.
    private var debugDate: Date?
    /// Developer aid: the occasions to take it to be, whatever the date; or fireworks at a set pace.
    private var debugOccasion: (occasions: [Occasion], pace: OccasionProgramme.Pace?)?
    /// What can be heard of the weather, when the user has asked to hear it.
    private let sound = SoundPlayer()
    /// Looks at the clock once a minute, for the things that go by the time of day.
    private var clockTimer: Timer?
    private var debugTools: DebugTools?
    /// Testing aid (SNOWDRIFT_ASSUME_AWAKE=1): carry on even though the display is asleep, locked or covered.
    private let assumesAwake = ProcessInfo.processInfo.environment["SNOWDRIFT_ASSUME_AWAKE"] == "1"
    /// Developer aid: stands in for a held mouse button, so that a window moved by a script is
    /// followed as closely as one being dragged.
    private final class DebugSwitch { var isOn = false }
    private let debugButton = DebugSwitch()
    private var debugWatchTimer: Timer?
    /// Leaves windows where they were while the system scales them for show.
    private var scalingHold = ScalingHold()
    private var holdTimer: Timer?
    /// The windows as the overlays were last told of them.
    private var steadyWindows: [WindowInfo] = []
    /// When the windows stopped being watched, if they are not being watched now, and for how
    /// long in all they have gone unwatched.
    private var unwatchedSince: TimeInterval?
    private var unwatchedTime: TimeInterval = 0
    /// Readings further apart than this say where a window is now, and nothing about how it got there.
    private static let longestGapForSpeed: TimeInterval = 1

    init(settings: Settings) {
        self.settings = settings
        snowmen = SnowmanStage(settings: settings)
        penguins = PenguinStage(settings: settings)
        lastWeather = (settings.effect, settings.isEnabled)
        lastRhythm = settings.weatherRhythm
        lastScene = WeatherScene.current(in: settings)
        // "Any kind of input": used only to ask how long ago the last one was.
        let anyInput = CGEventType(rawValue: ~0)
        let debugButton = debugButton
        tracker = WindowTracker(
            provider: CGWindowListProvider(),
            filter: WindowFilter(excludedPID: ProcessInfo.processInfo.processIdentifier),
            screens: { ScreenGeometry.allDisplayFrames() },
            // Windows are dragged, resized and closed with the mouse, so a held button is the cue to
            // look more often. This reads the button state only; no events are observed.
            isUserInteracting: { NSEvent.pressedMouseButtons != 0 || debugButton.isOn },
            // With nobody at the Mac, windows rarely change, so they are checked less often.
            // This asks only how many seconds have passed since the last input of any kind.
            secondsSinceUserInput: {
                anyInput.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) } ?? 0
            }
        )
        tracker.onChange = { [weak self] snapshot, diff in
            self?.windowsDidChange(snapshot, diff)
        }
        // A snowball rolled by hand takes its snow from the weather on whichever screen it is on.
        snowmen.onGather = { [weak self] owner, stretch, point in
            guard let self, let gathered = self.controller(at: point)?.gatherSnow(from: owner, stretch: stretch) else {
                return 0
            }
            // Wet snow packs: more of what a ball rolls over ends up in it. Powder hardly does.
            return gathered * self.snowCondition.traits.packing
        }
        snowmen.onSnowDepth = { [weak self] owner, point in
            self?.controller(at: point)?.snowDepth(on: owner, atScreenX: point.x) ?? 0
        }
        // The pointer drawn gently through settled snow leaves a furrow in it.
        snowmen.onPress = { [weak self] from, to in
            guard let controller = self?.controller(at: to) else { return }
            // Coming from another screen, the mark begins where it came on to this one.
            controller.pressSnow(fromScreenPoint: controller.geometry.frame.contains(from) ? from : to, to: to)
        }
        // A snowball that breaks goes back to being snow, on whichever screen it broke on.
        snowmen.onBurst = { [weak self] burst in
            self?.controller(at: burst.point)?.scatterSnow(
                ofBallWithRadius: burst.radius, atScreenPoint: burst.point,
                velocity: burst.velocity, onAnEdge: burst.onAnEdge
            )
        }
        snowmen.onPuff = { [weak self] point in
            self?.controller(at: point)?.puff(atScreenPoint: point)
        }
        // And whatever lands in the snow sends some of it flying.
        snowmen.onKick = { [weak self] kick in
            self?.controller(at: kick.point)?.kickUpSnow(
                from: kick.owner, stretch: kick.stretch, share: kick.share, speed: kick.speed
            )
        }
        // Penguins share the desktop with the snowmen. They walk round whatever stands there, a
        // snowball that runs into one bowls it over, and they send the snow flying too.
        penguins.onKick = { [weak self] kick in
            self?.controller(at: kick.point)?.kickUpSnow(
                from: kick.owner, stretch: kick.stretch, share: kick.share, speed: kick.speed
            )
        }
        // Penguins walk round snowmen and snowballs, and stop short of the fire.
        penguins.obstacles = { [weak self] in
            guard let self else { return [] }
            return self.snowmen.footprints() + self.campfireFootprints
                + self.controllers.values.compactMap(\.foxFootprint)
                + self.controllers.values.flatMap { $0.snowWorkFootprints(archesToo: false) }
        }
        // An igloo is built of the snow lying where it goes up.
        penguins.onGather = { [weak self] owner, stretch, point in
            _ = self?.controller(at: point)?.gatherSnow(from: owner, stretch: stretch)
        }
        // Where a penguin walks through snow, its feet leave marks in it for a while.
        penguins.onTracks = { [weak self] tracks in
            guard let first = tracks.spots.first else { return }
            self?.controller(at: CGPoint(x: first, y: tracks.y))?.addFootprints(
                on: tracks.owner, atScreenX: tracks.spots, small: tracks.small
            )
        }
        snowmen.onBallsMoved = { [weak self] balls in
            guard let self else { return }
            // Bowling a penguin over takes most of the speed off a snowball: the penguin goes
            // sliding on, and the ball rolls to a stop where it hit.
            for id in self.penguins.meet(balls) { self.snowmen.slowBall(id, keeping: 0.3) }
            // One that reaches the tin cans or the skittles knocks them over, and loses a
            // little of its speed to each.
            for ball in balls {
                guard let controller = self.controller(at: ball.center) else { continue }
                let kept = controller.meetGames(
                    ball: ball.id, atScreenPoint: ball.center, radius: ball.radius, velocity: ball.velocity
                )
                if kept < 1 { self.snowmen.slowBall(ball.id, keeping: kept) }
            }
        }
    }

    var status: Status {
        guard !controllers.isEmpty else { return settings.isEnabled ? .unavailable : .off }
        switch plan.pauseReason {
        case .switchedOff: return .off
        case .onBattery: return .pausedOnBattery
        case .displayAsleep, .sessionInactive: return .pausedWhileAsleep
        case nil: break
        }
        guard controllers.values.contains(where: \.isRendering) else { return .pausedWhileHidden }
        let kind = settings.effect
        return plan.isReduced ? .runningLightly(kind, onBattery: conditions.power.isOnBattery) : .running(kind)
    }

    func start() {
        let app = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter

        observe(app, NSApplication.didChangeScreenParametersNotification) { $0.syncOverlays() }
        observe(app, Settings.didChangeNotification, object: settings) { $0.settingsDidChange() }

        observe(workspace, NSWorkspace.screensDidSleepNotification) { $0.setDisplayAwake(false) }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { $0.setDisplayAwake(true) }
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.refreshSessionState() }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.refreshSessionState() }

        // The system announces when the screen is locked and unlocked. Nothing is drawn behind the
        // lock screen, so the weather rests until it is unlocked.
        let system = DistributedNotificationCenter.default()
        observe(system, Notification.Name("com.apple.screenIsLocked")) { $0.refreshSessionState() }
        observe(system, Notification.Name("com.apple.screenIsUnlocked")) { $0.refreshSessionState() }

        // Moments when windows are likely to have changed without the mouse being involved.
        for name in [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
        ] {
            observe(workspace, name) { $0.tracker.noteActivity() }
        }

        powerMonitor.onChange = { [weak self] in self?.refreshPlan() }
        conditions.isDisplayAwake = assumesAwake || CGDisplayIsAsleep(CGMainDisplayID()) == 0
        conditions.isSessionActive = assumesAwake || Self.isSessionInUse()

        // The Dock grows and shrinks as apps open and close; look again when they do, and now and then.
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observe(workspace, name) { manager in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { manager.refreshDocks() }
            }
        }
        let dockTimer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshDocks() }
        }
        dockTimer.tolerance = 5
        RunLoop.main.add(dockTimer, forMode: .common)
        self.dockTimer = dockTimer

        let clockTimer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.minuteDidPass() }
        }
        clockTimer.tolerance = 10
        RunLoop.main.add(clockTimer, forMode: .common)
        self.clockTimer = clockTimer

        // What was lying when the app was last open, if it is still to be put back. It is put
        // back on the screens as they get their overlays, and then forgotten.
        almanac = keeper.loadAlmanac()
        snowmen.onBuilt = { [weak self] in self?.noteSnowman() }
        if settings.remembersSnow, let memory = keeper.loadSnow(), memory.isFresh(at: Date(), in: settings.effect) {
            rememberedSnow = memory
        }
        refreshPlan(force: true)
        syncOverlays()
        rememberedSnow = nil
        updateExtras()
        updateForecasting()
        debugTools = DebugTools.makeIfRequested(
            controllers: { [weak self] in self?.orderedControllers ?? [] },
            toggle: { [settings] in settings.isEnabled.toggle() },
            switchTo: { [settings, weak self] change in
                // A kind of weather; "wind=0.8", "intensity=2", "screens=off"; or one of the winter extras:
                // "plough", "sleigh", "snowman" (build one), "snowman=add" (one appears), "snowmen=clear",
                // "snowman=drop@700x400" (carry the first one there and let go), "snowmen=list",
                // "snowballs=on", "snowball=400x300". Also "pointer=400x300" / "pointer=off" (a stand-in
                // pointer, in points from the bottom-left of each screen), "lightning=on", "pointerplay=off",
                // and "trigger=lightning" or "trigger=meteor" to make one happen now. For rolling by hand:
                // "roll" (a new snowball), "roll=at@700x400" (one that lands on whatever is below there),
                // "roll=to@900" (drag the newest one along its edge to x = 900
                // and let go), "roll=stack" (carry the newest onto the first and let go), "roll=drop@120"
                // (lift the newest 120 points and let go), "sweep=300x900@70"
                // (the pointer sweeps along at that height, no button down), "throw=700x600" (throw the
                // newest ball at that speed), "bowl=600" (set the newest ball rolling at that speed),
                // "size=20" (make the newest ball that big), "knock=3" (set the first snowman leaning at
                // that many radians a second), "snowmen=hit" (which window a click on each piece, and
                // beside it, would land on), "snowmen=hitmap" (the same as a small map of each piece's
                // window), "shortcut=throwSnowball@700x400" (what that keyboard
                // shortcut does, with the pointer there; see `ShortcutAction` for the names),
                // "sweeping=off". For what lies on windows: "mouse=down" and
                // "mouse=up" (as if a button were held, so a window moved by a script is followed as a
                // drag is), "snow=lay@14" (a covering that deep on every window top), "piles=list",
                // "watch=1234" (120 lines a second about what lies on that window) and "watch=off",
                // "hidden=on" and "hidden=off" (as if the weather were covered, as it is while
                // Mission Control is showing). For version 2: "scene=blizzard" (see `WeatherScene` for
                // the names), "gusts=on", "trigger=squall" (rain and hail: the next squall comes now),
                // "rhythm=seasons" (see `WeatherRhythm`), "forecast" (change the weather now, as it
                // would change when next due), "forecast=1@22" (the same, as if it were January at
                // ten at night), and "weather" (says what the weather is set to). For the penguins:
                // "penguin=add" and "penguin=add@700x500" (one drops in), "penguins=list",
                // "penguins=clear", "penguin=drop@700x400" (carry the first one there and let go),
                // "penguin=throw@600x300" (let the first one go where it is, at that speed),
                // "penguin=walk@900" (send the first one walking to x = 900), "penguin=knock@400"
                // (a snowball going that fast hits the first one), "penguin=poke" (click it),
                // "penguins=near" (for three seconds, as though the pointer were beside each one),
                // "penguins=hit" (which window a click on each one, and beside it, would land on)
                // and "penguins=shot" (a picture of each in the snapshot folder).
                if self?.onDebugCommand?(change) == true { return }
                if self?.debugVersionThree(change) == true { return }
                if self?.debugVersionFour(change) == true { return }
                let parts = change.split(separator: "=").map(String.init)
                func say(_ line: String) { FileHandle.standardError.write(Data((line + "\n").utf8)) }
                func point(_ text: String) -> CGPoint? {
                    let numbers = text.split(separator: "x").compactMap { Double($0) }
                    return numbers.count == 2 ? CGPoint(x: numbers[0], y: numbers[1]) : nil
                }
                if change == "plough" {
                    self?.sendSnowplough()
                } else if change == "sleigh" || change == "flyby" {
                    // Whatever flies past in the weather of the moment.
                    let sent = self?.sendFlyBy() ?? false
                    say("fly-by: \(sent ? "sent" : "nothing to send, or one is on its way")")
                } else if change == "snowman" {
                    self?.buildSnowman()
                } else if change == "snowman=add" {
                    self?.snowmen.addSnowman()
                } else if change == "roll" {
                    self?.rollSnowball()
                } else if parts.count == 2, parts[0] == "roll", parts[1].hasPrefix("at@"),
                          let spot = point(String(parts[1].dropFirst(3))) {
                    self?.rollSnowball(near: spot)
                } else if parts.count == 2, parts[0] == "bowl", let speed = Double(parts[1]) {
                    self?.snowmen.debugBowlNewest(at: CGFloat(speed))
                } else if parts.count == 2, parts[0] == "knock", let rate = Double(parts[1]) {
                    self?.snowmen.debugKnockFirst(by: CGFloat(rate))
                } else if parts.count == 2, parts[0] == "size", let radius = Double(parts[1]) {
                    self?.snowmen.debugSizeNewest(to: CGFloat(radius))
                } else if parts.count == 2, parts[0] == "shortcut" {
                    // "shortcut=buildSnowman@700x400": what that key would do with the pointer there.
                    let pieces = parts[1].split(separator: "@").map(String.init)
                    guard let name = pieces.first, let action = ShortcutAction(rawValue: name) else {
                        say("shortcut \(parts[1]): no such action")
                        return
                    }
                    let spot = pieces.count == 2 ? point(pieces[1]) : nil
                    let done = self?.perform(action, at: spot ?? NSEvent.mouseLocation) ?? false
                    say("shortcut \(name): \(done ? "done" : "not available just now")")
                } else if parts.count == 2, parts[0] == "sweep" {
                    // "sweep=300x900@70": the pointer sweeps from x = 300 to x = 900 at height 70.
                    let pieces = parts[1].split(separator: "@")
                    if pieces.count == 2, let span = point(String(pieces[0])), let height = Double(pieces[1]) {
                        self?.snowmen.debugSweep(
                            from: CGPoint(x: span.x, y: CGFloat(height)), to: CGPoint(x: span.y, y: CGFloat(height))
                        )
                    }
                } else if parts.count == 2, parts[0] == "draw" {
                    // "draw=300x70@900x70": the pointer is drawn gently from the one spot to the other.
                    let pieces = parts[1].split(separator: "@")
                    if pieces.count == 2, let from = point(String(pieces[0])), let to = point(String(pieces[1])) {
                        self?.snowmen.debugDraw(from: from, to: to)
                    }
                } else if parts.count == 2, parts[0] == "throw", let speed = point(parts[1]) {
                    self?.snowmen.debugThrowNewest(velocity: CGVector(dx: speed.x, dy: speed.y))
                } else if parts.count == 2, parts[0] == "sweeping" {
                    settings.sweepsSnowballs = parts[1] == "on"
                } else if change == "roll=stack" {
                    self?.snowmen.debugStackNewest()
                } else if parts.count == 2, parts[0] == "roll", parts[1].hasPrefix("drop@"),
                          let height = Double(parts[1].dropFirst(5)) {
                    self?.snowmen.debugDropNewest(from: CGFloat(height))
                } else if parts.count == 2, parts[0] == "roll", parts[1].hasPrefix("to@"),
                          let x = Double(parts[1].dropFirst(3)) {
                    self?.snowmen.debugRollNewest(to: CGFloat(x))
                } else if change == "snowmen=shot" {
                    // Saves a picture of each snowman and snowball in the snapshot folder.
                    guard let folder = ProcessInfo.processInfo.environment["SNOWDRIFT_SNAPSHOT_DIR"] else { return }
                    let directory = URL(fileURLWithPath: folder, isDirectory: true)
                    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let stamp = Int(Date().timeIntervalSince1970 * 10) % 100_000
                    for picture in self?.snowmen.debugPictures() ?? [] {
                        DebugTools.writePNG(picture.image, to: directory.appendingPathComponent("\(stamp)-\(picture.name).png"))
                    }
                } else if parts.count == 2, parts[0] == "mouse" {
                    self?.debugButton.isOn = parts[1] == "down"
                } else if parts.count == 2, parts[0] == "hidden" {
                    self?.controllers.values.forEach { $0.debugHidden = parts[1] == "on" }
                } else if parts.count == 2, parts[0] == "snow", parts[1].hasPrefix("lay@"),
                          let depth = Double(parts[1].dropFirst(4)) {
                    self?.controllers.values.forEach { $0.debugLayDown(depth: CGFloat(depth)) }
                } else if change == "piles=list" {
                    self?.controllers.values.forEach { $0.debugLines().forEach(say) }
                } else if parts.count == 2, parts[0] == "watch" {
                    self?.debugWatch(WindowID(parts[1]))
                } else if change == "penguin=add" {
                    say("penguin=add: \(self?.penguins.addPenguin() == true ? "done" : "no room for another")")
                } else if parts.count == 2, parts[0] == "penguin", parts[1].hasPrefix("add@"),
                          let spot = point(String(parts[1].dropFirst(4))) {
                    say("penguin=add: \(self?.penguins.addPenguin(near: spot) == true ? "done" : "no room for another")")
                } else if parts.count == 2, parts[0] == "penguin", parts[1].hasPrefix("drop@"),
                          let spot = point(String(parts[1].dropFirst(5))) {
                    self?.penguins.debugDropFirst(at: spot)
                } else if parts.count == 2, parts[0] == "penguin", parts[1].hasPrefix("throw@"),
                          let speed = point(String(parts[1].dropFirst(6))) {
                    self?.penguins.debugThrowFirst(velocity: CGVector(dx: speed.x, dy: speed.y))
                } else if parts.count == 2, parts[0] == "penguin", parts[1].hasPrefix("walk@"),
                          let x = Double(parts[1].dropFirst(5)) {
                    say("penguin=walk: \(self?.penguins.debugWalkFirst(to: CGFloat(x)) ?? "")")
                } else if parts.count == 2, parts[0] == "penguin", parts[1].hasPrefix("knock@"),
                          let speed = Double(parts[1].dropFirst(6)) {
                    self?.penguins.debugKnockFirst(velocity: CGVector(dx: speed, dy: 0))
                } else if change == "penguin=poke" {
                    self?.penguins.debugPokeFirst()
                } else if change == "penguins=near" {
                    self?.penguins.debugPretendPointerIsNear(for: 3)
                } else if change == "penguins=list" {
                    self?.penguins.debugLines().forEach(say)
                } else if change == "penguins=hit" {
                    self?.penguins.debugHitLines().forEach(say)
                } else if change == "penguins=clear" {
                    self?.removeAllPenguins()
                } else if change == "penguins=shot" {
                    guard let folder = ProcessInfo.processInfo.environment["SNOWDRIFT_SNAPSHOT_DIR"] else { return }
                    let directory = URL(fileURLWithPath: folder, isDirectory: true)
                    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let stamp = Int(Date().timeIntervalSince1970 * 10) % 100_000
                    for picture in self?.penguins.debugPictures() ?? [] {
                        DebugTools.writePNG(picture.image, to: directory.appendingPathComponent("\(stamp)-\(picture.name).png"))
                    }
                } else if change == "snowmen=list" {
                    self?.snowmen.debugLines().forEach(say)
                } else if change == "snowmen=hit" {
                    self?.snowmen.debugHitLines().forEach(say)
                } else if change == "snowmen=hitmap" {
                    self?.snowmen.debugHitMaps().forEach(say)
                } else if parts.count == 2, parts[0] == "snowman", parts[1].hasPrefix("drop@"),
                          let spot = point(String(parts[1].dropFirst(5))) {
                    self?.snowmen.debugCarryFirst(to: spot)
                } else if parts.count == 2, parts[0] == "pointer" {
                    let spot = point(parts[1])
                    self?.controllers.values.forEach { $0.debugPointer = spot }
                } else if parts.count == 2, parts[0] == "trigger" {
                    let done = self?.controllers.values.contains { $0.debugTrigger(parts[1]) } ?? false
                    say("trigger \(parts[1]): \(done ? "done" : "not available in this weather")")
                } else if parts.count == 2, parts[0] == "lightning" {
                    settings.lightning = parts[1] == "on"
                } else if parts.count == 2, parts[0] == "pointerplay" {
                    settings.pointerPlay = parts[1] == "on"
                } else if change == "snowmen=clear" {
                    self?.removeAllSnowmen()
                } else if parts.count == 2, parts[0] == "wallpaper" {
                    settings.changesWallpaper = parts[1] == "on"
                } else if parts.count == 2, parts[0] == "snowballs" {
                    settings.throwsSnowballs = parts[1] == "on"
                } else if parts.count == 2, parts[0] == "snowball" {
                    let numbers = parts[1].split(separator: "x").compactMap { Double($0) }
                    if numbers.count == 2 { self?.throwSnowball(atScreenPoint: CGPoint(x: numbers[0], y: numbers[1])) }
                } else if parts.count == 2, parts[0] == "game" {
                    // "game=list" (where each game stands), "game=tinCans" and "game=skittles" (a
                    // snowball thrown at the highest piece standing), "game=tinCans@1" (at that
                    // piece), "game=tinCans@1+9x0" (that far from its middle), and
                    // "game=skittles@roll" (a snowball set down beside the row, to be bowled
                    // with "bowl=").
                    if parts[1] == "list" {
                        let lines = self?.orderedControllers.flatMap(\.debugGames) ?? []
                        say(lines.isEmpty ? "games: none" : lines.joined(separator: "\n"))
                        return
                    }
                    let pieces = parts[1].split(separator: "@").map(String.init)
                    guard let name = pieces.first, let kind = KnockGame.Kind(rawValue: name) else {
                        say("game \(parts[1]): no such game")
                        return
                    }
                    let aim = pieces.count == 2 ? pieces[1].split(separator: "+").map(String.init) : []
                    let isRoll = aim.first == "roll"
                    if aim.first == "snowman" {
                        // "game=tinCans@snowman": a snowman is built right where the game stands.
                        guard let spot = self?.orderedControllers.lazy.compactMap({ $0.debugGameSpot(kind, piece: 1) }).first else {
                            say("game \(name): not set up")
                            return
                        }
                        self?.buildSnowman(near: spot)
                        say("game \(name): a snowman wanted at \(Int(spot.x))")
                        return
                    }
                    let piece = isRoll ? 0 : aim.first.flatMap { Int($0) }
                    guard let spot = self?.orderedControllers.lazy.compactMap({ $0.debugGameSpot(kind, piece: piece) }).first else {
                        say("game \(name): not set up, or that piece is down")
                        return
                    }
                    if isRoll {
                        // Set down to the left of the row, on whatever the row stands on.
                        self?.rollSnowball(near: CGPoint(x: spot.x - 95, y: spot.y + 30))
                        say("game \(name): a snowball beside it, at \(Int(spot.x - 95))")
                        return
                    }
                    let nudge = aim.count == 2 ? point(aim[1]) : nil
                    let target = CGPoint(x: spot.x + (nudge?.x ?? 0), y: spot.y + (nudge?.y ?? 0))
                    let thrown = self?.throwSnowball(atScreenPoint: target) ?? false
                    say("game \(name): snowball \(thrown ? "thrown" : "not thrown") at \(Int(target.x)),\(Int(target.y))")
                } else if parts.count == 2, parts[0] == "scene" {
                    if let scene = WeatherScene(rawValue: parts[1]) {
                        scene.apply(to: settings)
                    } else {
                        say("scene \(parts[1]): no such scene")
                    }
                } else if parts.count == 2, parts[0] == "gusts" {
                    settings.gustyWind = parts[1] == "on"
                } else if parts.count == 2, parts[0] == "ice" {
                    // "ice=on" and "ice=off": the Icicles and Frost setting.
                    settings.iceAndFrost = parts[1] == "on"
                } else if parts.count == 2, parts[0] == "snowmen", parts[1].hasPrefix("melt@") {
                    // "snowmen=melt@0.5" shows every snowman half melted and holds it there;
                    // "snowmen=melt@off" hands them back to the weather.
                    self?.snowmen.debugMelt(to: Double(parts[1].dropFirst(5)).map { CGFloat($0) })
                } else if parts.count == 2, parts[0] == "snowmen", parts[1].hasPrefix("cap@"),
                          let share = Double(parts[1].dropFirst(4)) {
                    // "snowmen=cap@0.8": that share of a full cap of snow on every snowman's hat.
                    self?.snowmen.debugCap(to: CGFloat(share))
                } else if change == "snowmen=shed" {
                    // Knocks the snow off every snowman's hat.
                    self?.snowmen.debugDropCaps()
                } else if parts.count == 2, parts[0] == "penguins", parts[1].hasPrefix("cap@"),
                          let share = Double(parts[1].dropFirst(4)) {
                    // "penguins=cap@0.8": that share of a full cap of snow on every penguin's head.
                    self?.penguins.debugCap(to: CGFloat(share))
                } else if parts.count == 2, parts[0] == "rhythm" {
                    if let rhythm = WeatherRhythm(rawValue: parts[1]) {
                        settings.weatherRhythm = rhythm
                    } else {
                        say("rhythm \(parts[1]): no such rhythm")
                    }
                } else if parts[0] == "forecast" {
                    if parts.count == 2 {
                        let numbers = parts[1].split(separator: "@").compactMap { Int($0) }
                        if numbers.count == 2 { self?.debugCalendar = (numbers[0], numbers[1]) }
                    }
                    self?.forecastIfDue(force: true)
                    say("forecast: \(self?.debugWeatherLine() ?? "")")
                } else if change == "weather" {
                    say("weather: \(self?.debugWeatherLine() ?? "")")
                } else if let kind = EffectKind(rawValue: change) {
                    settings.effect = kind
                } else if parts.count == 2, parts[0] == "wind", let value = Double(parts[1]) {
                    settings.wind = value
                } else if parts.count == 2, parts[0] == "intensity", let value = Double(parts[1]) {
                    settings.intensity = value
                } else if parts.count == 2, parts[0] == "screens" {
                    for screen in NSScreen.screens {
                        settings.setScreen(ScreenGeometry(screen: screen).identifier, enabled: parts[1] == "on")
                    }
                }
            }
        )
        debugTools?.drawCharacters = { [weak self] context, frame in
            self?.drawCharacters(in: context, screenFrame: frame)
        }
    }

    /// Draws the snowmen, the penguins and their igloo on one screen as they look at this
    /// moment: what stands on the desktop apart from the weather itself.
    /// - Parameter context: In points, with its origin at the bottom-left corner of that screen.
    func drawCharacters(in context: CGContext, screenFrame: CGRect) {
        snowmen.draw(in: context, screenFrame: screenFrame)
        penguins.draw(in: context, screenFrame: screenFrame)
    }

    func stop() {
        keepSnow()
        keeper.keep(almanac)
        realWeather.stop()
        sound.stop()
        observers.forEach { $0.center.removeObserver($0.token) }
        observers.removeAll()
        weatherTimer?.invalidate()
        dockTimer?.invalidate()
        flyByTimer?.invalidate()
        forecastTimer?.invalidate()
        forecastTimer = nil
        clockTimer?.invalidate()
        clockTimer = nil
        holdTimer?.invalidate()
        holdTimer = nil
        debugWatchTimer?.invalidate()
        debugWatchTimer = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        snowmen.close()
        penguins.close()
        powerMonitor.stop()
        tracker.stop()
        controllers.values.forEach { $0.close() }
        controllers.removeAll()
    }

    private func observe(
        _ center: NotificationCenter,
        _ name: Notification.Name,
        object: AnyObject? = nil,
        _ handler: @escaping @MainActor (OverlayManager) -> Void
    ) {
        let token = center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                handler(self)
            }
        }
        observers.append((center, token))
    }

    /// The overlays from left to right, so debug output numbers them the same way each time.
    private var orderedControllers: [OverlayWindowController] {
        controllers.values.sorted { $0.geometry.frame.minX < $1.geometry.frame.minX }
    }

    // MARK: - Screens

    /// Makes the overlays match the screens: one for each connected screen that has the weather
    /// switched on. Overlays that are still wanted are left running, so changing one screen does
    /// not clear the others.
    private func syncOverlays() {
        let screens = NSScreen.screens.map { (screen: $0, geometry: ScreenGeometry(screen: $0)) }
        let wanted = screens.filter { settings.isScreenEnabled($0.geometry.identifier) }

        for (identifier, controller) in controllers {
            // A screen that was unplugged, switched off, or moved or resized gets a fresh overlay.
            let stillThere = wanted.contains { $0.geometry == controller.geometry }
            if !stillThere {
                controller.close()
                controllers[identifier] = nil
            }
        }

        for (screen, geometry) in wanted where controllers[geometry.identifier] == nil {
            let controller = OverlayWindowController(
                screen: screen,
                kind: settings.effect,
                hidesFromScreenCapture: settings.hidesFromScreenCapture,
                ignoresVisibility: assumesAwake
            )
            controller.onRenderingChange = { [weak self] in self?.renderingDidChange() }
            controller.scores = ScoreBook(
                best: { [settings] in settings.bestThrows(for: $0) },
                record: { [settings] in settings.recordThrows($1, for: $0) }
            )
            controller.obstacles = { [weak self] in
                guard let self else { return [] }
                return self.snowmen.footprints(ballsToo: false) + (self.penguins.iglooFootprint.map { [$0] } ?? [])
            }
            controller.onHeat = { [weak self] in self?.heatDidChange() }
            controller.onSighting = { [weak self] sighting in self?.noteSighting(sighting) }
            // What was lying on this screen when the app was last open goes back on it.
            if let memory = rememberedSnow, let kept = memory.screens.first(where: { $0.screen == controller.screenKey }) {
                let away = Date().timeIntervalSince(memory.savedAt)
                controller.restore(kept, fallen: SnowMemory.fallen(in: away, intensity: settings.intensity))
            }
            controller.onSnowmanBuilt = { [weak self] feet, variant in
                self?.snowmen.addSnowman(atFeet: feet, variant: variant)
            }
            // A snowball thrown at the screen knocks whatever stands where it comes down.
            controller.onSnowballStrike = { [weak self] point, velocity, _ in
                // It comes in from one side or the other, and never quite straight on.
                let across = max(abs(velocity.dx), Self.thrownSnowballPace) * (velocity.dx < 0 ? -1 : 1)
                self?.snowmen.strike(at: point, radius: Self.thrownSnowballSize, velocity: CGVector(
                    dx: across * Self.thrownSnowballWeight, dy: velocity.dy
                ))
                self?.penguins.strike(
                    at: point, radius: Self.thrownSnowballSize, velocity: CGVector(dx: across * 2, dy: velocity.dy)
                )
            }
            // A squall in the snow now and then takes a snowman's hat.
            controller.onLightning = { [weak self] in self?.sound.thunder() }
            controller.onCue = { [weak self] cue in self?.sound.play(cue) }
            controller.onRinksChanged = { [weak self] in self?.rinksDidChange() }
            controller.onSquall = { [weak self] wind, frame in
                self?.snowmen.squall(blowing: wind, on: frame)
            }
            // Snowmen and snowballs on a window that is being dragged are drawn on it frame by frame, as its snow is.
            let screenName = geometry.identifier
            controller.onFollow = { [weak self] owner, origin in
                self?.snowmen.follow(owner, to: origin, screen: screenName)
                self?.penguins.follow(owner, to: origin, screen: screenName)
            }
            controller.setOptions(effectOptions)
            controller.setSideOptions(sideOptions)
            controller.setWeather(kind: settings.effect, intensity: settings.intensity, wind: settings.wind)
            controller.windowsDidChange(steadyWindows, velocities: [:])
            controllers[geometry.identifier] = controller
            controller.apply(plan)
        }

        chooseCampfireHost()

        // Share one particle allowance between the screens, so more displays do not mean more load.
        let ordered = orderedControllers
        let areas = ordered.map { $0.geometry.frame.width * $0.geometry.frame.height }
        let limits = ParticleBudget.limits(total: Self.particleBudget, areas: areas)
        for (controller, limit) in zip(ordered, limits) {
            controller.setParticleLimit(min(limit, Self.particlesPerScreen))
        }

        updateTracking()
        updateExtras()
        pushSurfacesToSnowmen()
        onStatusChange?()
    }

    private func refreshDocks() {
        controllers.values.forEach { $0.refreshDock() }
        chooseCampfireHost()
        pushSurfacesToSnowmen()
    }

    /// The choices from Settings that individual kinds of weather act on.
    private var effectOptions: EffectOptions {
        EffectOptions(
            lightning: settings.lightning, reactsToPointer: settings.pointerPlay, gusts: settings.gustyWind,
            ice: settings.iceAndFrost, strength: settings.intensity, isNight: isDark,
            paperBoats: settings.paperBoats, snow: snowCondition, ducks: settings.animals
        )
    }

    /// What the snow is like just now: as chosen, or slush while it is sleet that falls.
    private var snowCondition: SnowCondition {
        settings.snowCondition.suited(to: settings.effect)
    }

    /// A frozen puddle has become fit to skate on, or has stopped being: the penguins are told
    /// where the ice that will carry them now is.
    private func rinksDidChange() {
        penguins.setRinks(controllers.values.flatMap { controller in
            controller.bearingRinks.map { PenguinStage.Rink(stretch: $0, y: controller.geometry.frame.minY) }
        })
    }

    private var sideOptions: SideOptions {
        SideOptions(
            animals: settings.animals, programme: programme, games: settings.games, isDark: isDark,
            kite: settings.flyKite, clouds: settings.clouds,
            rainOnGlass: settings.rainOnGlass, mistedGlass: settings.mistedGlass,
            garden: settings.garden, whirlwinds: settings.whirlwinds,
            campfire: settings.campfire, warmLamp: settings.warmLamp, sky: skyTonight
        )
    }

    /// The moment the sky's calendar is read at: now, unless a trial has asked for another.
    private var skyMoment: Date { debugDate ?? Date() }

    /// What the sky's own calendar has for tonight, once it is dark: nil by day, on an ordinary
    /// night, and with the calendar switched off.
    private var skyTonight: SkyNight? {
        guard settings.skyCalendar, isDark else { return nil }
        let southern = Hemisphere.isSouthern(regionCode: Locale.current.region?.identifier)
        let night = SkyCalendar.tonight(at: skyMoment, calendar: .current, southern: southern)
        return night.isSpecial ? night : nil
    }

    /// A line for the menu about tonight's sky, if it has anything in it. It is there from the
    /// afternoon on, before it is dark enough to see any of it, and through the night.
    var skyLine: String? {
        guard settings.skyCalendar else { return nil }
        // Once it is light the night is over, and the next one is not told of until noon.
        guard isDark || Calendar.current.component(.hour, from: skyMoment) >= 12 else { return nil }
        let southern = Hemisphere.isSouthern(regionCode: Locale.current.region?.identifier)
        let night = SkyCalendar.tonight(at: skyMoment, calendar: .current, southern: southern)
        return night.isSpecial ? night.localizedLine : nil
    }

    /// What today's occasion, if it is one, puts on the screen at this hour.
    private var programme: OccasionProgramme {
        let now = Date()
        let zone = TimeZone.current
        if let debugOccasion {
            return debugOccasion.pace.map { OccasionProgramme(fireworks: $0) }
                ?? OccasionCalendar.programme(for: debugOccasion.occasions, on: now, timeZone: zone, isDark: isDark)
        }
        return OccasionCalendar.programme(on: now, timeZone: zone, choices: settings.occasionChoices, isDark: isDark)
    }

    /// Snowmen stand on the same edges the snow lands on. This hands them the latest ones from every screen.
    /// - Parameter velocities: How fast each window that moved is going, in display coordinates (y down).
    private func pushSurfacesToSnowmen(velocities: [WindowID: CGVector] = [:]) {
        var moving: [Surface.Owner: CGVector] = [:]
        // The stage works with y pointing up, as windows are placed.
        for (id, velocity) in velocities { moving[.window(id)] = CGVector(dx: velocity.dx, dy: -velocity.dy) }
        snowmen.setSurfaces(controllers.values.flatMap(\.displaySurfaces), velocities: moving)
        // Penguins stand on the same edges, as the snowmen have just worked them out.
        penguins.setSurfaces(snowmen.edges, velocities: moving)
    }

    // MARK: - Winter extras

    /// Whether snow is falling right now, which is when the winter extras are available.
    var isSnowing: Bool {
        plan.isRunning && settings.effect == .snow && !controllers.isEmpty
    }

    var snowmanCount: Int { snowmen.count }

    /// Builds a snowman: snowballs roll in along the bottom of a screen and stack up. On the screen
    /// the pointer is on if the weather is showing there, otherwise on any screen that can show it.
    /// - Parameter spot: Where it is wanted, in AppKit screen coordinates: it is built along the
    ///   bottom of that screen, as near below the spot as there is room. `nil` for anywhere.
    func buildSnowman(near spot: CGPoint? = nil) {
        let variant = Int.random(in: 0..<Artwork.snowmanVariants)
        let pointer = spot ?? NSEvent.mouseLocation
        let ordered = controllers.values.sorted { first, _ in first.geometry.frame.contains(pointer) }
        for controller in ordered {
            let frame = controller.geometry.frame
            let wanted = spot.flatMap { frame.contains($0) ? $0.x : nil }
            var taken = snowmen.standingAlongBottom(of: frame)
            // Not on top of the penguins' igloo either.
            if let igloo = penguins.iglooFootprint?.stretch, frame.minX <= igloo.upperBound, frame.maxX >= igloo.lowerBound {
                taken += [igloo.lowerBound + 10, (igloo.lowerBound + igloo.upperBound) / 2, igloo.upperBound - 10]
            }
            // Nor in the fire.
            for fire in campfireFootprints where fire.owner == .ground {
                taken += [fire.stretch.lowerBound - 20, (fire.stretch.lowerBound + fire.stretch.upperBound) / 2, fire.stretch.upperBound + 20]
            }
            // Nor into what has been built of snowballs there.
            for work in controller.snowWorkFootprints(archesToo: true) where work.owner == .ground || work.owner == .dock {
                taken += [work.stretch.lowerBound, (work.stretch.lowerBound + work.stretch.upperBound) / 2, work.stretch.upperBound]
            }
            if controller.buildSnowman(variant: variant, nearScreenX: wanted, avoiding: taken) { return }
        }
        // Nowhere to show it being built just now, so it simply appears.
        snowmen.addSnowman()
    }

    /// The overlay on the screen that `point` is on, in AppKit screen coordinates.
    private func controller(at point: CGPoint) -> OverlayWindowController? {
        controllers.values.first { $0.geometry.frame.insetBy(dx: -1, dy: -1).contains(point) }
    }

    /// Drops a small snowball on the screen for the user to roll themselves.
    /// - Parameter spot: Where, in AppKit screen coordinates: it lands on whatever is below
    ///   there. `nil` for somewhere along the bottom of the main screen.
    func rollSnowball(near spot: CGPoint? = nil) {
        snowmen.addSnowball(near: spot)
    }

    func removeAllSnowmen() {
        snowmen.removeAll()
    }

    var penguinCount: Int { penguins.count }

    /// A penguin drops in.
    /// - Parameter spot: Where, in AppKit screen coordinates: it comes down on whatever is below
    ///   there. `nil` for somewhere over the middle of the main screen.
    /// - Returns: False if there are already as many as there may be.
    @discardableResult
    func addPenguin(near spot: CGPoint? = nil) -> Bool {
        penguins.addPenguin(near: spot)
    }

    func removeAllPenguins() {
        penguins.removeAll()
    }

    /// Whether another grown penguin could drop in just now.
    var canAddPenguin: Bool { isSnowing && penguins.adultCount < PenguinStage.limit }

    /// Whether one of the things without a shortcut of its own could be done just now.
    func canPerform(_ command: PlayCommand) -> Bool {
        switch command {
        case .addChick:
            return isSnowing && penguins.areOut && penguins.adultCount > 0
                && penguins.chickCount < PenguinColony.chickLimit
        case .dressSnowmen:
            return snowmen.canDress
        case .fireworks:
            return controllers.values.contains(where: \.isRendering)
        case .buildIgloo:
            return penguins.canBuildIgloo
        case .removeIgloo:
            return penguins.hasIgloo
        case .buildWall, .buildArch, .buildLantern:
            return isSnowing
        case .showPostcards:
            return true
        }
    }

    /// Does one of the things that have no keyboard shortcut of their own.
    /// - Returns: Whether it could be done just now.
    @discardableResult
    func perform(_ command: PlayCommand) -> Bool {
        guard canPerform(command) else { return false }
        switch command {
        case .addChick: return penguins.addChick()
        case .dressSnowmen:
            snowmen.dressAll()
            return true
        case .fireworks:
            return controllers.values.reduce(false) { $1.setOffFireworks(5) || $0 }
        case .buildIgloo:
            return penguins.buildIgloo()
        case .removeIgloo:
            penguins.removeIgloo()
            return true
        case .buildWall: return buildWithSnowballs(.wall, near: nil)
        case .buildArch: return buildWithSnowballs(.arch, near: nil)
        case .buildLantern: return buildWithSnowballs(.lantern, near: nil)
        case .showPostcards:
            showPostcards()
            return true
        }
    }

    // MARK: - The time of day

    /// The hour to go by: the Mac's own clock, in the time zone it is set to.
    private var hourNow: Int {
        debugCalendar?.hour ?? Calendar.current.component(.hour, from: Date())
    }

    /// Whether it is night for the penguins, which sleep through it.
    private var isBedtime: Bool {
        debugNight ?? PenguinColony.isBedtime(hour: hourNow)
    }

    /// Whether it is dark out by the clock, which is when a clear sky shows its stars. It goes
    /// by when the sun usually sets at this time of year.
    private var isDark: Bool {
        if let debugNight { return debugNight }
        let southern = Hemisphere.isSouthern(regionCode: Locale.current.region?.identifier)
        if let debugCalendar {
            let season = Season.of(month: debugCalendar.month, southern: southern)
            return DayPart.at(minute: debugCalendar.hour * 60, sun: .typical(of: season)) == .night
        }
        return SkyLook.at(Date(), calendar: .current, southern: southern, sun: sunTimes).part == .night
    }

    // MARK: - The snow remembers, and the almanac

    private let keeper = Keeper()
    /// The book of records. Written to its file a little after anything in it changes.
    private(set) var almanac = Almanac()
    /// Told when something new has been written in the almanac.
    var onAlmanacChange: (() -> Void)?
    private var almanacIsDirty = false
    /// What was lying when the app was last open, while the screens are being set up.
    private var rememberedSnow: SnowMemory?
    /// When the weather stopped being shown because the Mac slept or was locked.
    private var lookedAwayAt: Date?
    private var minutesSinceKept = 0

    /// Less than this long away is not worth a fall of snow: Mission Control, a glance elsewhere.
    private static let shortestAbsence: TimeInterval = 90

    /// Writes down what is lying, so that it is still lying when the app is next opened. With
    /// the memory switched off, or nothing of the kind lying, the file is taken away.
    private func keepSnow() {
        guard settings.remembersSnow, settings.isEnabled, SnowMemory.keeps(settings.effect) else {
            keeper.keep(nil as SnowMemory?)
            return
        }
        let screens = controllers.values.compactMap { $0.keptScreen() }.sorted { $0.screen < $1.screen }
        // Nothing to go by while no screen is showing the weather: what is written stays.
        guard !screens.isEmpty else { return }
        keeper.keep(SnowMemory(savedAt: Date(), kind: settings.effect, screens: screens))
        minutesSinceKept = 0
    }

    /// It went on falling for a time when nobody could see it.
    private func snowFell(during seconds: TimeInterval) {
        guard settings.remembersSnow, seconds >= Self.shortestAbsence, SnowMemory.keeps(settings.effect) else { return }
        let depth = SnowMemory.fallen(in: seconds, intensity: settings.intensity)
        controllers.values.forEach { $0.addFall(depth: depth) }
        noteDepth()
    }

    private func noteSighting(_ sighting: Sighting) {
        guard almanac.note(sighting, at: Date()) else { return }
        almanacDidChange()
    }

    private func noteSnowman() {
        almanac.noteSnowman(at: Date())
        almanacDidChange()
    }

    /// Looks at how deep the snow is lying, in case it has never lain so deep.
    private func noteDepth() {
        let deepest = controllers.values.map(\.deepestSnow).max() ?? 0
        guard almanac.noteSnow(depth: Double(deepest), at: Date()) else { return }
        almanacDidChange()
    }

    /// Something new is in the almanac: whoever is showing it is told, and it is written to
    /// its file shortly, so that several things at once make one writing.
    private func almanacDidChange() {
        onAlmanacChange?()
        guard !almanacIsDirty else { return }
        almanacIsDirty = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.almanacIsDirty else { return }
            self.almanacIsDirty = false
            self.keeper.keep(self.almanac)
        }
    }

    /// Clears the almanac: every record and everything seen.
    func clearAlmanac() {
        almanac = Almanac()
        almanacIsDirty = false
        keeper.keep(almanac)
        onAlmanacChange?()
    }

    /// What is coming next in the sky, soonest first.
    var skyComing: [SkyEvent] {
        let southern = Hemisphere.isSouthern(regionCode: Locale.current.region?.identifier)
        return SkyCalendar.upcoming(after: skyMoment, calendar: .current, southern: southern)
    }

    /// Once a minute: whatever goes by the time of day looks at the clock.
    private func minuteDidPass() {
        // What is lying is written down every few minutes, so that little is lost if the app
        // is stopped without warning.
        if plan.isRunning {
            noteDepth()
            minutesSinceKept += 1
            if minutesSinceKept >= 5 { keepSnow() }
        }
        penguins.setNight(isBedtime)
        let options = effectOptions
        controllers.values.forEach { $0.setOptions(options) }
        let side = sideOptions
        controllers.values.forEach { $0.setSideOptions(side) }
        updateSound()
    }

    /// Developer aids for what was added in version 3. Returns whether the switch was one of them.
    ///
    /// "night=on", "night=off" and "night=clock" (penguins sleep at night), "penguin=chick" (a
    /// chick drops in), "penguin=hop" and "penguin=slide" (the first grown penguin jumps across
    /// to another window, or slides for the fun of it, if it can from where it is),
    /// "snowman=pluck-hat" (takes the hat off the first snowman as the mouse would and lets it
    /// drop; the others are scarf, nose, leftArm and rightArm, and "snowman=pluck-hat@2" takes it
    /// off the second snowman), "snowman=toss-hat" (takes it off and tosses it; "@2" as before),
    /// "snowman=wear" and "snowman=wear@2" (carries the newest thing lying about over the first
    /// snowman, or the second, and lets go), "snowman=headshot" and "snowman=headshot@2" (a
    /// snowball lands on its head), "snowman=squall" (a squall takes every hat),
    /// "snowman=discard" (throws away the newest thing lying about, as its own menu would),
    /// "snowman=saved" (prints what is written down about each snowman's clothes),
    /// "snowman=patience@3" (what lies about goes home or fades after three seconds, not minutes),
    /// "play=addChick" (what that command does; see `PlayCommand` for the names), and
    /// "animals=off" or "animals=on" (any of the on/off choices; see `PlaySwitch` for the names).
    /// For the animals there are also "trigger=on-windows" (they keep to window tops from then
    /// on), "trigger=frog", "trigger=hedgehog", "trigger=butterfly" and "trigger=owl" (the
    /// animal comes, hops or settles now), and "trigger=near" and "trigger=far" (the stand-in
    /// pointer goes beside the animal that is out, or well away from it).
    private func debugVersionThree(_ change: String) -> Bool {
        func say(_ line: String) { FileHandle.standardError.write(Data((line + "\n").utf8)) }
        let parts = change.split(separator: "=", maxSplits: 1).map(String.init)
        // Real weather: "real" (says how things stand), "real=look" (asks now), "real=/a/file.json"
        // (from now on the answer is read from that file, and nobody is asked), "real=held"
        // (as if the weather had just been set by hand), "real=free" (as if that were over),
        // "town=Berlin@52.5x13.4" (chooses a town without a search) and "town=none".
        if parts[0] == "real" {
            if parts.count == 2, parts[1].hasPrefix("/") {
                realWeather.debugFile = URL(fileURLWithPath: parts[1])
                realWeather.lookNow(force: true)
            } else if parts.count == 2, parts[1] == "look" {
                forecastIfDue(force: true)
            } else if parts.count == 2, parts[1] == "held" {
                heldByHandUntil = Date().addingTimeInterval(RealWeather.interval)
            } else if parts.count == 2, parts[1] == "free" {
                heldByHandUntil = nil
                showRealWeatherIfFree()
            }
            let sun = sunTimes.map { "sun \($0.rise / 60):\(String(format: "%02d", $0.rise % 60))-\($0.set / 60):\(String(format: "%02d", $0.set % 60))" } ?? "sun unknown"
            let held = heldByHandUntil.map { "held \(Int($0.timeIntervalSinceNow.rounded())) s" } ?? "free"
            say("real: \(realWeather.debugLine); \(sun); \(held); night=\(isDark); \(debugWeatherLine())")
            return true
        }
        if parts.count == 2, parts[0] == "town" {
            if parts[1] == "none" {
                settings.realWeatherPlace = nil
            } else {
                let pieces = parts[1].split(separator: "@").map(String.init)
                let numbers = pieces.count == 2 ? pieces[1].split(separator: "x").compactMap { Double($0) } : []
                guard numbers.count == 2 else {
                    say("town \(parts[1]): write it as Name@latitudexlongitude")
                    return true
                }
                settings.realWeatherPlace = WeatherPlace(name: pieces[0], latitude: numbers[0], longitude: numbers[1])
            }
            say("town: \(realWeather.debugLine)")
            return true
        }
        if parts.count == 2, let choice = PlaySwitch(rawValue: parts[0]), let state = ["on": true, "off": false][parts[1]] {
            settings[keyPath: choice.setting] = state
            say("\(parts[0]): \(state ? "on" : "off")")
            return true
        }
        switch parts.first {
        case "occasion" where parts.count == 2:
            // "occasion=ramadan", "occasion=newYear+ownDay", "occasion=finale" (fireworks at that
            // pace: occasional, steady or finale), "occasion=none", "occasion=calendar".
            let names = parts[1].split(separator: "+").map(String.init)
            let paces: [String: OccasionProgramme.Pace] = ["occasional": .occasional, "steady": .steady, "finale": .finale]
            if parts[1] == "calendar" {
                debugOccasion = nil
            } else if let pace = paces[parts[1]] {
                debugOccasion = ([], pace)
            } else {
                debugOccasion = (names.compactMap(Occasion.init(rawValue:)), nil)
            }
            minuteDidPass()
            say("occasion: \(programme)")
        case "sound" where parts.count == 1:
            say(sound.debugLine)
        case "trigger" where parts.count == 2 && parts[1] == "thunder":
            sound.thunder()
            say("trigger thunder: asked for")
        case "volume" where parts.count == 2:
            settings.soundVolume = Double(parts[1]) ?? 0.5
            say("volume: \(settings.soundVolume)")
        case "night" where parts.count == 2:
            debugNight = ["on": true, "off": false][parts[1]]
            minuteDidPass()
            say("night: \(isBedtime ? "it is night" : "it is day")")
        case "date" where parts.count == 2:
            // "date=2026-12-13" (eleven at night on that day, where the Mac is) and "date=now".
            let numbers = parts[1].split(separator: "-").compactMap { Int($0) }
            debugDate = numbers.count == 3
                ? Calendar.current.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2], hour: 23))
                : nil
            minuteDidPass()
            say("date: \(debugDate.map { "\($0)" } ?? "now"); sky: \(skyLine ?? "nothing tonight")")
        case "memory" where parts.count == 2 && parts[1] == "save":
            keepSnow()
            let memory = keeper.loadSnow()
            let piles = memory?.screens.flatMap(\.piles) ?? []
            say("memory=save: \(piles.count) edges written down, the deepest \(piles.map(\.deepest).max() ?? 0) points")
        case "away" where parts.count == 2:
            // "away=1800": as though the Mac had slept half an hour.
            let seconds = Double(parts[1]) ?? 0
            snowFell(during: seconds)
            say("away=\(Int(seconds)): \(SnowMemory.fallen(in: seconds, intensity: settings.intensity)) points fell")
        case "almanac" where parts.count == 1:
            noteDepth()
            let seen = Sighting.allCases.compactMap { sighting in
                almanac.record(of: sighting).map { "\(sighting.rawValue) x\($0.times)" }
            }
            say("almanac: deepest \(almanac.deepestSnow), snowmen \(almanac.snowmenBuilt), seen: \(seen.joined(separator: ", "))")
        case "sky" where parts.count == 1:
            let southern = Hemisphere.isSouthern(regionCode: Locale.current.region?.identifier)
            let coming = SkyCalendar.upcoming(after: skyMoment, calendar: .current, southern: southern)
                .map { "\($0.kind) \($0.date)" }.joined(separator: "; ")
            say("sky: \(skyLine ?? "nothing tonight"); showing: \(skyTonight != nil); coming: \(coming)")
        case "penguin" where parts.count == 2 && parts[1] == "chick":
            say("penguin=chick: \(penguins.addChick() ? "done" : "no grown penguin out, or chicks enough")")
        case "penguin" where parts.count == 2 && parts[1] == "igloo":
            say("penguin=igloo: \(penguins.debugIgloo("build"))")
        case "igloo" where parts.count == 2:
            // "igloo=knock", "igloo=remove", "igloo=build".
            say("igloo=\(parts[1]): \(penguins.debugIgloo(parts[1]))")
        case "penguin" where parts.count == 2 && parts[1] == "hop":
            say("penguin=hop: \(penguins.debugHopFirst())")
        case "penguin" where parts.count == 2 && parts[1] == "slide":
            say("penguin=slide: \(penguins.debugSlideFirst())")
        case "penguin" where parts.count == 2 && parts[1] == "skate":
            say("penguin=skate: \(penguins.debugSkateFirst())")
        case "snowman" where parts.count == 2 && ["pluck-", "toss-", "wear", "headshot", "squall", "discard", "saved", "patience"].contains { parts[1].hasPrefix($0) }:
            // "@2" at the end picks the second snowman; without it, the first.
            let pieces = parts[1].split(separator: "@", maxSplits: 1).map(String.init)
            let index = (pieces.count == 2 ? Int(pieces[1]) ?? 1 : 1) - 1
            let what = pieces[0]
            if what == "wear" {
                say("snowman=wear: \(snowmen.debugWearNewest(on: index))")
            } else if what == "headshot" {
                say("snowman=headshot: \(snowmen.debugHeadShot(at: index, speed: 900))")
            } else if what == "squall" {
                snowmen.squall(blowing: 90, on: nil, certain: true)
                say("snowman=squall: every hat goes")
            } else if what == "patience" {
                // "snowman=patience@3": what lies about goes home, or fades, after three seconds.
                snowmen.debugPatience = pieces.count == 2 ? Double(pieces[1]) : nil
                say("snowman=patience: \(snowmen.debugPatience.map { "\($0)s" } ?? "as usual")")
            } else if what == "discard" {
                say("snowman=discard: \(snowmen.debugRemoveNewestGarment())")
            } else if what == "saved" {
                snowmen.debugSavedOutfits().forEach(say)
            } else if let garment = SnowmanGarment(rawValue: String(what.drop { $0 != "-" }.dropFirst())) {
                let toss = what.hasPrefix("toss-") ? CGVector(dx: 260, dy: 300) : nil
                say("snowman=\(what): \(snowmen.debugPluck(garment, from: index, tossedAt: toss))")
            } else {
                say("snowman=\(what): no such thing to take off (hat, scarf, nose, leftArm, rightArm)")
            }
        case "play" where parts.count == 2:
            guard let command = PlayCommand(rawValue: parts[1]) else {
                say("play \(parts[1]): no such command")
                return true
            }
            say("play \(parts[1]): \(perform(command) ? "done" : "not available just now")")
        default:
            return false
        }
        return true
    }

    /// Developer aid: the switches added for version 4. "clouds" lists where each cloud is on
    /// every screen ("clouds=on" and "clouds=off" are the Clouds with the Weather setting, like
    /// any other on/off choice).
    private func debugVersionFour(_ change: String) -> Bool {
        func say(_ line: String) { FileHandle.standardError.write(Data((line + "\n").utf8)) }
        let parts = change.split(separator: "=", maxSplits: 1).map(String.init)
        switch parts.first {
        case "clouds" where parts.count == 1:
            let lines = controllers.values.flatMap { $0.debugClouds() }
            say("clouds: \(lines.count) out")
            lines.forEach(say)
        case "look" where parts.count == 2:
            // "look=light" and "look=dark": this copy takes that appearance, whatever the Mac's is.
            NSApp.appearance = NSAppearance(named: parts[1] == "dark" ? .darkAqua : .aqua)
        case "glass" where parts.count == 1:
            controllers.values.forEach { say($0.debugGlass()) }
        case "wipe" where parts.count == 1:
            // A wavy stroke through the mist on every screen, as a pointer would leave.
            controllers.values.forEach { $0.debugWipeGlass() }
        case "run" where parts.count == 1:
            controllers.values.forEach { $0.debugRunOnGlass() }
        case "snow" where parts.count == 2:
            // "snow=wet": the kind of snow, as chosen in the menu.
            guard let kind = SnowCondition(rawValue: parts[1]) else { return false }
            settings.snowCondition = kind
            say("snow: \(settings.snowCondition.rawValue)")
        default:
            return false
        }
        return true
    }

    /// Sends the snowplough along the Dock now. Returns false if there is no Dock to clear.
    @discardableResult
    func sendSnowplough() -> Bool {
        controllers.values.reduce(false) { $1.sendSnowplough() || $0 }
    }

    /// Melts away the snow that has settled, on every screen. Returns false if there was none.
    @discardableResult
    func clearSnow() -> Bool {
        controllers.values.reduce(false) { $1.clearSnow() || $0 }
    }

    // MARK: - Postcards

    /// Where postcards are kept: a folder of the app's own.
    private(set) lazy var postcardDirectory: URL = {
        // Testing aid: SNOWDRIFT_SUPPORT_DIR keeps them somewhere other than Application Support.
        if let override = ProcessInfo.processInfo.environment["SNOWDRIFT_SUPPORT_DIR"] {
            return URL(fileURLWithPath: override, isDirectory: true).appendingPathComponent("Postcards", isDirectory: true)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return Postcard.defaultDirectory(inApplicationSupport: support)
    }()

    /// The last one saved since the app was opened.
    private var lastPostcard: URL?

    /// Mists the glass over round a spot, in AppKit screen coordinates, as breathing on it
    /// does. The pointer can then write in it, and it clears again in half a minute.
    /// - Returns: False if the weather is not showing where the spot is.
    @discardableResult
    func breatheOnGlass(at point: CGPoint) -> Bool {
        controllers.values.contains { $0.breatheOnGlass(atScreenPoint: point) }
    }

    /// Scatters crumbs on whatever is below a spot, to bring the birds down to it.
    /// - Parameter point: In AppKit screen coordinates.
    /// - Returns: False if there are no birds about just now: at night, in rough weather, or
    ///   with the animals switched off.
    func scatterCrumbs(at point: CGPoint) -> Bool {
        controllers.values.contains { $0.scatterCrumbs(atScreenPoint: point) }
    }

    /// Sends a small whirlwind along whatever is below a spot: the top of a window, the Dock,
    /// or the bottom of the screen. It lifts what lies in its way.
    /// - Parameter point: In AppKit screen coordinates.
    /// - Returns: False if one is out already or there is nowhere long enough for one to run.
    @discardableResult
    func sendWhirlwind(near point: CGPoint) -> Bool {
        controllers.values.contains { $0.sendWhirlwind(nearScreenPoint: point) }
    }

    // MARK: - Building with snowballs

    /// Which of the three goes up next when none is named: a wall, an arch, a lantern, in turn.
    private var nextSnowWork = SnowWork.wall

    /// Starts building a wall, an arch or a lantern of snowballs: on the screen the pointer is
    /// on if the weather is showing there, otherwise on any screen that can show it.
    /// - Parameters:
    ///   - kind: Which; nil for the next in turn.
    ///   - spot: Where it is wanted, in AppKit screen coordinates: on whatever is under the
    ///     spot. `nil` for anywhere.
    /// - Returns: False if it is not snowing, or there is nowhere with the room for it.
    @discardableResult
    func buildWithSnowballs(_ kind: SnowWork?, near spot: CGPoint?) -> Bool {
        guard isSnowing else { return false }
        let wanted = kind ?? nextSnowWork
        let pointer = spot ?? NSEvent.mouseLocation
        let ordered = controllers.values.sorted { first, _ in first.geometry.frame.contains(pointer) }
        for controller in ordered where controller.buildWithSnowballs(wanted, nearScreenPoint: spot) {
            nextSnowWork = wanted.next
            return true
        }
        return false
    }

    // MARK: - Heat

    /// Whether the campfire is burning on some screen: it is heard while it is.
    private var fireIsBurning = false

    /// Where the campfire is burning, if it is: its edge and the stretch of that it takes up,
    /// in AppKit screen coordinates.
    private var campfireFootprints: [(owner: Surface.Owner, stretch: ClosedRange<CGFloat>)] {
        controllers.values.compactMap(\.campfireFootprint)
    }

    /// There is one campfire: on the screen that has the Dock, and failing that on the one
    /// furthest to the left.
    private func chooseCampfireHost() {
        let ordered = orderedControllers
        let host = ordered.first(where: \.hasDock) ?? ordered.first
        for controller in ordered { controller.hostsCampfire = controller === host }
    }

    /// Something warm has been lit, put out or moved: the snowmen and the penguins, which
    /// stand in windows of their own, are told where the warmth now is.
    private func heatDidChange() {
        let burning = !campfireFootprints.isEmpty
        if burning != fireIsBurning {
            fireIsBurning = burning
            updateSound()
        }
        snowmen.setHeat(controllers.values.flatMap(\.heat))
        penguins.setFire(campfireFootprints.first.map { fire in
            (fire.owner, (fire.stretch.lowerBound + fire.stretch.upperBound) / 2)
        })
    }

    /// Whether there are birds about to scatter crumbs for.
    var canScatterCrumbs: Bool {
        controllers.values.contains(where: \.hasBirds)
    }

    /// Whether there is weather showing to make a postcard of.
    var canSavePostcard: Bool {
        controllers.values.contains(where: \.isRendering)
    }

    /// The sky the backdrop of a postcard is painted under: the one over the Mac at this hour.
    private var skyNow: SkyLook {
        let southern = Hemisphere.isSouthern(regionCode: Locale.current.region?.identifier)
        var sky = SkyLook.at(Date(), calendar: .current, southern: southern, sun: sunTimes)
        if let debugNight { sky.part = debugNight ? .night : .day }
        return sky
    }

    /// Saves a picture of one screen's weather as the app has drawn it: the app's painting for a
    /// backdrop, a blank pane where each window is, and the weather and whatever is out in it.
    /// Nothing is taken from the screen.
    /// - Parameter spot: Where the pointer was when the shortcut was pressed: that screen is
    ///   the one pictured. Without it, the screen the pointer is on.
    /// - Returns: Whether there was weather showing to make a picture of.
    @discardableResult
    func savePostcard(near spot: CGPoint?) -> Bool {
        let showing = controllers.values.filter(\.isRendering)
        let pointer = spot ?? NSEvent.mouseLocation
        guard let controller = showing.first(where: { $0.geometry.frame.contains(pointer) }) ?? showing.first else {
            return false
        }
        let frame = controller.geometry.frame
        guard let overlay = controller.renderSnapshot(adding: { [weak self] context in
            self?.drawCharacters(in: context, screenFrame: frame)
        }, withNotices: false) else { return false }

        let date = Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: Localizer.shared.language.rawValue)
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        let order = PostcardMaker.Order(
            overlay: overlay, size: frame.size, scale: controller.backingScale, effect: controller.kind,
            sky: skyNow, panes: controller.postcardPanes, dock: controller.postcardDock,
            caption: "\(controller.kind.localizedName)  ·  \(formatter.string(from: date))"
        )
        let directory = postcardDirectory
        let name = Postcard.freeName(Postcard.name(at: date, calendar: .current)) {
            FileManager.default.fileExists(atPath: directory.appendingPathComponent($0 + ".jpg").path)
        }
        let url = directory.appendingPathComponent(name + ".jpg")
        // The painting takes a moment, so the card is put together off to one side.
        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak controller] in
            let card = PostcardMaker.compose(order)
            let saved = card.map { PostcardMaker.write($0, to: url) } ?? false
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if saved, let card {
                        self.lastPostcard = url
                        controller?.showPostcard(card)
                        Narrator.say("postcard: saved \(url.lastPathComponent), \(card.width)x\(card.height)")
                    } else {
                        Narrator.say("postcard: could not be saved to \(url.path)")
                        NSSound.beep()
                    }
                }
            }
        }
        return true
    }

    /// Opens the folder of postcards in the Finder, with the newest one picked out. Before
    /// the first postcard the folder is made, and opens empty.
    func showPostcards() {
        if let lastPostcard, FileManager.default.fileExists(atPath: lastPostcard.path) {
            NSWorkspace.shared.activateFileViewerSelecting([lastPostcard])
        } else {
            try? FileManager.default.createDirectory(at: postcardDirectory, withIntermediateDirectories: true)
            NSWorkspace.shared.open(postcardDirectory)
        }
    }

    // MARK: - Fly-bys

    /// Whether anything flies past in the weather that is showing.
    var canSendFlyBy: Bool {
        plan.isRunning && controllers.values.contains { $0.isRendering && $0.flyBy != nil }
    }

    /// Sends whatever flies past in this weather across one of the screens now.
    @discardableResult
    func sendFlyBy() -> Bool {
        controllers.values.filter(\.isRendering).shuffled().contains { $0.flyPast() }
    }

    /// Throws a snowball at a spot, in AppKit screen coordinates. It bursts into loose snow there,
    /// and rocks a snowman it hits.
    /// - Returns: False if the weather is not showing where the spot is.
    @discardableResult
    func throwSnowball(atScreenPoint point: CGPoint) -> Bool {
        controllers.values.contains { $0.throwSnowball(atScreenPoint: point) }
    }

    /// How many snowballs a flurry is, and how far round the spot they come down, in points.
    private static let flurrySize = 7
    private static let flurryReach: CGFloat = 70
    /// One of the weather's own snowballs is taken to be this big, in points, when it hits
    /// something. Thrown at the screen from in front of it, most of its speed is into the
    /// screen: it is taken to cross at this pace at least, in points per second, and to hit
    /// this much harder than that alone would have it. Together these make a snowman rock
    /// visibly at one hit, and leave a full-size one standing.
    private static let thrownSnowballSize: CGFloat = 13
    private static let thrownSnowballPace: CGFloat = 260
    private static let thrownSnowballWeight: CGFloat = 3
    @MainActor
    private final class Countdown {
        var left: Int
        init(_ count: Int) { left = count }
    }

    /// Throws several snowballs, one after another, at and around a spot in AppKit screen coordinates.
    /// - Returns: False if the weather is not showing where the spot is.
    @discardableResult
    func snowballFlurry(around point: CGPoint) -> Bool {
        guard isSnowing, throwSnowball(atScreenPoint: point) else { return false }
        let countdown = Countdown(Self.flurrySize - 1)
        let timer = Timer(timeInterval: 0.11, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.isSnowing, countdown.left > 0 else {
                    timer.invalidate()
                    return
                }
                countdown.left -= 1
                // Scattered evenly over a flattened circle round the spot.
                let angle = CGFloat.random(in: 0..<(2 * .pi))
                let reach = CGFloat.random(in: 0...1).squareRoot() * Self.flurryReach
                self.throwSnowball(atScreenPoint: CGPoint(
                    x: point.x + cos(angle) * reach, y: point.y + sin(angle) * reach * 0.7
                ))
                if countdown.left == 0 { timer.invalidate() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        return true
    }

    /// Somewhere in the middle of the screen the pointer is on: where a command chosen from the
    /// menu is carried out, since the pointer is then up at the menu bar.
    private func middleOfPointerScreen() -> CGPoint {
        let pointer = NSEvent.mouseLocation
        let frame = (NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main)?.frame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        return CGPoint(
            x: frame.minX + frame.width * .random(in: 0.3...0.7),
            y: frame.minY + frame.height * .random(in: 0.4...0.7)
        )
    }

    /// The last thing `perform` did, and when.
    private var lastAction: (action: ShortcutAction, time: CFTimeInterval)?

    /// Does what a keyboard shortcut or a command in the menu asks for.
    /// - Parameter spot: Where the pointer is, in AppKit screen coordinates, when a shortcut was
    ///   pressed: snowballs and snowmen go where it points. `nil` when the command was chosen
    ///   from a menu or a window, where the pointer says nothing about where they are wanted.
    /// - Returns: Whether it could be done just now. The winter ones need it to be snowing.
    @discardableResult
    func perform(_ action: ShortcutAction, at spot: CGPoint?) -> Bool {
        // A shortcut pressed while the menu is open can arrive twice over, once from macOS and
        // once from the menu. It is one press, and done once.
        let now = CACurrentMediaTime()
        if let last = lastAction, last.action == action, now - last.time < 0.08 { return true }
        lastAction = (action, now)

        if action.needsSnow, !isSnowing { return false }
        switch action {
        case .toggleWeather:
            settings.isEnabled.toggle()
            return true
        case .nextScene:
            // From settings that are no scene at all, the first one.
            choose(WeatherScene.current(in: settings)?.next ?? WeatherScene.allCases[0])
            return true
        case .throwSnowball:
            return throwSnowball(atScreenPoint: spot ?? middleOfPointerScreen())
        case .snowballFlurry:
            return snowballFlurry(around: spot ?? middleOfPointerScreen())
        case .rollSnowball:
            rollSnowball(near: spot)
            return true
        case .buildSnowman:
            buildSnowman(near: spot)
            return true
        case .addPenguin:
            return addPenguin(near: spot)
        case .sendSnowplough:
            return sendSnowplough()
        case .sendFlyBy:
            return sendFlyBy()
        case .postcard:
            return savePostcard(near: spot)
        case .breatheOnGlass:
            return breatheOnGlass(at: spot ?? middleOfPointerScreen())
        case .scatterCrumbs:
            return scatterCrumbs(at: spot ?? middleOfPointerScreen())
        case .sendWhirlwind:
            return sendWhirlwind(near: spot ?? middleOfPointerScreen())
        case .lightCampfire:
            settings.campfire.toggle()
            return true
        case .warmLamp:
            settings.warmLamp.toggle()
            return true
        case .throwPaperPlane:
            let from = spot ?? middleOfPointerScreen()
            return controllers.values.contains { $0.throwPaperPlane(fromScreenPoint: from) }
        case .blowBubbles:
            let from = spot ?? middleOfPointerScreen()
            return controllers.values.contains { $0.blow(.bubble, fromScreenPoint: from) }
        case .blowDandelion:
            let from = spot ?? middleOfPointerScreen()
            return controllers.values.contains { $0.blow(.seed, fromScreenPoint: from) }
        case .buildWithSnowballs:
            return buildWithSnowballs(nil, near: spot)
        case .clearSnow:
            return clearSnow()
        }
    }

    // MARK: - Scenes, and weather that changes by itself

    /// Puts a scene into effect, and switches the weather on if it was off.
    func choose(_ scene: WeatherScene) {
        settings.batch {
            scene.apply(to: settings)
            settings.isEnabled = true
        }
    }

    /// Starts or stops looking at whether it is time for the weather to change by itself.
    private func updateForecasting() {
        let rhythm = settings.weatherRhythm
        if rhythm != lastRhythm {
            lastRhythm = rhythm
            // Going by the seasons starts at once. A change every so often counts from now.
            settings.weatherChangedAt = rhythm == .seasons ? nil : Date()
            // Real weather starts with a clean slate, and leaves nothing behind when it goes.
            heldByHandUntil = nil
            realRecipe = nil
            if rhythm != .real { sunTimes = nil }
        }
        let wanted = rhythm != .off && settings.isEnabled
        // Nothing is asked of the internet unless real weather is chosen and the weather is on.
        if rhythm != .real || !wanted { realWeather.setWanted(false) }
        if wanted, forecastTimer == nil {
            let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.forecastIfDue() }
            }
            timer.tolerance = 15
            RunLoop.main.add(timer, forMode: .common)
            forecastTimer = timer
        } else if !wanted {
            forecastTimer?.invalidate()
            forecastTimer = nil
        }
        // Not from inside the settings change that led here.
        if wanted {
            DispatchQueue.main.async { [weak self] in self?.forecastIfDue() }
        }
    }

    /// Changes the weather if it is time to.
    ///
    /// What it changes to goes by the month and the hour on this Mac's clock, and by the region
    /// chosen in System Settings, which says which way round the seasons are. Nothing is looked
    /// up anywhere: there is no forecast behind it. The one exception is real weather, which
    /// the user has to choose: then the weather service is asked instead (see `RealWeatherService`).
    ///
    /// - Parameter force: Developer aid: change it now, whether or not it is time.
    private func forecastIfDue(force: Bool = false) {
        let rhythm = settings.weatherRhythm
        guard rhythm != .off, settings.isEnabled, !isForecasting else { return }
        if rhythm == .real {
            // Not a matter of the calendar: the weather service is asked, when it is time to,
            // and only while there is weather on a screen to show its answer.
            realWeather.setWanted(plan.isRunning)
            if force { realWeather.lookNow() } else { realWeather.lookIfDue() }
            showRealWeatherIfFree()
            return
        }
        let now = Date()
        guard force || WeatherForecaster.isDue(rhythm: rhythm, lastChange: settings.weatherChangedAt, now: now) else { return }

        let calendar = Calendar.current
        let month = debugCalendar?.month ?? calendar.component(.month, from: now)
        let hour = debugCalendar?.hour ?? calendar.component(.hour, from: now)
        let southern = Hemisphere.isSouthern(regionCode: Locale.current.region?.identifier)
        var generator = SystemRandomNumberGenerator()
        let scene = WeatherForecaster.next(
            rhythm: rhythm, current: WeatherScene.current(in: settings),
            month: month, hour: hour, southern: southern, using: &generator
        )
        settings.weatherChangedAt = now
        guard let scene else { return }
        isForecasting = true
        scene.apply(to: settings)
        isForecasting = false
    }

    // MARK: - Real weather

    /// The weather service has answered.
    private func realWeatherDidReport(_ report: WeatherReport) {
        guard settings.weatherRhythm == .real else { return }
        sunTimes = report.sunTimes(calendar: .current)
        realRecipe = RealWeather.recipe(for: report, windBefore: settings.wind)
        if realRecipe == nil { Narrator.say("real weather: nothing to show for code \(report.code)") }
        showRealWeatherIfFree()
    }

    /// Puts the weather the latest report asks for on the screen, unless the user has just
    /// chosen some other weather by hand: that stays for one turn, as it does with the other
    /// kinds of automatic weather, and then the real weather comes back.
    private func showRealWeatherIfFree(now: Date = Date()) {
        guard settings.weatherRhythm == .real, settings.isEnabled, !isForecasting, let recipe = realRecipe else { return }
        if let held = heldByHandUntil {
            guard now >= held else { return }
            heldByHandUntil = nil
        }
        guard !recipe.matches(settings) else { return }
        isForecasting = true
        recipe.apply(to: settings)
        isForecasting = false
        settings.weatherChangedAt = now
        Narrator.say("real weather: showing \(debugWeatherLine())")
    }

    /// Notices weather set by hand while real weather is being matched.
    private func noteWeatherSetByHand() {
        let now = WeatherScene.Recipe(
            effect: settings.effect, intensity: settings.intensity, wind: settings.wind,
            gusts: settings.gustyWind, lightning: settings.lightning, condition: settings.snowCondition
        )
        defer { lastWeatherSet = now }
        guard settings.weatherRhythm == .real, !isForecasting, realRecipe != nil,
              let before = lastWeatherSet, before != now else { return }
        heldByHandUntil = Date().addingTimeInterval(RealWeather.interval)
        Narrator.say("real weather: set by hand, held for \(Int(RealWeather.interval)) s")
    }

    /// Developer aid: what the weather is set to, on one line.
    private func debugWeatherLine() -> String {
        let scene = WeatherScene.current(in: settings)?.rawValue ?? "none"
        return "effect=\(settings.effect.rawValue) intensity=\(settings.intensity) wind=\(settings.wind) "
            + "gusts=\(settings.gustyWind ? "on" : "off") lightning=\(settings.lightning ? "on" : "off") "
            + "scene=\(scene) rhythm=\(settings.weatherRhythm.rawValue) enabled=\(settings.isEnabled)"
    }

    /// Brings what can be heard in line with the weather. Nothing sounds unless Sounds is on,
    /// and nothing sounds while the weather is not showing.
    private func updateSound() {
        var mix = SoundMix.of(
            settings.effect, intensity: settings.intensity, wind: settings.wind, gusts: settings.gustyWind, isNight: isDark
        )
        // A fire is heard whatever the weather, while it burns.
        if fireIsBurning {
            let wet = settings.effect == .rain || settings.effect == .sleet || settings.effect == .hail
            mix.fire = SoundMix.fireLevel(low: wet)
        }
        let showing = settings.isEnabled && plan.isRunning && !controllers.isEmpty
        sound.set(mix, volume: settings.soundVolume, isOn: settings.sounds && showing)
    }

    /// Brings the extras in line with the settings and with whether it is snowing.
    private func updateExtras() {
        updateSound()
        // Things made of snow stand for as long as it is cold enough, which it is in snow and in
        // hail. In anything milder the snowmen melt where they stand, and what they leave dries up
        // as the rain water does. They grow back when it is cold again.
        let showing = settings.isEnabled && !plan.hidesOverlay
        let falling = isSnowing ? CGFloat(settings.intensity) : 0
        snowmen.sweepsSnow = settings.sweepsSnowballs
        snowmen.drawsInSnow = settings.drawsInSnow
        snowmen.setThaw(
            over: Handover.snow(under: settings.effect).lifetime,
            drying: Handover.water(under: settings.effect).lifetime
        )
        snowmen.setVisible(showing)
        snowmen.setSnowfall(falling)
        // Penguins are out in the cold too. When it turns mild they hop off, and come back with it.
        // The edges are handed over again, for they are not kept up while there are none about.
        penguins.setAway(!Handover.isCold(settings.effect))
        penguins.setVisible(showing)
        penguins.setSnowfall(falling)
        penguins.setNight(isBedtime)
        penguins.setAwake(plan.isRunning)
        penguins.setSurfaces(snowmen.edges)
        controllers.values.forEach { $0.setPloughsAutomatically(settings.ploughsDockAutomatically) }

        // Clicks are watched only while the user has asked for snowballs and there is snow to throw.
        // The monitor is told where each click landed and nothing else, and macOS needs no permission
        // for it; the click itself still goes to whatever was clicked.
        let wantsClicks = isSnowing && settings.throwsSnowballs
        if wantsClicks, clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                MainActor.assumeIsolated { _ = self?.throwSnowball(atScreenPoint: NSEvent.mouseLocation) }
            }
        } else if !wantsClicks, let monitor = clickMonitor {
            NSEvent.removeMonitor(monitor)
            clickMonitor = nil
        }

        // Something crosses the sky now and then, in the kinds of weather that have something.
        let wantsFlyBys = plan.isRunning && settings.flyBys && !controllers.isEmpty
            && FlyBy.of(settings.effect, isNight: isDark) != nil
        if wantsFlyBys, flyByTimer == nil {
            scheduleFlyBy()
        } else if !wantsFlyBys {
            flyByTimer?.invalidate()
            flyByTimer = nil
        }
    }

    /// One comes by every few minutes, never on a fixed beat.
    private func scheduleFlyBy() {
        let timer = Timer(timeInterval: .random(in: FlyBy.wait), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.flyByTimer = nil
                self.sendFlyBy()
                self.updateExtras()
            }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        flyByTimer = timer
    }

    // MARK: - Settings

    private func settingsDidChange() {
        // When the rain stops, by being switched off or swapped for something else, a rainbow follows.
        let wasRaining = lastWeather.isOn && lastWeather.kind == .rain
        let isRaining = settings.isEnabled && settings.effect == .rain
        if wasRaining, !isRaining, settings.rainbowAfterRain, plan.isRunning {
            controllers.values.forEach { $0.showRainbow() }
        }
        let kindChanged = settings.effect != lastWeather.kind
        lastWeather = (settings.effect, settings.isEnabled)
        let scene = WeatherScene.current(in: settings)
        let sceneChanged = scene != lastScene
        lastScene = scene
        noteWeatherSetByHand()
        // Weather chosen by hand, a kind or a scene, stays for a full turn before it next changes by itself.
        if kindChanged || sceneChanged, !isForecasting, settings.weatherRhythm != .off, settings.weatherChangedAt != nil {
            settings.weatherChangedAt = Date()
        }

        syncOverlays()
        controllers.values.forEach { $0.setOptions(effectOptions) }
        controllers.values.forEach { $0.setSideOptions(sideOptions) }
        if kindChanged {
            applyWeather()
        } else if weatherTimer == nil {
            // A slider sends a stream of changes while it is dragged. Each one means re-routing
            // everything in the air, so they are applied a few times a second, not on every one.
            let timer = Timer(timeInterval: 0.12, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.applyWeather() }
            }
            RunLoop.main.add(timer, forMode: .common)
            weatherTimer = timer
        }
        refreshPlan()
        updateExtras()
        updateForecasting()
        onStatusChange?()
    }

    private func applyWeather() {
        weatherTimer?.invalidate()
        weatherTimer = nil
        for controller in controllers.values {
            controller.setWeather(kind: settings.effect, intensity: settings.intensity, wind: settings.wind)
        }
    }

    // MARK: - Run state

    private func setDisplayAwake(_ awake: Bool) {
        conditions.isDisplayAwake = awake || assumesAwake
        refreshPlan()
    }

    private func refreshSessionState() {
        conditions.isSessionActive = assumesAwake || Self.isSessionInUse()
        refreshPlan()
        // The lock notification can arrive a moment before the state itself changes; look again shortly.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            let inUse = self.assumesAwake || Self.isSessionInUse()
            guard inUse != self.conditions.isSessionActive else { return }
            self.conditions.isSessionActive = inUse
            self.refreshPlan()
        }
    }

    /// Whether this user's session is on screen and unlocked. Reads two flags the system keeps
    /// about the login session; nothing else.
    private static func isSessionInUse() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return true }
        let isLocked = session["CGSSessionScreenIsLocked"] as? Bool ?? false
        let isOnConsole = session[kCGSessionOnConsoleKey as String] as? Bool ?? true
        return isOnConsole && !isLocked
    }

    /// Works out what should be running from the settings and the state of the Mac, and applies it.
    private func refreshPlan(force: Bool = false) {
        conditions.isEnabled = settings.isEnabled
        conditions.pausesOnBattery = settings.pausesOnBattery
        conditions.power = powerMonitor.state
        controllers.values.forEach { $0.setHidesFromScreenCapture(settings.hidesFromScreenCapture) }

        let newPlan = RunPolicy.plan(for: conditions)
        guard force || newPlan != plan else { return }
        let wasRunning = plan.isRunning
        // The Mac is going to sleep, or being locked: what is lying is written down while it
        // can still be read, and the time is noted.
        if wasRunning, !newPlan.isRunning, newPlan.pauseReason != .switchedOff {
            keepSnow()
            lookedAwayAt = Date()
        }
        plan = newPlan
        controllers.values.forEach { $0.apply(newPlan) }
        // And it is back: it went on falling meanwhile.
        if newPlan.isRunning, !wasRunning, let since = lookedAwayAt {
            lookedAwayAt = nil
            snowFell(during: Date().timeIntervalSince(since))
        }
        if newPlan.pauseReason == .switchedOff { lookedAwayAt = nil }
        updateTracking()
        updateExtras()
        onStatusChange?()
        // The weather is back on a screen, or has left them all: the real weather is asked
        // about again at once, or left alone, without waiting for the next minute to come round.
        if newPlan.isRunning != wasRunning, settings.weatherRhythm == .real {
            DispatchQueue.main.async { [weak self] in self?.forecastIfDue() }
        }
    }

    private func renderingDidChange() {
        updateTracking()
        onStatusChange?()
    }

    /// Windows only need watching while some overlay is actually running.
    private func updateTracking() {
        let needed = plan.isRunning && controllers.values.contains(where: \.isRendering)
        if needed {
            guard !tracker.isRunning else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if let since = unwatchedSince { unwatchedTime += now - since }
            unwatchedSince = nil
            // Reads the windows at once, and reports them if they are not as they were left.
            tracker.start()
            scheduleHoldCheck()
        } else {
            guard tracker.isRunning else { return }
            tracker.stop()
            unwatchedSince = ProcessInfo.processInfo.systemUptime
            holdTimer?.invalidate()
            holdTimer = nil
        }
    }

    /// A clock that stands still while the windows are not being watched.
    ///
    /// While Mission Control is showing, the weather is hidden and the windows go unwatched. A
    /// window that was being held where it rested when that began is still held when it ends,
    /// however long it lasted, and is found back in its place.
    private var watchedTime: TimeInterval {
        (unwatchedSince ?? ProcessInfo.processInfo.systemUptime) - unwatchedTime
    }

    /// Developer aid: prints what lies on one window, and where it is drawn, 120 times a second.
    private func debugWatch(_ window: WindowID?) {
        debugWatchTimer?.invalidate()
        debugWatchTimer = nil
        guard let window else { return }
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                for controller in self.controllers.values {
                    guard let line = controller.debugWatch(window) else { continue }
                    let stamp = String(format: "%.4f", CACurrentMediaTime())
                    FileHandle.standardError.write(Data("watch t=\(stamp) \(line)\n".utf8))
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        debugWatchTimer = timer
    }

    // MARK: - Windows

    private func windowsDidChange(_ snapshot: WindowSnapshot, _ diff: WindowDiff) {
        // Window speed, so whatever lies on a window can be thrown off in the direction of a fast drag.
        let elapsed = min(max(snapshot.elapsed, 1.0 / 60.0), 0.25)
        var velocities: [WindowID: CGVector] = [:]
        // After a long gap (the weather was hidden, or nobody was at the Mac) a window found
        // somewhere else has simply been moved, and whatever lay on it is there with it.
        if snapshot.elapsed <= Self.longestGapForSpeed {
            for change in diff.moved + diff.resized {
                let delta = change.delta
                velocities[change.new.id] = CGVector(dx: delta.dx / elapsed, dy: delta.dy / elapsed)
            }
        }
        pushWindows(snapshot.windows, velocities: velocities)
    }

    /// Hands the windows on to every overlay, as they are to be taken to be.
    private func pushWindows(_ windows: [WindowInfo], velocities: [WindowID: CGVector]) {
        // With a button held, a window that changes size is being resized by hand.
        steadyWindows = scalingHold.steady(
            windows, at: watchedTime, userIsResizing: NSEvent.pressedMouseButtons != 0
        )
        // A window held where it was has not gone anywhere.
        var velocities = velocities
        for (read, taken) in zip(windows, steadyWindows) where read.bounds != taken.bounds {
            velocities[read.id] = nil
        }

        for controller in controllers.values {
            controller.windowsDidChange(steadyWindows, velocities: velocities)
        }
        pushSurfacesToSnowmen(velocities: velocities)

        scheduleHoldCheck()
    }

    /// A window left scaled is taken at its word in the end, whether or not anything else changes.
    private func scheduleHoldCheck() {
        holdTimer?.invalidate()
        holdTimer = nil
        guard tracker.isRunning, let deadline = scalingHold.nextDeadline else { return }
        let wait = max(0.05, deadline - watchedTime + 0.05)
        let timer = Timer(timeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.tracker.isRunning else { return }
                self.pushWindows(self.tracker.snapshot.windows, velocities: [:])
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }
}
