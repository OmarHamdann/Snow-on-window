import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private func isClose(_ a: CGFloat, _ b: CGFloat, within tolerance: CGFloat = 0.001) -> Bool {
    abs(a - b) <= tolerance
}

private let screenSize = CGSize(width: 1470, height: 956)
private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 1470, exposed: [0...1470])
/// A window top 600 points wide with both of its ends in the open.
private let ledge = Surface(
    owner: .window(1), y: 600, originX: 400, width: 600, exposed: [410...990], ledge: 410...990
)
/// The same, with another window standing over its right-hand end: snow has a wall to lie against there.
private let walled = Surface(
    owner: .window(1), y: 600, originX: 400, width: 600, exposed: [410...800], ledge: 410...990
)

/// A window top with snow of one kind lying `depth` deep on it, and none falling.
private func snowed(
    depth: CGFloat, _ condition: SnowCondition = .ordinary, on surface: Surface = ledge, seed: UInt64 = 42,
    _ configure: (inout SnowSimulation.Configuration) -> Void = { _ in }
) -> SnowSimulation {
    var configuration = SnowSimulation.Configuration()
    configuration.flakeDensity = 0
    // Nothing slides by itself unless a test asks for it.
    configuration.avalancheChance = 0
    configuration.traits = condition.traits
    configure(&configuration)
    var simulation = SnowSimulation(size: screenSize, configuration: configuration, seed: seed)
    simulation.setSurfaces([surface, ground])
    simulation.layDown(depth: depth)
    return simulation
}

private func run(_ simulation: inout SnowSimulation, for seconds: CGFloat, each: (inout SnowSimulation) -> Void = { _ in }) {
    for _ in 0..<Int((seconds * 30).rounded()) {
        simulation.step(deltaTime: 1.0 / 30.0)
        each(&simulation)
    }
}

private func onTheWindow(_ simulation: SnowSimulation) -> CGFloat {
    simulation.piles[.window(1)]?.pile.totalArea ?? 0
}

/// How deep the snow lies, on average, over a stretch of the window top given in screen points.
private func depth(_ simulation: SnowSimulation, from left: CGFloat, to right: CGFloat) -> CGFloat {
    guard let state = simulation.piles[.window(1)] else { return 0 }
    let columns = state.pile.columnRange(forLocalRange: (left - state.surface.originX)...(right - state.surface.originX))
    guard !columns.isEmpty else { return 0 }
    return state.pile.heights[columns].reduce(0, +) / CGFloat(columns.count)
}

private func overhang(_ simulation: SnowSimulation) -> SnowSimulation.Overhangs {
    simulation.piles[.window(1)]?.overhang ?? SnowSimulation.Overhangs()
}

/// A pile with a flat top and snow `depth` deep on the columns given.
private func flatPile(columns: Int = 100, depth: CGFloat, on range: Range<Int>? = nil) -> SnowPile {
    var pile = SnowPile(width: CGFloat(columns) * 4, configuration: .init(unevenness: 0))
    for column in range ?? 0..<columns {
        _ = pile.deposit(area: depth * 4, atLocalX: (CGFloat(column) + 0.5) * 4, within: column..<(column + 1))
    }
    return pile
}

@Suite("Snow conditions: powder, wet snow and slush")
struct SnowConditionTests {
    @Test func howColdItIsSaysWhatTheSnowIsLike() {
        #expect(SnowCondition.falling(atCelsius: -15) == .powder)
        #expect(SnowCondition.falling(atCelsius: -6) == .powder)
        #expect(SnowCondition.falling(atCelsius: -5.9) == .ordinary)
        #expect(SnowCondition.falling(atCelsius: -1) == .ordinary)
        #expect(SnowCondition.falling(atCelsius: -0.9) == .wet)
        #expect(SnowCondition.falling(atCelsius: 1.5) == .wet)
    }

