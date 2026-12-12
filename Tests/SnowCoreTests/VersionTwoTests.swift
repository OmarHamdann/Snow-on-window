import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private func isClose(_ a: CGFloat, _ b: CGFloat, tolerance: CGFloat = 0.001) -> Bool {
    abs(a - b) <= tolerance
}

@Suite("Seasons and automatic weather")
struct AutomaticWeatherTests {
    @Test func theMonthsFallIntoSeasonsTheNorthernWay() {
        #expect(Season.of(month: 12, southern: false) == .winter)
        #expect(Season.of(month: 1, southern: false) == .winter)
        #expect(Season.of(month: 2, southern: false) == .winter)
        #expect(Season.of(month: 3, southern: false) == .spring)
        #expect(Season.of(month: 5, southern: false) == .spring)
        #expect(Season.of(month: 6, southern: false) == .summer)
        #expect(Season.of(month: 8, southern: false) == .summer)
        #expect(Season.of(month: 9, southern: false) == .autumn)
        #expect(Season.of(month: 11, southern: false) == .autumn)
    }

    @Test func southOfTheEquatorTheSeasonsAreTheOtherWayRound() {
        #expect(Season.of(month: 1, southern: true) == .summer)
        #expect(Season.of(month: 4, southern: true) == .autumn)
        #expect(Season.of(month: 7, southern: true) == .winter)
        #expect(Season.of(month: 10, southern: true) == .spring)
    }

    @Test func aMonthNumberOutOfRangeStillLandsInASeason() {
        #expect(Season.of(month: 13, southern: false) == .winter)
        #expect(Season.of(month: 0, southern: false) == .winter)
        #expect(Season.of(month: 18, southern: false) == .summer)
    }

    @Test func aRegionIsSouthernOnlyIfItIsKnownToBe() {
        #expect(Hemisphere.isSouthern(regionCode: "AU"))
        #expect(Hemisphere.isSouthern(regionCode: "nz"))
        #expect(Hemisphere.isSouthern(regionCode: "ZA"))
        #expect(!Hemisphere.isSouthern(regionCode: "JO"))
        #expect(!Hemisphere.isSouthern(regionCode: "US"))
        #expect(!Hemisphere.isSouthern(regionCode: "??"))
        #expect(!Hemisphere.isSouthern(regionCode: nil))
    }

    @Test func nightRunsFromEveningToEarlyMorning() {
        #expect(WeatherForecaster.isNight(hour: 19))
        #expect(WeatherForecaster.isNight(hour: 23))
        #expect(WeatherForecaster.isNight(hour: 0))
        #expect(WeatherForecaster.isNight(hour: 5))
        #expect(!WeatherForecaster.isNight(hour: 6))
        #expect(!WeatherForecaster.isNight(hour: 12))
        #expect(!WeatherForecaster.isNight(hour: 18))
    }

    @Test func everySeasonHasSomethingToShowByDayAndByNight() {
        for season in Season.allCases {
            for hour in [3, 12, 21] {
                let choices = WeatherForecaster.candidates(season: season, hour: hour)
                #expect(!choices.isEmpty)
                #expect(choices.allSatisfy { $0.weight > 0 })
                #expect(Set(choices.map(\.scene)).count == choices.count)
            }
        }
    }

    @Test func firefliesAndShootingStarsComeOutOnlyAtNight() {
        for season in Season.allCases {
            let byDay = WeatherForecaster.candidates(season: season, hour: 12).map(\.scene)
            #expect(!byDay.contains(.summerNight))
            #expect(!byDay.contains(.starryNight))
        }
    }

    @Test func fogComesInTheEarlyMorningAndNeverInSummer() {
        for season in Season.allCases {
            for hour in 0..<24 {
                let scenes = WeatherForecaster.candidates(season: season, hour: hour).map(\.scene)
                let misty = (5...9).contains(hour) && season != .summer
                #expect(scenes.contains(.mistyMorning) == misty, "\(season) at \(hour)")
            }
        }
    }

