import Foundation
import Testing
@testable import SnowCore

private let universal: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    return calendar
}()

/// A moment in universal time.
private func moment(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
    universal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? Date()
}

private func tonight(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 23, southern: Bool = false) -> SkyNight {
    SkyCalendar.tonight(at: moment(year, month, day, hour), calendar: universal, southern: southern)
}

@Suite("The sky's calendar: which night it is")
struct SkyCalendarNightTests {
    @Test func theSmallHoursBelongToTheEveningBefore() {
        let late = SkyCalendar.evening(of: moment(2026, 12, 13, 23, 30), calendar: universal)
        #expect(late.year == 2026 && late.month == 12 && late.day == 13)
        let small = SkyCalendar.evening(of: moment(2026, 12, 14, 3, 0), calendar: universal)
        #expect(small.year == 2026 && small.month == 12 && small.day == 13)
        let afternoon = SkyCalendar.evening(of: moment(2026, 12, 14, 13, 0), calendar: universal)
        #expect(afternoon.day == 14)
        // And over the new year.
        let newYear = SkyCalendar.evening(of: moment(2027, 1, 1, 2, 0), calendar: universal)
        #expect(newYear.year == 2026 && newYear.month == 12 && newYear.day == 31)
    }

    @Test func itGoesByTheTimeWhereTheMacIs() {
        // Eleven at night in Tokyo is two in the afternoon in universal time, the same day.
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
        let there = SkyCalendar.tonight(at: moment(2026, 12, 13, 14, 0), calendar: tokyo, southern: false)
        #expect(there.day == 13)
        #expect(there.shower == .geminids)
        // Two in the morning there the next day is still that night.
        let later = SkyCalendar.tonight(at: moment(2026, 12, 13, 17, 0), calendar: tokyo, southern: false)
        #expect(later.day == 13)
    }
}

@Suite("The sky's calendar: showers of shooting stars")
struct SkyCalendarShowerTests {
    @Test func everyShowerIsOnOnItsBestNight() {
        for shower in YearlyShower.allCases {
            let night = tonight(2027, shower.best.month, shower.best.day)
            #expect(night.shower == shower, "\(shower)")
            #expect(abs(night.showerShare - 1) < 0.001, "\(shower)")
            // And in the small hours of the morning after.
            let after = SkyCalendar.tonight(
                at: moment(2027, shower.best.month, shower.best.day, 23).addingTimeInterval(4 * 3600),
                calendar: universal, southern: false
            )
            #expect(after.shower == shower, "\(shower)")
        }
    }

    @Test func theNightsEitherSideAreLesserOnes() {
        // The Geminids go on for most of a week.
        let shares = (11...15).map { tonight(2026, 12, $0).showerShare }
        #expect(abs(shares[2] - 1) < 0.001)
        #expect(shares[1] < shares[2] && shares[0] < shares[1])
        #expect(shares[3] < shares[2] && shares[4] < shares[3])
        #expect(shares[0] > 0 && shares[4] > 0)
        #expect(tonight(2026, 12, 10).shower == nil)
        #expect(tonight(2026, 12, 16).shower == nil)
        // The Quadrantids are over in a night or so.
        #expect(tonight(2027, 1, 2).shower == .quadrantids)
        #expect(tonight(2027, 1, 4).shower == .quadrantids)
        #expect(tonight(2027, 1, 1).shower == nil)
        #expect(tonight(2027, 1, 5).shower == nil)
    }

    @Test func mostNightsHaveNone() {
        var nights = 0
        var withOne = 0
        var date = moment(2027, 1, 1, 23)
        while universal.component(.year, from: date) == 2027 {
            nights += 1
            if SkyCalendar.tonight(at: date, calendar: universal, southern: false).shower != nil { withOne += 1 }
            date = date.addingTimeInterval(86400)
        }
        #expect(nights == 365)
        // Four that go on five nights and four that go on three.
        #expect(withOne == 32)
    }

    @Test func aGreatShowerGivesMoreThanASmallOne() throws {
        let geminids = try #require(tonight(2026, 12, 13).shootingStarEvery)
        let ursids = try #require(tonight(2026, 12, 22).shootingStarEvery)
        let before = try #require(tonight(2026, 12, 11).shootingStarEvery)
        #expect(geminids.upperBound < ursids.lowerBound)
        #expect(geminids.upperBound < before.upperBound)
        #expect(geminids.lowerBound >= 7)
        #expect(ursids.upperBound <= 225)
        #expect(tonight(2026, 12, 17).shootingStarEvery == nil)
    }

    @Test func everyShowerFliesItsOwnWay() {
        for shower in YearlyShower.allCases {
            #expect((15...60).contains(shower.flight.steepness), "\(shower)")
            #expect(shower.spread >= 1 && shower.hourlyRate > 0)
            #expect(shower.share(nightsFromBest: shower.spread + 1) == 0)
            #expect(shower.share(nightsFromBest: -shower.spread) > 0)
        }
        let ways = Set(YearlyShower.allCases.map { "\($0.flight.steepness) \($0.flight.goesRight)" })
        #expect(ways.count == YearlyShower.allCases.count)
    }
}

@Suite("The sky's calendar: the longest night")
struct SkyCalendarSolsticeTests {
    @Test func theSolsticesAreWhereTheAlmanacsPutThem() {
        // As the published tables give them, in universal time.
        let known: [(Solstice, Int, Date)] = [
            (.december, 2024, moment(2024, 12, 21, 9, 21)),
            (.december, 2025, moment(2025, 12, 21, 15, 3)),
            (.december, 2026, moment(2026, 12, 21, 20, 50)),
            (.june, 2024, moment(2024, 6, 20, 20, 51)),
            (.june, 2025, moment(2025, 6, 21, 2, 42)),
        ]
        for (which, year, when) in known {
            let worked = SkyCalendar.solstice(which, year: year)
            #expect(abs(worked.timeIntervalSince(when)) < 180, "\(which) \(year): \(worked)")
        }
    }

