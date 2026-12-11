import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private func isClose(_ a: Double, _ b: Double, within tolerance: Double = 0.0001) -> Bool {
    abs(a - b) <= tolerance
}

/// A moment in universal time.
private func moment(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? Date()
}

@Suite("The sky: the parts of a day")
struct DayPartTests {
    @Test func aWinterDayGoesFromNightThroughDawnAndDayAndDuskToNight() {
        let sun = SunTimes.typical(of: .winter)
        #expect(sun == SunTimes(rise: 7 * 60 + 30, set: 17 * 60))
        #expect(DayPart.at(minute: 3 * 60, sun: sun) == .night)
        #expect(DayPart.at(minute: 6 * 60 + 49, sun: sun) == .night)
        #expect(DayPart.at(minute: 6 * 60 + 50, sun: sun) == .dawn)
        #expect(DayPart.at(minute: 7 * 60 + 30, sun: sun) == .dawn)
        #expect(DayPart.at(minute: 8 * 60 + 10, sun: sun) == .dawn)
        #expect(DayPart.at(minute: 8 * 60 + 11, sun: sun) == .day)
        #expect(DayPart.at(minute: 12 * 60, sun: sun) == .day)
        #expect(DayPart.at(minute: 16 * 60 + 19, sun: sun) == .day)
        #expect(DayPart.at(minute: 16 * 60 + 20, sun: sun) == .dusk)
        #expect(DayPart.at(minute: 17 * 60 + 40, sun: sun) == .dusk)
        #expect(DayPart.at(minute: 17 * 60 + 41, sun: sun) == .night)
        #expect(DayPart.at(minute: 23 * 60 + 59, sun: sun) == .night)
    }

    @Test func theClockGoesRoundAtMidnight() {
        let sun = SunTimes.typical(of: .spring)
        #expect(DayPart.at(minute: 0, sun: sun) == .night)
        #expect(DayPart.at(minute: 1440, sun: sun) == .night)
        #expect(DayPart.at(minute: 1440 + 12 * 60, sun: sun) == .day)
        #expect(DayPart.at(minute: -60, sun: sun) == .night)
    }

    @Test func summerDaysAreLongerThanWinterOnes() {
        let length = { (season: Season) -> Int in
            let sun = SunTimes.typical(of: season)
            return sun.set - sun.rise
        }
        #expect(length(.summer) > length(.spring))
        #expect(length(.spring) > length(.autumn))
        #expect(length(.autumn) > length(.winter))
        // Half past eight on a summer evening is still light; in winter it has long been dark.
        #expect(DayPart.at(minute: 20 * 60 + 30, sun: .typical(of: .summer)) == .dusk)
        #expect(DayPart.at(minute: 20 * 60 + 30, sun: .typical(of: .winter)) == .night)
        // Every part of the day comes round in every season.
        for season in Season.allCases {
            let parts = Set((0..<1440).map { DayPart.at(minute: $0, sun: .typical(of: season)) })
            #expect(parts == Set(DayPart.allCases))
        }
    }

    @Test func knownSunTimesAreGoneByWhenTheyAreGiven() {
        // Far north in midwinter the sun is up for only a few hours.
        let north = SunTimes(rise: 10 * 60, set: 14 * 60)
        #expect(DayPart.at(minute: 9 * 60, sun: north) == .night)
        #expect(DayPart.at(minute: 12 * 60, sun: north) == .day)
        #expect(DayPart.at(minute: 15 * 60, sun: north) == .night)
    }
}

@Suite("The sky: the moon's phase")
struct MoonPhaseTests {
    @Test func itIsNewAtEclipsesOfTheSun() {
        // The moon is exactly between us and the sun at an eclipse of the sun.
        for date in [moment(2000, 1, 6, 18, 14), moment(2017, 8, 21, 18, 30), moment(2024, 4, 8, 18, 21), moment(2026, 8, 12, 17, 37)] {
            let phase = MoonPhase.at(date)
            let fromNew = min(phase.age, 1 - phase.age)
            #expect(fromNew < 0.006, "\(date): \(phase.age)")
            #expect(phase.lit < 0.001)
            #expect(phase.step == 0)
        }
    }

    @Test func itIsFullAtEclipsesOfTheMoon() {
        for date in [moment(2019, 1, 21, 5, 16), moment(2022, 11, 8, 11, 2), moment(2025, 3, 14, 6, 55)] {
            let phase = MoonPhase.at(date)
            #expect(abs(phase.age - 0.5) < 0.006, "\(date): \(phase.age)")
            #expect(phase.lit > 0.999)
            #expect(phase.step == 14)
        }
    }

    @Test func itGrowsForHalfTheMonthAndShrinksForTheOtherHalf() {
        let new = moment(2024, 4, 8, 18, 21)
        var last = MoonPhase.at(new).lit
        // A week on it is about half lit and growing; three weeks on, about half lit and shrinking.
        let week = MoonPhase.at(new.addingTimeInterval(7.4 * 86400))
        #expect(week.isWaxing)
        #expect(abs(week.lit - 0.5) < 0.08)
        let threeWeeks = MoonPhase.at(new.addingTimeInterval(22.1 * 86400))
        #expect(!threeWeeks.isWaxing)
        #expect(abs(threeWeeks.lit - 0.5) < 0.08)
        // Day by day it only grows until it is full.
        for day in 1...13 {
            let lit = MoonPhase.at(new.addingTimeInterval(Double(day) * 86400)).lit
            #expect(lit > last)
            last = lit
        }
        // And a month is a little over twenty-nine and a half days.
        let next = MoonPhase.at(new.addingTimeInterval(29.53 * 86400))
        #expect(min(next.age, 1 - next.age) < 0.02)
    }

