import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private final class FakeProvider: WindowListProviding {
    var windows: [WindowInfo] = []
    private(set) var callCount = 0

    func currentWindows() -> [WindowInfo] {
        callCount += 1
        return windows
    }
}

private final class FakeClock {
    var now: TimeInterval = 1000
}

private final class FakeMouse {
    var isButtonDown = false
    var secondsSinceInput: TimeInterval = 0
}

private let mainScreen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
private let widgetLayer = WindowFilter.defaultWidgetLayers.lowerBound + 1

@Suite("WindowFilter")
struct WindowFilterTests {
    private let filter = WindowFilter(excludedPID: 42)

    @Test func dropsTheAppsOwnWindows() {
        #expect(filter.classify(window(1, pid: 42), screens: [mainScreen]) == nil)
        #expect(filter.classify(window(1, pid: 43), screens: [mainScreen]) != nil)
    }

    @Test func dropsWindowsTooSmallToHoldSnow() {
        #expect(filter.classify(window(1, w: 30, h: 300), screens: [mainScreen]) == nil)
        #expect(filter.classify(window(1, w: 300, h: 10), screens: [mainScreen]) == nil)
    }

    @Test func dropsInvisibleWindows() {
        #expect(filter.classify(window(1, alpha: 0), screens: [mainScreen]) == nil)
    }

    @Test(arguments: [0, 3, 8, 19])
    func keepsOrdinaryWindowLayers(layer: Int) {
        #expect(filter.classify(window(1, layer: layer), screens: [mainScreen])?.kind == .standard)
    }

    @Test(arguments: [20, 24, 25, 101, 2001])
    func dropsSystemLayersLikeTheDockAndMenuBar(layer: Int) {
        #expect(filter.classify(window(1, layer: layer), screens: [mainScreen]) == nil)
    }

    @Test func recognisesADesktopWidget() {
        let widget = window(7, x: 8, y: 38, w: 180, h: 180, layer: widgetLayer)
        #expect(filter.classify(widget, screens: [mainScreen])?.kind == .widget)
    }

    @Test func dropsScreenWideBackdropsOnTheWidgetLayers() {
        let strip = window(8, x: 0, y: 0, w: 1920, h: 91, layer: widgetLayer)
        #expect(filter.classify(strip, screens: [mainScreen]) == nil)
    }

    @Test func dropsTheDesktopItself() {
        let desktopIcons = window(9, w: 1920, h: 1080, layer: WindowFilter.defaultWidgetLayers.lowerBound - 1)
        #expect(filter.classify(desktopIcons, screens: [mainScreen]) == nil)
    }

    @Test func keepsFrontToBackOrder() {
        let kept = filter.apply(
            to: [window(3), window(1, pid: 42), window(2, layer: 24), window(5)],
            screens: [mainScreen]
        )
        #expect(kept.map(\.id) == [3, 5])
    }
}

@MainActor
@Suite("WindowTracker")
struct WindowTrackerTests {
    private let provider = FakeProvider()
    private let clock = FakeClock()
    private let mouse = FakeMouse()
    private let configuration = WindowTracker.Configuration()

    private func makeTracker() -> WindowTracker {
        let clock = self.clock
        let mouse = self.mouse
        return WindowTracker(
            provider: provider,
            filter: WindowFilter(excludedPID: 42),
            screens: { [mainScreen] },
            isUserInteracting: { mouse.isButtonDown },
            secondsSinceUserInput: { mouse.secondsSinceInput },
            clock: { clock.now }
        )
    }

    /// A tracker that has done its first read and gone quiet again.
    private func makeSettledTracker() -> WindowTracker {
        provider.windows = [window(1)]
        let tracker = makeTracker()
        tracker.poll()
        clock.now += 2
        tracker.tick()
        return tracker
    }

    /// Wakes the tracker once per tick interval for `seconds`; returns how many of those wake-ups read the list.
    private func reads(of tracker: WindowTracker, over seconds: TimeInterval) -> Int {
        let before = tracker.readCount
        for _ in 0..<Int((seconds / configuration.tickInterval).rounded()) {
            clock.now += configuration.tickInterval
            tracker.tick()
        }
        return tracker.readCount - before
    }

    @Test func theFirstPollReportsEveryWindowAsAdded() {
        provider.windows = [window(1), window(2, x: 500)]
        let tracker = makeTracker()
        var reports: [WindowDiff] = []
        tracker.onChange = { _, diff in reports.append(diff) }

        tracker.poll()

        #expect(reports.count == 1)
        #expect(reports.first?.added.map(\.id) == [1, 2])
        #expect(tracker.snapshot.windows.map(\.id) == [1, 2])
    }

    @Test func aPollWithNoChangeReportsNothing() {
        provider.windows = [window(1)]
        let tracker = makeTracker()
        var reportCount = 0
        tracker.onChange = { _, _ in reportCount += 1 }

        tracker.poll()
        let second = tracker.poll()
        tracker.poll()

        #expect(second.isEmpty)
        #expect(reportCount == 1)
        #expect(provider.callCount == 3)
    }

    @Test func aMoveIsReportedWithTheTimeSinceThePreviousPoll() {
        provider.windows = [window(1, x: 100)]
        let tracker = makeTracker()
        var last: (snapshot: WindowSnapshot, diff: WindowDiff)?
        tracker.onChange = { snapshot, diff in last = (snapshot, diff) }

        tracker.poll()
        // Several quiet polls pass before the window moves.
        clock.now += 5
        tracker.poll()
        clock.now += 0.08
        provider.windows = [window(1, x: 160)]
        tracker.poll()

        #expect(last?.diff.moved.first?.delta == CGVector(dx: 60, dy: 0))
        #expect(abs((last?.snapshot.elapsed ?? 0) - 0.08) < 0.0001)
        #expect(tracker.snapshot.windows.first?.bounds.minX == 160)
    }