    @Test func sleetLaysSlushWhateverWasChosen() {
        for choice in SnowCondition.choices {
            #expect(choice.suited(to: .sleet) == .slush)
            #expect(choice.suited(to: .snow) == choice)
            // Snow still lying under other weather is the snow it was.
            #expect(choice.suited(to: .rain) == choice)
        }
        // Slush is what sleet brings, and is never what snow is made of.
        #expect(!SnowCondition.choices.contains(.slush))
        #expect(SnowCondition.slush.suited(to: .snow) == .ordinary)
        #expect(SnowCondition.slush.suited(to: .sleet) == .slush)
    }

    @Test func ordinarySnowIsTheMeasureOfTheOthers() {
        #expect(SnowCondition.ordinary.traits == SnowTraits())
        // So a snow engine that is told nothing snows as it always did.
        #expect(SnowSimulation.Configuration().traits == SnowTraits())
    }

    @Test func eachKindDiffersFromOrdinarySnowTheWayItShould() {
        let powder = SnowCondition.powder.traits
        let ordinary = SnowCondition.ordinary.traits
        let wet = SnowCondition.wet.traits
        let slush = SnowCondition.slush.traits

        // In the air: powder is small, slow and blown about; wet snow is big and heavy.
        #expect(powder.flakeSize < ordinary.flakeSize && ordinary.flakeSize < wet.flakeSize)
        #expect(powder.fallSpeed < ordinary.fallSpeed && ordinary.fallSpeed < wet.fallSpeed)
        #expect(powder.sway > ordinary.sway && ordinary.sway > wet.sway)
        #expect(powder.windHold > ordinary.windHold && ordinary.windHold > wet.windHold)
        // Lying: the wetter, the steeper it stands and the higher at an open end. Slush is flattest of all.
        #expect(slush.slope < powder.slope && powder.slope < ordinary.slope && ordinary.slope < wet.slope)
        #expect(slush.edge < powder.edge && powder.edge < ordinary.edge && ordinary.edge < wet.edge)
        // In the wind: powder goes first, wet snow hardly at all, slush never.
        #expect(powder.skim > ordinary.skim && ordinary.skim > wet.skim && wet.skim > slush.skim)
        #expect(powder.drifting > ordinary.drifting && ordinary.drifting > wet.drifting)
        #expect(slush.drifting == 0 && slush.skim == 0)
        // Overhangs: wet snow sticks and carries the longest; powder barely holds one.
        #expect(powder.sticking < ordinary.sticking && ordinary.sticking < wet.sticking)
        #expect(powder.overhang < ordinary.overhang && ordinary.overhang < wet.overhang)
        #expect(slush.overhang == 0)
        // On a window that moves, and in the hand.
        #expect(slush.grip < powder.grip && powder.grip < ordinary.grip && ordinary.grip < wet.grip)
        #expect(slush.packing < powder.packing && powder.packing < ordinary.packing && ordinary.packing < wet.packing)
        // Only sleet has rain in it, and only slush runs away as it lies.
        for snow in [powder, ordinary, wet] {
            #expect(snow.rainShare == 0)
            #expect(snow.seep == 0)
        }
        #expect(slush.rainShare > 0.2 && slush.rainShare < 0.9)
        #expect(slush.seep > 0)
    }

    @Test func wetFlakesAreBiggerAndFallFasterThanPowder() {
        func flakes(_ condition: SnowCondition) -> [SnowParticle] {
            var configuration = SnowSimulation.Configuration()
            configuration.traits = condition.traits
            var simulation = SnowSimulation(size: screenSize, configuration: configuration, seed: 7)
            simulation.setSurfaces([ground])
            run(&simulation, for: 6)
            return simulation.particles.filter { $0.isAlive && $0.kind == .flake }
        }
        func mean(_ values: [CGFloat]) -> CGFloat { values.reduce(0, +) / CGFloat(max(values.count, 1)) }

        let powder = flakes(.powder)
        let wet = flakes(.wet)
        #expect(powder.count > 50 && wet.count > 50)
        #expect(mean(wet.map(\.diameter)) > mean(powder.map(\.diameter)) * 1.3)
        #expect(mean(wet.map(\.fallSpeed)) > mean(powder.map(\.fallSpeed)) * 1.3)
        #expect(mean(wet.map(\.swayAmplitude)) < mean(powder.map(\.swayAmplitude)) * 0.6)
        // No rain in either.
        #expect(!(powder + wet).contains { $0.isRain })
    }

