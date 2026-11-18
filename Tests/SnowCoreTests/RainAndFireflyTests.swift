import CoreGraphics
import Testing
@testable import SnowCore

@Suite("RainField")
struct RainFieldTests {
    private let size = CGSize(width: 800, height: 600)
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 800, exposed: [0...800])
    private let ledge = Surface(owner: .window(1), y: 300, originX: 200, width: 400, exposed: [210...590])

    private func landing(from start: CGPoint, slant: CGFloat = 0, surfaces: [Surface], onWindows: Bool = true) -> (point: CGPoint, splashes: Bool) {
        RainField.landing(from: start, slant: slant, speed: 900, surfaces: surfaces, size: size, landsOnWindows: onWindows)
    }

    // MARK: Where a lane ends

    @Test func aDropOverOpenGroundLandsOnIt() {
        let result = landing(from: CGPoint(x: 100, y: 620), surfaces: [ledge, ground])
        #expect(result.point == CGPoint(x: 100, y: 0))
        #expect(result.splashes)
    }

    @Test func aDropOverAWindowTopLandsOnIt() {
        let result = landing(from: CGPoint(x: 300, y: 620), surfaces: [ledge, ground])
        #expect(result.point == CGPoint(x: 300, y: 300))
        #expect(result.splashes)
    }

    @Test func aForegroundDropFallsPastTheWindowToTheGround() {
        let result = landing(from: CGPoint(x: 300, y: 620), surfaces: [ledge, ground], onWindows: false)
        #expect(result.point == CGPoint(x: 300, y: 0))
    }

    @Test func theDockCatchesEveryDropOverItEvenForegroundOnes() {
        let dock = Surface(owner: .dock, y: 64, originX: 150, width: 500, exposed: [150...650])
        let sides = Surface(owner: .ground, y: 0, originX: 0, width: 800, exposed: [0...90, 710...800])
        let result = landing(from: CGPoint(x: 400, y: 620), surfaces: [dock, sides], onWindows: false)
        #expect(result.point == CGPoint(x: 400, y: 64))
        #expect(result.splashes)
        // Between the Dock's surface and the ground beside it nothing is known to be there: no splash.
        #expect(!landing(from: CGPoint(x: 120, y: 620), surfaces: [dock, sides], onWindows: false).splashes)
    }

    @Test func aDropOverACoveredStretchOfAWindowFallsPastIt() {
        var covered = ledge
        covered.exposed = [210...250]
        #expect(landing(from: CGPoint(x: 300, y: 620), surfaces: [covered, ground]).point.y == 0)
    }

    @Test func theHighestSurfaceInTheWayWins() {
        let upper = Surface(owner: .window(2), y: 450, originX: 250, width: 200, exposed: [260...440])
        #expect(landing(from: CGPoint(x: 300, y: 620), surfaces: [ledge, upper, ground]).point.y == 450)
    }

    @Test func slantedRainLandsDownwind() {
        // Falling 600 points at 900 points a second takes two thirds of a second; at 300 sideways that is 200 points.
        let result = landing(from: CGPoint(x: 100, y: 600), slant: 300, surfaces: [ground])
        #expect(abs(result.point.x - 300) < 0.0001)
        #expect(result.point.y == 0)
    }

    @Test func slantCanCarryADropOntoAWindowItDidNotStartOver() {
        // Starts left of the window, but the wind carries it over the edge by the time it has fallen that far.
        let result = landing(from: CGPoint(x: 150, y: 600), slant: 300, surfaces: [ledge, ground])
        #expect(result.point.y == 300)
        #expect(abs(result.point.x - 250) < 0.0001)
    }

    @Test func aDropBlownOffTheSideMakesNoSplash() {
        let result = landing(from: CGPoint(x: 750, y: 600), slant: 300, surfaces: [ground])
        #expect(!result.splashes)
        #expect(result.point.y < 0)
    }

    // MARK: The field as a whole

    @Test func theNumberOfDropsFollowsTheScreenTheIntensityAndTheLimit() {
        var field = RainField(size: size, seed: 5)
        #expect(field.drops.count == 120)
        field.intensity = 2
        #expect(field.drops.count == 240)
        field.dropLimit = 50
        #expect(field.drops.count == 50)
        field.intensity = 0
        #expect(field.drops.isEmpty)
    }

    @Test func withOnlyTheGroundEveryLaneThatStaysOnScreenSplashesThere() {
        var field = RainField(size: size, seed: 5)
        field.setSurfaces([ground])
        for drop in field.drops where (0...800).contains(drop.end.x) {
            #expect(drop.end.y == 0)
            #expect(drop.splashes)
        }
        #expect(field.drops.filter(\.splashes).count > 100)
        #expect(field.drops.allSatisfy { $0.start.y > 600 && $0.fallDuration > 0.5 && $0.fallDuration < 0.9 })
    }

    @Test func openingAWindowOnlyReroutesTheLanesItIsInTheWayOf() {
        var field = RainField(size: size, seed: 5)
        field.setSurfaces([ground])
        let before = field.drops

        field.setSurfaces([ledge, ground])

        var rerouted = 0
        for (old, new) in zip(before, field.drops) {
            let isOverLedge = old.landsOnWindows && (210...590).contains(old.end.x)
            if isOverLedge {
                #expect(new.end.y == 300)
                #expect(new.revision == old.revision + 1)
                rerouted += 1
            } else {
                #expect(new == old)
            }
        }
        #expect(rerouted > 5)
    }

    @Test func setSurfacesWithNoChangeTouchesNothing() {
        var field = RainField(size: size, seed: 5)
        field.setSurfaces([ledge, ground])
        let before = field.drops
        field.setSurfaces([ledge, ground])
        #expect(field.drops == before)
    }

    @Test func windSlantsEveryLaneAndStartsThemFurtherUpwind() {
        var field = RainField(size: size, seed: 5)
        field.setSurfaces([ground])
        let calm = field.drops

        field.setSlant(300)

        #expect(field.drops.allSatisfy { $0.end.x > $0.start.x })
        #expect(zip(calm, field.drops).allSatisfy { $1.revision > $0.revision })
        // Lanes begin left of the screen so the upwind side still gets rain.
        #expect(field.drops.contains { $0.start.x < -100 })
        let onScreen = field.drops.filter { $0.splashes }
        #expect(onScreen.contains { $0.end.x < 100 })
    }

    @Test func reseedingGivesSomeDropsNewLanes() {
        var field = RainField(size: size, seed: 5)
        field.setSurfaces([ground])
        let before = field.drops
        field.reseed(10)
        let changed = zip(before, field.drops).filter { $0 != $1 }.count
        #expect(changed > 0 && changed <= 10)
        #expect(field.drops.count == before.count)
    }
}