    @Test func theNorthernLightsAreForWinterNightsAndClearSkiesForTheDay() {
        for season in Season.allCases {
            for hour in 0..<24 {
                let scenes = WeatherForecaster.candidates(season: season, hour: hour).map(\.scene)
                if scenes.contains(.northernLights) {
                    #expect(season == .winter && WeatherForecaster.isNight(hour: hour))
                }
                if scenes.contains(.clearSky) {
                    #expect(!WeatherForecaster.isNight(hour: hour))
                    #expect(season == .spring || season == .summer)
                }
            }
        }
        #expect(WeatherForecaster.candidates(season: .winter, hour: 23).map(\.scene).contains(.northernLights))
        #expect(WeatherForecaster.candidates(season: .summer, hour: 13).map(\.scene).contains(.clearSky))
    }

    @Test func itSnowsInWinterAndNotInSummer() {
        let winter = WeatherForecaster.candidates(season: .winter, hour: 12).map(\.scene)
        #expect(winter.contains(.gentleSnowfall))
        let snowy: Set<WeatherScene> = [.gentleSnowfall, .blizzard, .hailstorm]
        for hour in [3, 12, 21] {
            let summer = WeatherForecaster.candidates(season: .summer, hour: hour).map(\.scene)
            #expect(snowy.isDisjoint(with: summer))
        }
    }

    @Test func theWeatherIsDueWhenItsTimeIsUp() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        // Left alone, it never changes.
        #expect(!WeatherForecaster.isDue(rhythm: .off, lastChange: nil, now: now))
        #expect(!WeatherForecaster.isDue(rhythm: .off, lastChange: now.addingTimeInterval(-90_000), now: now))
        // Never changed yet: due at once.
        #expect(WeatherForecaster.isDue(rhythm: .seasons, lastChange: nil, now: now))

        #expect(!WeatherForecaster.isDue(rhythm: .everyQuarterHour, lastChange: now.addingTimeInterval(-899), now: now))
        #expect(WeatherForecaster.isDue(rhythm: .everyQuarterHour, lastChange: now.addingTimeInterval(-900), now: now))
        #expect(!WeatherForecaster.isDue(rhythm: .everyHour, lastChange: now.addingTimeInterval(-3599), now: now))
        #expect(WeatherForecaster.isDue(rhythm: .everyHour, lastChange: now.addingTimeInterval(-3600), now: now))
        #expect(!WeatherForecaster.isDue(rhythm: .seasons, lastChange: now.addingTimeInterval(-1800), now: now))
        #expect(WeatherForecaster.isDue(rhythm: .seasons, lastChange: now.addingTimeInterval(-3700), now: now))
    }

    @Test func aClockSetBackDoesNotHoldTheWeatherStill() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        // The last change is "in the future": the clock has gone back since.
        #expect(WeatherForecaster.isDue(rhythm: .everyHour, lastChange: now.addingTimeInterval(7200), now: now))
        // A few seconds out is only the clock being nudged.
        #expect(!WeatherForecaster.isDue(rhythm: .everyHour, lastChange: now.addingTimeInterval(20), now: now))
    }

    @Test func leftAloneTheForecasterChoosesNothing() {
        var generator = SeededGenerator(seed: 7)
        #expect(WeatherForecaster.next(
            rhythm: .off, current: .blizzard, month: 1, hour: 12, southern: false, using: &generator
        ) == nil)
    }

    @Test func followingTheSeasonsItOnlyChoosesWhatSuitsTheSeason() {
        var generator = SeededGenerator(seed: 21)
        for month in 1...12 {
            for hour in [2, 9, 14, 20] {
                for southern in [false, true] {
                    let allowed = WeatherForecaster
                        .candidates(season: Season.of(month: month, southern: southern), hour: hour).map(\.scene)
                    for _ in 0..<12 {
                        let scene = WeatherForecaster.next(
                            rhythm: .seasons, current: nil, month: month, hour: hour, southern: southern, using: &generator
                        )
                        #expect(scene.map(allowed.contains) == true)
                    }
                }
            }
        }
    }

    @Test func itNeverChoosesTheSceneAlreadyShowing() {
        var generator = SeededGenerator(seed: 5)
        for current in WeatherScene.allCases {
            for _ in 0..<40 {
                let hourly = WeatherForecaster.next(
                    rhythm: .everyHour, current: current, month: 6, hour: 12, southern: false, using: &generator
                )
                #expect(hourly != nil && hourly != current)
            }
        }
        for _ in 0..<60 {
            let wintry = WeatherForecaster.next(
                rhythm: .seasons, current: .gentleSnowfall, month: 1, hour: 12, southern: false, using: &generator
            )
            #expect(wintry == .blizzard || wintry == .hailstorm || wintry == .wintryShower)
        }
    }

    @Test func aChangeEveryHourGetsRoundToEveryScene() {
        var generator = SeededGenerator(seed: 99)
        var seen: Set<WeatherScene> = []
        var current: WeatherScene?
        for _ in 0..<300 {
            current = WeatherForecaster.next(
                rhythm: .everyQuarterHour, current: current, month: 3, hour: 10, southern: false, using: &generator
            )
            if let current { seen.insert(current) }
        }
        #expect(seen.count == WeatherScene.allCases.count)
    }

    @Test func theLikelierSceneIsChosenMoreOften() {
        var generator = SeededGenerator(seed: 3)
        var counts: [WeatherScene: Int] = [:]
        for _ in 0..<800 {
            if let scene = WeatherForecaster.next(
                rhythm: .seasons, current: nil, month: 1, hour: 12, southern: false, using: &generator
            ) {
                counts[scene, default: 0] += 1
            }
        }
        // Winter days: gentle snow five times in eight, a blizzard two, hail one.
        #expect((counts[.gentleSnowfall] ?? 0) > (counts[.blizzard] ?? 0))
        #expect((counts[.blizzard] ?? 0) > (counts[.hailstorm] ?? 0))
        #expect((counts[.hailstorm] ?? 0) > 40)
    }
}