    @Test func sleetIsSnowWithRainInItAndTheRainAddsNoSnow() {
        var configuration = SnowSimulation.Configuration()
        configuration.traits = SnowCondition.slush.traits
        var simulation = SnowSimulation(size: screenSize, configuration: configuration, seed: 7)
        simulation.setSurfaces([ground])
        var rain = 0
        var snow = 0
        var seen = Set<Int>()
        run(&simulation, for: 8) { simulation in
            for slot in simulation.particles.indices where simulation.particles[slot].isAlive {
                let particle = simulation.particles[slot]
                guard particle.kind == .flake, seen.insert(slot &* 1_000_003 &+ Int(particle.generation)).inserted else { continue }
                if particle.isRain { rain += 1 } else { snow += 1 }
                if particle.isRain {
                    // A drop carries no snow, falls far faster than any flake and does not sway.
                    #expect(particle.area == 0)
                    #expect(particle.fallSpeed > 400)
                    #expect(particle.swayAmplitude == 0)
                } else {
                    #expect(particle.area > 0)
                    #expect(particle.fallSpeed < 400)
                }
            }
        }
        #expect(rain > 40)
        #expect(snow > 40)
        // About the share of rain the slush asks for.
        let share = CGFloat(rain) / CGFloat(rain + snow)
        #expect(abs(share - SnowCondition.slush.traits.rainShare) < 0.12)
        #expect(simulation.flakeCount <= simulation.targetFlakeCount)
    }

    @Test func wetSnowStaysOnAWindowTopWherePowderRunsOffTheEnds() {
        var left: [SnowCondition: CGFloat] = [:]
        for condition in SnowCondition.choices {
            var simulation = snowed(depth: 16, condition)
            run(&simulation, for: 20)
            left[condition] = onTheWindow(simulation)
        }
        // Wet snow stands up at the ends of the edge; powder slumps and trickles over them.
        #expect(left[.wet]! > left[.ordinary]! + 20)
        #expect(left[.ordinary]! > left[.powder]! + 20)
    }

    @Test func slushSinksAndDripsWhereSnowStays() {
        var snow = snowed(depth: 14, .ordinary)
        var slush = snowed(depth: 14, .slush)
        var drips = 0
        run(&snow, for: 60)
        run(&slush, for: 60) { drips += $0.drainMeltDrips().count }

        #expect(depth(snow, from: 600, to: 800) > 13)
        // The water runs out of it: after a minute less than half its depth is left in the middle.
        #expect(depth(slush, from: 600, to: 800) < 7)
        #expect(depth(slush, from: 600, to: 800) > 1)
        #expect(drips > 3)
    }

    @Test func snowThatTurnsToSlushTakesOnItsWaysWhereItLies() throws {
        var simulation = snowed(depth: 14, .wet)
        run(&simulation, for: 2)
        let wetGrip = try #require(simulation.piles[.window(1)]).load.grip
        #expect(isClose(wetGrip.holding, RestingLoad.Grip().holding * SnowCondition.wet.traits.grip))

        simulation.configuration.traits = SnowCondition.slush.traits
        let slushGrip = try #require(simulation.piles[.window(1)]).load.grip
        #expect(isClose(slushGrip.holding, RestingLoad.Grip().holding * SnowCondition.slush.traits.grip))
        #expect(isClose(slushGrip.sliding, RestingLoad.Grip().sliding * SnowCondition.slush.traits.grip))

        // And it starts to sink at once.
        let before = depth(simulation, from: 600, to: 800)
        run(&simulation, for: 20)
        #expect(depth(simulation, from: 600, to: 800) < before * 0.85)
    }

