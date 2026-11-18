import CoreGraphics
import Testing
@testable import SnowCore

@Suite("RunPolicy")
struct RunPolicyTests {
    private let battery = PowerState(isOnBattery: true)
    private let lowPower = PowerState(isLowPowerMode: true)

    @Test func onMainsPowerTheSnowRunsInFull() {
        let plan = RunPolicy.plan(for: RunConditions())
        #expect(plan.isRunning)
        #expect(plan.intensity == 1)
        #expect(plan.framesPerSecond == RunPolicy.fullFrameRate)
        #expect(plan.updatesPerSecond == RunPolicy.fullUpdateRate)
        #expect(!plan.isReduced)
        #expect(!plan.hidesOverlay)
    }

    @Test func onBatteryTheSnowIsHalvedButKeepsFalling() {
        let plan = RunPolicy.plan(for: RunConditions(power: battery))
        #expect(plan.isRunning)
        #expect(plan.intensity == 0.5)
        #expect(plan.framesPerSecond == RunPolicy.savingFrameRate)
        #expect(plan.updatesPerSecond == RunPolicy.savingUpdateRate)
        #expect(plan.isReduced)
    }

    @Test func lowPowerModeHalvesTheSnowEvenOnMains() {
        let plan = RunPolicy.plan(for: RunConditions(power: lowPower))
        #expect(plan.isRunning)
        #expect(plan.intensity == 0.5)
        #expect(plan.framesPerSecond == RunPolicy.savingFrameRate)
    }

    @Test func pauseOnBatteryStopsTheSnowOnBattery() {
        let plan = RunPolicy.plan(for: RunConditions(pausesOnBattery: true, power: battery))
        #expect(plan.pauseReason == .onBattery)
        #expect(!plan.isRunning)
        // The overlay is taken away rather than left frozen on screen.
        #expect(plan.hidesOverlay)
    }

    @Test func pauseOnBatteryDoesNothingOnMains() {
        #expect(RunPolicy.plan(for: RunConditions(pausesOnBattery: true)).isRunning)
        // Low Power Mode while plugged in is not "on battery": thin the snow, do not stop it.
        let plan = RunPolicy.plan(for: RunConditions(pausesOnBattery: true, power: lowPower))
        #expect(plan.isRunning)
        #expect(plan.isReduced)
    }

    @Test func switchingOffStopsAndHidesTheSnow() {
        let plan = RunPolicy.plan(for: RunConditions(isEnabled: false))
        #expect(plan.pauseReason == .switchedOff)
        #expect(plan.hidesOverlay)
    }

    @Test func aSleepingDisplayStopsTheWorkButLeavesTheOverlayInPlace() {
        let plan = RunPolicy.plan(for: RunConditions(isDisplayAwake: false))
        #expect(plan.pauseReason == .displayAsleep)
        #expect(!plan.hidesOverlay)
    }

    @Test func anotherUsersSessionStopsTheWork() {
        let plan = RunPolicy.plan(for: RunConditions(isSessionActive: false))
        #expect(plan.pauseReason == .sessionInactive)
        #expect(!plan.hidesOverlay)
    }

    @Test func beingSwitchedOffOutranksEveryOtherReason() {
        let conditions = RunConditions(
            isEnabled: false, pausesOnBattery: true, power: battery, isDisplayAwake: false, isSessionActive: false
        )
        #expect(RunPolicy.plan(for: conditions).pauseReason == .switchedOff)
    }

    @Test func aSleepingDisplayOutranksBattery() {
        let conditions = RunConditions(pausesOnBattery: true, power: battery, isDisplayAwake: false)
        #expect(RunPolicy.plan(for: conditions).pauseReason == .displayAsleep)
    }

    @Test func theSameConditionsGiveTheSamePlan() {
        let conditions = RunConditions(power: battery)
        #expect(RunPolicy.plan(for: conditions) == RunPolicy.plan(for: conditions))
    }
}

@Suite("ParticleBudget")
struct ParticleBudgetTests {
    @Test func oneScreenGetsTheWholeAllowance() {
        #expect(ParticleBudget.limits(total: 1200, areas: [1_405_320]) == [1200])
    }

    @Test func equalScreensShareEqually() {
        #expect(ParticleBudget.limits(total: 1200, areas: [100, 100, 100]) == [400, 400, 400])
    }

    @Test func aBiggerScreenGetsABiggerShare() {
        let limits = ParticleBudget.limits(total: 1200, areas: [2_073_600, 1_405_320])
        #expect(limits[0] > limits[1])
        #expect(limits == [715, 484])
    }

    @Test func theSharesNeverAddUpToMoreThanTheAllowance() {
        let limits = ParticleBudget.limits(total: 1000, areas: [3, 3, 3, 1, 7, 11])
        #expect(limits.reduce(0, +) <= 1000)
        #expect(limits.reduce(0, +) >= 1000 - limits.count)
    }

    @Test func noScreensOrNoAllowanceGivesNothing() {
        #expect(ParticleBudget.limits(total: 1200, areas: []).isEmpty)
        #expect(ParticleBudget.limits(total: 0, areas: [10, 20]) == [0, 0])
        #expect(ParticleBudget.limits(total: 1200, areas: [0, 0]) == [0, 0])
    }
}
