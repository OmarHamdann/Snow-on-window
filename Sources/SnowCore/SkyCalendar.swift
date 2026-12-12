import Foundation

/// A shower of shooting stars that comes round on the same nights every year, when the Earth
/// crosses the dust a comet has left along its path.
public enum YearlyShower: String, CaseIterable, Sendable {
    case quadrantids, lyrids, etaAquariids, perseids, orionids, leonids, geminids, ursids

    /// The evening its best night begins on. The real best night moves by a day from year to
    /// year, with the leap years; this is the usual one.
    public var best: (month: Int, day: Int) {
        switch self {
        case .quadrantids: return (1, 3)
        case .lyrids: return (4, 22)
        case .etaAquariids: return (5, 5)
        case .perseids: return (8, 12)
        case .orionids: return (10, 21)
        case .leonids: return (11, 17)
        case .geminids: return (12, 13)
        case .ursids: return (12, 22)
        }
    }

    /// How many shooting stars an hour a watcher under a dark sky counts on its best night.
    public var hourlyRate: Double {
        switch self {
        case .quadrantids: return 110
        case .lyrids: return 18
        case .etaAquariids: return 50
        case .perseids: return 100
        case .orionids: return 20
        case .leonids: return 15
        case .geminids: return 150
        case .ursids: return 10
        }
    }

    /// How many nights either side of the best one it is still worth looking. Some are over in
    /// a night; the big summer and winter ones go on for most of a week.
    public var spread: Int {
        switch self {
        case .perseids, .geminids, .etaAquariids, .orionids: return 2
        case .quadrantids, .lyrids, .leonids, .ursids: return 1
        }
    }

    /// The way its stars cross the screen: how steeply they come down, in degrees below level,
    /// and whether they go to the right. Every star of one shower flies the same way, as they
    /// seem to in the sky, where they all come out of one point. Which way that is on a screen
    /// is for looks: it is not where the real point is.
    public var flight: (steepness: Double, goesRight: Bool) {
        switch self {
        case .quadrantids: return (38, false)
        case .lyrids: return (30, true)
        case .etaAquariids: return (22, true)
        case .perseids: return (34, false)
        case .orionids: return (44, true)
        case .leonids: return (26, false)
        case .geminids: return (40, true)
        case .ursids: return (48, false)
        }
    }

    /// How good a night this far from the best one is: 1 on the best, nothing beyond its spread.
    public func share(nightsFromBest nights: Int) -> Double {
        let away = abs(nights)
        guard away <= spread else { return 0 }
        if away == 0 { return 1 }
        return spread == 1 ? 0.4 : (away == 1 ? 0.55 : 0.25)
    }
}

/// One of the two days a year the sun stands still before turning back.
public enum Solstice: Sendable {
    case june, december
}

/// What one night's sky has in it, apart from the weather.
public struct SkyNight: Equatable, Sendable {
    /// The evening the night begins on.
    public var year: Int
    public var month: Int
    public var day: Int
    /// The shower of shooting stars that is on, if one is.
    public var shower: YearlyShower?
    /// How good a night of it this is: 1 on its best night, less on the nights either side.
    public var showerShare: Double
    /// The longest night of the year, where the Mac is.
    public var isLongestNight: Bool
    /// The moon in the middle of the night.
    public var moon: MoonPhase

    public init(
        year: Int, month: Int, day: Int, shower: YearlyShower? = nil, showerShare: Double = 0,
        isLongestNight: Bool = false, moon: MoonPhase = MoonPhase(age: 0)
    ) {
        self.year = year
        self.month = month
        self.day = day
        self.shower = shower
        self.showerShare = shower == nil ? 0 : showerShare
        self.isLongestNight = isLongestNight
        self.moon = moon
    }

    /// The moon is full, or so nearly that nobody could tell: the night of it, and the night
    /// before or after or both, as they fall within a little over a day of it.
    public var isFullMoon: Bool {
        abs(moon.age - 0.5) <= SkyCalendar.fullMoonWindow
    }

    /// Whether there is anything out of the ordinary in the sky tonight.
    public var isSpecial: Bool {
        shower != nil || isLongestNight || isFullMoon
    }