    @Test func noIciclesGrowInSleetAndThoseThereAreDripAway() {
        let eave = Eave(owner: .window(1), y: 300, originX: 400, width: 600, exposed: [412...988])
        var simulation = snowed(depth: 14, .ordinary)
        simulation.setEaves([eave])
        simulation.layDownIce(share: 0.6)
        let before = simulation.ice.totalLength
        #expect(before > 0)

        simulation.configuration.traits = SnowCondition.slush.traits
        run(&simulation, for: 30)
        #expect(simulation.ice.totalLength < before * 0.8)
    }
}

@Suite("Snow piles: steeper and flatter snow, wind along the edge, slush")
struct SnowPileConditionTests {
    private func spread(_ pile: SnowPile) -> Int {
        pile.heights.filter { $0 > 0.5 }.count
    }

    @Test func wetSnowStandsSteeperThanDry() {
        var dry = flatPile(depth: 24, on: 46..<54)
        var wet = dry
        let all = [0..<100]
        for _ in 0..<400 {
            _ = dry.relax(exposed: all, slope: 0.3)
            _ = wet.relax(exposed: all, slope: 1.2)
        }
        // Neither heap reached an end, so both still hold all their snow.
        #expect(isClose(dry.totalArea, 24 * 4 * 8, within: 0.01))
        #expect(isClose(wet.totalArea, 24 * 4 * 8, within: 0.01))
        // The dry heap has slumped lower and wider.
        #expect(spread(dry) > spread(wet) + 6)
        #expect(dry.heights.max()! < wet.heights.max()! - 3)
    }

    @Test func theSlopeGivenReplacesThePilesOwnAndNoneLeavesItAlone() {
        var plain = flatPile(depth: 24, on: 46..<54)
        var same = plain
        for _ in 0..<200 {
            _ = plain.relax(exposed: [0..<100])
            _ = same.relax(exposed: [0..<100], slope: plain.configuration.maxSlope)
        }
        #expect(plain == same)
    }

    @Test func anOverhangHoldsUpTheEndItHangsFrom() {
        var pile = flatPile(depth: 12)
        var spilledLeft: CGFloat = 0
        var spilledRight: CGFloat = 0
        for _ in 0..<300 {
            let result = pile.relax(exposed: [0..<100], open: 0..<100, edges: (left: 2.5, right: 11))
            for spill in result.spills {
                if spill.direction < 0 { spilledLeft += spill.area } else { spilledRight += spill.area }
            }
        }
        // The left end has come down to what an open end holds; the right is held up.
        #expect(pile.heights[0] < 3)
        #expect(pile.heights[99] > 9)
        #expect(spilledLeft > spilledRight * 3)
    }

    @Test func windCarriesSnowDownwindAndLosesNoneBetweenWalls() {
        // Snow on the middle of an edge, with the edge going on out of sight both ways.
        var pile = flatPile(depth: 8, on: 20..<80)
        let before = pile.totalArea
        var carried: CGFloat = 0
        // Long enough for snow from the far end to get all the way along.
        for _ in 0..<500 {
            let result = pile.drift(share: 0.2, rightward: true, sheltered: 1, exposed: [20..<80], open: 0..<100)
            carried += result.carriedOff
        }
        #expect(carried == 0)
        #expect(isClose(pile.totalArea, before, within: 0.01))
        // Scoured down to what lies out of the wind over most of it, and heaped at the far end.
        #expect(pile.heights[20..<60].max()! < 1.2)
        #expect(pile.heights[70..<80].min()! > 30)
        // Nothing crept past the wall.
        #expect(pile.heights[80..<100].allSatisfy { $0 == 0 })
    }

    @Test func aDriftAgainstAWallStandsNoDeeperThanItsHeadroom() {
        var pile = flatPile(depth: 20, on: 20..<80)
        for _ in 0..<600 {
            _ = pile.drift(share: 0.3, rightward: true, sheltered: 1, exposed: [20..<80], open: 0..<100, headroom: 1.3)
        }
        for column in 20..<80 {
            #expect(pile.heights[column] <= pile.limits[column] * 1.3 + 0.001)
        }
        // Deeper than snow that fell there could ever lie.
        #expect(pile.heights[79] > pile.limits[79])
    }

