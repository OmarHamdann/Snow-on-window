import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private func stillSimulation(seed: UInt64 = 5) -> SnowSimulation {
    var configuration = SnowSimulation.Configuration()
    configuration.intensity = 0
    configuration.icicles = false
    return SnowSimulation(size: CGSize(width: 1000, height: 600), configuration: configuration, seed: seed)
}

private let ledge = Surface(owner: .window(7), y: 300, originX: 200, width: 600, exposed: [200...800])
private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 1000, exposed: [0...1000])

@Suite("The snow remembers: what is written down")
struct SnowMemoryTests {
    @Test func edgesAreWrittenDownByWhatTheyBelongTo() {
        #expect(KeptPile.name(of: .dock) == "dock")
        #expect(KeptPile.name(of: .ground) == "ground")
        #expect(KeptPile.name(of: .window(1234)) == "window 1234")
    }

    @Test func onlyWhatFallsAndLiesIsKept() {
        #expect(SnowMemory.keeps(.snow))
        #expect(SnowMemory.keeps(.sleet))
        #expect(SnowMemory.keeps(.sandstorm))
        #expect(!SnowMemory.keeps(.rain))
        #expect(!SnowMemory.keeps(.clear))
        #expect(!SnowMemory.keeps(.leaves))
    }

    @Test func itIsPutBackOnlyIntoTheSameWeatherAndNotTooLate() {
        let then = Date(timeIntervalSince1970: 1_800_000_000)
        let memory = SnowMemory(savedAt: then, kind: .snow, screens: [])
        #expect(memory.isFresh(at: then.addingTimeInterval(60), in: .snow))
        #expect(memory.isFresh(at: then.addingTimeInterval(2 * 86400), in: .snow))
        #expect(!memory.isFresh(at: then.addingTimeInterval(4 * 86400), in: .snow))
        #expect(!memory.isFresh(at: then.addingTimeInterval(60), in: .sleet))
        #expect(!memory.isFresh(at: then.addingTimeInterval(60), in: .rain))
        // A clock that has been put back is not believed.
        #expect(!memory.isFresh(at: then.addingTimeInterval(-3600), in: .snow))
    }

    @Test func moreFallsTheLongerNobodyLooksUpToALimit() {
        #expect(SnowMemory.fallen(in: 0, intensity: 1) == 0)
        #expect(SnowMemory.fallen(in: -50, intensity: 1) == 0)
        #expect(SnowMemory.fallen(in: 600, intensity: 0) == 0)
        let fiveMinutes = SnowMemory.fallen(in: 300, intensity: 1)
        let halfAnHour = SnowMemory.fallen(in: 1800, intensity: 1)
        #expect(fiveMinutes > 2 && fiveMinutes < 8)
        #expect(halfAnHour > 20 && halfAnHour < 40)
        // Harder snow leaves more.
        #expect(SnowMemory.fallen(in: 300, intensity: 2) > fiveMinutes * 1.9)
        // A week away is no more than a few hours' worth.
        let week = SnowMemory.fallen(in: 7 * 86400, intensity: 1)
        let limit = SnowMemory.fallen(in: SnowMemory.longestFall, intensity: 1)
        #expect(abs(week - limit) < 0.001)
    }

    @Test func itGoesToAFileAndComesBackTheSame() throws {
        let memory = SnowMemory(
            savedAt: Date(timeIntervalSince1970: 1_800_000_000), kind: .snow,
            screens: [KeptScreen(screen: "0,0,1470,956", piles: [
                KeptPile(owner: "window 7", width: 600, columnWidth: 4, heights: [0, 1.5, 12.3, 0.1]),
            ])]
        )
        let data = try JSONEncoder().encode(memory)
        let back = try JSONDecoder().decode(SnowMemory.self, from: data)
        #expect(back == memory)
        #expect(!back.isEmpty)
        #expect(SnowMemory(savedAt: Date(), kind: .snow, screens: []).isEmpty)
        let bare = SnowMemory(savedAt: Date(), kind: .snow, screens: [
            KeptScreen(screen: "a", piles: [KeptPile(owner: "dock", width: 10, columnWidth: 4, heights: [0, 0, 0])]),
        ])
        #expect(bare.isEmpty)
    }
}