@Suite("FireflySwarm")
struct FireflySwarmTests {
    private let size = CGSize(width: 1470, height: 956)

    @Test func theNumberFollowsTheScreenTheIntensityAndTheLimit() {
        #expect(FireflySwarm.targetCount(for: size, intensity: 1, limit: 100) == 31)
        #expect(FireflySwarm.targetCount(for: size, intensity: 2, limit: 100) == 62)
        #expect(FireflySwarm.targetCount(for: size, intensity: 2, limit: 40) == 40)
        #expect(FireflySwarm.targetCount(for: size, intensity: 0, limit: 40) == 0)
    }

    @Test func everyLoopJoinsUpWithItself() {
        var swarm = FireflySwarm(size: size, seed: 9)
        swarm.setCount(30)
        for firefly in swarm.fireflies {
            let start = firefly.position(at: 0)
            let end = firefly.position(at: firefly.period)
            #expect(abs(start.x - end.x) < 0.0001)
            #expect(abs(start.y - end.y) < 0.0001)
        }
    }

    @Test func everyLoopStaysOnTheScreen() {
        var swarm = FireflySwarm(size: size, seed: 9)
        swarm.setCount(30)
        for firefly in swarm.fireflies {
            for point in firefly.loop(samples: 200) {
                #expect(point.x >= -1 && point.x <= size.width + 1)
                #expect(point.y >= -1 && point.y <= size.height + 1)
            }
        }
    }

    @Test func aLoopIsSampledEvenlyAndClosed() {
        var swarm = FireflySwarm(size: size, seed: 9)
        swarm.setCount(1)
        let firefly = swarm.fireflies[0]
        let loop = firefly.loop(samples: 120)
        #expect(loop.count == 121)
        #expect(abs(loop[0].x - loop[120].x) < 0.0001)
        #expect(loop[30] == firefly.position(at: firefly.period / 4))
        // It really wanders rather than sitting still.
        let xs = loop.map(\.x)
        #expect(xs.max()! - xs.min()! > 100)
    }

    @Test func changingTheNumberLeavesThoseAlreadyFlyingAlone() {
        var swarm = FireflySwarm(size: size, seed: 9)
        swarm.setCount(10)
        let first = swarm.fireflies
        swarm.setCount(25)
        #expect(swarm.fireflies.count == 25)
        #expect(Array(swarm.fireflies.prefix(10)) == first)
        swarm.setCount(4)
        #expect(swarm.fireflies == Array(first.prefix(4)))
    }

    @Test func theSameSeedGivesTheSameSwarm() {
        var a = FireflySwarm(size: size, seed: 9)
        var b = FireflySwarm(size: size, seed: 9)
        a.setCount(20)
        b.setCount(20)
        #expect(a.fireflies == b.fireflies)
    }
}

@Suite("Wind")
struct WindTests {
    @Test func travelIsTheRunningTotalOfSpeed() {
        let wind = Wind(base: 40)
        // Check the formula against adding up the speed in small steps.
        var summed: CGFloat = 0
        let step: CGFloat = 0.001
        for index in 0..<20_000 { summed += wind.speed(at: (CGFloat(index) + 0.5) * step) * step }
        #expect(abs((wind.travel(at: 20) - wind.travel(at: 0)) - summed) < 0.01)
    }

    @Test func aSteadyWindWithNoGustsCarriesThingsEvenly() {
        let wind = Wind(base: 30, gustiness: 0)
        #expect(wind.speed(at: 5) == 30)
        #expect(abs(wind.travel(at: 10) - wind.travel(at: 4) - 180) < 0.0001)
    }

    @Test func moreArrivalsComeFromTheSideAsTheWindRises() {
        let size = CGSize(width: 1470, height: 956)
        let calm = Wind.sideEntryShare(drift: 0, fallSpeed: 60, size: size)
        let breeze = Wind.sideEntryShare(drift: 30, fallSpeed: 60, size: size)
        let gale = Wind.sideEntryShare(drift: -200, fallSpeed: 60, size: size)
        #expect(calm == 0)
        #expect(breeze > 0 && breeze < gale)
        #expect(gale > 0.5 && gale < 1)
    }
}
