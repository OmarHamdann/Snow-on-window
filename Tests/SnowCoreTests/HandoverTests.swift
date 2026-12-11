import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private func isClose(_ a: CGFloat, _ b: CGFloat, within tolerance: CGFloat = 0.001) -> Bool {
    abs(a - b) <= tolerance
}

private let screenSize = CGSize(width: 1470, height: 956)
private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 1470, exposed: [0...1470])
private let ledge = Surface(
    owner: .window(1), y: 600, originX: 400, width: 600, exposed: [410...990], ledge: 410...990
)
/// The underside of the same window, 300 points tall.
private let eave = Eave(owner: .window(1), y: 300, originX: 400, width: 600, exposed: [412...988])

/// A window top with snow lying `depth` deep on it, and none falling.
private func snowed(
    depth: CGFloat, seed: UInt64 = 42, _ configure: (inout SnowSimulation.Configuration) -> Void = { _ in }
) -> SnowSimulation {
    var configuration = SnowSimulation.Configuration()
    configuration.flakeDensity = 0
    // Nothing slides by itself unless a test asks for it.
    configuration.avalancheChance = 0
    configure(&configuration)
    var simulation = SnowSimulation(size: screenSize, configuration: configuration, seed: seed)
    simulation.setSurfaces([ledge, ground])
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

private func onTheGround(_ simulation: SnowSimulation) -> CGFloat {
    simulation.piles[.ground]?.pile.totalArea ?? 0
}

private func isSliding(_ simulation: SnowSimulation) -> Bool {
    simulation.piles[.window(1)]?.isSliding ?? false
}

@Suite("Deep snow slides off a window")
struct AvalancheTests {
    @Test func aSlideCarriesAGoodPartOfTheSnowOverOneEnd() {
        var simulation = snowed(depth: 26)
        run(&simulation, for: 1)
        _ = simulation.drainPowder()
        let before = onTheWindow(simulation)
        let groundBefore = onTheGround(simulation)

        let started = simulation.startAvalanche(on: .window(1))
        #expect(started)
        #expect(isSliding(simulation))
        #expect(simulation.hasMotion)
        // One at a time.
        let again = simulation.startAvalanche(on: .window(1))
        #expect(!again)

        var powder: [SnowSimulation.Powder] = []
        var slidFor: CGFloat = 0
        run(&simulation, for: 4) { simulation in
            powder += simulation.drainPowder()
            if isSliding(simulation) { slidFor += 1.0 / 30.0 }
        }

        // It is over in about a second, and it takes a good part of the snow but not all of it.
        #expect(!isSliding(simulation))
        #expect(slidFor > 0.3 && slidFor < 2)
        let after = onTheWindow(simulation)
        #expect(after < before * 0.75)
        #expect(after > before * 0.15)

        // Powder flies at the end it pours over, and only there.
        #expect(powder.count >= 2)
        let direction = powder.first?.direction ?? 0
        #expect(abs(direction) == 1)
        #expect(powder.allSatisfy {
            $0.direction == direction && $0.point == CGPoint(x: direction > 0 ? 990 : 410, y: 600)
                && $0.weight > 0 && $0.weight <= 1
        })

        // What went over came down on the ground below.
        run(&simulation, for: 3)
        #expect(onTheGround(simulation) - groundBefore > (before - after) * 0.3)
    }

    @Test func itGoesTheWayTheWindIsBlowing() {
        for (wind, expected) in [(CGFloat(60), CGFloat(1)), (CGFloat(-60), CGFloat(-1))] {
            var simulation = snowed(depth: 26)
            simulation.setWind(wind, squall: 0)
            simulation.startAvalanche(on: .window(1))
            var powder: [SnowSimulation.Powder] = []
            run(&simulation, for: 2) { powder += $0.drainPowder() }
            #expect(!powder.isEmpty)
            #expect(powder.allSatisfy { $0.direction == expected })
        }
    }

    @Test func thereIsNothingToSlideOnABareWindow() {
        var simulation = snowed(depth: 0)
        let started = simulation.startAvalanche(on: .window(1))
        #expect(!started)
        let none = simulation.startDeepestAvalanche()
        #expect(!none)
        let nowhere = simulation.startAvalanche(on: .window(99))
        #expect(!nowhere)
    }

    @Test func aTopThatIsFullEnoughGoesByItself() {
        var simulation = snowed(depth: 26) { $0.avalancheChance = 1 }
        #expect((simulation.piles[.window(1)]?.fullness ?? 0) >= simulation.configuration.avalancheFullness)
        let before = onTheWindow(simulation)
        var slid = false
        run(&simulation, for: 3) { if isSliding($0) { slid = true } }
        #expect(slid)
        #expect(onTheWindow(simulation) < before * 0.8)
    }

    @Test func aTopThatIsNotFullStaysPut() {
        var simulation = snowed(depth: 14) { $0.avalancheChance = 1 }
        run(&simulation, for: 1)
        #expect((simulation.piles[.window(1)]?.fullness ?? 0) < simulation.configuration.avalancheFullness)
        let before = onTheWindow(simulation)
        var slid = false
        run(&simulation, for: 6) { if isSliding($0) { slid = true } }
        #expect(!slid)
        #expect(isClose(onTheWindow(simulation), before, within: before * 0.005))
    }

    @Test func nothingSlidesInAThawOrWhenItIsSwitchedOff() {
        var off = snowed(depth: 26) {
            $0.avalancheChance = 1
            $0.avalanches = false
        }
        var thawing = snowed(depth: 26) { $0.avalancheChance = 1 }
        thawing.thawRate = 0.2
        var clearing = snowed(depth: 26) { $0.avalancheChance = 1 }
        clearing.thawSettled(over: 4)

        var slid = false
        run(&off, for: 4) { if isSliding($0) { slid = true } }
        run(&thawing, for: 4) { if isSliding($0) { slid = true } }
        run(&clearing, for: 3.5) { if isSliding($0) { slid = true } }
        #expect(!slid)
    }

    @Test func afterASlideTheSameTopRestsAWhile() {
        var simulation = snowed(depth: 26) {
            $0.avalancheChance = 1
            $0.avalancheRest = 20
        }
        // It goes at once, and is over within three seconds.
        var slid = false
        run(&simulation, for: 3) { if isSliding($0) { slid = true } }
        #expect(slid)
        #expect(!isSliding(simulation))

        // Full again straight away, it still waits.
        simulation.layDown(depth: 26)
        slid = false
        run(&simulation, for: 10) { if isSliding($0) { slid = true } }
        #expect(!slid)

        // And once it has rested it can go again.
        run(&simulation, for: 15) { if isSliding($0) { slid = true } }
        #expect(slid)
    }
}

