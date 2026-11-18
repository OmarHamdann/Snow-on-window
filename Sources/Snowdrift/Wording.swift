import SnowCore

// The app's names for things, in the language in use.

@MainActor
extension EffectKind {
    /// The name of this kind of weather, as the menu and the settings window show it.
    var localizedName: String {
        switch self {
        case .snow: return L10n.text("effect.snow", "Snow")
        case .rain: return L10n.text("effect.rain", "Rain")
        case .leaves: return L10n.text("effect.leaves", "Leaves")
        case .sakura: return L10n.text("effect.sakura", "Sakura")
        case .fireflies: return L10n.text("effect.fireflies", "Fireflies")
        }
    }

    /// A few words saying this weather is under way.
    fileprivate func localizedActivity(lightly: Bool) -> String {
        switch self {
        case .snow:
            return lightly ? L10n.text("status.snow.light", "Snowing lightly") : L10n.text("status.snow", "Snowing")
        case .rain:
            return lightly ? L10n.text("status.rain.light", "Raining lightly") : L10n.text("status.rain", "Raining")
        case .leaves:
            return lightly
                ? L10n.text("status.leaves.light", "A few leaves falling") : L10n.text("status.leaves", "Leaves falling")
        case .sakura:
            return lightly
                ? L10n.text("status.sakura.light", "A few petals falling") : L10n.text("status.sakura", "Petals falling")
        case .fireflies:
            return lightly
                ? L10n.text("status.fireflies.light", "A few fireflies out") : L10n.text("status.fireflies", "Fireflies out")
        }
    }
}

@MainActor
extension OverlayManager.Status {
    /// One line saying what the weather is doing and, if it is held back, why.
    var localizedDescription: String {
        switch self {
        case .unavailable:
            return L10n.text("status.unavailable", "No screen switched on")
        case .off:
            return L10n.text("status.off", "Weather is off")
        case .running(let kind):
            return kind.localizedActivity(lightly: false)
        case .runningLightly(let kind, onBattery: true):
            return L10n.format("status.reason.battery", "%@: on battery", kind.localizedActivity(lightly: true))
        case .runningLightly(let kind, onBattery: false):
            return L10n.format("status.reason.lowPower", "%@: Low Power Mode", kind.localizedActivity(lightly: true))
        case .pausedOnBattery:
            return L10n.text("status.paused.battery", "Paused: on battery")
        case .pausedWhileAsleep:
            return L10n.text("status.paused.asleep", "Paused: screen locked or asleep")
        case .pausedWhileHidden:
            return L10n.text("status.paused.hidden", "Paused: hidden by a full-screen app")
        }
    }
}