@Suite("The snow remembers: putting it back")
struct SnowRestoreTests {
    @Test func whatWasLyingIsPutBackAsItLay() {
        var first = stillSimulation()
        first.setSurfaces([ledge, ground])
        first.layDown(depth: 12)
        for _ in 0..<30 { first.step(deltaTime: 1.0 / 30) }
        let kept = first.keptPiles()
        #expect(kept.count == 1)
        #expect(kept.first?.owner == "window 7")
        let before = first.piles[.window(7)]?.pile.totalArea ?? 0
        #expect(before > 5000)

        var second = stillSimulation(seed: 99)
        second.setSurfaces([ledge, ground])
        let result1 = second.restore(kept)
        #expect(result1.count == 1)
        let after = second.piles[.window(7)]?.pile.totalArea ?? 0
        // To the tenth of a point each column was written down to.
        #expect(abs(after - before) < before * 0.01)
        let was = first.piles[.window(7)]?.pile.height(atLocalX: 300) ?? 0
        let now = second.piles[.window(7)]?.pile.height(atLocalX: 300) ?? -1
        #expect(abs(was - now) < 0.11)
        // And it lies there: nothing falls off for having been put back.
        for _ in 0..<60 { second.step(deltaTime: 1.0 / 30) }
        let later = second.piles[.window(7)]?.pile.totalArea ?? 0
        #expect(later > after * 0.97)
    }

    @Test func notOnAnEdgeThatHasChangedOrGone() {
        var first = stillSimulation()
        first.setSurfaces([ledge])
        first.layDown(depth: 10)
        let kept = first.keptPiles()

        // The window is a different width now.
        var resized = stillSimulation()
        resized.setSurfaces([Surface(owner: .window(7), y: 300, originX: 200, width: 500, exposed: [200...700])])
        let result2 = resized.restore(kept)
        #expect(result2.isEmpty)
        // The window has gone, and another is somewhere else.
        var other = stillSimulation()
        other.setSurfaces([Surface(owner: .window(8), y: 340, originX: 260, width: 600, exposed: [260...860])])
        let result3 = other.restore(kept)
        #expect(result3.isEmpty)
        #expect(other.piles[.window(8)]?.pile.isEmpty ?? true)
        // It has moved, and is the same window still: the snow went with it.
        var moved = stillSimulation()
        moved.setSurfaces([Surface(owner: .window(7), y: 420, originX: 90, width: 600, exposed: [90...690])])
        let result4 = moved.restore(kept)
        #expect(result4.count == 1)
    }

    @Test func aWindowThatCameBackUnderANewNumberIsKnownByItsPlace() {
        var first = stillSimulation()
        first.setSurfaces([ledge, ground])
        first.layDown(depth: 10)
        let kept = first.keptPiles()
        let before = first.piles[.window(7)]?.pile.totalArea ?? 0

        // The Mac was restarted: the same window, in the same place, has another number now.
        var restarted = stillSimulation()
        let same = Surface(owner: .window(41), y: ledge.y, originX: ledge.originX, width: ledge.width, exposed: ledge.exposed)
        restarted.setSurfaces([same, ground])
        let back = restarted.restore(kept)
        #expect(back == ["window 7"])
        let after = restarted.piles[.window(41)]?.pile.totalArea ?? 0
        #expect(abs(after - before) < before * 0.01)

        // Two windows in that one spot: only the one gets it.
        var doubled = stillSimulation()
        let twin = Surface(owner: .window(42), y: ledge.y, originX: ledge.originX, width: ledge.width, exposed: [])
        doubled.setSurfaces([same, twin, ground])
        let once = doubled.restore(kept)
        #expect(once.count == 1)

        // While the window it lay on is still about under its own number, nobody else gets it.
        var both = stillSimulation()
        let elsewhere = Surface(owner: .window(7), y: 520, originX: 40, width: 600, exposed: [40...640])
        both.setSurfaces([elsewhere, same, ground])
        let mine = both.restore(kept)
        #expect(mine == ["window 7"])
        #expect(both.piles[.window(41)]?.pile.isEmpty ?? true)
        let moved = both.piles[.window(7)]?.pile.totalArea ?? 0
        #expect(moved > before * 0.9)

        // The Dock and the ground are never taken for a window, whatever is written down.
        var bare = stillSimulation()
        bare.setSurfaces([Surface(owner: .dock, y: ledge.y, originX: ledge.originX, width: ledge.width, exposed: ledge.exposed)])
        let none = bare.restore(kept)
        #expect(none.isEmpty)
    }