    @Test func anOpenDownwindEndLetsTheSnowGo() {
        var pile = flatPile(depth: 8)
        let before = pile.totalArea
        var carried: CGFloat = 0
        for _ in 0..<150 {
            carried += pile.drift(share: 0.2, rightward: true, sheltered: 1, exposed: [0..<100], open: 0..<100).carriedOff
        }
        #expect(carried > 200)
        // What left is exactly what is missing.
        #expect(isClose(pile.totalArea + carried, before, within: 0.01))
    }

    @Test func aWindTheOtherWayDoesTheSameTheOtherWayRound() {
        var right = flatPile(depth: 8, on: 20..<80)
        var left = right
        for _ in 0..<60 {
            _ = right.drift(share: 0.2, rightward: true, sheltered: 1, exposed: [20..<80], open: 0..<100)
            _ = left.drift(share: 0.2, rightward: false, sheltered: 1, exposed: [20..<80], open: 0..<100)
        }
        for column in 0..<100 {
            #expect(isClose(right.heights[column], left.heights[99 - column], within: 0.0001))
        }
    }

    @Test func snowLyingOutOfTheWindStaysAndSoDoesAllOfItInStillAir() {
        var shallow = flatPile(depth: 0.9)
        let moved = shallow.drift(share: 0.5, rightward: true, sheltered: 1, exposed: [0..<100], open: 0..<100)
        #expect(moved == SnowPile.Drifting())
        #expect(isClose(shallow.totalArea, 0.9 * 400, within: 0.001))

        var deep = flatPile(depth: 12)
        let still = deep.drift(share: 0, rightward: true, sheltered: 1, exposed: [0..<100], open: 0..<100)
        #expect(still == SnowPile.Drifting())
    }

    @Test func slushLosesTheSameShareEverywhereAndItsLastFilmAllAtOnce() {
        var pile = flatPile(depth: 10, on: 0..<50)
        for column in 50..<60 {
            _ = pile.deposit(area: 2 * 4, atLocalX: (CGFloat(column) + 0.5) * 4, within: column..<(column + 1))
        }
        _ = pile.deposit(area: 0.1 * 4, atLocalX: 242, within: 60..<61)

        let gone = pile.seep(share: 0.1)
        #expect(isClose(pile.heights[10], 9))
        #expect(isClose(pile.heights[55], 1.8))
        #expect(pile.heights[60] == 0)
        #expect(isClose(gone, (50 * 1 + 10 * 0.2 + 0.1) * 4))
        // Nothing to lose leaves nothing lost.
        var bare = SnowPile(width: 400)
        #expect(bare.seep(share: 0.5) == 0)
        #expect(pile.seep(share: 0) == 0)
    }
}

@Suite("Drifts and overhangs: what a steady wind does to snow on a window")
struct DriftTests {
    @Test func theWindScoursTheUpwindEndOfAWindowTop() {
        var simulation = snowed(depth: 12, .powder)
        simulation.setWind(70, squall: 0)
        #expect(simulation.driftStrength > 0.5)
        let before = onTheWindow(simulation)
        run(&simulation, for: 60)

        // Thin where the wind comes on to it, and still deep further along.
        #expect(depth(simulation, from: 420, to: 480) < 4)
        #expect(depth(simulation, from: 800, to: 900) > 9)
        // What went, went over the downwind end.
        #expect(onTheWindow(simulation) < before - 300)
    }

    @Test func aWindTheOtherWayScoursTheOtherEnd() {
        var simulation = snowed(depth: 12, .powder)
        simulation.setWind(-70, squall: 0)
        run(&simulation, for: 60)
        #expect(depth(simulation, from: 920, to: 980) < 4)
        #expect(depth(simulation, from: 500, to: 600) > 9)
    }

    @Test func inStillAirNothingMoves() {
        var simulation = snowed(depth: 12, .powder)
        simulation.setWind(0, squall: 0)
        #expect(simulation.driftStrength == 0)
        run(&simulation, for: 5)
        let settled = onTheWindow(simulation)
        let left = depth(simulation, from: 500, to: 600)
        run(&simulation, for: 40)
        #expect(isClose(onTheWindow(simulation), settled, within: 1))
        #expect(isClose(depth(simulation, from: 500, to: 600), left, within: 0.05))
        #expect(overhang(simulation).isEmpty)
    }

