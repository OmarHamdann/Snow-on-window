import Foundation

/// A ready-made mood: a kind of weather, how much of it there is, and how the wind blows.
///
/// Choosing one sets several settings at once. Nothing else is stored: the scene in use is
/// whichever one the settings happen to match, if any.
public enum WeatherScene: String, CaseIterable, Sendable {
    case gentleSnowfall
    case blizzard
    case wintryShower
    case lightShower
    case thunderstorm
    case hailstorm
    case desertWind
    case mistyMorning
    case passingClouds
    case autumnBreeze
    case blossomDrift
    case clearSky
    case summerNight
    case starryNight
    case northernLights

    /// What a scene sets.
    public struct Recipe: Equatable, Sendable {
        public var effect: EffectKind
        public var intensity: Double
        /// Which way and how hard the wind blows, as the wind setting has it.
        public var wind: Double
        public var gusts: Bool
        /// Whether the rain comes with lightning. Nil for scenes without rain, which leave that
        /// choice as it is.
        public var lightning: Bool?
        /// What the snow is like. Nil for everything but real weather, which knows how cold it
        /// is: the rest leave that choice as it is.
        public var condition: SnowCondition?

        public init(
            effect: EffectKind, intensity: Double, wind: Double, gusts: Bool, lightning: Bool? = nil,
            condition: SnowCondition? = nil
        ) {
            self.effect = effect
            self.intensity = intensity
            self.wind = wind
            self.gusts = gusts
            self.lightning = lightning
            self.condition = condition
        }

        /// Puts it into effect. Everything is changed together, and announced once.
        public func apply(to settings: Settings) {
            settings.batch {
                settings.effect = effect
                settings.intensity = intensity
                settings.wind = wind
                settings.gustyWind = gusts
                if let lightning { settings.lightning = lightning }
                if let condition { settings.snowCondition = condition }
            }
        }

        /// Whether the settings are exactly what it sets.
        public func matches(_ settings: Settings) -> Bool {
            settings.effect == effect
                && abs(settings.intensity - intensity) < 0.005
                && abs(settings.wind - wind) < 0.005
                && settings.gustyWind == gusts
                && (lightning == nil || settings.lightning == lightning)
                && (condition == nil || settings.snowCondition == condition)
        }
    }

    public var recipe: Recipe {
        switch self {
        case .gentleSnowfall:
            return Recipe(effect: .snow, intensity: 0.7, wind: 0.05, gusts: false)
        case .blizzard:
            return Recipe(effect: .snow, intensity: 2, wind: 0.75, gusts: true)
        case .wintryShower:
            return Recipe(effect: .sleet, intensity: 1, wind: 0.3, gusts: true)
        case .passingClouds:
            return Recipe(effect: .cloudy, intensity: 0.6, wind: 0.25, gusts: false)
        case .lightShower:
            return Recipe(effect: .rain, intensity: 0.6, wind: 0.1, gusts: false, lightning: false)
        case .thunderstorm:
            return Recipe(effect: .rain, intensity: 1.8, wind: 0.45, gusts: true, lightning: true)
        case .hailstorm:
            return Recipe(effect: .hail, intensity: 1.4, wind: 0.3, gusts: true)
        case .desertWind:
            return Recipe(effect: .sandstorm, intensity: 1.2, wind: 0.7, gusts: true)
        case .autumnBreeze:
            return Recipe(effect: .leaves, intensity: 1, wind: 0.4, gusts: true)
        case .blossomDrift:
            return Recipe(effect: .sakura, intensity: 1, wind: 0.15, gusts: false)
        case .summerNight:
            return Recipe(effect: .fireflies, intensity: 1, wind: 0, gusts: false)
        case .starryNight:
            return Recipe(effect: .meteors, intensity: 1, wind: 0, gusts: false)
        case .mistyMorning:
            return Recipe(effect: .fog, intensity: 1, wind: 0.1, gusts: false)
        case .clearSky:
            return Recipe(effect: .clear, intensity: 1, wind: 0.1, gusts: false)
        case .northernLights:
            return Recipe(effect: .aurora, intensity: 1, wind: 0, gusts: false)
        }
    }

    /// Puts the scene into effect. Everything is changed together, and announced once.
    public func apply(to settings: Settings) {
        recipe.apply(to: settings)
    }

    /// Whether the settings are exactly what this scene sets.
    public func matches(_ settings: Settings) -> Bool {
        recipe.matches(settings)
    }

    /// The scene the settings amount to, if they are one of them.
    public static func current(in settings: Settings) -> WeatherScene? {
        allCases.first { $0.matches(settings) }
    }

    /// The scene after this one, going round: what "Next Scene" moves on to.
    public var next: WeatherScene {
        let all = Self.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }
}

/// The four seasons.
public enum Season: String, CaseIterable, Sendable {
    case winter, spring, summer, autumn

    /// The season a month falls in. December to February is winter north of the equator and
    /// summer south of it.
    /// - Parameter month: 1 for January to 12 for December.
    public static func of(month: Int, southern: Bool) -> Season {
        let northern: Season
        switch ((month - 1) % 12 + 12) % 12 + 1 {
        case 12, 1, 2: northern = .winter
        case 3, 4, 5: northern = .spring
        case 6, 7, 8: northern = .summer
        default: northern = .autumn
        }
        guard southern else { return northern }
        switch northern {
        case .winter: return .summer
        case .spring: return .autumn
        case .summer: return .winter
        case .autumn: return .spring
        }
    }
}