    @Test func theLongestNightIsTheOneNearestTheWinterSolstice() {
        #expect(tonight(2026, 12, 21).isLongestNight)
        #expect(!tonight(2026, 12, 20).isLongestNight)
        #expect(!tonight(2026, 12, 22).isLongestNight)
        // In the small hours it is still the longest night.
        #expect(SkyCalendar.tonight(at: moment(2026, 12, 22, 4), calendar: universal, southern: false).isLongestNight)
        // A solstice in the morning belongs to the night that is ending, not the one to come.
        let early = SkyCalendar.longestNight(year: 2024, calendar: universal, southern: false)
        #expect(early.month == 12 && early.day == 20)
        // There is one a year.
        var count = 0
        var date = moment(2026, 1, 1, 23)
        while universal.component(.year, from: date) == 2026 {
            if SkyCalendar.tonight(at: date, calendar: universal, southern: false).isLongestNight { count += 1 }
            date = date.addingTimeInterval(86400)
        }
        #expect(count == 1)
    }

    @Test func southOfTheEquatorItIsInJune() {
        let night = SkyCalendar.longestNight(year: 2025, calendar: universal, southern: true)
        #expect(night.month == 6 && night.day == 20)
        #expect(tonight(2025, 6, 20, southern: true).isLongestNight)
        #expect(!tonight(2025, 6, 20).isLongestNight)
        #expect(!tonight(2025, 12, 21, southern: true).isLongestNight)
    }
}

@Suite("The sky's calendar: the full moon")
struct SkyCalendarMoonTests {
    @Test func theMoonIsFullOnTheNightOfAnEclipseOfIt() {
        // The moon is exactly full at an eclipse of the moon.
        #expect(tonight(2025, 3, 13).isFullMoon)
        #expect(tonight(2022, 11, 7).isFullMoon)
        #expect(!tonight(2025, 3, 7).isFullMoon)
        #expect(!tonight(2025, 3, 20).isFullMoon)
        // And at an eclipse of the sun it is new.
        #expect(!tonight(2026, 8, 12).isFullMoon)
    }

    @Test func itIsFullTwoOrThreeNightsAMonth() {
        var runs: [Int] = []
        var run = 0
        var date = moment(2026, 1, 1, 23)
        for _ in 0..<365 {
            if SkyCalendar.tonight(at: date, calendar: universal, southern: false).isFullMoon {
                run += 1
            } else if run > 0 {
                runs.append(run)
                run = 0
            }
            date = date.addingTimeInterval(86400)
        }
        #expect((12...13).contains(runs.count))
        let fits = runs.allSatisfy { (2...3).contains($0) }
        #expect(fits, "\(runs)")
    }

    @Test func theNextFullMoonIsFound() {
        // Starting from an eclipse of the sun, the full moon is half a month on.
        let new = moment(2026, 8, 12, 17, 37)
        let full = SkyCalendar.nextFullMoon(after: new)
        let days = full.timeIntervalSince(new) / 86400
        #expect(days > 13.5 && days < 16)
        #expect(abs(MoonPhase.at(full).age - 0.5) < 0.002)
        // And from just after a full moon it is the next one, a month on.
        let after = SkyCalendar.nextFullMoon(after: full.addingTimeInterval(3600))
        let month = after.timeIntervalSince(full) / 86400
        #expect(month > 29 && month < 30.2)
    }
}

@Suite("The sky's calendar: what is coming")
struct SkyCalendarUpcomingTests {
    @Test func whatIsComingIsInOrderAndInTheFuture() {
        let now = moment(2026, 12, 12, 22)
        let coming = SkyCalendar.upcoming(after: now, calendar: universal, southern: false)
        #expect(coming.count == 3)
        let inOrder = zip(coming, coming.dropFirst()).allSatisfy { $0.date <= $1.date }
        #expect(inOrder)
        let ahead = coming.allSatisfy { $0.date > now.addingTimeInterval(-12 * 3600) }
        #expect(ahead)
        // The Geminids' best night is tomorrow, the longest night nine days off.
        #expect(coming.first?.kind == .shower(.geminids))
        #expect(coming.contains { $0.kind == .longestNight && universal.component(.day, from: $0.date) == 21 })
        #expect(coming.contains { $0.kind == .fullMoon })
    }

    @Test func afterTheLastShowerOfTheYearItIsNextYearsFirst() {
        let coming = SkyCalendar.upcoming(after: moment(2026, 12, 25, 22), calendar: universal, southern: false)
        #expect(coming.contains { $0.kind == .shower(.quadrantids) && universal.component(.year, from: $0.date) == 2027 })
        #expect(coming.contains { $0.kind == .longestNight && universal.component(.year, from: $0.date) == 2027 })
    }

    @Test func whichWeatherShowsTheSky() {
        #expect(SkyCalendar.showsSky(in: .clear))
        #expect(SkyCalendar.showsSky(in: .snow))
        #expect(SkyCalendar.showsSky(in: .meteors))
        #expect(!SkyCalendar.showsSky(in: .rain))
        #expect(!SkyCalendar.showsSky(in: .fog))
        #expect(!SkyCalendar.showsSky(in: .sandstorm))
        #expect(!SkyCalendar.showsSky(in: .cloudy))
    }
}