@Suite("Snow and ice melting as the weather turns")
struct SteadyThawTests {
    @Test func whileItIsColdNothingMelts() {
        var simulation = snowed(depth: 20)
        // The ends of a fresh pile crumble for a moment; that is not melting.
        run(&simulation, for: 3)
        let before = onTheWindow(simulation)
        let deepest = simulation.deepestSnow
        var drips = 0
        run(&simulation, for: 10) { drips += $0.drainMeltDrips().count }
        #expect(isClose(simulation.deepestSnow, deepest, within: 0.01))
        #expect(isClose(onTheWindow(simulation), before, within: before * 0.01))
        #expect(drips == 0)
    }

    @Test func snowGoesDownSteadilyAndIsGoneInTheTimeTheNewWeatherAllows() {
        var simulation = snowed(depth: 20)
        run(&simulation, for: 1)
        let deepest = simulation.deepestSnow
        #expect(isClose(deepest, 20, within: 1.5))

        // Rain washes it away in half a minute.
        simulation.thawRate = Handover.thawRate(under: .rain, deepest: deepest)
        var drips: [SnowSimulation.MeltDrip] = []
        run(&simulation, for: 15) { drips += $0.drainMeltDrips() }
        #expect(isClose(simulation.deepestSnow, deepest / 2, within: 1.5))

        run(&simulation, for: 16) { drips += $0.drainMeltDrips() }
        #expect(simulation.piles[.window(1)] == nil)
        #expect(simulation.deepestSnow == 0)

        // As it melts it drips from the window's two corners onto the ground below.
        #expect(drips.count > 10)
        #expect(drips.contains { $0.start.x == 398.5 })
        #expect(drips.contains { $0.start.x == 1001.5 })
        #expect(drips.allSatisfy {
            ($0.start.x == 398.5 || $0.start.x == 1001.5) && $0.start.y == 598
                && $0.end == CGPoint(x: $0.start.x, y: 0) && $0.lands && $0.duration > 0.5
        })
    }

    @Test func iciclesGrowUnderSnowThatLiesDeepEnough() {
        var simulation = snowed(depth: 6)
        simulation.setEaves([eave])
        run(&simulation, for: 60)
        #expect(simulation.ice.totalLength > 20)
        #expect(!simulation.ice.isBare)

        // A dusting is not enough.
        var dusted = snowed(depth: 0.6)
        dusted.setEaves([eave])
        run(&dusted, for: 60)
        #expect(dusted.ice.rows.isEmpty)

        // Nor do they grow when they are switched off, or while it thaws.
        var off = snowed(depth: 6) { $0.icicles = false }
        off.setEaves([eave])
        run(&off, for: 60)
        #expect(off.ice.rows.isEmpty)
        var thawing = snowed(depth: 20)
        thawing.setEaves([eave])
        thawing.thawRate = 0.05
        run(&thawing, for: 60)
        #expect(thawing.ice.rows.isEmpty)
    }

    @Test func inAThawTheIciclesDripAndGo() {
        var simulation = snowed(depth: 20)
        simulation.setEaves([eave])
        simulation.layDownIce(share: 1)
        #expect(simulation.ice.totalLength > 100)

        simulation.thawRate = 0.2
        simulation.iceMeltRate = 2
        var drips: [IceField.Drip] = []
        run(&simulation, for: 20) { drips += $0.drainIceDrips() }
        #expect(simulation.ice.isBare)
        #expect(simulation.ice.rows.isEmpty)
        #expect(drips.count > 5)
        #expect(drips.allSatisfy { $0.start.y < 300 && $0.lands && $0.end.y == 0 })
    }

    @Test func clearingTheSnowOrSwitchingIceOffTakesTheIciclesToo() {
        var cleared = snowed(depth: 20)
        cleared.setEaves([eave])
        cleared.layDownIce(share: 1)
        cleared.thawSettled(over: 1.6)
        run(&cleared, for: 2)
        #expect(cleared.ice.isBare)

        var switched = snowed(depth: 20)
        switched.setEaves([eave])
        switched.layDownIce(share: 1)
        switched.configuration.icicles = false
        run(&switched, for: 6)
        #expect(switched.ice.isBare)
    }
}

