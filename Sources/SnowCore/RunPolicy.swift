import Foundation

/// Where the Mac is getting its power from, and whether the user asked it to save energy.
public struct PowerState: Equatable, Sendable {
    public var isOnBattery: Bool
    public var isLowPowerMode: Bool

    public init(isOnBattery: Bool = false, isLowPowerMode: Bool = false) {
        self.isOnBattery = isOnBattery
        self.isLowPowerMode = isLowPowerMode
    }
}

/// Everything that decides whether, and how hard, the effect should run.
public struct RunConditions: Equatable, Sendable {
    /// The user's On/Off switch.
    public var isEnabled: Bool
    /// The user's "Pause on Battery" option.
    public var pausesOnBattery: Bool
    public var power: PowerState
    public var isDisplayAwake: Bool
    /// False while another user is switched in (fast user switching).
    public var isSessionActive: Bool

    public init(
        isEnabled: Bool = true,
        pausesOnBattery: Bool = false,
        power: PowerState = PowerState(),
        isDisplayAwake: Bool = true,
        isSessionActive: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.pausesOnBattery = pausesOnBattery
        self.power = power
        self.isDisplayAwake = isDisplayAwake
        self.isSessionActive = isSessionActive
    }
}

/// What the app should do right now.
public struct RunPlan: Equatable, Sendable {
    public enum PauseReason: Equatable, Sendable {
        case switchedOff
        case displayAsleep
        case sessionInactive
        case onBattery
    }

    /// Why nothing is running; `nil` while the effect is running.
    public var pauseReason: PauseReason?
    /// 1 is the full effect; 0.5 while saving power.
    public var intensity: Double
    /// How smoothly the system is asked to animate the effect.
    public var framesPerSecond: Int
    /// How often the effect itself wakes to check what has landed. Motion stays smooth whatever
    /// this is, because the system animates in between.
    public var updatesPerSecond: Int

    public init(
        pauseReason: PauseReason? = nil,
        intensity: Double = 1,
        framesPerSecond: Int = RunPolicy.fullFrameRate,
        updatesPerSecond: Int = RunPolicy.fullUpdateRate
    ) {
        self.pauseReason = pauseReason
        self.intensity = intensity
        self.framesPerSecond = framesPerSecond
        self.updatesPerSecond = updatesPerSecond
    }

    public var isRunning: Bool { pauseReason == nil }
    public var isReduced: Bool { intensity < 1 }

    /// Whether the overlay should be taken off screen. With the display asleep nothing is
    /// visible anyway, so the windows are left where they are and only the work stops.
    public var hidesOverlay: Bool {
        pauseReason == .switchedOff || pauseReason == .onBattery
    }
}

public enum RunPolicy {
    public static let fullFrameRate = 60
    public static let savingFrameRate = 30
    public static let fullUpdateRate = 30
    public static let savingUpdateRate = 15
    public static let savingIntensity = 0.5

    public static func plan(for conditions: RunConditions) -> RunPlan {
        let saving = conditions.power.isOnBattery || conditions.power.isLowPowerMode
        var plan = RunPlan(
            intensity: saving ? savingIntensity : 1,
            framesPerSecond: saving ? savingFrameRate : fullFrameRate,
            updatesPerSecond: saving ? savingUpdateRate : fullUpdateRate
        )

        if !conditions.isEnabled {
            plan.pauseReason = .switchedOff
        } else if !conditions.isDisplayAwake {
            plan.pauseReason = .displayAsleep
        } else if !conditions.isSessionActive {
            plan.pauseReason = .sessionInactive
        } else if conditions.pausesOnBattery, conditions.power.isOnBattery {
            plan.pauseReason = .onBattery
        }
        return plan
    }
}

/// Shares one app-wide particle allowance between screens, so adding displays cannot multiply the load.
public enum ParticleBudget {
    /// - Parameters:
    ///   - total: Particles allowed across all screens.
    ///   - areas: Each screen's area; bigger screens get a bigger share.
    public static func limits(total: Int, areas: [CGFloat]) -> [Int] {
        let usable = areas.map { max($0, 0) }
        let sum = usable.reduce(0, +)
        guard total > 0, sum > 0 else { return Array(repeating: 0, count: areas.count) }
        return usable.map { Int((CGFloat(total) * $0 / sum).rounded(.down)) }
    }
}
