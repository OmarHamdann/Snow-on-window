import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

@Suite("Clouds: how much there is, and when each one comes and goes")
struct CloudTests {
    @Test func eachKindOfWeatherHasTheCloudThatSuitsIt() {
        // Weather that falls out of cloud has cloud; weather that wants a sky to be seen has none.
        for kind in [EffectKind.rain, .sleet, .hail, .snow, .cloudy, .leaves] {
            #expect(Clouds.cover(for: kind, intensity: 1).amount > 0, "\(kind)")
        }
        for kind in [EffectKind.sakura, .fireflies, .meteors, .fog, .aurora, .clear, .sandstorm] {
            #expect(Clouds.cover(for: kind, intensity: 1) == .none, "\(kind)")
        }
        // Every kind there is has been thought about.
        #expect(EffectKind.allCases.count == 13)

        // Storm cloud is darker than rain cloud, which is darker than snow cloud.
        let hail = Clouds.cover(for: .hail, intensity: 1)
        let rain = Clouds.cover(for: .rain, intensity: 1)
        let snow = Clouds.cover(for: .snow, intensity: 1)
        let fair = Clouds.cover(for: .cloudy, intensity: 0.4)
        #expect(hail.darkness > rain.darkness)
        #expect(rain.darkness > snow.darkness)
        #expect(snow.darkness >= fair.darkness)
        // A few fair-weather clouds leave most of the sky open.
        #expect(fair.amount < 0.5)
    }

    @Test func moreOfTheWeatherMeansMoreAndDarkerCloud() {
        for kind in [EffectKind.rain, .sleet, .hail, .snow, .cloudy] {
            var last = CloudCover.none
            for intensity in stride(from: Settings.intensityRange.lowerBound, through: Settings.intensityRange.upperBound, by: 0.25) {
                let cover = Clouds.cover(for: kind, intensity: intensity)
                #expect(cover.amount >= last.amount, "\(kind) at \(intensity)")
                #expect(cover.darkness >= last.darkness, "\(kind) at \(intensity)")
                #expect((0...1).contains(cover.amount) && (0...1).contains(cover.darkness))
                last = cover
            }
        }
        // A setting outside what the slider allows is taken as the nearest it does allow.
        #expect(Clouds.cover(for: .rain, intensity: 50) == Clouds.cover(for: .rain, intensity: Settings.intensityRange.upperBound))
        #expect(Clouds.cover(for: .rain, intensity: -3) == Clouds.cover(for: .rain, intensity: Settings.intensityRange.lowerBound))
        // The Clouds kind goes from a few clouds to a sky closed over.
        #expect(Clouds.cover(for: .cloudy, intensity: Settings.intensityRange.lowerBound).amount < 0.45)
        #expect(Clouds.cover(for: .cloudy, intensity: Settings.intensityRange.upperBound).amount > 0.95)
    }

    @Test func theStockIsTheSameEveryTimeAndSpreadOverTheSky() {
        let stock = Clouds.stock(count: 12, seed: 99)
        #expect(stock == Clouds.stock(count: 12, seed: 99))
        #expect(stock != Clouds.stock(count: 12, seed: 100))
        #expect(stock.count == 12)
        #expect(Clouds.stock(count: 0, seed: 1).isEmpty)

        // One rank to each step of the way from a clear sky to a full one, so that the sky
        // fills evenly as the amount goes up.
        let ranks = stock.map(\.rank).sorted()
        for (index, rank) in ranks.enumerated() {
            #expect(abs(rank - (CGFloat(index) + 0.5) / 12) < 0.0001)
        }
        // Heights and places along the way are spread out too: one in each twelfth.
        for values in [stock.map(\.level), stock.map(\.start)] {
            let slots = Set(values.map { Int(($0 * 12).rounded(.down)) })
            #expect(slots.count == 12)
            #expect(values.allSatisfy { (0...1).contains($0) })
        }
        for cloud in stock {
            #expect((0..<Clouds.shapeCount).contains(cloud.shape))
            #expect(cloud.height > 0.05 && cloud.height < 0.2)
            #expect(cloud.stretch > 2 && cloud.stretch < 4)
            #expect(cloud.pace > 0.5 && cloud.pace < 1.5)
        }
        // Low clouds are nearer, and pass faster than high ones.
        let low = stock.filter { $0.level < 0.25 }.map(\.pace).reduce(0, +) / CGFloat(stock.filter { $0.level < 0.25 }.count)
        let high = stock.filter { $0.level > 0.75 }.map(\.pace).reduce(0, +) / CGFloat(stock.filter { $0.level > 0.75 }.count)
        #expect(low > high)
    }