/// Which half of the world a region is in, to tell its seasons.
public enum Hemisphere {
    /// Countries and territories that lie wholly or mostly south of the equator.
    private static let southernRegions: Set<String> = [
        "AO", "AR", "AU", "BO", "BR", "BW", "CL", "FJ", "FK", "LS", "MG", "MU", "MW", "MZ", "NA", "NC",
        "NZ", "PE", "PF", "PG", "PY", "RE", "SB", "SZ", "TL", "TO", "TZ", "UY", "VU", "WS", "ZA", "ZM", "ZW",
    ]

    /// Whether a region, by its two-letter code as the Mac's region setting gives it, has its
    /// seasons the southern way round. A region that is not known counts as northern.
    public static func isSouthern(regionCode: String?) -> Bool {
        guard let code = regionCode?.uppercased() else { return false }
        return southernRegions.contains(code)
    }
}

/// Whether the weather changes by itself, and how.
public enum WeatherRhythm: String, CaseIterable, Sendable {
    /// It stays as it was set.
    case off
    /// A scene that suits the time of year and the time of day, looked at afresh every hour.
    case seasons
    /// A different scene every quarter of an hour.
    case everyQuarterHour
    /// A different scene every hour.
    case everyHour
    /// The weather a town the user chose is really having, asked of a public weather service
    /// over the internet. It is the one thing the app ever goes on the internet for, and it
    /// does so only while this is chosen.
    case real

    /// Seconds between changes.
    public var interval: TimeInterval? {
        switch self {
        case .off: return nil
        case .seasons, .everyHour: return 3600
        case .everyQuarterHour: return 900
        case .real: return RealWeather.interval
        }
    }

    /// Whether it needs the internet.
    public var usesInternet: Bool { self == .real }
}

/// Decides when the weather changes by itself, and what to.
///
/// It goes by the calendar and the clock, and by nothing outside the Mac: there is no forecast
/// behind it, only what suits the month and the hour. (Matching real weather is not its
/// business: see `RealWeather`.)
public enum WeatherForecaster {
    /// Evening and night, when fireflies and shooting stars are out.
    public static func isNight(hour: Int) -> Bool {
        hour >= 19 || hour < 6
    }

    /// The scenes that suit a season and an hour, each with how likely it is to be picked.
    public static func candidates(season: Season, hour: Int) -> [(scene: WeatherScene, weight: Double)] {
        let night = isNight(hour: hour)
        var choices: [(scene: WeatherScene, weight: Double)]
        switch (season, night) {
        case (.winter, false): choices = [(.gentleSnowfall, 5), (.blizzard, 2), (.hailstorm, 1), (.wintryShower, 1)]
        case (.winter, true): choices = [(.gentleSnowfall, 5), (.blizzard, 2), (.starryNight, 1), (.northernLights, 2)]
        case (.spring, false): choices = [(.blossomDrift, 5), (.lightShower, 2), (.clearSky, 1), (.passingClouds, 2)]
        case (.spring, true): choices = [(.blossomDrift, 4), (.lightShower, 1), (.starryNight, 1)]
        case (.summer, false):
            choices = [(.clearSky, 3), (.lightShower, 3), (.thunderstorm, 2), (.passingClouds, 2), (.desertWind, 1)]
        case (.summer, true): choices = [(.summerNight, 5), (.starryNight, 3)]
        case (.autumn, false): choices = [(.autumnBreeze, 5), (.lightShower, 2), (.thunderstorm, 1), (.passingClouds, 2)]
        case (.autumn, true): choices = [(.autumnBreeze, 4), (.lightShower, 1), (.starryNight, 1)]
        }
        // Fog is a thing of early mornings, and of every season but summer.
        if isMistyHour(hour), season != .summer { choices.append((.mistyMorning, 3)) }
        return choices
    }

    /// The early hours, when fog lies about before the day burns it off.
    public static func isMistyHour(_ hour: Int) -> Bool {
        (5...9).contains(hour)
    }

    /// Whether it is time for the weather to change.
    /// - Parameter lastChange: When it last changed by itself. Nil if it never has, which is due at once.
    public static func isDue(rhythm: WeatherRhythm, lastChange: Date?, now: Date) -> Bool {
        guard let interval = rhythm.interval else { return false }
        guard let lastChange else { return true }
        let elapsed = now.timeIntervalSince(lastChange)
        // A clock that was set back does not hold the weather still for ever.
        return elapsed >= interval || elapsed < -60
    }

    /// The scene to change to, or nil when the weather is to be left alone.
    ///
    /// - Parameters:
    ///   - current: The scene showing now, if the settings amount to one. It is not picked again
    ///     where there is another to pick.
    ///   - month: 1 to 12.
    ///   - hour: 0 to 23.
    public static func next<Generator: RandomNumberGenerator>(
        rhythm: WeatherRhythm,
        current: WeatherScene?,
        month: Int,
        hour: Int,
        southern: Bool,
        using generator: inout Generator
    ) -> WeatherScene? {
        var choices: [(scene: WeatherScene, weight: Double)]
        switch rhythm {
        case .off:
            return nil
        case .seasons:
            choices = candidates(season: Season.of(month: month, southern: southern), hour: hour)
        case .everyQuarterHour, .everyHour:
            choices = WeatherScene.allCases.map { ($0, 1) }
        case .real:
            // What the weather is really doing is not for this to pick.
            return nil
        }
        if choices.count > 1 { choices.removeAll { $0.scene == current } }
        let total = choices.reduce(0) { $0 + $1.weight }
        guard total > 0 else { return choices.first?.scene }
        var pick = Double.random(in: 0..<total, using: &generator)
        for choice in choices {
            pick -= choice.weight
            if pick < 0 { return choice.scene }
        }
        return choices.last?.scene
    }
}