@Suite("Squalls")
struct SquallTests {
    @Test func aWindWithoutSquallsBlowsAsItAlwaysDid() {
        let plain = Wind(base: 40)
        for time in stride(from: CGFloat(0), through: 200, by: 7.3) {
            #expect(plain.squallSpeed(at: time) == 0)
            #expect(plain.squallTravel(at: time) == 0)
            #expect(plain.squallStrength(at: time) == 0)
            #expect(plain.steppedSquallSpeed(at: time) == 0)
            #expect(isClose(plain.speed(at: time), 40 + 10 * sin(0.13 * time) + 5 * sin(0.31 * time + 1.7)))
        }
    }

    @Test func aSquallSwellsPeaksAndDiesAway() {
        let wind = Wind(base: 30, gustiness: 0, squall: 200)
        // The first comes nineteen seconds in and lasts eight.
        #expect(wind.squallSpeed(at: 10) == 0)
        #expect(wind.squallSpeed(at: 18.9) == 0)
        #expect(wind.squallSpeed(at: 21) > 0)
        #expect(wind.squallSpeed(at: 21) < wind.squallSpeed(at: 22))
        #expect(isClose(wind.squallSpeed(at: 23), 200))
        #expect(isClose(wind.squallStrength(at: 23), 1))
        #expect(wind.squallSpeed(at: 25) < wind.squallSpeed(at: 24))
        #expect(wind.squallSpeed(at: 27.5) == 0)
        #expect(wind.squallSpeed(at: 40) == 0)
        // And then again, forty-seven seconds after the first.
        #expect(isClose(wind.squallSpeed(at: 70), 200))
        // At its height the whole wind is the steady wind and the squall together.
        #expect(isClose(wind.speed(at: 23), 230))
    }

    @Test func squallsBlowTheWayTheWindDoes() {
        let leftward = Wind(base: -30, gustiness: 0, squall: 200)
        #expect(isClose(leftward.squallSpeed(at: 23), -200))
        // The second line of squalls goes the same way.
        #expect(leftward.squallSpeed(at: 57.5) < 0)
        let rightward = Wind(base: 30, gustiness: 0, squall: 200)
        #expect(rightward.squallSpeed(at: 57.5) > 0)
    }

    @Test func inACalmTheyComeFromEitherSide() {
        let calm = Wind(base: 0, gustiness: 0, squall: 200)
        #expect(calm.squallSpeed(at: 23) > 0)
        // The second line, which starts at fifty-two seconds, blows the other way.
        #expect(calm.squallSpeed(at: 57.5) < 0)
    }