    @Test func aPhaseIsAShareOfTheMonthWhateverItIsMadeFrom() {
        #expect(isClose(MoonPhase(age: 1.25).age, 0.25))
        #expect(isClose(MoonPhase(age: -0.25).age, 0.75))
        #expect(isClose(MoonPhase(age: 0).lit, 0))
        #expect(isClose(MoonPhase(age: 0.25).lit, 0.5))
        #expect(isClose(MoonPhase(age: 0.5).lit, 1))
        #expect(isClose(MoonPhase(age: 0.75).lit, 0.5))
        #expect(MoonPhase(age: 0.25).isWaxing)
        #expect(!MoonPhase(age: 0.75).isWaxing)
    }

    @Test func thereAreTwentyEightShapesOfMoonAndEachPhaseIsTheNearest() {
        #expect(MoonPhase.steps == 28)
        for step in 0..<MoonPhase.steps {
            #expect(MoonPhase(step: step).step == step)
        }
        #expect(MoonPhase(age: 0.99).step == 0)
        #expect(MoonPhase(age: 0.017).step == 0)
        #expect(MoonPhase(age: 0.019).step == 1)
        #expect(MoonPhase(age: 0.5).step == 14)
        #expect(isClose(MoonPhase(step: 7).lit, MoonPhase(step: 21).lit))
        // Every moment of a month lands on one of them.
        let start = moment(2026, 12, 1, 0, 0)
        let seen = Set((0..<(30 * 24)).map { MoonPhase.at(start.addingTimeInterval(Double($0) * 3600)).step })
        #expect(seen == Set(0..<MoonPhase.steps))
    }
}

@Suite("The sky: what a painting is asked for")
struct SkyLookTests {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }

    @Test func theSkyAtAMomentIsItsPartOfTheDayAndItsMoon() {
        // The small hours before the eclipse of March 2025: night, with a full moon.
        let night = SkyLook.at(moment(2025, 3, 14, 3, 0), calendar: utc, southern: false)
        #expect(night == SkyLook(part: .night, moonStep: 14))
        // Noon the same day is day, by the same moon.
        #expect(SkyLook.at(moment(2025, 3, 14, 12, 0), calendar: utc, southern: false).part == .day)
        // A quarter past six on a spring morning is dawn.
        #expect(SkyLook.at(moment(2025, 3, 14, 6, 15), calendar: utc, southern: false).part == .dawn)
    }

    @Test func southOfTheEquatorTheSeasonsAndTheMoonAreTheOtherWayRound() {
        // Half past eight on a December evening: summer in the south and still dusk, winter in the north and dark.
        let evening = moment(2026, 12, 11, 20, 30)
        #expect(SkyLook.at(evening, calendar: utc, southern: true).part == .dusk)
        #expect(SkyLook.at(evening, calendar: utc, southern: false).part == .night)
        #expect(SkyLook.at(evening, calendar: utc, southern: true).southern)
        #expect(SkyLook.at(evening, calendar: utc, southern: true).fileTag != SkyLook.at(evening.addingTimeInterval(3 * 3600), calendar: utc, southern: false).fileTag)
    }

    @Test func sunTimesThatAreKnownTakeTheSeasonsPlace() {
        let noon = moment(2026, 12, 11, 12, 0)
        #expect(SkyLook.at(noon, calendar: utc, southern: false).part == .day)
        // Where the sun does not get up until the afternoon, noon is still night.
        #expect(SkyLook.at(noon, calendar: utc, southern: false, sun: SunTimes(rise: 13 * 60, set: 14 * 60)).part == .night)
    }

    @Test func weatherOfTheNightHasANightSkyAtAnyHour() {
        let noon = SkyLook(part: .day, moonStep: 5, southern: true)
        for kind in EffectKind.allCases {
            let look = noon.suited(to: kind)
            #expect(look.part == (kind.isOfTheNight ? .night : .day), "\(kind)")
            #expect(look.moonStep == 5 && look.southern)
        }
    }

    @Test func theFileTagTellsOneSkyFromAnother() {
        #expect(SkyLook(part: .day, moonStep: 3).fileTag.isEmpty)
        #expect(SkyLook(part: .dawn, moonStep: 3).fileTag == "-dawn")
        #expect(SkyLook(part: .dusk, moonStep: 3).fileTag == "-dusk")
        #expect(SkyLook(part: .night, moonStep: 3).fileTag == "-night-m03")
        #expect(SkyLook(part: .night, moonStep: 21, southern: true).fileTag == "-night-m21s")
        // The moon is one of twenty-eight, however it is counted.
        #expect(SkyLook(part: .night, moonStep: 28).moonStep == 0)
        #expect(SkyLook(part: .night, moonStep: -1).moonStep == 27)
        // Only the night shows the moon, so only the night's file changes with it.
        #expect(SkyLook(part: .dusk, moonStep: 3).fileTag == SkyLook(part: .dusk, moonStep: 17).fileTag)
        #expect(SkyLook(part: .night, moonStep: 3).fileTag != SkyLook(part: .night, moonStep: 17).fileTag)
    }
}