    @Test func aLightAirMovesNothingEither() {
        var simulation = snowed(depth: 12, .powder)
        simulation.setWind(8, squall: 0)
        #expect(simulation.driftStrength == 0)
    }

    @Test func snowThatHasStoppedFallingHasSettledAndStays() {
        var simulation = snowed(depth: 12, .powder)
        simulation.setWind(70, squall: 0)
        simulation.configuration.intensity = 0
        #expect(simulation.driftStrength == 0)
        run(&simulation, for: 5)
        let settled = depth(simulation, from: 420, to: 480)
        run(&simulation, for: 40)
        #expect(isClose(depth(simulation, from: 420, to: 480), settled, within: 0.05))
    }

    @Test func powderDriftsFarMoreThanWetSnowAndSlushNotAtAll() {
        var scoured: [SnowCondition: CGFloat] = [:]
        for condition in [SnowCondition.powder, .ordinary, .wet] {
            var simulation = snowed(depth: 12, condition)
            // Let the ends settle to what this kind of snow holds before the wind gets up.
            run(&simulation, for: 10)
            let before = depth(simulation, from: 440, to: 520)
            simulation.setWind(70, squall: 0)
            run(&simulation, for: 40)
            scoured[condition] = before - depth(simulation, from: 440, to: 520)
        }
        #expect(scoured[.powder]! > scoured[.ordinary]! * 1.5)
        #expect(scoured[.ordinary]! > scoured[.wet]! * 2)

        var slush = snowed(depth: 12, .slush)
        slush.setWind(70, squall: 0)
        #expect(slush.driftStrength == 0)
    }

    @Test func snowHeapsUpAgainstAWindowStandingInItsWay() {
        var simulation = snowed(depth: 10, .powder, on: walled)
        simulation.setWind(70, squall: 0)
        let before = onTheWindow(simulation)
        run(&simulation, for: 90)

        // Scoured where the wind comes on, and a drift against the wall deeper than it lay.
        #expect(depth(simulation, from: 420, to: 480) < 4)
        #expect(depth(simulation, from: 760, to: 796) > 14)
        // A wall lets nothing over: the snow is all still there, bar what ran off the open upwind end.
        #expect(onTheWindow(simulation) > before * 0.9)
        #expect(overhang(simulation).isEmpty)
    }

    @Test func anOverhangGrowsOutBeyondTheDownwindEnd() {
        for (wind, side) in [(CGFloat(80), CGFloat(1)), (CGFloat(-80), CGFloat(-1))] {
            var simulation = snowed(depth: 14, .wet)
            simulation.setWind(wind, squall: 0)
            var longest: CGFloat = 0
            var upwind: CGFloat = 0
            run(&simulation, for: 40) { simulation in
                longest = max(longest, overhang(simulation)[side])
                upwind = max(upwind, overhang(simulation)[-side])
            }
            // Out beyond the end the wind blows towards, and never the other.
            #expect(longest > 3)
            #expect(upwind == 0)
        }
    }

    @Test func anOverhangHoldsUpTheSnowAtTheEndItHangsFrom() {
        var with = snowed(depth: 14, .wet)
        var without = with
        // Before the snow at the ends has had time to slump and run off.
        with.layOverhang(on: .window(1), side: 1, reach: 12)
        run(&with, for: 20)
        run(&without, for: 20)
        // Deeper at that end than an open end would have it, and no different at the other.
        #expect(depth(with, from: 982, to: 990) > depth(without, from: 982, to: 990) + 3)
        #expect(isClose(depth(with, from: 410, to: 418), depth(without, from: 410, to: 418), within: 0.5))
        #expect(overhang(with).right == 12)
    }

