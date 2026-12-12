import Foundation
import SnowCore

// The app's names for things, in the language in use.

@MainActor
extension EffectKind {
    /// The name of this kind of weather, as the menu and the settings window show it.
    var localizedName: String {
        switch self {
        case .snow: return L10n.text("effect.snow", "Snow")
        case .sleet: return L10n.text("effect.sleet", "Sleet")
        case .rain: return L10n.text("effect.rain", "Rain")
        case .hail: return L10n.text("effect.hail", "Hail")
        case .sandstorm: return L10n.text("effect.sandstorm", "Sandstorm")
        case .leaves: return L10n.text("effect.leaves", "Leaves")
        case .sakura: return L10n.text("effect.sakura", "Sakura")
        case .fireflies: return L10n.text("effect.fireflies", "Fireflies")
        case .meteors: return L10n.text("effect.meteors", "Shooting Stars")
        case .fog: return L10n.text("effect.fog", "Fog")
        case .cloudy: return L10n.text("effect.cloudy", "Clouds")
        case .aurora: return L10n.text("effect.aurora", "Northern Lights")
        case .clear: return L10n.text("effect.clear", "Clear Sky")
        }
    }

    /// A few words saying this weather is under way.
    fileprivate func localizedActivity(lightly: Bool) -> String {
        switch self {
        case .snow:
            return lightly ? L10n.text("status.snow.light", "Snowing lightly") : L10n.text("status.snow", "Snowing")
        case .sleet:
            return lightly ? L10n.text("status.sleet.light", "A little sleet falling") : L10n.text("status.sleet", "Sleet falling")
        case .rain:
            return lightly ? L10n.text("status.rain.light", "Raining lightly") : L10n.text("status.rain", "Raining")
        case .hail:
            return lightly ? L10n.text("status.hail.light", "Hailing lightly") : L10n.text("status.hail", "Hailing")
        case .sandstorm:
            return lightly
                ? L10n.text("status.sandstorm.light", "A little sand blowing") : L10n.text("status.sandstorm", "Sand blowing")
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
        case .fog:
            return lightly ? L10n.text("status.fog.light", "A little fog drifting") : L10n.text("status.fog", "Fog drifting")
        case .cloudy:
            return lightly
                ? L10n.text("status.cloudy.light", "A few clouds drifting") : L10n.text("status.cloudy", "Clouds drifting")
        case .aurora:
            return lightly
                ? L10n.text("status.aurora.light", "Faint northern lights") : L10n.text("status.aurora", "Northern lights out")
        case .clear:
            return L10n.text("status.clear", "Clear skies")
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
        case .sendFlyBy: return L10n.text("sights.sendFlyBy", "Send a Fly-By Now")
        case .postcard: return L10n.text("shortcut.postcard", "Save a Postcard")
        case .breatheOnGlass: return L10n.text("sights.breathe", "Breathe on the Glass")
        case .scatterCrumbs: return L10n.text("sights.crumbs", "Scatter Crumbs for the Birds")
        case .sendWhirlwind: return L10n.text("sights.whirlwind", "Send a Whirlwind")
        case .throwPaperPlane: return L10n.text("toys.paperPlane", "Throw a Paper Plane")
        case .blowBubbles: return L10n.text("toys.bubbles", "Blow Soap Bubbles")
        case .blowDandelion: return L10n.text("toys.dandelion", "Blow a Dandelion Clock")
        case .lightCampfire: return L10n.text("heat.campfire", "Light or Put Out the Campfire")
        case .warmLamp: return L10n.text("heat.lamp", "Warm Lamp On or Off")
        case .buildWithSnowballs: return L10n.text("winter.buildWithSnowballs", "Build with Snowballs")
        case .clearSnow: return L10n.text("winter.clearSnow", "Clear the Snow")
        }
    }

    /// A line of explanation for the ones that came with version 4, shown when the pointer
    /// rests on them in the menu and under them in the settings window.
    var localizedTip: String? {
        switch self {
        case .scatterCrumbs:
            return L10n.text(
                "sights.crumbs.tip",
                "Crumbs fall on whatever is under the pointer when the shortcut is pressed, and the birds fly down to peck at them, bringing a couple more with them. Birds are about in most kinds of weather, though not in hail, a sandstorm or the weather of the night."
            )
        case .sendWhirlwind:
            return L10n.text(
                "sights.whirlwind.tip",
                "A small whirlwind runs along whatever is under the pointer when the shortcut is pressed, lifts what lies in its way and drops it further on."
            )
        case .throwPaperPlane:
            return L10n.text(
                "toys.paperPlane.tip",
                "A paper plane is thrown from the pointer when the shortcut is pressed. It glides, stalls and swoops with the wind, turns at the sides of the screen, and thrown hard enough goes right over in a loop. It lands on a window, the Dock or the bottom of the screen and lies there a few minutes. Sweep the pointer quickly past one that is lying and it is flicked into the air again."
            )
        case .blowBubbles:
            return L10n.text(
                "toys.bubbles.tip",
                "A breath of soap bubbles drifts off from the pointer on the wind. Each lasts a few seconds, sits a moment where it settles, and bursts at a touch of the pointer. One that settles on snow while it is freezing turns to ice."
            )
        case .blowDandelion:
            return L10n.text(
                "toys.dandelion.tip",
                "The seeds of a dandelion clock float off from the pointer on the wind and settle on windows, the Dock and the bottom of the screen. Brush the pointer past seeds that are lying and they lift again. Neither they nor soap bubbles last long in the wet."
            )
        case .buildWithSnowballs:
            return L10n.text(
                "winter.buildWithSnowballs.tip",
                "Builds a wall, an arch and a lantern of snowballs in turn, on whatever is under the pointer when the shortcut is pressed. No more than four stand on a screen at once: a fifth brings the oldest down."
            )
        default:
            return nil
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
        case .wintryShower: return L10n.text("scene.wintryShower", "Wintry Shower")
        case .lightShower: return L10n.text("scene.lightShower", "Light Shower")
        case .thunderstorm: return L10n.text("scene.thunderstorm", "Thunderstorm")
        case .hailstorm: return L10n.text("scene.hailstorm", "Hailstorm")
        case .desertWind: return L10n.text("scene.desertWind", "Desert Wind")
        case .autumnBreeze: return L10n.text("scene.autumnBreeze", "Autumn Breeze")
        case .blossomDrift: return L10n.text("scene.blossomDrift", "Blossom Drift")
        case .summerNight: return L10n.text("scene.summerNight", "Summer Night")
        case .starryNight: return L10n.text("scene.starryNight", "Starry Night")
        case .mistyMorning: return L10n.text("scene.mistyMorning", "Misty Morning")
        case .passingClouds: return L10n.text("scene.passingClouds", "Passing Clouds")
        case .clearSky: return L10n.text("scene.clearSky", "Clear Sky")
        case .northernLights: return L10n.text("scene.northernLights", "Northern Lights")
        }
    }
}

