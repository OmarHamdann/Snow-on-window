import Foundation

/// When the sun comes up and goes down, in minutes after midnight by the clock on the wall.
///
/// These are usually the times where the Mac is, with sunrise before sunset. They can also be
/// those of a town far away, told by the Mac's own clock, and then the sun may come up there
/// late in the Mac's evening and go down in its morning.
public struct SunTimes: Equatable, Sendable {
    public var rise: Int
    public var set: Int

    public init(rise: Int, set: Int) {
        self.rise = rise
        self.set = set
    }

    /// What is usual for a season in the middle latitudes, where most people live. The app goes
    /// by this when it knows nothing of where the Mac is.
    public static func typical(of season: Season) -> SunTimes {
        switch season {
        case .winter: return SunTimes(rise: 7 * 60 + 30, set: 17 * 60)
        case .spring: return SunTimes(rise: 6 * 60 + 15, set: 19 * 60)
        case .summer: return SunTimes(rise: 5 * 60 + 30, set: 20 * 60 + 30)
        case .autumn: return SunTimes(rise: 6 * 60 + 45, set: 18 * 60)
        }
    }
}

/// The four parts of a day, as the sky shows them.
public enum DayPart: String, CaseIterable, Sendable {
    case dawn, day, dusk, night

    /// How long the sky keeps its dawn colours either side of sunrise, in minutes, and its dusk
    /// colours either side of sunset.
    public static let twilight = 40

    /// The part of the day at a time by the clock.
    /// - Parameter minute: Minutes after midnight.
    public static func at(minute: Int, sun: SunTimes) -> DayPart {
        let minute = ((minute % 1440) + 1440) % 1440
        if apart(minute, sun.rise) <= twilight { return .dawn }
        if apart(minute, sun.set) <= twilight { return .dusk }
        let isUp = sun.rise <= sun.set
            ? minute > sun.rise && minute < sun.set
            : minute > sun.rise || minute < sun.set
        return isUp ? .day : .night
    }

    /// Minutes between two times of day, the short way round the clock.
    private static func apart(_ one: Int, _ other: Int) -> Int {
        let gap = abs(one - other) % 1440
        return min(gap, 1440 - gap)
    }
}

/// Where the moon is in its month.
public struct MoonPhase: Equatable, Sendable {
    /// How far round it is from one new moon to the next: 0 at new moon, a quarter at first
    /// quarter, a half at full moon, three quarters at last quarter.
    public var age: Double

    public init(age: Double) {
        self.age = age - age.rounded(.down)
    }

    /// The share of its face that is lit: 0 at new moon, 1 at full.
    public var lit: Double { (1 - cos(2 * .pi * age)) / 2 }

    /// Growing towards full.
    public var isWaxing: Bool { age < 0.5 }

    /// The paintings show the moon in this many shapes, a new one about every day.
    public static let steps = 28

    /// Which of those shapes this is: 0 is the new moon and 14 the full.
    public var step: Int { Int((age * Double(Self.steps)).rounded()) % Self.steps }

    public init(step: Int) {
        self.init(age: Double(step) / Double(Self.steps))
    }

    /// The moon's phase at a moment, worked out from the date and nothing else.
    ///
    /// It finds where the sun and the moon each are along their path through the sky, from their
    /// steady motion and the largest of their wobbles, and takes the angle between them. That is
    /// right to about a degree, which the moon covers in two hours.
    public static func at(_ date: Date) -> MoonPhase {
        // Days since noon on 1 January 2000, where astronomers start counting from.
        let days = date.timeIntervalSince1970 / 86400 - 10957.5
        func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
        let elongation = radians(297.8501921 + 12.19074912 * days)
        let sunAnomaly = radians(357.5291092 + 0.98560028 * days)
        let moonAnomaly = radians(134.9633964 + 13.06499295 * days)
        let latitude = radians(93.2720950 + 13.22935024 * days)

        // The moon runs ahead of its steady place and falls behind it, mostly with its distance.
        var moon = 218.3164477 + 13.17639648 * days
        moon += 6.288774 * sin(moonAnomaly)
        moon += 1.274027 * sin(2 * elongation - moonAnomaly)
        moon += 0.658314 * sin(2 * elongation)
        moon += 0.213618 * sin(2 * moonAnomaly)
        moon -= 0.185116 * sin(sunAnomaly)
        moon -= 0.114332 * sin(2 * latitude)
        moon += 0.058793 * sin(2 * elongation - 2 * moonAnomaly)
        moon += 0.057066 * sin(2 * elongation - sunAnomaly - moonAnomaly)
        moon += 0.053322 * sin(2 * elongation + moonAnomaly)
        moon += 0.045758 * sin(2 * elongation - sunAnomaly)
        // And so, a little, does the sun.
        var sun = 280.46646 + 0.98564736 * days
        sun += 1.914602 * sin(sunAnomaly)
        sun += 0.019993 * sin(2 * sunAnomaly)
        return MoonPhase(age: (moon - sun) / 360)
    }
}

/// How the sky of a painted wallpaper is to look.
public struct SkyLook: Equatable, Hashable, Sendable {
    public var part: DayPart
    /// Which shape of moon is in a night sky: see `MoonPhase.step`.
    public var moonStep: Int
    /// The moon as it is seen from south of the equator, where it is lit from the other side.
    public var southern: Bool

    public init(part: DayPart, moonStep: Int, southern: Bool = false) {
        self.part = part
        self.moonStep = ((moonStep % MoonPhase.steps) + MoonPhase.steps) % MoonPhase.steps
        self.southern = southern
    }

    /// The sky at a moment.
    /// - Parameter sun: When the sun rises and sets, if that is known; otherwise what is usual
    ///   for the season.
    public static func at(_ date: Date, calendar: Calendar, southern: Bool, sun: SunTimes? = nil) -> SkyLook {
        let parts = calendar.dateComponents([.month, .hour, .minute], from: date)
        let season = Season.of(month: parts.month ?? 1, southern: southern)
        let minute = (parts.hour ?? 12) * 60 + (parts.minute ?? 0)
        return SkyLook(
            part: DayPart.at(minute: minute, sun: sun ?? .typical(of: season)),
            moonStep: MoonPhase.at(date).step, southern: southern
        )
    }

    /// The sky as one kind of weather shows it. Fireflies, shooting stars and the northern
    /// lights are things of the night, and their sky is a night sky at any hour.
    public func suited(to kind: EffectKind) -> SkyLook {
        kind.isOfTheNight ? SkyLook(part: .night, moonStep: moonStep, southern: southern) : self
    }

    /// The part of a painting's file name that tells one sky from another. A daytime sky has
    /// none, so the painting made for it is the same file as one made without any sky in mind.
    public var fileTag: String {
        switch part {
        case .day: return ""
        case .dawn: return "-dawn"
        case .dusk: return "-dusk"
        case .night: return String(format: "-night-m%02d", moonStep) + (southern ? "s" : "")
        }
    }
}