    @Test func anOverhangBreaksOffUnderItsOwnWeightAndFallsAsSnow() {
        var simulation = snowed(depth: 16, .ordinary) {
            $0.traits.drifting = 4
            $0.traits.sticking = 0.5
            $0.traits.overhang = 8
        }
        simulation.setWind(85, squall: 0)
        var longest: CGFloat = 0
        var breaks = 0
        var puffs: [SnowSimulation.Powder] = []
        var last: CGFloat = 0
        run(&simulation, for: 60) { simulation in
            let reach = overhang(simulation).right
            longest = max(longest, reach)
            if reach < last - 2 { breaks += 1 }
            last = reach
            puffs += simulation.drainPowder()
        }
        #expect(breaks >= 1)
        // It never got much further out than it can carry.
        #expect(longest > 4)
        #expect(longest < 8 * 1.2 + 3)
        // Each break is seen: powder flies from the downwind end.
        #expect(puffs.count >= breaks)
        #expect(puffs.allSatisfy { $0.direction == 1 && $0.point.x >= 990 })
    }

    @Test func aBrokenOverhangComesDownOnWhatIsBelow() {
        var simulation = snowed(depth: 12, .wet)
        run(&simulation, for: 3)
        let ground = simulation.piles[.ground]?.pile.totalArea ?? 0
        simulation.layOverhang(on: .window(1), side: 1, reach: 14)
        #expect(overhang(simulation).right == 14)
        // A jerk hard enough to shake snow loose brings the overhang down with it.
        simulation.startAvalanche(on: .window(1))
        #expect(overhang(simulation).isEmpty)
        run(&simulation, for: 3)
        #expect((simulation.piles[.ground]?.pile.totalArea ?? 0) > ground + 20)
    }

    @Test func anOverhangLongerThanTheNewSnowCanCarryBreaksWhenTheSnowChanges() {
        var simulation = snowed(depth: 12, .wet)
        run(&simulation, for: 2)
        simulation.layOverhang(on: .window(1), side: -1, reach: 15)
        #expect(overhang(simulation).left == 15)
        // Powder cannot hold what wet snow built.
        simulation.configuration.traits = SnowCondition.powder.traits
        #expect(overhang(simulation).left == 0)
    }

    @Test func anOverhangNeedsAnEndInTheOpenToHangFrom() {
        var simulation = snowed(depth: 12, .wet, on: walled)
        run(&simulation, for: 2)
        simulation.layOverhang(on: .window(1), side: 1, reach: 10)
        #expect(overhang(simulation).right == 0)
        simulation.layOverhang(on: .window(1), side: -1, reach: 10)
        #expect(overhang(simulation).left == 10)

        // Another window comes to stand over that end: the overhang is knocked off.
        let covered = Surface(
            owner: .window(1), y: 600, originX: 400, width: 600, exposed: [500...800], ledge: 410...990
        )
        simulation.setSurfaces([covered, ground])
        #expect(overhang(simulation).left == 0)
    }

    @Test func anOverhangMeltsBackInAThaw() {
        var simulation = snowed(depth: 12, .wet)
        run(&simulation, for: 2)
        simulation.layOverhang(on: .window(1), side: 1, reach: 12)
        simulation.thawRate = 0.2
        run(&simulation, for: 10)
        let reach = overhang(simulation).right
        #expect(reach < 12 - 4)
        run(&simulation, for: 30)
        #expect(overhang(simulation).right == 0)
    }

    @Test func theSizeOfAnOverhangAndTheSnowInItGoTogether() {
        let area = Cornice.area(reach: 10, root: 8)
        #expect(isClose(area, Cornice.fill * 80))
        #expect(isClose(Cornice.growth(for: area, root: 8), 10))
        // A little snow at the root does not make a long thin one.
        #expect(isClose(Cornice.growth(for: 18, root: 0.5), 18 / (Cornice.fill * Cornice.leastRoot)))
        #expect(Cornice.area(reach: -3, root: 8) == 0)
        #expect(Cornice.edgeHeight(2.5, reach: 0) == 2.5)
        #expect(Cornice.edgeHeight(2.5, reach: 10) > 2.5 + 8)
        #expect(Cornice.edgeHeight(.infinity, reach: 0) == .infinity)
    }
}
