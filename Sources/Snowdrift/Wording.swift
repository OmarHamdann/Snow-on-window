import SnowCore

// The app's names for things, in the language in use.

@MainActor
extension EffectKind {
    /// The name of this kind of weather, as the menu and the settings window show it.
    var localizedName: String {
        switch self {
        case .snow: return L10n.text("effect.snow", "Snow")
        case .rain: return L10n.text("effect.rain", "Rain")
        case .hail: return L10n.text("effect.hail", "Hail")
        case .leaves: return L10n.text("effect.leaves", "Leaves")
        case .sakura: return L10n.text("effect.sakura", "Sakura")
        case .fireflies: return L10n.text("effect.fireflies", "Fireflies")
        case .meteors: return L10n.text("effect.meteors", "Shooting Stars")
        }
    }

    /// A few words saying this weather is under way.
    fileprivate func localizedActivity(lightly: Bool) -> String {
        switch self {
        case .snow:
            return lightly ? L10n.text("status.snow.light", "Snowing lightly") : L10n.text("status.snow", "Snowing")
        case .rain:
            return lightly ? L10n.text("status.rain.light", "Raining lightly") : L10n.text("status.rain", "Raining")
        case .hail:
            return lightly ? L10n.text("status.hail.light", "Hailing lightly") : L10n.text("status.hail", "Hailing")
        case .leaves:
            return lightly
                ? L10n.text("status.leaves.light", "A few leaves falling") : L10n.text("status.leaves", "Leaves falling")
        case .sakura:
            return lightly
                ? L10n.text("status.sakura.light", "A few petals falling") : L10n.text("status.sakura", "Petals falling")
        case .fireflies:
            return lightly
                ? L10n.text("status.fireflies.light", "A few fireflies out") : L10n.text("status.fireflies", "Fireflies out")
        case .meteors:
            return lightly
                ? L10n.text("status.meteors.light", "A few stars falling") : L10n.text("status.meteors", "Stars falling")
        }
    }
}

@MainActor
extension ShortcutAction {
    /// What the shortcut does, as the menu and the settings window name it.
    var localizedName: String {
        switch self {
        case .toggleWeather: return L10n.text("shortcut.toggleWeather", "Turn Weather On or Off")
        case .nextScene: return L10n.text("shortcut.nextScene", "Next Scene")
        case .throwSnowball: return L10n.text("winter.throwSnowball", "Throw a Snowball")
        case .snowballFlurry: return L10n.text("winter.snowballFlurry", "Snowball Flurry")
        case .rollSnowball: return L10n.text("winter.rollSnowball", "Roll a Snowball")
        case .buildSnowman: return L10n.text("winter.buildSnowman", "Build a Snowman")
        case .addPenguin: return L10n.text("winter.addPenguin", "Add a Penguin")
        case .sendSnowplough: return L10n.text("winter.sendPlough", "Send Snowplough Now")
        case .sendSleigh: return L10n.text("winter.sendSleigh", "Send Sleigh Now")
        case .clearSnow: return L10n.text("winter.clearSnow", "Clear the Snow")
        }
    }
}

@MainActor
extension WeatherScene {
    /// The scene's name, as the menu and the settings window show it.
    var localizedName: String {
        switch self {
        case .gentleSnowfall: return L10n.text("scene.gentleSnowfall", "Gentle Snowfall")
        case .blizzard: return L10n.text("scene.blizzard", "Blizzard")
        case .lightShower: return L10n.text("scene.lightShower", "Light Shower")
        case .thunderstorm: return L10n.text("scene.thunderstorm", "Thunderstorm")
        case .hailstorm: return L10n.text("scene.hailstorm", "Hailstorm")
        case .autumnBreeze: return L10n.text("scene.autumnBreeze", "Autumn Breeze")
        case .blossomDrift: return L10n.text("scene.blossomDrift", "Blossom Drift")
        case .summerNight: return L10n.text("scene.summerNight", "Summer Night")
        case .starryNight: return L10n.text("scene.starryNight", "Starry Night")
        }
    }
}

@MainActor
extension WeatherRhythm {
    /// How the weather changes by itself, as the menu and the settings window put it.
    var localizedName: String {
        switch self {
        case .off: return L10n.text("rhythm.off", "Off")
        case .seasons: return L10n.text("rhythm.seasons", "Follow the Seasons")
        case .everyQuarterHour: return L10n.text("rhythm.everyQuarterHour", "New Scene Every 15 Minutes")
        case .everyHour: return L10n.text("rhythm.everyHour", "New Scene Every Hour")
        }
    }
}

@MainActor
extension ShortcutModifiers {
    /// The keys held with a shortcut's letter, by name.
    var localizedName: String {
        switch self {
        case .controlOption:
            return L10n.text("shortcut.keys.controlOption", "Control + Option")
        case .controlOptionShift:
            return L10n.text("shortcut.keys.controlOptionShift", "Control + Option + Shift")
        case .controlOptionCommand:
            return L10n.text("shortcut.keys.controlOptionCommand", "Control + Option + Command")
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