    @Test func howFarASquallCarriesThingsIsItsSpeedAddedUp() {
        for wind in [Wind(base: 20, gustiness: 0, squall: 180), Wind(base: 0, gustiness: 0, squall: 90), Wind(base: -15, gustiness: 0, squall: 240)] {
            var travelled: CGFloat = 0
            let step: CGFloat = 0.005
            var time: CGFloat = 0
            for checkpoint in [CGFloat(15), 22, 27, 40, 55, 60, 70, 130, 200] {
                while time < checkpoint - step / 2 {
                    travelled += wind.squallSpeed(at: time + step / 2) * step
                    time += step
                }
                #expect(isClose(wind.squallTravel(at: checkpoint), travelled, tolerance: 0.5), "at \(checkpoint)")
            }
        }
    }

    @Test func theWholeTravelIsTheWholeSpeedAddedUp() {
        let wind = Wind(base: 35, gustiness: 1, squall: 160)
        var travelled = wind.travel(at: 0)
        let step: CGFloat = 0.005
        var time: CGFloat = 0
        while time < 80 - step / 2 {
            travelled += wind.speed(at: time + step / 2) * step
            time += step
        }
        #expect(isClose(wind.travel(at: 80), travelled, tolerance: 0.5))
    }

    @Test func aSteppedSquallKeepsToAFewEvenStrengths() {
        let wind = Wind(base: 10, gustiness: 0, squall: 120)
        var seen: Set<Int> = []
        for time in stride(from: CGFloat(18), through: 28, by: 0.05) {
            let stepped = wind.steppedSquallSpeed(at: time, steps: 4)
            let steps = stepped / 30
            #expect(isClose(steps, steps.rounded()))
            #expect(abs(stepped - wind.squallSpeed(at: time)) <= 15.001)
            seen.insert(Int(steps.rounded()))
        }
        // Nothing, a quarter, a half, three quarters, and all of it.
        #expect(seen == [0, 1, 2, 3, 4])
    }
}

