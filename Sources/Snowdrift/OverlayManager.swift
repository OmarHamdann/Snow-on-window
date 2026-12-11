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
    private var sleighTimer: Timer?
    private var dockTimer: Timer?
    /// Looks once a minute at whether it is time for the weather to change by itself.
    private var forecastTimer: Timer?
    private var lastRhythm: WeatherRhythm
    /// The scene the settings last made up, to tell when another is chosen by hand.
    private var lastScene: WeatherScene?
    /// True while the weather is being changed by the app itself, not by hand.
    private var isForecasting = false
    /// Developer aid: a month and an hour to go by in place of today's.
    private var debugCalendar: (month: Int, hour: Int)?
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
            self?.controller(at: point)?.gatherSnow(from: owner, stretch: stretch) ?? 0
        }
        snowmen.onSnowDepth = { [weak self] owner, point in
            self?.controller(at: point)?.snowDepth(on: owner, atScreenX: point.x) ?? 0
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
        penguins.obstacles = { [weak self] in self?.snowmen.footprints() ?? [] }
        snowmen.onBallsMoved = { [weak self] balls in
            guard let self else { return }
            // Bowling a penguin over takes most of the speed off a snowball: the penguin goes
            // sliding on, and the ball rolls to a stop where it hit.
            for id in self.penguins.meet(balls) { self.snowmen.slowBall(id, keeping: 0.3) }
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

        refreshPlan(force: true)
        syncOverlays()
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
                let parts = change.split(separator: "=").map(String.init)
                func say(_ line: String) { FileHandle.standardError.write(Data((line + "\n").utf8)) }
                func point(_ text: String) -> CGPoint? {
                    let numbers = text.split(separator: "x").compactMap { Double($0) }
                    return numbers.count == 2 ? CGPoint(x: numbers[0], y: numbers[1]) : nil
                }
                if change == "plough" {
                    self?.sendSnowplough()
                } else if change == "sleigh" {
                    self?.sendSleigh()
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
    }

    func stop() {
        observers.forEach { $0.center.removeObserver($0.token) }
        observers.removeAll()
        weatherTimer?.invalidate()
        dockTimer?.invalidate()
        sleighTimer?.invalidate()
        forecastTimer?.invalidate()
        forecastTimer = nil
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
            // Snowmen and snowballs on a window that is being dragged are drawn on it frame by frame, as its snow is.
            let screenName = geometry.identifier
            controller.onFollow = { [weak self] owner, origin in
                self?.snowmen.follow(owner, to: origin, screen: screenName)
                self?.penguins.follow(owner, to: origin, screen: screenName)
            }
            controller.setOptions(effectOptions)
            controller.setWeather(kind: settings.effect, intensity: settings.intensity, wind: settings.wind)
            controller.windowsDidChange(steadyWindows, velocities: [:])
            controllers[geometry.identifier] = controller
            controller.apply(plan)
        }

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
        pushSurfacesToSnowmen()
    }

    /// The choices from Settings that individual kinds of weather act on.
    private var effectOptions: EffectOptions {
        EffectOptions(
            lightning: settings.lightning, reactsToPointer: settings.pointerPlay, gusts: settings.gustyWind,
            ice: settings.iceAndFrost, strength: settings.intensity
        )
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
            let taken = snowmen.standingAlongBottom(of: frame)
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

    /// Sends a sleigh across one of the screens now.
    @discardableResult
    func sendSleigh() -> Bool {
        controllers.values.filter(\.isRendering).shuffled().contains { $0.flySleigh() }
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
        case .sendSleigh:
            return sendSleigh()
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
        }
        let wanted = rhythm != .off && settings.isEnabled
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
    /// up anywhere: there is no forecast behind it.
    ///
    /// - Parameter force: Developer aid: change it now, whether or not it is time.
    private func forecastIfDue(force: Bool = false) {
        let rhythm = settings.weatherRhythm
        guard rhythm != .off, settings.isEnabled, !isForecasting else { return }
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

    /// Developer aid: what the weather is set to, on one line.
    private func debugWeatherLine() -> String {
        let scene = WeatherScene.current(in: settings)?.rawValue ?? "none"
        return "effect=\(settings.effect.rawValue) intensity=\(settings.intensity) wind=\(settings.wind) "
            + "gusts=\(settings.gustyWind ? "on" : "off") lightning=\(settings.lightning ? "on" : "off") "
            + "scene=\(scene) rhythm=\(settings.weatherRhythm.rawValue) enabled=\(settings.isEnabled)"
    }

    /// Brings the extras in line with the settings and with whether it is snowing.
    private func updateExtras() {
        // Things made of snow stand for as long as it is cold enough, which it is in snow and in
        // hail. In anything milder the snowmen melt where they stand, and what they leave dries up
        // as the rain water does. They grow back when it is cold again.
        let showing = settings.isEnabled && !plan.hidesOverlay
        let falling = isSnowing ? CGFloat(settings.intensity) : 0
        snowmen.sweepsSnow = settings.sweepsSnowballs
        snowmen.setThaw(
            over: Handover.snow(under: settings.effect).lifetime,
            drying: Handover.water(under: settings.effect).lifetime
        )
        snowmen.setVisible(showing)
        snowmen.setSnowfall(falling)
        // Penguins are out in the cold too. When it turns mild they hop off, and come back with it.
        // The edges are handed over again, for they are not kept up while there are none about.
        penguins.setAway(!Handover.isFreezing(settings.effect))
        penguins.setVisible(showing)
        penguins.setSnowfall(falling)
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

        let wantsSleigh = isSnowing && settings.sleighVisits
        if wantsSleigh, sleighTimer == nil {
            scheduleSleigh()
        } else if !wantsSleigh {
            sleighTimer?.invalidate()
            sleighTimer = nil
        }
    }

    /// The sleigh comes by every few minutes, never on a fixed beat.
    private func scheduleSleigh() {
        let timer = Timer(timeInterval: .random(in: 240...540), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.sleighTimer = nil
                self.sendSleigh()
                self.updateExtras()
            }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        sleighTimer = timer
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
        // Weather chosen by hand, a kind or a scene, stays for a full turn before it next changes by itself.
        if kindChanged || sceneChanged, !isForecasting, settings.weatherRhythm != .off, settings.weatherChangedAt != nil {
            settings.weatherChangedAt = Date()
        }

        syncOverlays()
        controllers.values.forEach { $0.setOptions(effectOptions) }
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
        plan = newPlan
        controllers.values.forEach { $0.apply(newPlan) }
        updateTracking()
        updateExtras()
        onStatusChange?()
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