@MainActor
extension SnowCondition {
    /// What the snow is like, as the menu and the settings window put it. Slush is never
    /// offered: it is what sleet brings.
    var localizedName: String {
        switch self {
        case .powder: return L10n.text("snow.powder", "Powder")
        case .ordinary, .slush, .sand: return L10n.text("snow.ordinary", "Ordinary")
        case .wet: return L10n.text("snow.wet", "Wet")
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
        case .real: return L10n.text("rhythm.real", "Match Real Weather")
        }
    }
}

@MainActor
extension WeatherCondition {
    /// The kind of weather in words, as a weather report puts it.
    var localizedName: String {
        switch self {
        case .clear: return L10n.text("real.condition.clear", "clear")
        case .mainlyClear: return L10n.text("real.condition.mainlyClear", "mainly clear")
        case .partlyCloudy: return L10n.text("real.condition.partlyCloudy", "partly cloudy")
        case .overcast: return L10n.text("real.condition.overcast", "overcast")
        case .fog: return L10n.text("real.condition.fog", "fog")
        case .drizzle: return L10n.text("real.condition.drizzle", "drizzle")
        case .freezingDrizzle: return L10n.text("real.condition.freezingDrizzle", "freezing drizzle")
        case .lightRain: return L10n.text("real.condition.lightRain", "light rain")
        case .rain: return L10n.text("real.condition.rain", "rain")
        case .heavyRain: return L10n.text("real.condition.heavyRain", "heavy rain")
        case .freezingRain: return L10n.text("real.condition.freezingRain", "freezing rain")
        case .lightSnow: return L10n.text("real.condition.lightSnow", "light snow")
        case .snow: return L10n.text("real.condition.snow", "snow")
        case .heavySnow: return L10n.text("real.condition.heavySnow", "heavy snow")
        case .snowGrains: return L10n.text("real.condition.snowGrains", "snow grains")
        case .rainShowers: return L10n.text("real.condition.rainShowers", "rain showers")
        case .heavyRainShowers: return L10n.text("real.condition.heavyRainShowers", "heavy rain showers")
        case .snowShowers: return L10n.text("real.condition.snowShowers", "snow showers")
        case .heavySnowShowers: return L10n.text("real.condition.heavySnowShowers", "heavy snow showers")
        case .thunderstorm: return L10n.text("real.condition.thunderstorm", "thunderstorm")
        case .thunderstormWithHail: return L10n.text("real.condition.thunderstormWithHail", "thunderstorm with hail")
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

@MainActor
extension YearlyShower {
    /// Its name, as it stands in a sentence: "the Geminids".
    var localizedName: String {
        switch self {
        case .quadrantids: return L10n.text("sky.shower.quadrantids", "the Quadrantids")
        case .lyrids: return L10n.text("sky.shower.lyrids", "the Lyrids")
        case .etaAquariids: return L10n.text("sky.shower.etaAquariids", "the Eta Aquariids")
        case .perseids: return L10n.text("sky.shower.perseids", "the Perseids")
        case .orionids: return L10n.text("sky.shower.orionids", "the Orionids")
        case .leonids: return L10n.text("sky.shower.leonids", "the Leonids")
        case .geminids: return L10n.text("sky.shower.geminids", "the Geminids")
        case .ursids: return L10n.text("sky.shower.ursids", "the Ursids")
        }
    }
}

@MainActor
extension SkyNight {
    /// What is in the sky tonight, each thing as it stands in a sentence.
    var localizedSights: [String] {
        var sights: [String] = []
        if let shower {
            sights.append(L10n.format("sky.sight.shower", "shooting stars of %@", shower.localizedName))
        }
        if isLongestNight { sights.append(L10n.text("sky.sight.longestNight", "the longest night of the year")) }
        if isFullMoon { sights.append(L10n.text("sky.sight.fullMoon", "a full moon")) }
        return sights
    }

    /// A line about tonight's sky: "Tonight: shooting stars of the Geminids".
    var localizedLine: String {
        // Joined as the language the app is showing joins a list, which need not be the Mac's own.
        let joiner = ListFormatter()
        joiner.locale = Locale(identifier: Localizer.shared.language.rawValue)
        let sights = localizedSights
        return L10n.format("sky.tonight", "Tonight: %@", joiner.string(from: sights) ?? sights.joined(separator: ", "))
    }
}