@Suite("One weather hands over to the next")
struct HandoverRuleTests {
    @Test func snowKeepsInTheColdGoesQuicklyInRainAndSlowlyWhenItIsMild() {
        #expect(Handover.snow(under: .snow) == .keeps)
        #expect(Handover.snow(under: .hail) == .keeps)
        #expect(Handover.snow(under: .rain) == .goes(over: 30))
        for mild in [EffectKind.leaves, .sakura, .fireflies, .meteors] {
            #expect(Handover.snow(under: mild) == .goes(over: 80))
        }
    }

    @Test func itIsFreezingExactlyWhereSnowKeeps() {
        for kind in EffectKind.allCases {
            #expect(Handover.isFreezing(kind) == (Handover.snow(under: kind) == .keeps))
        }
        // The northern lights are out on bitter nights: snow keeps under them as under snow.
        #expect(EffectKind.allCases.filter(Handover.isFreezing) == [.snow, .hail, .aurora])
    }

    @Test func fogEatsSnowAndKeepsThingsWetAndAClearSkyIsMild() {
        #expect(Handover.snow(under: .fog) == .goes(over: 60))
        #expect(Handover.water(under: .fog) == .goes(over: 120))
        #expect(Handover.snow(under: .clear) == .goes(over: 80))
        #expect(Handover.water(under: .clear) == .goes(over: 40))
        #expect(Handover.snow(under: .aurora) == .keeps)
        #expect(Handover.water(under: .aurora) == .freezes(goneIn: 70))
        // Snow goes faster in fog than in dry mild air, and slower than in rain.
        let inFog = Handover.thawRate(under: .fog, deepest: 30)
        #expect(inFog > Handover.thawRate(under: .clear, deepest: 30))
        #expect(inFog < Handover.thawRate(under: .rain, deepest: 30))
        for litter in [EffectKind.leaves, .sakura] {
            for kind in [EffectKind.fog, .aurora, .clear] {
                #expect(Handover.litter(litter, under: kind) == .goes(over: 45))
            }
        }
    }