    @Test func whatFellMeanwhileComesWithIt() {
        var first = stillSimulation()
        first.setSurfaces([ledge])
        first.layDown(depth: 6)
        let kept = first.keptPiles()
        let before = first.piles[.window(7)]?.pile.totalArea ?? 0

        var second = stillSimulation()
        second.setSurfaces([ledge])
        let back = second.restore(kept, fallen: 5)
        #expect(back.count == 1)
        let after = second.piles[.window(7)]?.pile.totalArea ?? 0
        // Five points more along six hundred, give or take the waves in it and the room there is.
        #expect(after > before + 1500)
        #expect(after < before + 4500)
    }

    @Test func whatIsThereAlreadyIsNotWrittenOver() {
        var first = stillSimulation()
        first.setSurfaces([ledge])
        first.layDown(depth: 4)
        let thin = first.keptPiles()

        var second = stillSimulation()
        second.setSurfaces([ledge])
        second.layDown(depth: 14)
        let before = second.piles[.window(7)]?.pile.totalArea ?? 0
        let result5 = second.restore(thin)
        #expect(result5.isEmpty)
        let after = second.piles[.window(7)]?.pile.totalArea ?? 0
        #expect(abs(after - before) < 0.001)
    }

    @Test func nonsenseInTheFileDoesNoHarm() {
        var simulation = stillSimulation()
        simulation.setSurfaces([ledge])
        let count = Int((600.0 / 4).rounded(.up))
        var heights = [Double](repeating: 5, count: count)
        heights[3] = -40
        heights[4] = 1e9
        heights[5] = .nan
        let odd = KeptPile(owner: "window 7", width: 600, columnWidth: 4, heights: heights)
        let result6 = simulation.restore([odd])
        #expect(result6.count == 1)
        let pile = simulation.piles[.window(7)]?.pile
        let all = pile?.heights ?? []
        let sane = all.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 100 }
        #expect(sane)
        // The wrong number of columns is not put back at all.
        var wrong = stillSimulation()
        wrong.setSurfaces([ledge])
        let result7 = wrong.restore([KeptPile(owner: "window 7", width: 600, columnWidth: 4, heights: [1, 2, 3])])
        #expect(result7.isEmpty)
        let result8 = wrong.restore([KeptPile(owner: "window 7", width: 600, columnWidth: 2, heights: heights)])
        #expect(result8.isEmpty)
    }
}

@Suite("The snow remembers: what fell while nobody looked")
struct SnowFallAwayTests {
    @Test func everythingIsDeeperForIt() {
        var simulation = stillSimulation()
        simulation.setSurfaces([ledge, ground])
        let added = simulation.addFall(depth: 6)
        #expect(added > 0)
        let onLedge = simulation.piles[.window(7)]?.pile
        let onGround = simulation.piles[.ground]?.pile
        let ledgeArea = onLedge?.totalArea ?? 0
        let groundArea = onGround?.totalArea ?? 0
        // About six points deep along each, more here and less there.
        #expect(ledgeArea > 600 * 6 * 0.7 && ledgeArea < 600 * 6 * 1.3)
        #expect(groundArea > 1000 * 6 * 0.7 && groundArea < 1000 * 6 * 1.3)
        let heights = onLedge?.heights ?? []
        let least = heights.min() ?? 0
        let most = heights.max() ?? 0
        #expect(least > 2.5)
        #expect(most < 9)
        #expect(most - least > 0.5)
        #expect(abs(added - ledgeArea - groundArea) < 1)
    }

    @Test func noDeeperThanAnEdgeHolds() {
        var simulation = stillSimulation()
        simulation.setSurfaces([ledge])
        simulation.addFall(depth: 500)
        let pile = simulation.piles[.window(7)]?.pile
        let heights = pile?.heights ?? []
        let limits = pile?.limits ?? []
        let within = zip(heights, limits).allSatisfy { $0 <= $1 + 0.001 }
        #expect(within)
        #expect((heights.max() ?? 0) > 10)
        // Full is full: more adds nothing.
        let result9 = simulation.addFall(depth: 20)
        #expect(result9 < 1)
        let result10 = simulation.addFall(depth: 0)
        #expect(result10 == 0)
        let result11 = simulation.addFall(depth: -3)
        #expect(result11 == 0)
    }