    @Test func aWiderScreenKeepsMoreClouds() {
        #expect(Clouds.stockCount(screenWidth: 1470) > Clouds.stockCount(screenWidth: 900))
        #expect(Clouds.stockCount(screenWidth: 200) == 6)
        #expect(Clouds.stockCount(screenWidth: 9000) == 16)
    }

    @Test func theNumberOfCloudsOutFollowsTheAmount() {
        let stock = Clouds.stock(count: 10, seed: 4)
        func out(_ amount: CGFloat) -> Int { stock.filter { Clouds.isOut(rank: $0.rank, amount: amount) }.count }
        #expect(out(0) == 0)
        #expect(out(0.3) == 3)
        #expect(out(0.6) == 6)
        #expect(out(1) == 10)
    }

    @Test func theSkyFillsInOrderOfRankAndClearsLastComeFirstGone() throws {
        // Filling from clear to three quarters: low ranks first.
        let early = try #require(Clouds.moment(ofRank: 0.1, from: 0, to: 0.75))
        let late = try #require(Clouds.moment(ofRank: 0.7, from: 0, to: 0.75))
        #expect(early < late)
        #expect(early >= 0)
        #expect(late <= Clouds.changeTime(from: 0, to: 0.75))
        // A cloud the change does not reach stays as it is.
        #expect(Clouds.moment(ofRank: 0.9, from: 0, to: 0.75) == nil)
        #expect(Clouds.moment(ofRank: 0.2, from: 0.5, to: 0.75) == nil)
        #expect(Clouds.moment(ofRank: 0.2, from: 0.5, to: 0.5) == nil)

        // Clearing: the last to have come goes first.
        let firstToGo = try #require(Clouds.moment(ofRank: 0.7, from: 0.75, to: 0))
        let lastToGo = try #require(Clouds.moment(ofRank: 0.1, from: 0.75, to: 0))
        #expect(firstToGo < lastToGo)
        #expect(lastToGo <= Clouds.changeTime(from: 0.75, to: 0))
    }

    @Test func cloudGathersFasterThanItBreaksUp() {
        #expect(Clouds.changeTime(from: 0, to: 1) == Clouds.gatherTime)
        #expect(Clouds.changeTime(from: 1, to: 0) == Clouds.clearingTime)
        #expect(Clouds.gatherTime < Clouds.clearingTime)
        #expect(Clouds.changeTime(from: 0.4, to: 0.4) == 0)
        #expect(abs(Clouds.changeTime(from: 0.25, to: 0.75) - Clouds.gatherTime / 2) < 0.0001)
    }

    @Test func theyKeepToTheTopOfTheScreen() {
        // The lowest cloud's lowest edge is still in the upper third of the screen.
        for cloud in Clouds.stock(count: 16, seed: 21) {
            let middle = Clouds.height(of: cloud, screenHeight: 1000)
            #expect(middle - cloud.height * 1000 / 2 > 660)
            #expect(middle < 1000)
        }
        #expect(Clouds.band.lowerBound > 0.7)
        #expect(Clouds.band.upperBound < 1)
    }