@Suite("Snow blown off and melted")
struct BlownSnowTests {
    private let flat = SnowPile.Configuration(columnWidth: 4, maxHeight: 28, unevenness: 0, edgeHeight: .infinity)
    private let size = CGSize(width: 800, height: 600)
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 800, exposed: [0...800])
    private let ledgeOwner = Surface.Owner.window(1)
    private let ledge = Surface(owner: .window(1), y: 300, originX: 200, width: 400, exposed: [210...590])

    /// A pile with snow `depth` deep on every column.
    private func pile(depth: CGFloat, width: CGFloat = 200) -> SnowPile {
        var pile = SnowPile(width: width, configuration: flat)
        for column in 0..<pile.columnCount {
            _ = pile.deposit(area: depth * 4, atLocalX: (CGFloat(column) + 0.5) * 4, within: column..<(column + 1))
        }
        return pile
    }

    @Test func theSnowAboveADepthIsMeasured() {
        let deep = pile(depth: 20)
        #expect(isClose(deep.area(above: 12, in: [0..<deep.columnCount]), 8 * 200))
        #expect(isClose(deep.area(above: 12, in: [0..<10]), 8 * 40))
        #expect(deep.area(above: 20, in: [0..<deep.columnCount]) == 0)
        #expect(deep.area(above: 25, in: [0..<deep.columnCount]) == 0)
    }

    @Test func skimmingTakesAShareOfTheTopAndLeavesTheRest() {
        var deep = pile(depth: 20)
        let before = deep.totalArea
        let wisps = deep.skim(above: 12, share: 0.5, clumpArea: 22)

        // Half of the eight points standing above the sheltered depth.
        #expect(deep.heights.allSatisfy { isClose($0, 16) })
        let carried = wisps.reduce(0) { $0 + $1.area }
        #expect(isClose(carried, 4 * 200, tolerance: 0.01))
        #expect(isClose(deep.totalArea + carried, before, tolerance: 0.01))
        #expect(wisps.count > 10)
        #expect(wisps.allSatisfy { $0.localX >= 0 && $0.localX <= 200 && $0.height >= 15.9 })
    }

    @Test func snowBelowTheShelteredDepthIsNotSkimmed() {
        var shallow = pile(depth: 10)
        #expect(shallow.skim(above: 12, share: 1, clumpArea: 22).isEmpty)
        #expect(shallow.heights.allSatisfy { isClose($0, 10) })
        // And a share of nothing takes nothing.
        var deep = pile(depth: 20)
        #expect(deep.skim(above: 12, share: 0, clumpArea: 22).isEmpty)
        #expect(deep.heights.allSatisfy { isClose($0, 20) })
    }

    @Test func skimmingCanBeKeptToPartOfThePile() {
        var deep = pile(depth: 20)
        _ = deep.skim(above: 12, share: 1, in: [0..<10], clumpArea: 22)
        #expect(deep.heights[..<10].allSatisfy { isClose($0, 12) })
        #expect(deep.heights[10...].allSatisfy { isClose($0, 20) })
    }

    @Test func aThawLowersTheSnowEverywhereByTheSameDepth() {
        var deep = pile(depth: 20)
        let gone = deep.melt(by: 6)
        #expect(isClose(gone, 6 * 200))
        #expect(deep.heights.allSatisfy { isClose($0, 14) })
        // It cannot take more than there is.
        #expect(isClose(deep.melt(by: 100), 14 * 200))
        #expect(deep.totalArea == 0)
        #expect(deep.melt(by: 5) == 0)
        #expect(deep.melt(by: 0) == 0)
    }

    // MARK: In the simulation

    /// Deep snow lying on the ledge, under a clear sky.
    private func simulationWithDeepSnow(squall: CGFloat, depth: CGFloat = 26) -> SnowSimulation {
        var configuration = SnowSimulation.Configuration()
        configuration.flakeDensity = 0
        // These are about wind and thaw. Snow this deep would otherwise slide off by itself.
        configuration.avalanches = false
        var simulation = SnowSimulation(size: size, configuration: configuration, seed: 42)
        simulation.setSurfaces([ledge, ground])
        simulation.layDown(depth: depth)
        simulation.setWind(0, squall: squall)
        return simulation
    }

    private func run(_ simulation: inout SnowSimulation, seconds: Double) {
        for _ in 0..<Int(seconds * 60) { simulation.step(deltaTime: 1.0 / 60.0) }
    }

    private func snowOnLedge(_ simulation: SnowSimulation) -> CGFloat {
        simulation.piles[ledgeOwner]?.pile.totalArea ?? 0
    }

    @Test func aSquallBlowsLooseSnowOffAWindowTop() {
        var simulation = simulationWithDeepSnow(squall: 200)
        run(&simulation, seconds: 17)
        let before = snowOnLedge(simulation)
        #expect(before > 5000)
        #expect(simulation.squallNow == 0)

        // Through the first squall, which starts two seconds from now and lasts eight.
        run(&simulation, seconds: 6)
        #expect(simulation.squallNow > 100)
        run(&simulation, seconds: 6)
        let after = snowOnLedge(simulation)
        #expect(after < before - 300)
        // It trims the crest. What lies below the sheltered depth stays.
        let sheltered = 28 * 0.6 * 0.95
        let heights = try! #require(simulation.piles[ledgeOwner]).pile.heights
        let middle = heights[20..<(heights.count - 20)]
        #expect(middle.reduce(0, +) / CGFloat(middle.count) > sheltered)

        // What blew off went downwind and clear of the window, and comes down on the ground.
        run(&simulation, seconds: 12)
        #expect((simulation.piles[.ground]?.pile.totalArea ?? 0) > 100)
    }

    @Test func withoutSquallsTheSnowLiesWhereItIs() {
        var simulation = simulationWithDeepSnow(squall: 0)
        run(&simulation, seconds: 17)
        let before = snowOnLedge(simulation)
        run(&simulation, seconds: 14)
        #expect(isClose(snowOnLedge(simulation), before, tolerance: 1))
    }

    @Test func aSquallLeavesShallowSnowAlone() {
        var simulation = simulationWithDeepSnow(squall: 200, depth: 9)
        run(&simulation, seconds: 17)
        let before = snowOnLedge(simulation)
        #expect(before > 1000)
        run(&simulation, seconds: 14)
        #expect(isClose(snowOnLedge(simulation), before, tolerance: 1))
    }

    @Test func theWindCanBeMadeGustyAndCalmAgainWhileItSnows() {
        var simulation = simulationWithDeepSnow(squall: 0)
        #expect(simulation.squallNow == 0)
        simulation.setWind(0, squall: 150)
        run(&simulation, seconds: 23)
        #expect(simulation.squallNow > 140)
        simulation.setWind(0, squall: 0)
        #expect(simulation.squallNow == 0)
        // Changing only the steady wind keeps whatever squalls there were.
        simulation.setWind(0, squall: 150)
        simulation.setWind(40)
        #expect(simulation.configuration.squall == 150)
    }

    @Test func clearingTheSnowMeltsEverythingThatHasSettled() {
        var simulation = simulationWithDeepSnow(squall: 0)
        // Some on the ground as well.
        _ = simulation
        run(&simulation, seconds: 1)
        #expect(simulation.totalPileArea > 5000)
        #expect(!simulation.isThawing)

        simulation.thawSettled(over: 1.6)
        #expect(simulation.isThawing)
        run(&simulation, seconds: 0.8)
        let halfway = simulation.totalPileArea
        #expect(halfway > 0)
        #expect(halfway < 5000)
        run(&simulation, seconds: 1)
        #expect(simulation.totalPileArea == 0)
        #expect(!simulation.isThawing)
    }

    @Test func afterAThawTheSnowSettlesAgain() {
        var configuration = SnowSimulation.Configuration()
        configuration.flakeDensity *= 3
        var simulation = SnowSimulation(size: size, configuration: configuration, seed: 8)
        simulation.setSurfaces([ledge, ground])
        run(&simulation, seconds: 40)
        #expect(simulation.totalPileArea > 50)

        simulation.thawSettled(over: 1)
        run(&simulation, seconds: 1.2)
        let justAfter = simulation.totalPileArea
        run(&simulation, seconds: 40)
        #expect(simulation.totalPileArea > justAfter + 50)
    }
}