    @Test func waterKeepsInRainFreezesInTheColdAndDriesOtherwise() {
        #expect(Handover.water(under: .rain) == .keeps)
        #expect(Handover.water(under: .snow) == .freezes(goneIn: 70))
        #expect(Handover.water(under: .hail) == .freezes(goneIn: 70))
        for mild in [EffectKind.leaves, .sakura, .fireflies, .meteors] {
            #expect(Handover.water(under: mild) == .goes(over: 40))
        }
        // It freezes exactly where it is freezing.
        for kind in EffectKind.allCases {
            let freezes = if case .freezes = Handover.water(under: kind) { true } else { false }
            #expect(freezes == Handover.isFreezing(kind))
        }
    }

    @Test func fallenLeavesKeepUnderTheirOwnKindAndUnderTheFirstSnow() {
        for litter in [EffectKind.leaves, .sakura] {
            #expect(Handover.litter(litter, under: litter) == .keeps)
            #expect(Handover.litter(litter, under: .snow) == .keeps)
            // Rain and hail beat them off.
            #expect(Handover.litter(litter, under: .rain) == .goes(over: 25))
            #expect(Handover.litter(litter, under: .hail) == .goes(over: 25))
            #expect(Handover.litter(litter, under: .fireflies) == .goes(over: 45))
            #expect(Handover.litter(litter, under: .meteors) == .goes(over: 45))
        }
        // Leaves do not keep under petals, nor petals under leaves.
        #expect(Handover.litter(.leaves, under: .sakura) == .goes(over: 45))
        #expect(Handover.litter(.sakura, under: .leaves) == .goes(over: 45))
    }

    @Test func onlyWhatKeepsHasNoLifetime() {
        #expect(Aftermath.keeps.lifetime == nil)
        #expect(Aftermath.freezes(goneIn: 70).lifetime == 70)
        #expect(Aftermath.goes(over: 30).lifetime == 30)
    }

    @Test func theThawIsPacedToClearTheDeepestSnowInTime() {
        #expect(Handover.thawRate(under: .snow, deepest: 24) == 0)
        #expect(Handover.thawRate(under: .hail, deepest: 24) == 0)
        #expect(isClose(Handover.thawRate(under: .rain, deepest: 24), 0.8))
        #expect(isClose(Handover.thawRate(under: .leaves, deepest: 24), 0.3))
        #expect(Handover.thawRate(under: .rain, deepest: 0) == 0)
    }
}

@Suite("Fallen leaves hurried off by the next weather")
struct HurriedLitterTests {
    /// Twelve leaves lying on a window top, with no more falling.
    private func littered() -> DriftSimulation {
        var simulation = DriftSimulation(size: screenSize, style: .leaves, seed: 11)
        simulation.setSurfaces([ledge, ground])
        simulation.layDown(count: 12)
        simulation.intensity = 0
        return simulation
    }

    private func run(_ simulation: inout DriftSimulation, until time: CGFloat) {
        while simulation.time < time - 0.0001 { simulation.step(deltaTime: 1.0 / 20.0) }
    }

    @Test func leftAloneTheyLieWhereTheyAre() {
        var simulation = littered()
        #expect(simulation.restingCount == 12)
        run(&simulation, until: 25)
        #expect(simulation.restingCount == 12)
        #expect(simulation.restDeadline == nil)
    }

    @Test func hurriedTheyGoOneAtATimeAndAllInTime() {
        var simulation = littered()
        simulation.hurryRests(within: 20)
        #expect(simulation.restDeadline == 20)

        // None goes at the very first moment, some have gone half way through, and all by the end.
        run(&simulation, until: 1)
        #expect(simulation.restingCount == 12)
        run(&simulation, until: 10)
        #expect(simulation.restingCount > 0 && simulation.restingCount < 12)
        run(&simulation, until: 20.1)
        #expect(simulation.restingCount == 0)
    }

    @Test func whatSettlesAfterwardsIsGoneByThenToo() {
        var simulation = DriftSimulation(size: screenSize, style: .leaves, seed: 11)
        simulation.setSurfaces([ledge, ground])
        simulation.prewarm()
        simulation.hurryRests(within: 30)

        var mostResting = 0
        while simulation.time < 45 {
            simulation.step(deltaTime: 1.0 / 20.0)
            mostResting = max(mostResting, simulation.restingCount)
            // Nothing lies beyond the time it was all to be gone by, or for more than a moment after that.
            let limit = max(30, simulation.time + 1) + 0.001
            for item in simulation.items where item.isAlive {
                guard case .resting = item.state else { continue }
                #expect(item.restUntil <= limit)
            }
        }
        // Leaves did land and lie in that time: the check was not an empty one.
        #expect(mostResting > 3)
    }
}

