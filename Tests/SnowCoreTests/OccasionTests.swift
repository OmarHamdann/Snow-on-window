import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private let utc = TimeZone(identifier: "UTC")!

/// A moment by the ordinary calendar, in the time zone given.
private func moment(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, in zone: TimeZone = utc) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

@Suite("Occasions: which days they are")
struct OccasionCalendarTests {
    private let all = OccasionChoices(newYear: true, ramadan: true, ownDay: MonthDay(month: 7, day: 14))

    @Test func newYearIsTheLastDayOfTheYearAndTheFirstOfTheNext() {
        #expect(OccasionCalendar.occasions(on: moment(2026, 12, 31, 9), timeZone: utc, choices: all) == [.newYear])
        #expect(OccasionCalendar.occasions(on: moment(2027, 1, 1, 23, 59), timeZone: utc, choices: all) == [.newYear])
        #expect(OccasionCalendar.occasions(on: moment(2026, 12, 30, 23, 59), timeZone: utc, choices: all).isEmpty)
        #expect(OccasionCalendar.occasions(on: moment(2027, 1, 2, 0, 0), timeZone: utc, choices: all).isEmpty)
    }

    @Test func whatDayItIsDependsOnWhereTheMacIs() {
        // Eleven at night on 30 December in London is already the 31st in Tokyo.
        let instant = moment(2026, 12, 30, 23)
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        #expect(OccasionCalendar.occasions(on: instant, timeZone: utc, choices: all).isEmpty)
        #expect(OccasionCalendar.occasions(on: instant, timeZone: tokyo, choices: all) == [.newYear])
    }

    @Test func ramadanIsTheNinthMonthOfTheUmmAlQuraCalendar() {
        // The month began on 11 March in 2024, 1 March in 2025 and 18 February in 2026.
        for inside in [moment(2024, 3, 11), moment(2024, 4, 9), moment(2025, 3, 1), moment(2025, 3, 29), moment(2026, 2, 18), moment(2026, 3, 19)] {
            #expect(OccasionCalendar.occasions(on: inside, timeZone: utc, choices: all) == [.ramadan], "\(inside)")
        }
        for outside in [moment(2024, 3, 10), moment(2024, 4, 10), moment(2025, 2, 28), moment(2025, 3, 30), moment(2026, 2, 17), moment(2026, 3, 20)] {
            #expect(OccasionCalendar.occasions(on: outside, timeZone: utc, choices: all).isEmpty, "\(outside)")
        }
    }

    @Test func aDayOfOnesOwnComesRoundEveryYear() {
        for year in [2026, 2027, 2031] {
            #expect(OccasionCalendar.occasions(on: moment(year, 7, 14), timeZone: utc, choices: all) == [.ownDay])
            #expect(OccasionCalendar.occasions(on: moment(year, 7, 15), timeZone: utc, choices: all).isEmpty)
        }
    }

    @Test func aLeapDayIsKeptOnThe28thInOtherYears() {
        let leap = OccasionChoices(newYear: false, ramadan: false, ownDay: MonthDay(month: 2, day: 29))
        #expect(OccasionCalendar.occasions(on: moment(2028, 2, 29), timeZone: utc, choices: leap) == [.ownDay])
        #expect(OccasionCalendar.occasions(on: moment(2028, 2, 28), timeZone: utc, choices: leap).isEmpty)
        #expect(OccasionCalendar.occasions(on: moment(2027, 2, 28), timeZone: utc, choices: leap) == [.ownDay])
        #expect(OccasionCalendar.occasions(on: moment(2027, 3, 1), timeZone: utc, choices: leap).isEmpty)
        // 2100 is not a leap year, 2000 was.
        #expect(OccasionCalendar.occasions(on: moment(2100, 2, 28), timeZone: utc, choices: leap) == [.ownDay])
        #expect(OccasionCalendar.occasions(on: moment(2000, 2, 28), timeZone: utc, choices: leap).isEmpty)
    }

    @Test func onlyTheOccasionsTheUserKeepsAreFound() {
        let none = OccasionChoices(newYear: false, ramadan: false, ownDay: nil)
        for date in [moment(2026, 12, 31), moment(2025, 3, 15), moment(2026, 7, 14)] {
            #expect(OccasionCalendar.occasions(on: date, timeZone: utc, choices: none).isEmpty)
        }
        // A day of one's own on New Year's Day is both.
        let both = OccasionChoices(newYear: true, ramadan: false, ownDay: MonthDay(month: 1, day: 1))
        #expect(OccasionCalendar.occasions(on: moment(2027, 1, 1), timeZone: utc, choices: both) == [.newYear, .ownDay])
    }