@Suite("Leaves in a squall")
struct BlownLeavesTests {
    private let size = CGSize(width: 800, height: 600)
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 800, exposed: [0...800])
    private let ledgeOwner = Surface.Owner.window(1)
    private let ledge = Surface(owner: .window(1), y: 300, originX: 200, width: 400, exposed: [210...590])

    private func run(_ simulation: inout DriftSimulation, seconds: Double) {
        for _ in 0..<Int(seconds * 30) { simulation.step(deltaTime: 1.0 / 30.0) }
    }

    private func lying(on owner: Surface.Owner, in simulation: DriftSimulation) -> Int {
        simulation.items.filter {
            guard $0.isAlive, case let .resting(itemOwner, _) = $0.state else { return false }
            return itemOwner == owner
        }.count
    }

    @Test func aSquallLiftsLeavesOffAWindowTop() {
        var lifted = 0
        var kept = 0
        for seed: UInt64 in [11, 12, 13, 14] {
            var style = DriftStyle.leaves
            // Leaves that lie a long time, so that only the wind takes them away.
            style.restDuration = 400...500
            var calm = DriftSimulation(size: size, style: style, seed: seed)
            calm.setSurfaces([ledge, ground])
            // Up to just before the squall that comes at 113 seconds.
            run(&calm, seconds: 111)
            var windy = calm
            windy.setWind(0, squall: 220)
            let before = lying(on: ledgeOwner, in: calm)
            #expect(before > 3)

            run(&calm, seconds: 10)
            run(&windy, seconds: 10)
            kept += lying(on: ledgeOwner, in: calm) - before
            lifted += before - lying(on: ledgeOwner, in: windy)
        }
        // In the calm the leaves stay, and more land. In the squall most of them go.
        #expect(kept >= 0)
        #expect(lifted > 8)
    }

    @Test func leavesOnTheGroundAreInTheLeeOfIt() {
        var style = DriftStyle.leaves
        style.restDuration = 400...500
        var simulation = DriftSimulation(size: size, style: style, seed: 21)
        simulation.setSurfaces([ground])
        run(&simulation, seconds: 111)
        simulation.setWind(0, squall: 220)
        let before = lying(on: .ground, in: simulation)
        #expect(before > 5)
        run(&simulation, seconds: 10)
        #expect(lying(on: .ground, in: simulation) >= before)
    }
}