    @Test func filteredWindowsNeverReachTheSnapshot() {
        provider.windows = [window(1, pid: 42), window(2, layer: 24), window(3)]
        let tracker = makeTracker()
        tracker.poll()
        #expect(tracker.snapshot.windows.map(\.id) == [3])
    }

    @Test func aChangeInAnIgnoredWindowReportsNothing() {
        provider.windows = [window(1), window(2, layer: 24)]
        let tracker = makeTracker()
        var reportCount = 0
        tracker.onChange = { _, _ in reportCount += 1 }

        tracker.poll()
        provider.windows = [window(1), window(2, x: 300, layer: 24)]
        tracker.poll()

        #expect(reportCount == 1)
    }

    @Test func resetMakesTheNextPollReportEverythingAgain() {
        provider.windows = [window(1)]
        let tracker = makeTracker()
        var reports: [WindowDiff] = []
        tracker.onChange = { _, diff in reports.append(diff) }

        tracker.poll()
        tracker.reset()
        tracker.poll()

        #expect(reports.count == 2)
        #expect(reports.last?.added.map(\.id) == [1])
    }

    @Test func wakeUpsSpeedUpAfterAChangeThenSettleBack() {
        provider.windows = [window(1)]
        let tracker = makeTracker()
        #expect(tracker.currentInterval == configuration.tickInterval)

        tracker.poll()
        #expect(tracker.currentInterval == configuration.activeInterval)

        clock.now += configuration.activeDuration + 0.01
        tracker.poll()
        #expect(tracker.currentInterval == configuration.tickInterval)
    }

    // MARK: Reading only when there is a reason to

    @Test func aQuietWakeUpDoesNotReadTheWindowList() {
        let tracker = makeSettledTracker()
        let before = provider.callCount

        clock.now += configuration.tickInterval
        let didRead = tracker.tick()

        #expect(!didRead)
        #expect(provider.callCount == before)
    }

    @Test func whenNothingIsHappeningTheListIsReadAboutTwiceASecond() {
        let tracker = makeSettledTracker()
        // 36 wake-ups in three seconds, of which only about six should cost a read.
        let count = reads(of: tracker, over: 3)
        #expect(count >= 5 && count <= 7)
    }

    @Test func withNobodyAtTheMacTheListIsReadOnlyEveryTwoSeconds() {
        let tracker = makeSettledTracker()
        mouse.secondsSinceInput = 60
        // 72 wake-ups in six seconds; three reads.
        let count = reads(of: tracker, over: 6)
        #expect(count >= 2 && count <= 4)
    }

    @Test func readsReturnToNormalAsSoonAsSomeoneTouchesTheMac() {
        let tracker = makeSettledTracker()
        mouse.secondsSinceInput = 60
        _ = reads(of: tracker, over: 4)

        mouse.secondsSinceInput = 0
        let count = reads(of: tracker, over: 3)
        #expect(count >= 5 && count <= 7)
    }

    @Test func aHeldMouseButtonMakesEveryWakeUpRead() {
        let tracker = makeSettledTracker()
        mouse.isButtonDown = true
        #expect(reads(of: tracker, over: 1) == 12)
    }

    @Test func aHeldMouseButtonBringsWakeUpsAsOftenAsAChangeDoes() {
        let tracker = makeSettledTracker()
        #expect(tracker.currentInterval == configuration.tickInterval)

        // Nothing has moved yet, but a drag may be about to start.
        mouse.isButtonDown = true
        clock.now += configuration.tickInterval
        tracker.tick()
        #expect(tracker.currentInterval == configuration.activeInterval)
        clock.now += configuration.activeInterval
        #expect(tracker.tick())
        #expect(tracker.currentInterval == configuration.activeInterval)

        // Let go, and it is back to waking a dozen times a second.
        mouse.isButtonDown = false
        clock.now += configuration.activeInterval
        tracker.tick()
        #expect(tracker.currentInterval == configuration.tickInterval)
    }

    @Test func readsCarryOnBrieflyAfterTheButtonIsReleasedThenStop() {
        let tracker = makeSettledTracker()
        mouse.isButtonDown = true
        _ = reads(of: tracker, over: 0.25)
        mouse.isButtonDown = false

        // A window closed by a click vanishes just after the button comes up.
        clock.now += configuration.tickInterval
        #expect(tracker.tick())

        clock.now += configuration.interactionLinger
        _ = tracker.tick()
        clock.now += configuration.tickInterval
        #expect(!tracker.tick())
    }

    @Test func aChangeKeepsReadsGoingWithoutTheMouse() {
        let tracker = makeSettledTracker()
        // Something moves on its own, found by a routine read.
        provider.windows = [window(1, x: 40)]
        clock.now += configuration.quietInterval
        #expect(tracker.tick())

        // The next wake-ups read every time, to follow the movement closely.
        clock.now += configuration.activeInterval
        #expect(tracker.tick())
        clock.now += configuration.activeInterval
        #expect(tracker.tick())

        // Once it stops, the tracker goes quiet again.
        clock.now += configuration.activeDuration
        _ = tracker.tick()
        clock.now += configuration.tickInterval
        #expect(!tracker.tick())
    }

    @Test func beingToldSomethingHappenedReadsAtOnce() {
        let tracker = makeSettledTracker()
        tracker.start()
        defer { tracker.stop() }
        let before = tracker.readCount

        tracker.noteActivity()

        #expect(tracker.readCount == before + 1)
        #expect(tracker.currentInterval == configuration.activeInterval)
    }
}