    @Test func aMonthAndDayAreBroughtIntoRange() {
        #expect(MonthDay(month: 13, day: 40) == MonthDay(month: 12, day: 31))
        #expect(MonthDay(month: 0, day: 0) == MonthDay(month: 1, day: 1))
        #expect(MonthDay(month: 6, day: 31).day == 30)
        #expect(MonthDay(month: 2, day: 30).day == 29)
        #expect(MonthDay.length(of: 2) == 29)
    }
}

@Suite("Occasions: what shows when")
struct OccasionProgrammeTests {
    private let all = OccasionChoices(newYear: true, ramadan: true, ownDay: MonthDay(month: 7, day: 14))

    private func programme(_ date: Date, dark: Bool) -> OccasionProgramme {
        OccasionCalendar.programme(on: date, timeZone: utc, choices: all, isDark: dark)
    }

    @Test func anOrdinaryDayHasNothing() {
        #expect(programme(moment(2026, 10, 3, 22), dark: true) == .none)
        #expect(OccasionProgramme.none.isEmpty)
    }

    @Test func newYearsFireworksNeedTheDarkAndBuildToMidnight() {
        #expect(programme(moment(2026, 12, 31, 14), dark: false).isEmpty)
        #expect(programme(moment(2026, 12, 31, 20), dark: true).fireworks == .occasional)
        #expect(programme(moment(2026, 12, 31, 23, 5), dark: true).fireworks == .steady)
        #expect(programme(moment(2027, 1, 1, 0, 0), dark: true).fireworks == .finale)
        #expect(programme(moment(2027, 1, 1, 0, 19), dark: true).fireworks == .finale)
        #expect(programme(moment(2027, 1, 1, 0, 20), dark: true).fireworks == .occasional)
        #expect(programme(moment(2027, 1, 1, 12), dark: false).isEmpty)
        #expect(programme(moment(2027, 1, 1, 21), dark: true).fireworks == .occasional)
        // Midnight is dark wherever it is, whatever the app was told.
        #expect(programme(moment(2027, 1, 1, 0, 5), dark: false).fireworks == .finale)
        #expect(!programme(moment(2027, 1, 1, 0, 5), dark: true).lanterns)
    }

    @Test func lanternsHangAllThroughRamadanAndAreLitAfterDark() {
        let day = programme(moment(2025, 3, 15, 13), dark: false)
        #expect(day.lanterns && !day.lanternsLit)
        #expect(day.fireworks == nil && !day.balloons)
        let night = programme(moment(2025, 3, 15, 21), dark: true)
        #expect(night.lanterns && night.lanternsLit)
        #expect(night.fireworks == nil)
    }

    @Test func aDayOfOnesOwnHasBalloonsByDayAndFireworksAfterDark() {
        let day = programme(moment(2026, 7, 14, 13), dark: false)
        #expect(day.balloons && day.fireworks == nil)
        let night = programme(moment(2026, 7, 14, 22), dark: true)
        #expect(!night.balloons && night.fireworks == .occasional)
    }

    @Test func aDayOfOnesOwnOnNewYearsEveKeepsTheFasterFireworks() {
        let choices = OccasionChoices(newYear: true, ramadan: false, ownDay: MonthDay(month: 12, day: 31))
        let late = OccasionCalendar.programme(on: moment(2026, 12, 31, 23, 30), timeZone: utc, choices: choices, isDark: true)
        #expect(late.fireworks == .steady)
        let day = OccasionCalendar.programme(on: moment(2026, 12, 31, 12), timeZone: utc, choices: choices, isDark: false)
        #expect(day.balloons && day.fireworks == nil)
    }

    @Test func theFasterThePaceTheShorterTheWait() {
        let paces: [OccasionProgramme.Pace] = [.occasional, .steady, .finale]
        #expect(paces == paces.sorted())
        #expect(OccasionProgramme.Pace.finale.pause.upperBound < OccasionProgramme.Pace.steady.pause.lowerBound)
        #expect(OccasionProgramme.Pace.steady.pause.upperBound < OccasionProgramme.Pace.occasional.pause.lowerBound)
    }
}