@Suite("Hail")
struct HailTests {
    private let size = CGSize(width: 800, height: 600)
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 800, exposed: [0...800])
    private let ledge = Surface(owner: .window(1), y: 300, originX: 200, width: 400, exposed: [210...590])

    private func flight(
        fromX x: CGFloat, slant: CGFloat = 0, speed: CGFloat = 800, spring: CGFloat = 0.4, skid: CGFloat = 0,
        surfaces: [Surface], landsOnWindows: Bool = true
    ) -> (legs: [Hailstone.Leg], comesToRest: Bool) {
        HailField.flight(
            from: CGPoint(x: x, y: 620), slant: slant, speed: speed, spring: spring, skid: skid,
            surfaces: surfaces, size: size, landsOnWindows: landsOnWindows
        )
    }

    @Test func aStoneFallsStraightToTheFirstThingInItsWay() {
        let onLedge = flight(fromX: 400, surfaces: [ledge, ground])
        #expect(onLedge.legs[0].kind == .descent)
        #expect(onLedge.legs[0].end == CGPoint(x: 400, y: 300))
        #expect(isClose(onLedge.legs[0].duration, 320.0 / 800))

        let pastIt = flight(fromX: 100, surfaces: [ledge, ground])
        #expect(pastIt.legs[0].end == CGPoint(x: 100, y: 0))
    }

    @Test func itBouncesLowerEachTimeAndComesToRest() {
        let stone = flight(fromX: 400, surfaces: [ledge, ground])
        #expect(stone.comesToRest)
        let rises = stone.legs.filter { $0.kind == .rise }
        let drops = stone.legs.filter { $0.kind == .drop }
        #expect(rises.count >= 2)
        #expect(rises.count == drops.count)
        #expect(rises.count <= HailField.Configuration().maxBounces)

        // The first bounce: up at four tenths of 800, which under this gravity is about 19.7 points.
        #expect(isClose(rises[0].end.y, 300 + 320 * 320 / (2 * 2600), tolerance: 0.01))
        #expect(isClose(rises[0].duration, 320.0 / 2600))
        let heights = rises.map { $0.end.y - 300 }
        for (higher, lower) in zip(heights, heights.dropFirst()) {
            #expect(lower < higher * 0.5)
        }
        // Each bounce comes back down on the ledge, and the stone ends up lying there.
        #expect(drops.allSatisfy { $0.end.y == 300 })
        #expect(stone.legs.last?.end.y == 300)
    }

    @Test func aBounceIsUpThenDownAndTakesAsLongEachWay() {
        let stone = flight(fromX: 400, surfaces: [ledge, ground])
        for index in stone.legs.indices where stone.legs[index].kind == .rise {
            let rise = stone.legs[index]
            let drop = stone.legs[index + 1]
            #expect(drop.kind == .drop)
            // Back to the height it left, so the way down takes as long as the way up.
            #expect(isClose(rise.duration, drop.duration, tolerance: 0.0001))
        }
    }

    @Test func aStoneThatIsTooSlowToBounceJustLies() {
        let stone = flight(fromX: 400, speed: 200, spring: 0.3, surfaces: [ledge, ground])
        #expect(stone.legs.count == 1)
        #expect(stone.comesToRest)
    }

    @Test func aBounceCanCarryItOverTheEndOfAWindow() {
        // It lands near the right-hand end and is knocked further right.
        let stone = flight(fromX: 580, skid: 150, surfaces: [ledge, ground])
        #expect(stone.legs[0].end == CGPoint(x: 580, y: 300))
        let firstDrop = try! #require(stone.legs.first { $0.kind == .drop })
        #expect(firstDrop.end.x > 590)
        #expect(firstDrop.end.y == 0)
        // Falling all that way takes longer than the rise did.
        let firstRise = try! #require(stone.legs.first { $0.kind == .rise })
        #expect(firstDrop.duration > firstRise.duration * 2)
        #expect(stone.comesToRest)
        #expect(stone.legs.last?.end.y == 0)
    }

    @Test func aStoneInFrontOfTheWindowsPassesThem() {
        let stone = flight(fromX: 400, surfaces: [ledge, ground], landsOnWindows: false)
        #expect(stone.legs[0].end == CGPoint(x: 400, y: 0))
        #expect(stone.legs.allSatisfy { $0.end.y < 300 })
        #expect(stone.comesToRest)
    }

    @Test func withNothingUnderItItLeavesTheScreen() {
        let stone = flight(fromX: 400, surfaces: [])
        #expect(stone.legs.count == 1)
        #expect(!stone.comesToRest)
        #expect(stone.legs[0].end.y < 0)
    }

    @Test func aBounceOffTheScreenIsNotARest() {
        // A ledge with nothing below it: knocked off the end, the stone falls out of sight.
        let stone = flight(fromX: 580, skid: 150, surfaces: [ledge])
        #expect(!stone.comesToRest)
        #expect(stone.legs.last?.kind == .drop)
        #expect((stone.legs.last?.end.y ?? 0) < 0)
    }

    @Test func slantingHailLandsDownwindAndIsCarriedOnAsItBounces() {
        let stone = flight(fromX: 300, slant: 200, surfaces: [ledge, ground])
        // A quarter of a point sideways for each point fallen.
        #expect(isClose(stone.legs[0].end.x, 300 + 320 * 0.25))
        let firstRise = try! #require(stone.legs.first { $0.kind == .rise })
        #expect(firstRise.end.x > stone.legs[0].end.x)
    }

    @Test func aDropComesDownOnTheHighestThingUnderIt() {
        let lower = Surface(owner: .window(2), y: 150, originX: 0, width: 800, exposed: [0...800])
        let onLedge = HailField.drop(
            from: CGPoint(x: 400, y: 320), drift: 0, gravity: 2600, surfaces: [lower, ledge, ground], landsOnWindows: true
        )
        #expect(onLedge.lands)
        #expect(onLedge.point == CGPoint(x: 400, y: 300))
        #expect(isClose(onLedge.duration, (2 * 20.0 / 2600).squareRoot()))

        // In front of the windows there is only the ground.
        let past = HailField.drop(
            from: CGPoint(x: 400, y: 320), drift: 0, gravity: 2600, surfaces: [lower, ledge, ground], landsOnWindows: false
        )
        #expect(past.point.y == 0)

        // Moving sideways, it is where it comes down that counts, not where it started.
        let carried = HailField.drop(
            from: CGPoint(x: 585, y: 320), drift: 200, gravity: 2600, surfaces: [ledge, ground], landsOnWindows: true
        )
        #expect(carried.point.y == 0)
        #expect(carried.point.x > 590)
    }

    @Test func theFieldKeepsAsManyStonesAsItsSizeAndIntensityAskFor() {
        var field = HailField(size: size, seed: 4)
        let usual = field.targetCount
        #expect(usual > 20)
        #expect(field.stones.count == usual)
        field.intensity = 2
        #expect(field.stones.count == field.targetCount)
        #expect(field.targetCount > usual)
        field.stoneLimit = 30
        #expect(field.stones.count == 30)
        field.intensity = 0.25
        #expect(field.stones.count <= 30)
    }

    @Test func everyStoneHasAFlightThatMakesSense() {
        var field = HailField(size: size, seed: 9)
        field.setSurfaces([ledge, ground])
        #expect(field.stones.contains { $0.landsOnWindows })
        #expect(field.stones.contains { !$0.landsOnWindows })
        for stone in field.stones {
            #expect(stone.legs.first?.kind == .descent)
            #expect(stone.legs.allSatisfy { $0.duration > 0 })
            #expect(stone.flightDuration > 0.3)
            #expect(stone.lifetime >= stone.flightDuration)
            #expect(stone.bounces <= field.configuration.maxBounces)
            if stone.comesToRest {
                #expect(stone.hitsSomething)
                #expect(stone.lifetime > stone.flightDuration)
                let end = stone.legs.last?.end.y ?? -1
                #expect(end == 0 || end == 300)
            }
            if !stone.landsOnWindows {
                #expect(stone.legs.allSatisfy { $0.kind == .descent || $0.end.y < 300 })
            }
        }
    }

    @Test func onlyTheStonesWhoseWayIsChangedAreSentAgain() {
        var field = HailField(size: size, seed: 9)
        field.setSurfaces([ground])
        let before = field.stones
        field.setSurfaces([ledge, ground])
        var changed = 0
        for (old, new) in zip(before, field.stones) {
            let landsOnLedge = new.legs.first?.end.y == 300
            if landsOnLedge {
                #expect(new.revision == old.revision + 1)
                changed += 1
            } else if new.legs == old.legs {
                #expect(new.revision == old.revision)
            }
        }
        #expect(changed > 0)
        #expect(changed < before.count)
    }

    @Test func aStoneThatHasHadItsDayIsReplacedByAnother() {
        var field = HailField(size: size, seed: 9)
        field.setSurfaces([ledge, ground])
        let old = field.stones[3]
        field.recast(3)
        #expect(field.stones[3].revision == old.revision + 1)
        #expect(field.stones[3].lane != old.lane)
        #expect(field.stones[3].legs.first?.kind == .descent)
        // One that is not there is left alone.
        field.recast(100_000)
    }
}