    /// How long goes by between one shooting star and the next, in seconds: nil when no shower
    /// is on. A screen is a small piece of sky watched for a short while, so they come far
    /// oftener than the real ones would in it, but a great shower still gives many more than a
    /// small one, and its best night more than the nights either side.
    public var shootingStarEvery: ClosedRange<Double>? {
        guard let shower, showerShare > 0 else { return nil }
        let power = (shower.hourlyRate / 150).squareRoot() * showerShare
        let usual = min(max(16 / power, 14), 150)
        return (usual * 0.5)...(usual * 1.5)
    }
}

/// Something in the sky that is on its way.
public struct SkyEvent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case shower(YearlyShower)
        case fullMoon
        case longestNight
    }

    public var kind: Kind
    /// The moment of a full moon; for the others, noon on the day their night begins.
    public var date: Date

    public init(kind: Kind, date: Date) {
        self.kind = kind
        self.date = date
    }
}

/// The sky's own calendar: the showers of shooting stars on their own nights, the longest night
/// of the year, and the full moon. All of it is worked out from the date, on the Mac.
public enum SkyCalendar {
    /// How far either side of exactly full the moon still counts as full, as a share of its
    /// month: a little over a day.
    public static let fullMoonWindow = 0.04

    /// The moon's month, from one new moon to the next, in days.
    public static let moonMonth = 29.530588

    /// Whether a kind of weather leaves any sky to be seen. Rain, sleet, hail, fog, a sandstorm
    /// and an overcast day hide it. Snow is let off: stars over falling snow are too good to
    /// leave out.
    public static func showsSky(in kind: EffectKind) -> Bool {
        switch kind {
        case .clear, .snow, .leaves, .sakura, .fireflies, .meteors, .aurora: return true
        case .rain, .sleet, .hail, .fog, .cloudy, .sandstorm: return false
        }
    }