@Suite("Rain knows which edge it lands on")
struct RainLandingEdgeTests {
    @Test func everyDropIsRoutedToTheEdgeItsLaneEndsOn() {
        var field = RainField(size: screenSize, seed: 5)
        field.setSurfaces([ledge, ground])
        #expect(field.drops.count > 100)

        var onTheWindow = 0
        var onTheGround = 0
        for drop in field.drops {
            switch drop.landsOn {
            case .window(1)?:
                onTheWindow += 1
                #expect(drop.landsOnWindows && drop.splashes)
                #expect(drop.end.y == 600 && (410...990).contains(drop.end.x))
            case .ground?:
                onTheGround += 1
                #expect(drop.splashes && drop.end.y == 0)
            case nil:
                // It left the screen without landing on anything.
                #expect(!drop.splashes)
            default:
                Issue.record("A drop landed on an edge that is not there: \(String(describing: drop.landsOn))")
            }
        }
        #expect(onTheWindow > 5)
        #expect(onTheGround > onTheWindow)
        // A drop that falls behind windows never lands on one.
        #expect(!field.drops.contains { !$0.landsOnWindows && $0.landsOn == .window(1) })
    }

    @Test func aWindowComingUnderALaneTakesItsWaterAndGivesItBackWhenItGoes() {
        var field = RainField(size: screenSize, seed: 5)
        field.setSurfaces([ground])
        #expect(!field.drops.contains { $0.landsOn == .window(1) })
        field.setSurfaces([ledge, ground])
        #expect(field.drops.contains { $0.landsOn == .window(1) })
        field.setSurfaces([ground])
        #expect(!field.drops.contains { $0.landsOn == .window(1) })
        #expect(field.drops.contains { $0.landsOn == .ground })
    }

    @Test func aLaneEndsOnTheHighestEdgeInItsWay() {
        let top = CGPoint(x: 700, y: 980)
        let onto = RainField.landingEdge(
            from: top, slant: 0, speed: 900, surfaces: [ledge, ground], size: screenSize, landsOnWindows: true
        )
        #expect(onto.owner == .window(1))
        #expect(onto.point == CGPoint(x: 700, y: 600))

        // A drop that falls behind windows goes on down to the ground.
        let behind = RainField.landingEdge(
            from: top, slant: 0, speed: 900, surfaces: [ledge, ground], size: screenSize, landsOnWindows: false
        )
        #expect(behind.owner == .ground)
        #expect(behind.point == CGPoint(x: 700, y: 0))

        // Slanting rain lands downwind of where it started.
        let slanted = RainField.landingEdge(
            from: CGPoint(x: 300, y: 980), slant: 300, speed: 900, surfaces: [ledge, ground], size: screenSize, landsOnWindows: true
        )
        #expect(slanted.owner == .window(1))
        #expect(isClose(slanted.point.x, 300 + 380.0 / 3))

        // The plainer question gives the same answer.
        let plain = RainField.landing(
            from: top, slant: 0, speed: 900, surfaces: [ledge, ground], size: screenSize, landsOnWindows: true
        )
        #expect(plain.point == onto.point)
        #expect(plain.splashes)
    }
}

@Suite("A share that moves steadily")
struct RampTests {
    @Test func itStartsHoldingStill() {
        let ramp = Ramp(0.3)
        #expect(ramp.value(at: 0) == 0.3)
        #expect(ramp.value(at: 1000) == 0.3)
        #expect(!ramp.isMoving(at: 0))
        #expect(ramp.timeLeft(at: 0) == 0)
        // A share is never less than nothing or more than the whole.
        #expect(Ramp(1.4).value(at: 0) == 1)
        #expect(Ramp(-2).value(at: 0) == 0)
        #expect(Ramp().value(at: 0) == 0)
    }

