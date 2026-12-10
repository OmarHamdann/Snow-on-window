import CoreGraphics
import Foundation

/// Watches the window list and reports only real changes.
///
/// Reading the list is the tracker's one real cost (a round trip to the window
/// server), so it is not read on every wake-up. The tracker wakes about 12
/// times a second and reads the list when something suggests it may have
/// changed:
///
/// - a mouse button is down or was just released (windows are dragged, resized and closed with the
///   mouse); while it is down the tracker wakes 30 times a second, so that the first movement of a
///   drag is seen as soon as any later one,
/// - a change was seen a moment ago (reads then run at 30 Hz to follow a drag closely),
/// - the app was told something happened (`noteActivity()`), or
/// - half a second has passed, which catches everything else, such as a window closed from the keyboard.
///
/// When nobody has touched the Mac for a few seconds, that last interval stretches to two seconds.
@MainActor
public final class WindowTracker {
    public struct Configuration: Sendable {
        /// How often the tracker wakes to decide whether to read the window list.
        public var tickInterval: TimeInterval
        /// Wake-up interval while windows are actually changing.
        public var activeInterval: TimeInterval
        /// How long reads stay fast after the last detected change.
        public var activeDuration: TimeInterval
        /// Longest gap between reads when nothing suggests a change.
        public var quietInterval: TimeInterval
        /// How long after a mouse button is released reads continue on every wake-up.
        public var interactionLinger: TimeInterval
        /// Longest gap between reads once the Mac has had no input for `idleAfter` seconds.
        public var idleQuietInterval: TimeInterval
        public var idleAfter: TimeInterval

        public init(
            tickInterval: TimeInterval = 1.0 / 12.0,
            activeInterval: TimeInterval = 1.0 / 30.0,
            activeDuration: TimeInterval = 0.6,
            quietInterval: TimeInterval = 0.5,
            interactionLinger: TimeInterval = 0.5,
            idleQuietInterval: TimeInterval = 2,
            idleAfter: TimeInterval = 3
        ) {
            self.tickInterval = tickInterval
            self.activeInterval = activeInterval
            self.activeDuration = activeDuration
            self.quietInterval = quietInterval
            self.interactionLinger = interactionLinger
            self.idleQuietInterval = idleQuietInterval
            self.idleAfter = idleAfter
        }
    }

    public typealias ChangeHandler = @MainActor (WindowSnapshot, WindowDiff) -> Void

    /// Called only when a read finds a difference.
    public var onChange: ChangeHandler?
    public private(set) var snapshot = WindowSnapshot()
    public private(set) var isRunning = false
    /// How many times the window list has been read; useful for checking the tracker stays quiet.
    public private(set) var readCount = 0

    private let provider: WindowListProviding
    private let filter: WindowFilter
    private let configuration: Configuration
    private let screens: () -> [CGRect]
    private let isUserInteracting: () -> Bool
    private let secondsSinceUserInput: () -> TimeInterval
    private let clock: () -> TimeInterval
    private var timer: Timer?
    private var lastPollTime: TimeInterval?
    private var lastInteraction: TimeInterval?
    /// Whether a mouse button was down at the last wake-up.
    private var isButtonDown = false
    private var activeUntil: TimeInterval = 0

    /// - Parameters:
    ///   - isUserInteracting: A cheap hint that the user may be moving windows right now,
    ///     typically "is a mouse button down". It is asked on every wake-up.
    ///   - secondsSinceUserInput: How long since the Mac last had any keyboard or mouse input.
    ///     Only the length of time is used.
    public init(
        provider: WindowListProviding,
        filter: WindowFilter = WindowFilter(),
        configuration: Configuration = Configuration(),
        screens: @escaping () -> [CGRect] = { [] },
        isUserInteracting: @escaping () -> Bool = { false },
        secondsSinceUserInput: @escaping () -> TimeInterval = { 0 },
        clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.provider = provider
        self.filter = filter
        self.configuration = configuration
        self.screens = screens
        self.isUserInteracting = isUserInteracting
        self.secondsSinceUserInput = secondsSinceUserInput
        self.clock = clock
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        poll()
        scheduleNextTick()
    }

    public func stop() {
        isRunning = false
        timer?.invalidate()
        timer = nil
    }

    /// Forgets the last snapshot, so the next read reports every window as added.
    public func reset() {
        snapshot = WindowSnapshot()
        lastPollTime = nil
    }

    /// Something outside the tracker suggests windows changed (an app was switched to, the Space changed).
    /// Reads now and keeps reading quickly for a moment.
    public func noteActivity() {
        activeUntil = max(activeUntil, clock() + configuration.activeDuration)
        if isRunning { poll() }
    }

    /// The interval the next wake-up will be scheduled with.
    public var currentInterval: TimeInterval {
        // A held button may be the start of a drag. What lies on the window should leave with it,
        // not a twelfth of a second later.
        isButtonDown || clock() < activeUntil ? configuration.activeInterval : configuration.tickInterval
    }

    /// One wake-up. Reads the window list only if there is a reason to.
    /// - Returns: Whether the list was read.
    @discardableResult
    public func tick() -> Bool {
        let now = clock()
        isButtonDown = isUserInteracting()
        if isButtonDown { lastInteraction = now }

        let interacting = lastInteraction.map { now - $0 <= configuration.interactionLinger } ?? false
        let changing = now < activeUntil
        guard interacting || changing || isOverdue(at: now) else { return false }
        poll()
        return true
    }

    /// Whether enough time has passed since the last read that one is due anyway.
    private func isOverdue(at now: TimeInterval) -> Bool {
        guard let lastPollTime else { return true }
        let sinceRead = now - lastPollTime
        // Half a tick of slack so timer jitter cannot push a read out by a whole extra tick.
        let slack = configuration.tickInterval / 2
        if sinceRead < configuration.quietInterval - slack { return false }
        if sinceRead >= configuration.idleQuietInterval - slack { return true }
        // Between the two: due unless nobody is at the Mac.
        return secondsSinceUserInput() < configuration.idleAfter
    }

    /// Reads the window list now. Returns the diff against the previous read (empty when nothing changed).
    @discardableResult
    public func poll() -> WindowDiff {
        let now = clock()
        let elapsed = lastPollTime.map { now - $0 } ?? 0
        lastPollTime = now
        readCount += 1

        let windows = filter.apply(to: provider.currentWindows(), screens: screens())
        let diff = WindowDiffer.diff(from: snapshot.windows, to: windows)
        guard !diff.isEmpty else { return diff }

        snapshot = WindowSnapshot(windows: windows, timestamp: now, elapsed: elapsed)
        activeUntil = now + configuration.activeDuration
        onChange?(snapshot, diff)
        return diff
    }

    private func scheduleNextTick() {
        guard isRunning else { return }
        let interval = currentInterval
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isRunning else { return }
                self.tick()
                self.scheduleNextTick()
            }
        }
        timer.tolerance = interval * 0.2
        // .common keeps the tracker alive while a menu is open or a window is being dragged.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