    /// The evening a moment's night begins on. After midnight and up to noon it is still the
    /// night that began the evening before.
    public static func evening(of date: Date, calendar: Calendar) -> (year: Int, month: Int, day: Int) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date.addingTimeInterval(-12 * 3600))
        return (parts.year ?? 2000, parts.month ?? 1, parts.day ?? 1)
    }

    /// The moment of a solstice, to within a minute or two.
    ///
    /// This is the method in Jean Meeus's "Astronomical Algorithms": a smooth curve through the
    /// years for where the solstice falls on average, and the two dozen largest wobbles the
    /// planets and the moon put on it.
    public static func solstice(_ which: Solstice, year: Int) -> Date {
        let y = (Double(year) - 2000) / 1000
        let mean: Double
        switch which {
        case .june:
            mean = 2451716.56767 + 365241.62603 * y + 0.00325 * y * y + 0.00888 * y * y * y - 0.00030 * y * y * y * y
        case .december:
            mean = 2451900.05952 + 365242.74049 * y - 0.06223 * y * y - 0.00823 * y * y * y + 0.00032 * y * y * y * y
        }
        let centuries = (mean - 2451545.0) / 36525
        func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
        let w = radians(35999.373 * centuries - 2.47)
        let spread = 1 + 0.0334 * cos(w) + 0.0007 * cos(2 * w)
        let terms: [(Double, Double, Double)] = [
            (485, 324.96, 1934.136), (203, 337.23, 32964.467), (199, 342.08, 20.186), (182, 27.85, 445267.112),
            (156, 73.14, 45036.886), (136, 171.52, 22518.443), (77, 222.54, 65928.934), (74, 296.72, 3034.906),
            (70, 243.58, 9037.513), (58, 119.81, 33718.147), (52, 297.17, 150.678), (50, 21.02, 2281.226),
            (45, 247.54, 29929.562), (44, 325.15, 31555.956), (29, 60.93, 4443.417), (18, 155.12, 67555.328),
            (17, 288.79, 4562.452), (16, 198.04, 62894.029), (14, 199.76, 31436.921), (12, 95.39, 14577.848),
            (12, 287.11, 31931.756), (12, 320.81, 34777.259), (9, 227.73, 1222.114), (8, 15.45, 16859.074),
        ]
        var wobble = 0.0
        for (size, phase, pace) in terms { wobble += size * cos(radians(phase + pace * centuries)) }
        let day = mean + 0.00001 * wobble / spread
        // From the astronomers' count of days to the Mac's count of seconds, less the minute
        // and a bit by which their steady clock is ahead of the one that follows the Earth.
        return Date(timeIntervalSince1970: (day - 2440587.5) * 86400 - 69)
    }

    /// The evening the longest night of a year begins on: the night nearest the winter
    /// solstice, which is in December north of the equator and in June south of it.
    public static func longestNight(year: Int, calendar: Calendar, southern: Bool) -> (year: Int, month: Int, day: Int) {
        evening(of: solstice(southern ? .june : .december, year: year), calendar: calendar)
    }

    /// What the sky has in it on the night a moment belongs to.
    public static func tonight(at date: Date, calendar: Calendar, southern: Bool) -> SkyNight {
        let evening = evening(of: date, calendar: calendar)
        let noon = calendar.date(from: DateComponents(
            year: evening.year, month: evening.month, day: evening.day, hour: 12
        )) ?? date

        // The shower whose best night is nearest, if it is near enough. Round the new year one
        // that belongs to January is looked for from December, and the other way about.
        var found: (shower: YearlyShower, share: Double)?
        for shower in YearlyShower.allCases {
            for year in [evening.year - 1, evening.year, evening.year + 1] {
                guard let best = calendar.date(from: DateComponents(
                    year: year, month: shower.best.month, day: shower.best.day, hour: 12
                )) else { continue }
                let nights = Int(((noon.timeIntervalSince(best)) / 86400).rounded())
                let share = shower.share(nightsFromBest: nights)
                if share > (found?.share ?? 0) { found = (shower, share) }
            }
        }

        let longest = longestNight(year: evening.year, calendar: calendar, southern: southern)
        // The middle of the night, more or less: twelve hours after noon.
        let midnight = noon.addingTimeInterval(12 * 3600)
        return SkyNight(
            year: evening.year, month: evening.month, day: evening.day,
            shower: found?.shower, showerShare: found?.share ?? 0,
            isLongestNight: longest.year == evening.year && longest.month == evening.month && longest.day == evening.day,
            moon: MoonPhase.at(midnight)
        )
    }

    /// The moment of the next full moon after a given one.
    public static func nextFullMoon(after date: Date) -> Date {
        func toFull(_ moment: Date) -> Double {
            // How far short of full it is, as a share of its month, between minus a half and a half.
            let short = 0.5 - MoonPhase.at(moment).age
            return short - short.rounded()
        }
        var short = 0.5 - MoonPhase.at(date).age
        if short <= 0 { short += 1 }
        var moment = date.addingTimeInterval(short * moonMonth * 86400)
        // It does not keep quite a steady pace, so the first guess is looked at again.
        for _ in 0..<4 { moment = moment.addingTimeInterval(toFull(moment) * moonMonth * 86400) }
        return moment
    }

    /// What is coming next in the sky, soonest first: the next shower's best night, the next
    /// full moon, the next longest night. Tonight's own are left out.
    public static func upcoming(after date: Date, calendar: Calendar, southern: Bool) -> [SkyEvent] {
        let evening = evening(of: date, calendar: calendar)
        guard let tonightNoon = calendar.date(from: DateComponents(
            year: evening.year, month: evening.month, day: evening.day, hour: 12
        )) else { return [] }
        var events: [SkyEvent] = []

        var showers: [SkyEvent] = []
        for shower in YearlyShower.allCases {
            for year in [evening.year, evening.year + 1] {
                guard let best = calendar.date(from: DateComponents(
                    year: year, month: shower.best.month, day: shower.best.day, hour: 12
                )), best > tonightNoon else { continue }
                showers.append(SkyEvent(kind: .shower(shower), date: best))
                break
            }
        }
        if let next = showers.min(by: { $0.date < $1.date }) { events.append(next) }

        // A full moon that is still tonight's is not what is coming.
        var full = nextFullMoon(after: date)
        if tonight(at: full, calendar: calendar, southern: southern) == tonight(at: date, calendar: calendar, southern: southern) {
            full = nextFullMoon(after: full.addingTimeInterval(3 * 86400))
        }
        events.append(SkyEvent(kind: .fullMoon, date: full))

        for year in [evening.year, evening.year + 1] {
            let night = longestNight(year: year, calendar: calendar, southern: southern)
            guard let noon = calendar.date(from: DateComponents(year: night.year, month: night.month, day: night.day, hour: 12)),
                  noon > tonightNoon else { continue }
            events.append(SkyEvent(kind: .longestNight, date: noon))
            break
        }
        return events.sorted { $0.date < $1.date }
    }
}
