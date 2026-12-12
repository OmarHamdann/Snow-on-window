import CoreGraphics
import Testing
@testable import SnowCore

@Suite("A garden after rain")
struct GardenTests {
    private func garden(width: CGFloat = 800, seed: UInt64 = 3) -> Garden {
        var generator = SeededGenerator(seed: seed)
        var garden = Garden()
        garden.lay(on: .window(1), width: width, using: &generator)
        return garden
    }

    private func let_it_rain(_ garden: inout Garden, for seconds: Double) {
        for _ in 0..<Int(seconds) { garden.advance(by: 1, in: .wet) }
    }

    @Test func onlyRainIsWetAndOnlyWinterWeatherIsCold() {
        #expect(Garden.Weather.of(.rain) == .wet)
        for kind in [EffectKind.snow, .sleet, .hail] { #expect(Garden.Weather.of(kind) == .cold) }
        for kind in [EffectKind.leaves, .sakura, .fireflies, .meteors, .fog, .cloudy, .aurora, .clear] {
            #expect(Garden.Weather.of(kind) == .mild)
        }
    }

    @Test func aBedIsLaidAlongTheEdgeWithRoomBetweenThePlants() throws {
        let garden = garden(width: 800)
        let plants = try #require(garden.beds[.window(1)])
        #expect(plants.count >= 20 && plants.count <= Garden.bedLimit)
        let offsets = plants.map(\.offset)
        #expect(offsets == offsets.sorted())
        let first = try #require(offsets.first)
        let last = try #require(offsets.last)
        #expect(first >= Garden.margin && last <= 800 - Garden.margin)
        for (a, b) in zip(offsets, offsets.dropFirst()) {
            #expect(b - a >= Garden.spacing.lowerBound - 0.001)
        }
        let kinds = Set(plants.map(\.kind))
        #expect(kinds.count == 3)
        #expect(garden.upCount == 0)
    }

    @Test func nothingComesUpWithoutRain() {
        var garden = garden()
        for _ in 0..<600 { garden.advance(by: 1, in: .mild) }
        #expect(garden.upCount == 0)
        #expect(garden.wetness == 0)
    }

    @Test func rainBringsThemUpOverAFewMinutesGrassFirst() throws {
        var garden = garden()
        let_it_rain(&garden, for: 30)
        let early = try #require(garden.beds[.window(1)])
        let earlyUp = early.filter(\.isUp)
        #expect(!earlyUp.isEmpty)
        let earlyKinds = Set(earlyUp.map(\.kind))
        #expect(earlyKinds == [.grass])
        #expect(garden.fullCount == 0)

        let_it_rain(&garden, for: 90)
        #expect(garden.upCount == garden.count)
        #expect(garden.fullCount > 0 && garden.fullCount < garden.count)

        let_it_rain(&garden, for: 180)
        #expect(garden.fullCount == garden.count)
        #expect(garden.isAtRest(in: .wet))
    }

    @Test func aPlantGoesThroughItsStagesInOrder() {
        var garden = garden()
        var seen: [Int: [Int]] = [:]
        for _ in 0..<320 {
            for change in garden.advance(by: 1, in: .wet) {
                #expect(change.to == change.from + 1)
                seen[change.index, default: [0]].append(change.to)
            }
        }
        #expect(seen.count == garden.count)
        let wholeWay = seen.values.filter { $0 == [0, 1, 2, 3] }.count
        #expect(wholeWay == garden.count)
    }

    @Test func theyGoOnGrowingAfterTheRainWhileTheGroundIsDamp() {
        var garden = garden()
        let_it_rain(&garden, for: 110)
        let before = garden.fullCount
        for _ in 0..<200 { garden.advance(by: 1, in: .mild) }
        #expect(garden.fullCount > before)
        #expect(garden.fullCount == garden.count)
        // And a dry spell does them no harm.
        for _ in 0..<2000 { garden.advance(by: 1, in: .mild) }
        #expect(garden.wetness == 0)
        #expect(garden.fullCount == garden.count)
        #expect(garden.isAtRest(in: .mild))
    }

    @Test func frostTakesThemAFewAtATime() {
        var garden = garden()
        let_it_rain(&garden, for: 320)
        let all = garden.count
        garden.advance(by: 1, in: .cold)
        #expect(garden.upCount == all)
        for _ in 0..<12 { garden.advance(by: 1, in: .cold) }
        #expect(garden.upCount > 0 && garden.upCount < all)
        for _ in 0..<20 { garden.advance(by: 1, in: .cold) }
        #expect(garden.upCount == 0)
        #expect(garden.wetness == 0)
        #expect(garden.isAtRest(in: .cold))
        // The next rain brings them up afresh.
        let_it_rain(&garden, for: 320)
        #expect(garden.fullCount == all)
    }

    @Test func anOrdinaryMoveOfAWindowHarmsNothing() {
        var garden = garden()
        let_it_rain(&garden, for: 320)
        for _ in 0..<50 {
            let knocked = garden.shake(.window(1), force: Garden.firmness - 1)
            #expect(knocked.isEmpty)
        }
        #expect(garden.fullCount == garden.count)
    }

    @Test func aHardShakeKnocksSomeBackAndAHarderOneMore() throws {
        var mild = garden()
        var hard = garden()
        let_it_rain(&mild, for: 320)
        let_it_rain(&hard, for: 320)
        let few = mild.shake(.window(1), force: 260)
        let many = hard.shake(.window(1), force: 700)
        #expect(!few.isEmpty)
        #expect(many.count > few.count)
        // Never the lot at once, and what is knocked back is a shoot again, not gone.
        #expect(many.count < hard.count)
        #expect(hard.upCount == hard.count)
        let shoots = many.filter { $0.to == 1 && $0.from >= 2 }.count
        #expect(shoots == many.count)
        // Grass bends, and mostly stays.
        let plants = try #require(hard.beds[.window(1)])
        let grass = plants.filter { $0.kind == .grass }
        let grassDown = grass.filter { $0.stage == 1 }.count
        let others = plants.filter { $0.kind != .grass }
        let othersDown = others.filter { $0.stage == 1 }.count
        #expect(Double(grassDown) / Double(grass.count) < Double(othersDown) / Double(others.count))
        // Another window's shake is nothing to this one.
        let elsewhere = hard.shake(.window(2), force: 900)
        #expect(elsewhere.isEmpty)
    }

    @Test func shakingAgainJustAsHardKnocksNoMoreAndTheHardestShakeLeavesSomeStanding() {
        var garden = garden()
        let_it_rain(&garden, for: 320)
        let first = garden.shake(.window(1), force: 420)
        #expect(!first.isEmpty)
        for _ in 0..<40 {
            let again = garden.shake(.window(1), force: 420)
            #expect(again.isEmpty)
        }
        // A harder one takes some of what stood through that.
        let harder = garden.shake(.window(1), force: 640)
        #expect(!harder.isEmpty)
        // And the hardest there could be still leaves some of it standing.
        garden.shake(.window(1), force: 100_000)
        #expect(garden.fullCount > 0)
        #expect(Garden.share(shakenLooseBy: 100_000) == 0.85)
        #expect(Garden.share(shakenLooseBy: Garden.firmness - 0.5) == 0)
    }

    @Test func anEdgeThatGrowsIsPlantedFurtherAndOneThatShrinksLosesItsEnd() throws {
        var generator = SeededGenerator(seed: 5)
        var garden = Garden()
        garden.lay(on: .dock, width: 300, using: &generator)
        let before = try #require(garden.beds[.dock])
        garden.lay(on: .dock, width: 600, using: &generator)
        let grown = try #require(garden.beds[.dock])
        #expect(grown.count > before.count)
        #expect(Array(grown.prefix(before.count)) == before)
        garden.lay(on: .dock, width: 200, using: &generator)
        let shrunk = try #require(garden.beds[.dock])
        let furthest = try #require(shrunk.map(\.offset).max())
        #expect(furthest <= 200 - Garden.margin)
        #expect(shrunk.count < before.count)
        garden.forget(.dock)
        #expect(garden.count == 0)
    }

    @Test func noMoreArePlantedThanThereIsRoomFor() {
        var generator = SeededGenerator(seed: 5)
        var garden = Garden()
        garden.lay(on: .window(1), width: 4000, using: &generator)
        #expect(garden.count == Garden.bedLimit)
        garden.lay(on: .window(2), width: 900, room: 7, using: &generator)
        #expect(garden.beds[.window(2)]?.count == 7)
    }
}