    @Test func itMovesSteadilyToWhereItIsHeadingAndStopsThere() {
        var ramp = Ramp()
        ramp.head(to: 1, fullTime: 10, at: 5)
        #expect(ramp.value(at: 0) == 0)
        #expect(ramp.value(at: 5) == 0)
        #expect(isClose(ramp.value(at: 7.5), 0.25))
        #expect(isClose(ramp.value(at: 10), 0.5))
        #expect(ramp.value(at: 15) == 1)
        #expect(ramp.value(at: 99) == 1)

        #expect(ramp.isMoving(at: 14.9))
        #expect(!ramp.isMoving(at: 15))
        #expect(isClose(ramp.timeLeft(at: 12), 3))
        #expect(ramp.timeLeft(at: 20) == 0)
        #expect(ramp.target == 1)
    }

    @Test func theNearerItIsTheSoonerItArrives() {
        var ramp = Ramp(0.75)
        ramp.head(to: 1, fullTime: 20, at: 0)
        #expect(isClose(ramp.arrival, 5))
        #expect(isClose(ramp.value(at: 2.5), 0.875))
        // Told to go where it already is, it is there.
        ramp.set(1, at: 6)
        ramp.head(to: 1, fullTime: 20, at: 6)
        #expect(!ramp.isMoving(at: 6))
    }

    @Test func turnedRoundItSetsOffFromWhereItHadGotTo() {
        var ramp = Ramp()
        ramp.head(to: 1, fullTime: 10, at: 0)
        ramp.head(to: 0, fullTime: 10, at: 4)
        #expect(isClose(ramp.value(at: 4), 0.4))
        #expect(isClose(ramp.value(at: 6), 0.2))
        #expect(isClose(ramp.arrival, 8))
        #expect(ramp.value(at: 8) == 0)
        // A different pace on the way back is the pace it goes at.
        ramp.head(to: 1, fullTime: 2, at: 8)
        #expect(isClose(ramp.value(at: 9), 0.5))
    }

    @Test func heldItStaysWhereItWas() {
        var ramp = Ramp()
        ramp.head(to: 1, fullTime: 10, at: 0)
        ramp.hold(at: 3)
        #expect(isClose(ramp.value(at: 3), 0.3))
        #expect(isClose(ramp.value(at: 100), 0.3))
        #expect(!ramp.isMoving(at: 3))
    }

    @Test func itNeverHeadsBeyondEitherEndAndNoTimeMeansAtOnce() {
        var ramp = Ramp(0.5)
        ramp.head(to: 3, fullTime: 10, at: 0)
        #expect(ramp.target == 1)
        #expect(isClose(ramp.arrival, 5))
        ramp.head(to: -1, fullTime: 0, at: 1)
        #expect(ramp.target == 0)
        #expect(ramp.value(at: 1) == 0)
        #expect(!ramp.isMoving(at: 1))
    }
}

@Suite("A snowman melting")
struct SnowmanMeltTests {
    private let stages = stride(from: CGFloat(0), through: 1, by: 0.02).map { $0 }

    @Test func unmeltedItIsWhole() {
        #expect(SnowmanMelt.height(0) == 1)
        #expect(SnowmanMelt.width(0) == 1)
        #expect(SnowmanMelt.bodyOpacity(0) == 1)
        #expect(SnowmanMelt.slushOpacity(0) == 0)
        #expect(SnowmanMelt.hatDrop(0, headHeight: 100) == 0)
        #expect(SnowmanMelt.hatTilt(0) == 0)
    }

    @Test func meltedRightDownItIsSlushWithItsHatLyingOnTop() {
        #expect(isClose(SnowmanMelt.height(1), SnowmanMelt.leastHeight))
        #expect(isClose(SnowmanMelt.width(1), 1.22))
        #expect(SnowmanMelt.bodyOpacity(1) == 0)
        #expect(SnowmanMelt.slushOpacity(1) == 1)
        // The hat has come down with the head, nearly to the ground, and tipped over.
        #expect(isClose(SnowmanMelt.hatDrop(1, headHeight: 100), 100 * (1 - SnowmanMelt.leastHeight)))
        #expect(isClose(SnowmanMelt.hatTilt(1), 0.3))
    }