    @Test func onlyWhereItCanBeSeenToFall() {
        var simulation = stillSimulation()
        // The right half of the edge is behind another window.
        simulation.setSurfaces([Surface(owner: .window(7), y: 300, originX: 200, width: 600, exposed: [200...500])])
        simulation.addFall(depth: 6)
        let pile = simulation.piles[.window(7)]?.pile
        #expect((pile?.height(atLocalX: 100) ?? 0) > 2.5)
        #expect((pile?.height(atLocalX: 500) ?? 9) < 0.001)
    }
}

@Suite("The almanac")
struct AlmanacTests {
    private let day = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func itStartsEmpty() {
        let almanac = Almanac()
        #expect(almanac.isEmpty)
        #expect(almanac.since == nil)
        #expect(almanac.sightingsSeen == 0)
        #expect(almanac.record(of: .foxDive) == nil)
    }

    @Test func theDeepestSnowIsARecordOnlyWhenItIsDeeper() {
        var almanac = Almanac()
        let result12 = almanac.noteSnow(depth: 12.34, at: day)
        #expect(result12)
        #expect(abs(almanac.deepestSnow - 12.3) < 0.001)
        #expect(almanac.deepestSnowAt == day)
        #expect(almanac.since == day)
        // Not for the same again, nor for a hair more.
        let result13 = almanac.noteSnow(depth: 12.3, at: day.addingTimeInterval(60))
        #expect(!result13)
        let result14 = almanac.noteSnow(depth: 12.6, at: day.addingTimeInterval(60))
        #expect(!result14)
        let result15 = almanac.noteSnow(depth: 3, at: day.addingTimeInterval(60))
        #expect(!result15)
        let result16 = almanac.noteSnow(depth: .nan, at: day.addingTimeInterval(60))
        #expect(!result16)
        #expect(almanac.deepestSnowAt == day)
        let later = day.addingTimeInterval(86400)
        let result17 = almanac.noteSnow(depth: 20, at: later)
        #expect(result17)
        #expect(almanac.deepestSnowAt == later)
        #expect(almanac.since == day)
        #expect(!almanac.isEmpty)
    }

    @Test func snowmenAreCounted() {
        var almanac = Almanac()
        almanac.noteSnowman(at: day)
        almanac.noteSnowman(at: day.addingTimeInterval(30))
        #expect(almanac.snowmenBuilt == 2)
        #expect(almanac.lastSnowmanAt == day.addingTimeInterval(30))
        #expect(almanac.since == day)
    }

    @Test func aThingSeenIsCountedOnceEachTime() {
        var almanac = Almanac()
        let result18 = almanac.note(.whirlwind, at: day)
        #expect(result18)
        // The same whirlwind, a moment later.
        let result19 = almanac.note(.whirlwind, at: day.addingTimeInterval(20))
        #expect(!result19)
        #expect(almanac.record(of: .whirlwind)?.times == 1)
        // Another, that afternoon.
        let afternoon = day.addingTimeInterval(4 * 3600)
        let result20 = almanac.note(.whirlwind, at: afternoon)
        #expect(result20)
        #expect(almanac.record(of: .whirlwind)?.times == 2)
        #expect(almanac.record(of: .whirlwind)?.first == day)
        #expect(almanac.record(of: .whirlwind)?.last == afternoon)
        let result21 = almanac.note(.foxDive, at: afternoon)
        #expect(result21)
        #expect(almanac.sightingsSeen == 2)
        #expect(almanac.record(of: .ducks) == nil)
    }

    @Test func itGoesToAFileAndComesBackTheSame() throws {
        var almanac = Almanac()
        almanac.noteSnow(depth: 31.5, at: day)
        almanac.noteSnowman(at: day)
        almanac.note(.moonlitSnow, at: day)
        let data = try JSONEncoder().encode(almanac)
        #expect(try JSONDecoder().decode(Almanac.self, from: data) == almanac)
    }

    @Test func aThingALaterVersionKnowsOfIsNotLost() throws {
        // A file written by a version that has seen something this one has no name for.
        let text = """
        {"deepestSnow": 4, "snowmenBuilt": 1, "seen": {"comet": {"times": 2, "first": 0, "last": 10}}}
        """
        var almanac = try JSONDecoder().decode(Almanac.self, from: Data(text.utf8))
        #expect(almanac.seen["comet"]?.times == 2)
        #expect(almanac.sightingsSeen == 0)
        almanac.note(.ducks, at: day)
        let back = try JSONDecoder().decode(Almanac.self, from: JSONEncoder().encode(almanac))
        #expect(back.seen["comet"]?.times == 2)
        #expect(back.sightingsSeen == 1)
    }
}
