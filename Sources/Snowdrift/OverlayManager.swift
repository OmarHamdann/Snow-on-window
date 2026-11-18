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
    /// Watches for mouse clicks, only while "Throw Snowballs on Click" is on and it is snowing.
    private var clickMonitor: Any?
    private var sleighTimer: Timer?
    private var dockTimer: Timer?
    private var debugTools: DebugTools?
    /// Testing aid (SNOWDRIFT_ASSUME_AWAKE=1): carry on even though the display is asleep, locked or covered.
    private let assumesAwake = ProcessInfo.processInfo.environment["SNOWDRIFT_ASSUME_AWAKE"] == "1"

    init(settings: Settings) {
        self.settings = settings
        snowmen = SnowmanStage(settings: settings)
        lastWeather = (settings.effect, settings.isEnabled)
        // "Any kind of input": used only to ask how long ago the last one was.
        let anyInput = CGEventType(rawValue: ~0)
        tracker = WindowTracker(
            provider: CGWindowListProvider(),
            filter: WindowFilter(excludedPID: ProcessInfo.processInfo.processIdentifier),
            screens: { ScreenGeometry.allDisplayFrames() },
            // Windows are dragged, resized and closed with the mouse, so a held button is the cue to
            // look more often. This reads the button state only; no events are observed.
            isUserInteracting: { NSEvent.pressedMouseButtons != 0 },
            // With nobody at the Mac, windows rarely change, so they are checked less often.
            // This asks only how many seconds have passed since the last input of any kind.
            secondsSinceUserInput: {
                anyInput.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) } ?? 0
            }
        )
        tracker.onChange = { [weak self] snapshot, diff in
            self?.windowsDidChange(snapshot, diff)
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
        debugTools = DebugTools.makeIfRequested(
            controllers: { [weak self] in self?.orderedControllers ?? [] },
            toggle: { [settings] in settings.isEnabled.toggle() },
            switchTo: { [settings, weak self] change in
                // A kind of weather; "wind=0.8", "intensity=2", "screens=off"; or one of the winter extras:
                // "plough", "sleigh", "snowman", "snowmen=clear", "snowballs=on", "snowball=400x300".
                if self?.onDebugCommand?(change) == true { return }
                let parts = change.split(separator: "=").map(String.init)
                if change == "plough" {
                    self?.sendSnowplough()
                } else if change == "sleigh" {
                    self?.sendSleigh()
                } else if change == "snowman" {
                    self?.addSnowman()
                } else if change == "snowmen=clear" {
                    self?.removeAllSnowmen()
                } else if parts.count == 2, parts[0] == "wallpaper" {
                    settings.changesWallpaper = parts[1] == "on"
                } else if parts.count == 2, parts[0] == "snowballs" {
                    settings.throwsSnowballs = parts[1] == "on"
                } else if parts.count == 2, parts[0] == "snowball" {
                    let numbers = parts[1].split(separator: "x").compactMap { Double($0) }
                    if numbers.count == 2 { self?.throwSnowball(atScreenPoint: CGPoint(x: numbers[0], y: numbers[1])) }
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
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        snowmen.close()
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
            controller.setWeather(kind: settings.effect, intensity: settings.intensity, wind: settings.wind)
            controller.windowsDidChange(tracker.snapshot.windows, velocities: [:])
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
        onStatusChange?()
    }

    private func refreshDocks() {
        controllers.values.forEach { $0.refreshDock() }
    }

    // MARK: - Winter extras

    /// Whether snow is falling right now, which is when the winter extras are available.
    var isSnowing: Bool {
        plan.isRunning && settings.effect == .snow && !controllers.isEmpty
    }

    var snowmanCount: Int { snowmen.count }

    func addSnowman() {
        snowmen.addSnowman()
    }

    func removeAllSnowmen() {
        snowmen.removeAll()
    }

    /// Sends the snowplough along the Dock now. Returns false if there is no Dock to clear.
    @discardableResult
    func sendSnowplough() -> Bool {
        controllers.values.reduce(false) { $1.sendSnowplough() || $0 }
    }

    /// Sends a sleigh across one of the screens now.
    @discardableResult
    func sendSleigh() -> Bool {
        controllers.values.filter(\.isRendering).shuffled().contains { $0.flySleigh() }
    }

    private func throwSnowball(atScreenPoint point: CGPoint) {
        for controller in controllers.values where controller.throwSnowball(atScreenPoint: point) { break }
    }

    /// Brings the extras in line with the settings and with whether it is snowing.
    private func updateExtras() {
        // Snowmen are out while the weather is snow and the overlay is showing.
        snowmen.setVisible(settings.isEnabled && settings.effect == .snow && !plan.hidesOverlay)
        controllers.values.forEach { $0.setPloughsAutomatically(settings.ploughsDockAutomatically) }

        // Clicks are watched only while the user has asked for snowballs and there is snow to throw.
        // The monitor is told where each click landed and nothing else, and macOS needs no permission
        // for it; the click itself still goes to whatever was clicked.
        let wantsClicks = isSnowing && settings.throwsSnowballs
        if wantsClicks, clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                MainActor.assumeIsolated { self?.throwSnowball(atScreenPoint: NSEvent.mouseLocation) }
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

        syncOverlays()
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
            tracker.start()
        } else {
            tracker.stop()
        }
    }

    // MARK: - Windows

    private func windowsDidChange(_ snapshot: WindowSnapshot, _ diff: WindowDiff) {
        // Window speed, so whatever lies on a window can be thrown off in the direction of a fast drag.
        let elapsed = min(max(snapshot.elapsed, 1.0 / 60.0), 0.25)
        var velocities: [WindowID: CGVector] = [:]
        for change in diff.moved + diff.resized {
            let delta = change.delta
            velocities[change.new.id] = CGVector(dx: delta.dx / elapsed, dy: delta.dy / elapsed)
        }

        for controller in controllers.values {
            controller.windowsDidChange(snapshot.windows, velocities: velocities)
        }
    }
}