    @Test func itOnlyEverSinksSpreadsAndFades() {
        for (earlier, later) in zip(stages, stages.dropFirst()) {
            #expect(SnowmanMelt.height(later) < SnowmanMelt.height(earlier))
            #expect(SnowmanMelt.width(later) > SnowmanMelt.width(earlier))
            #expect(SnowmanMelt.bodyOpacity(later) <= SnowmanMelt.bodyOpacity(earlier))
            #expect(SnowmanMelt.slushOpacity(later) >= SnowmanMelt.slushOpacity(earlier))
            #expect(SnowmanMelt.hatDrop(later, headHeight: 80) > SnowmanMelt.hatDrop(earlier, headHeight: 80))
            #expect(SnowmanMelt.hatTilt(later) >= SnowmanMelt.hatTilt(earlier))
        }
    }

    @Test func theSlushIsThereBeforeTheSnowmanHasGone() {
        // At every stage one or the other is drawn solidly: the snowman never fades to nothing
        // over bare ground.
        for stage in stages {
            #expect(max(SnowmanMelt.bodyOpacity(stage), SnowmanMelt.slushOpacity(stage)) > 0.8)
        }
        // It is still whole to look at when it stops being something to pick up or run into.
        #expect(SnowmanMelt.bodyOpacity(SnowmanMelt.slushFrom) == 1)
        #expect(SnowmanMelt.slushOpacity(SnowmanMelt.slushFrom) > 0.5)
    }

    @Test func aStageOutsideItsRangeCountsAsTheNearestEnd() {
        #expect(SnowmanMelt.height(-1) == 1)
        #expect(isClose(SnowmanMelt.height(2), SnowmanMelt.leastHeight))
        #expect(SnowmanMelt.bodyOpacity(7) == 0)
        #expect(SnowmanMelt.remainsOpacity(dried: -3) == 1)
    }

    @Test func whatIsLeftDriesUpAtTheLast() {
        #expect(SnowmanMelt.remainsOpacity(dried: 0) == 1)
        #expect(SnowmanMelt.remainsOpacity(dried: 0.55) == 1)
        #expect(SnowmanMelt.remainsOpacity(dried: 1) == 0)
        for (earlier, later) in zip(stages, stages.dropFirst()) {
            #expect(SnowmanMelt.remainsOpacity(dried: later) <= SnowmanMelt.remainsOpacity(dried: earlier))
        }
    }
}

@Suite("Snow settling on a hat")
struct SnowCapTests {
    @Test func itGathersFasterTheHarderItSnowsAndNotAtAllWhenItDoesNot() {
        #expect(SnowCap.fullTime(atIntensity: 0, base: 75) == nil)
        #expect(SnowCap.fullTime(atIntensity: 0.02, base: 75) == nil)
        #expect(SnowCap.fullTime(atIntensity: 1, base: 75) == 75)
        #expect(SnowCap.fullTime(atIntensity: 2, base: 75) == 37.5)
        // The lightest snow still gets there, and a blizzard is not instant.
        #expect(isClose(SnowCap.fullTime(atIntensity: 0.1, base: 75) ?? 0, 75 / 0.35))
        #expect(SnowCap.fullTime(atIntensity: 9, base: 75) == 30)
    }

    @Test func aPenguinIsCappedSoonerThanASnowman() {
        #expect(SnowCap.penguinTime < SnowCap.snowmanTime)
    }

    @Test func aCapGrowsTallerAndWiderAndShowsAlmostAtOnce() {
        #expect(SnowCap.height(0) == 0)
        #expect(SnowCap.height(1) == 1)
        #expect(isClose(SnowCap.width(0), 0.6))
        #expect(SnowCap.width(1) == 1)
        #expect(SnowCap.opacity(0) == 0)
        #expect(isClose(SnowCap.opacity(1.0 / 7), 1))
        #expect(SnowCap.opacity(1) == 1)
        // Shares outside the range count as the nearest end.
        #expect(SnowCap.height(3) == 1)
        #expect(SnowCap.height(-1) == 0)
        #expect(isClose(SnowCap.width(-1), 0.6))
        #expect(SnowCap.opacity(-1) == 0)
    }

    @Test func aLittleSnowFallsOffUnseenAndALotComesOffInAPuff() {
        #expect(SnowCap.leastToFall > 0)
        #expect(SnowCap.leastToFall < SnowCap.puffFrom)
        #expect(SnowCap.puffFrom < 1)
        // By the time there is enough to fall off, it can be seen.
        #expect(SnowCap.opacity(SnowCap.leastToFall) > 0.8)
    }
}