    @Test func theWindCarriesThemAndStillAirDoesNotStopThem() {
        #expect(Clouds.drift(wind: 0) > 0)
        #expect(Clouds.drift(wind: 1) > Clouds.drift(wind: 0.3))
        #expect(Clouds.drift(wind: 0.3) > Clouds.drift(wind: 0))
        #expect(Clouds.drift(wind: -0.5) == -Clouds.drift(wind: 0.5))
        // Past the end of the slider it blows no harder.
        #expect(Clouds.drift(wind: 4) == Clouds.drift(wind: 1))
    }

    @Test func aCloudCrossesFromOutOfSightToOutOfSight() {
        let width: CGFloat = 300
        let screen: CGFloat = 1400
        // Going right it starts wholly off the left and ends wholly off the right.
        #expect(Clouds.position(progress: 0, width: width, screenWidth: screen, rightward: true) == -150)
        #expect(Clouds.position(progress: 1, width: width, screenWidth: screen, rightward: true) == 1550)
        #expect(Clouds.position(progress: 0, width: width, screenWidth: screen, rightward: false) == 1550)
        #expect(Clouds.position(progress: 1, width: width, screenWidth: screen, rightward: false) == -150)

        // Where it is and how far along it is say the same thing, either way round.
        for rightward in [true, false] {
            for share in stride(from: CGFloat(0), through: 1, by: 0.125) {
                let x = Clouds.position(progress: share, width: width, screenWidth: screen, rightward: rightward)
                #expect(abs(Clouds.progress(at: x, width: width, screenWidth: screen, rightward: rightward) - share) < 0.0001)
            }
        }
        // When the wind swings round, a cloud turns back from where it is: the same place is
        // the rest of the way along, seen the other way.
        let x = Clouds.position(progress: 0.3, width: width, screenWidth: screen, rightward: true)
        #expect(abs(Clouds.progress(at: x, width: width, screenWidth: screen, rightward: false) - 0.7) < 0.0001)

        // A harder wind takes it across sooner.
        let slow = Clouds.crossing(width: width, screenWidth: screen, speed: Clouds.drift(wind: 0))
        let fast = Clouds.crossing(width: width, screenWidth: screen, speed: Clouds.drift(wind: 1))
        #expect(fast < slow)
        #expect(abs(slow - 1700 / Clouds.drift(wind: 0)) < 0.0001)
        // The way it goes makes no difference to how long it takes.
        #expect(Clouds.crossing(width: width, screenWidth: screen, speed: -20) == Clouds.crossing(width: width, screenWidth: screen, speed: 20))
    }

    @Test func atNightTheyAreDarkShapesAndFainter() {
        let fair = CloudCover(amount: 0.4, darkness: 0.15)
        let day = CloudLook(cover: fair, isNight: false)
        let night = CloudLook(cover: fair, isNight: true)
        #expect(abs(day.shade - 0.15) < 0.0001)
        #expect(night.shade >= 0.8)
        #expect(night.opacity < day.opacity)
        // No cloud, nothing shown.
        #expect(CloudLook(cover: .none, isNight: false).opacity == 0)
        #expect(CloudLook(cover: .none, isNight: true).opacity == 0)
        // Storm cloud at night is no lighter than by day.
        let storm = CloudCover(amount: 0.9, darkness: 0.95)
        #expect(CloudLook(cover: storm, isNight: true).shade >= CloudLook(cover: storm, isNight: false).shade)
    }

    @Test func theLidClosesOnlyOverASkyMostlyCloud() {
        #expect(CloudLook(cover: CloudCover(amount: 0.4, darkness: 0.2), isNight: false).lid == 0)
        #expect(CloudLook(cover: CloudCover(amount: 0.55, darkness: 0.2), isNight: false).lid == 0)
        let most = CloudLook(cover: CloudCover(amount: 0.8, darkness: 0.2), isNight: false).lid
        #expect(most > 0 && most < 1)
        #expect(abs(CloudLook(cover: CloudCover(amount: 1, darkness: 0.2), isNight: false).lid - 1) < 0.0001)
    }

    @Test func aCoverIsKeptWithinBounds() {
        let cover = CloudCover(amount: 3, darkness: -2)
        #expect(cover.amount == 1)
        #expect(cover.darkness == 0)
    }
}
