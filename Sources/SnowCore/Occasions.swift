import Foundation

/// A day in the year: a month and a day of it, by the calendar most of the world dates by.
public struct MonthDay: Equatable, Hashable, Sendable {
    public var month: Int
    public var day: Int

    /// Anything out of range is brought into it: there is no thirteenth month and no 31 June.
    public init(month: Int, day: Int) {
        self.month = min(max(month, 1), 12)
        self.day = min(max(day, 1), MonthDay.length(of: self.month))
    }

    /// How many days a month can have. February is given its leap day.
    public static func length(of month: Int) -> Int {
        [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][min(max(month, 1), 12) - 1]
    }
}

/// A day the screen dresses up for.
public enum Occasion: String, CaseIterable, Sendable {
    /// The last evening of the year and the first day of the next.
    case newYear
    /// The month of Ramadan.
    case ramadan
    /// A day of the user's own choosing, which comes round every year.
    case ownDay
}

/// Which occasions the user wants kept.
public struct OccasionChoices: Equatable, Sendable {
    public var newYear: Bool
    public var ramadan: Bool
    /// The user's own day, if they keep one.
    public var ownDay: MonthDay?

    public init(newYear: Bool = true, ramadan: Bool = true, ownDay: MonthDay? = nil) {
        self.newYear = newYear
        self.ramadan = ramadan
        self.ownDay = ownDay
    }
}

/// What an occasion puts on the screen at a given moment.
public struct OccasionProgramme: Equatable, Sendable {
    /// How thick and fast the fireworks come.
    public enum Pace: Int, Comparable, Sendable {
        /// One now and then.
        case occasional
        /// One after another, with a breath between.
        case steady
        /// Midnight on New Year's Eve: several in the air at once.
        case finale

        public static func < (left: Pace, right: Pace) -> Bool { left.rawValue < right.rawValue }

        /// Seconds from one firework to the next.
        public var pause: ClosedRange<Double> {
            switch self {
            case .occasional: return 20...50
            case .steady: return 6...14
            case .finale: return 1.2...3
            }
        }
    }

    /// Nil for none.
    public var fireworks: Pace?
    /// A string of lanterns along the top of the screen.
    public var lanterns: Bool
    /// Whether the lanterns are lit, which they are after dark.
    public var lanternsLit: Bool
    /// Balloons drift up the screen.
    public var balloons: Bool

    public init(fireworks: Pace? = nil, lanterns: Bool = false, lanternsLit: Bool = false, balloons: Bool = false) {
        self.fireworks = fireworks
        self.lanterns = lanterns
        self.lanternsLit = lanternsLit
        self.balloons = balloons
    }

    public static let none = OccasionProgramme()

    public var isEmpty: Bool { fireworks == nil && !lanterns && !balloons }
}

/// Works out from the date which occasions it is, and from the hour what they show.
///
/// It reads the clock and the calendar and nothing else. Ramadan is taken from the Umm al-Qura
/// calendar, which is worked out ahead of time; where the month is begun by sighting the new
/// moon it can start a day sooner or later than this says.
public enum OccasionCalendar {
    /// The occasions that fall on a date, of those the user keeps.
    /// - Parameter timeZone: Where the Mac is, which decides what day it is there.
    public static func occasions(on date: Date, timeZone: TimeZone, choices: OccasionChoices) -> [Occasion] {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = timeZone
        let today = gregorian.dateComponents([.year, .month, .day], from: date)
        guard let year = today.year, let month = today.month, let day = today.day else { return [] }

        var found: [Occasion] = []
        if choices.newYear, (month == 12 && day == 31) || (month == 1 && day == 1) {
            found.append(.newYear)
        }
        if choices.ramadan {
            var islamic = Calendar(identifier: .islamicUmmAlQura)
            islamic.timeZone = timeZone
            if islamic.component(.month, from: date) == 9 { found.append(.ramadan) }
        }
        if let own = choices.ownDay {
            let isLeap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
            // A day of 29 February is kept on the 28th in the years that have no 29th.
            let keptOn = own.month == 2 && own.day == 29 && !isLeap ? MonthDay(month: 2, day: 28) : own
            if keptOn.month == month, keptOn.day == day { found.append(.ownDay) }
        }
        return found
    }

    /// What is on the screen at a moment.
    ///
    /// Fireworks need the dark. On New Year's Eve they come now and then through the evening,
    /// one after another in the last hour of the year, and thick and fast for the first twenty
    /// minutes of the new one. Lanterns hang all through Ramadan and are lit after dark. The
    /// user's own day has balloons while it is light and fireworks now and then once it is dark.
    public static func programme(on date: Date, timeZone: TimeZone, choices: OccasionChoices, isDark: Bool) -> OccasionProgramme {
        programme(for: occasions(on: date, timeZone: timeZone, choices: choices), on: date, timeZone: timeZone, isDark: isDark)
    }

    public static func programme(for occasions: [Occasion], on date: Date, timeZone: TimeZone, isDark: Bool) -> OccasionProgramme {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = timeZone
        let now = gregorian.dateComponents([.month, .hour, .minute], from: date)
        var programme = OccasionProgramme()

        if occasions.contains(.newYear) {
            let isFirstMinutes = now.month == 1 && now.hour == 0 && (now.minute ?? 0) < 20
            if isFirstMinutes {
                // Midnight is dark wherever it is.
                programme.fireworks = .finale
            } else if isDark {
                programme.fireworks = now.month == 12 && now.hour == 23 ? .steady : .occasional
            }
        }
        if occasions.contains(.ramadan) {
            programme.lanterns = true
            programme.lanternsLit = isDark
        }
        if occasions.contains(.ownDay) {
            if isDark {
                programme.fireworks = max(programme.fireworks ?? .occasional, .occasional)
            } else {
                programme.balloons = true
            }
        }
        return programme
    }
}
