import CoreGraphics
import Testing
@testable import SnowCore

@Suite("SnowSimulation")
struct SnowSimulationTests {
    private let size = CGSize(width: 800, height: 600)
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 800, exposed: [0...800])
    private let ledgeOwner = Surface.Owner.window(1)
    /// A window top 300 points up, 400 wide.
    private let ledge = Surface(owner: .window(1), y: 300, originX: 200, width: 400, exposed: [210...590])

    private func makeSimulation(
        seed: UInt64 = 42,
        configure: (inout SnowSimulation.Configuration) -> Void = { _ in }
    ) -> SnowSimulation {
        var configuration = SnowSimulation.Configuration()
        configure(&configuration)
        return SnowSimulation(size: size, configuration: configuration, seed: seed)
    }

    private func run(_ simulation: inout SnowSimulation, seconds: Double) {
        for _ in 0..<Int(seconds * 60) { simulation.step(deltaTime: 1.0 / 60.0) }
    }

    private func clumps(in simulation: SnowSimulation) -> [SnowParticle] {
        simulation.particles.filter { $0.isAlive && $0.kind == .clump }
    }

    private func clumpSlots(in simulation: SnowSimulation) -> Set<Int> {
        Set(simulation.particles.indices.filter {
            simulation.particles[$0].isAlive && simulation.particles[$0].kind == .clump
        })
    }

    /// A simulation that has been snowing on the ledge long enough to build a pile.
    private func simulationWithSnowOnLedge(seconds: Double = 90) -> SnowSimulation {
        var simulation = makeSimulation()
        simulation.setSurfaces([ledge, ground])
        run(&simulation, seconds: seconds)
        return simulation
    }

    /// The same, after the snowfall has stopped and everything in the air has come down.
    private func simulationWithSnowOnLedgeAndClearSky() -> SnowSimulation {
        var simulation = simulationWithSnowOnLedge(seconds: 45)
        simulation.configuration.flakeDensity = 0
        run(&simulation, seconds: 30)
        return simulation
    }

    // MARK: Falling and settling

    @Test func snowStartsFallingAndStaysWithinThePool() {
        var simulation = makeSimulation()
        simulation.setSurfaces([ground])
        var peak = 0
        for _ in 0..<1200 {
            simulation.step(deltaTime: 1.0 / 60.0)
            peak = max(peak, simulation.liveCount)
            #expect(simulation.flakeCount <= simulation.targetFlakeCount)
        }
        #expect(peak > 0)
        #expect(peak <= simulation.configuration.maxParticles)
        #expect(simulation.liveCount == simulation.particles.filter(\.isAlive).count)
    }

    @Test func snowSettlesOnTheGround() {
        var simulation = makeSimulation()
        simulation.setSurfaces([ground])
        run(&simulation, seconds: 60)
        #expect((simulation.piles[.ground]?.pile.totalArea ?? 0) > 50)
    }

    @Test func snowSettlesOnAWindowTopOnlyWhereItIsExposed() throws {
        let simulation = simulationWithSnowOnLedge()
        let state = try #require(simulation.piles[ledgeOwner])

        #expect(state.pile.totalArea > 50)
        // Local columns 0–2 and 97–99 are the rounded corners, outside the exposed stretch.
        #expect(state.pile.area(in: [0..<3, 97..<100]) == 0)
    }

    @Test func aWindowBelowAnotherStillGetsSnow() throws {
        // Two window tops stacked over the same stretch of screen.
        let upper = Surface(owner: .window(2), y: 450, originX: 200, width: 400, exposed: [210...590])
        var simulation = makeSimulation()
        simulation.setSurfaces([upper, ledge, ground])
        run(&simulation, seconds: 60)

        let upperArea = try #require(simulation.piles[.window(2)]).pile.totalArea
        let lowerArea = try #require(simulation.piles[ledgeOwner]).pile.totalArea
        #expect(upperArea > 50)
        // The lower one catches what passed the upper one: less, but a real share.
        #expect(lowerArea > upperArea * 0.3)
        #expect(lowerArea < upperArea)
    }

    @Test func flakesMeantForTheForegroundFallPastWindows() {
        var simulation = makeSimulation { $0.windowLandingChance = 0 }
        simulation.setSurfaces([ledge, ground])
        run(&simulation, seconds: 60)

        #expect((simulation.piles[ledgeOwner]?.pile.totalArea ?? 0) == 0)
        #expect((simulation.piles[.ground]?.pile.totalArea ?? 0) > 0)
    }

    @Test func pilesNeverGrowPastTheirLimit() {
        var simulation = makeSimulation { $0.flakeArea = 400 }
        simulation.setSurfaces([ledge, ground])
        run(&simulation, seconds: 120)

        let window = simulation.piles[ledgeOwner]?.pile.heights.max() ?? 0
        let floor = simulation.piles[.ground]?.pile.heights.max() ?? 0
        #expect(window > 0 && window <= simulation.configuration.windowPile.maxHeight)
        #expect(floor > 0 && floor <= simulation.configuration.groundPile.maxHeight)
    }

    // MARK: Disturbing a pile

    @Test func closingAWindowDropsAllItsSnow() {
        var simulation = simulationWithSnowOnLedge()
        let alreadyFalling = clumpSlots(in: simulation)

        simulation.setSurfaces([ground])

        #expect(simulation.piles[ledgeOwner] == nil)
        let fresh = clumpSlots(in: simulation).subtracting(alreadyFalling).map { simulation.particles[$0] }
        #expect(!fresh.isEmpty)
        #expect(fresh.allSatisfy { $0.ignoredOwner == ledgeOwner })
        // The snow starts from where the pile sat, not from the top of the screen.
        #expect(fresh.allSatisfy { $0.position.y >= 299 && $0.position.y <= 335 })
        #expect(fresh.allSatisfy { $0.position.x >= 195 && $0.position.x <= 605 })
    }

    @Test func snowThatFellOffEndsUpOnTheGround() {
        var simulation = simulationWithSnowOnLedgeAndClearSky()
        #expect(simulation.liveCount == 0)
        let groundBefore = simulation.piles[.ground]?.pile.totalArea ?? 0
        let onLedge = simulation.piles[ledgeOwner]?.pile.totalArea ?? 0
        #expect(onLedge > 50)

        // With nothing else falling, whatever the ground gains is the snow from the ledge.
        simulation.setSurfaces([ground])
        run(&simulation, seconds: 6)

        let expected = onLedge * simulation.configuration.groundAreaFactor
        let gained = (simulation.piles[.ground]?.pile.totalArea ?? 0) - groundBefore
        #expect(gained > expected * 0.85)
        #expect(gained < expected * 1.02)
        #expect(simulation.liveCount == 0)
    }

    @Test func nudgingAWindowShakesOffSomeSnowAndCarriesTheRest() throws {
        var simulation = simulationWithSnowOnLedge()
        let before = try #require(simulation.piles[ledgeOwner]).pile.totalArea

        var moved = ledge
        moved.originX += 6
        moved.exposed = [216...596]
        simulation.setSurfaces([moved, ground], velocities: [ledgeOwner: CGVector(dx: 60, dy: 0)])

        let state = try #require(simulation.piles[ledgeOwner])
        #expect(state.pile.totalArea < before * 0.75)
        #expect(state.pile.totalArea > before * 0.4)
        #expect(state.surface.originX == 206)
        #expect(!clumps(in: simulation).isEmpty)
    }

    @Test func flingingAWindowThrowsAllTheSnowTheWayItWasMoving() throws {
        var simulation = simulationWithSnowOnLedge()
        let alreadyFalling = clumpSlots(in: simulation)

        var moved = ledge
        moved.originX += 120
        moved.exposed = [330...710]
        simulation.setSurfaces([moved, ground], velocities: [ledgeOwner: CGVector(dx: 2400, dy: 0)])

        #expect(try #require(simulation.piles[ledgeOwner]).pile.isEmpty)
        let thrown = clumpSlots(in: simulation).subtracting(alreadyFalling).map { simulation.particles[$0] }
        #expect(!thrown.isEmpty)
        let meanSpeed = thrown.reduce(0) { $0 + $1.velocity.dx } / CGFloat(thrown.count)
        #expect(meanSpeed > 300)
    }

    @Test func resizingAWindowDropsItsSnow() throws {
        var simulation = simulationWithSnowOnLedge()

        var wider = ledge
        wider.width = 520
        wider.exposed = [210...710]
        simulation.setSurfaces([wider, ground], velocities: [ledgeOwner: .zero])

        let state = try #require(simulation.piles[ledgeOwner])
        #expect(state.pile.isEmpty)
        #expect(state.pile.columnCount == 130)
    }

    @Test func snowUnderANewlyCoveredStretchFalls() throws {
        var simulation = simulationWithSnowOnLedge()
        let before = try #require(simulation.piles[ledgeOwner]).pile

        // Another window now covers the right half of the edge.
        var covered = ledge
        covered.exposed = [210...400]
        simulation.setSurfaces([covered, ground])

        let after = try #require(simulation.piles[ledgeOwner]).pile
        #expect(after.area(in: [50..<100]) == 0)
        #expect(abs(after.area(in: [0..<50]) - before.area(in: [0..<50])) < 0.01)
        #expect(!clumps(in: simulation).isEmpty)
    }

    @Test func snowDoesNotLandBackOnTheWindowItFellFrom() throws {
        var simulation = simulationWithSnowOnLedgeAndClearSky()

        // Drag the window quickly downward: its snow is left hanging above the new top edge.
        var lowered = ledge
        lowered.y -= 40
        simulation.setSurfaces([lowered, ground], velocities: [ledgeOwner: CGVector(dx: 0, dy: -2400)])
        #expect(try #require(simulation.piles[ledgeOwner]).pile.isEmpty)
        #expect(!clumps(in: simulation).isEmpty)

        // The clumps fall straight through the edge they came from and reach the ground.
        run(&simulation, seconds: 6)
        #expect(try #require(simulation.piles[ledgeOwner]).pile.isEmpty)
        #expect(simulation.liveCount == 0)
    }

    // MARK: Paths

    @Test func aParticleIsInTheSamePlaceHoweverOftenTheSnowIsStepped() {
        var fine = makeSimulation()
        var coarse = makeSimulation()
        fine.prewarm()
        coarse.prewarm()

        for _ in 0..<120 { fine.step(deltaTime: 1.0 / 60.0) }
        for _ in 0..<40 { coarse.step(deltaTime: 1.0 / 20.0) }

        // Flakes that were in the air from the start and are still falling in both runs.
        var compared = 0
        for (a, b) in zip(fine.particles, coarse.particles)
        where a.isAlive && b.isAlive && a.generation == b.generation && a.birthTime == 0 && b.birthTime == 0 {
            #expect(abs(a.position.x - b.position.x) < 0.000001)
            #expect(abs(a.position.y - b.position.y) < 0.000001)
            compared += 1
        }
        #expect(compared > 50)
    }

    @Test func aFlakesFuturePathIsWhereItActuallyGoes() throws {
        var simulation = makeSimulation()
        simulation.prewarm()
        // A flake high enough to still be falling two seconds from now.
        let highFlake = simulation.particles.firstIndex { $0.isAlive && $0.position.y > 400 }
        let slot = try #require(highFlake)
        let path = simulation.futurePath(ofSlot: slot, interval: 0.25, maxSamples: 9)
        #expect(path.count == 9)
        #expect(path[0] == simulation.particles[slot].position)

        for step in 1...120 {
            simulation.step(deltaTime: 1.0 / 60.0)
            guard step % 15 == 0 else { continue }
            let expected = path[step / 15]
            let actual = simulation.particles[slot].position
            #expect(abs(actual.x - expected.x) < 0.000001)
            #expect(abs(actual.y - expected.y) < 0.000001)
        }
    }

    @Test func aClumpsFuturePathIsWhereItActuallyGoes() throws {
        var simulation = simulationWithSnowOnLedgeAndClearSky()
        simulation.setSurfaces([ground])
        let clump = simulation.particles.firstIndex { $0.isAlive && $0.kind == .clump }
        let slot = try #require(clump)
        let path = simulation.futurePath(ofSlot: slot, interval: 1.0 / 30.0, maxSamples: 10)
        #expect(path.count == 10)

        for step in 1...9 {
            simulation.step(deltaTime: 1.0 / 30.0)
            let actual = simulation.particles[slot].position
            #expect(abs(actual.x - path[step].x) < 0.000001)
            #expect(abs(actual.y - path[step].y) < 0.000001)
        }
        // It is falling, and picking up speed as it goes.
        #expect(path[9].y < path[0].y)
        #expect(path[8].y - path[9].y > path[0].y - path[1].y)
    }

    @Test func aFuturePathRunsUntilTheParticleLeavesTheScreen() throws {
        var simulation = makeSimulation()
        simulation.prewarm()
        let anyFlake = simulation.particles.firstIndex(where: \.isAlive)
        let slot = try #require(anyFlake)
        let path = simulation.futurePath(ofSlot: slot, interval: 0.25)

        let last = try #require(path.last)
        let leftTheScreen = last.y < 0 || last.x < 0 || last.x > size.width
        #expect(leftTheScreen)
        // Everything before the last point is still on or near the screen.
        #expect(path.dropLast().allSatisfy { $0.y >= -10 })
        #expect(path.count < 200)
    }

    @Test func aDeadParticleHasNoFuturePath() {
        let simulation = makeSimulation()
        #expect(simulation.futurePath(ofSlot: 0, interval: 0.25).isEmpty)
    }

    // MARK: Wind

    @Test func changingTheWindLeavesFlakesWhereTheyAreButOnANewCourse() {
        var simulation = makeSimulation()
        simulation.prewarm()
        run(&simulation, seconds: 2)
        let before = simulation.particles

        simulation.setWind(120)

        for (old, new) in zip(before, simulation.particles) where old.isAlive {
            #expect(old.position == new.position)
            // A new generation tells the renderer to hand the system a new path.
            #expect(old.generation != new.generation)
        }
        // Stepping on from here is smooth: no flake jumps.
        simulation.step(deltaTime: 1.0 / 30.0)
        for (old, new) in zip(before, simulation.particles) where old.isAlive && new.isAlive && new.birthTime <= 2.01 {
            #expect(abs(new.position.x - old.position.x) < 12)
        }
    }

    @Test func settingTheSameWindAgainChangesNothing() {
        var simulation = makeSimulation()
        simulation.prewarm()
        simulation.setWind(40)
        let generations = simulation.particles.map(\.generation)
        simulation.setWind(40)
        #expect(simulation.particles.map(\.generation) == generations)
    }

    @Test func aStrongWindBringsFlakesInFromTheUpwindSide() {
        var simulation = makeSimulation()
        simulation.setWind(-160)
        simulation.setSurfaces([ground])
        run(&simulation, seconds: 30)

        let fromTheSide = simulation.particles.filter { $0.isAlive && $0.kind == .flake && $0.origin.x > size.width && $0.origin.y < 590 }
        #expect(fromTheSide.count > 10)
        let upwindHalf = simulation.particles.filter { $0.isAlive && $0.position.x > 400 }
        #expect(upwindHalf.count > simulation.liveCount / 4)
    }

    // MARK: Density

    @Test func halfIntensityMeansHalfTheFlakes() {
        var simulation = makeSimulation()
        let full = simulation.targetFlakeCount
        simulation.configuration.intensity = 0.5
        #expect(simulation.targetFlakeCount == full / 2)
        simulation.configuration.intensity = 0
        #expect(simulation.targetFlakeCount == 0)
    }

    @Test func theFlakeLimitCapsABigScreen() {
        var simulation = SnowSimulation(size: CGSize(width: 5120, height: 2880), seed: 1)
        #expect(simulation.targetFlakeCount == simulation.configuration.flakeLimit)
        simulation.configuration.flakeLimit = 120
        #expect(simulation.targetFlakeCount == 120)

        simulation.setSurfaces([ground])
        var peak = 0
        for _ in 0..<1800 {
            simulation.step(deltaTime: 1.0 / 30.0)
            peak = max(peak, simulation.flakeCount)
        }
        #expect(peak > 60 && peak <= 120)
    }

    @Test func loweringTheIntensityThinsTheSnowOut() {
        var simulation = makeSimulation()
        simulation.setSurfaces([ground])
        simulation.prewarm()
        run(&simulation, seconds: 20)
        let before = simulation.flakeCount

        simulation.configuration.intensity = 0.5
        run(&simulation, seconds: 40)

        // Flakes already in the air are left to land; new ones arrive at half the rate.
        #expect(simulation.flakeCount <= simulation.targetFlakeCount)
        #expect(simulation.flakeCount < before)
        #expect(simulation.flakeCount > 0)
    }

    @Test func runningAtThirtyFramesASecondBehavesLikeSixty() {
        // The app now draws 30 frames a second; the snow must fall and settle at the same rate.
        var smooth = makeSimulation()
        var coarse = makeSimulation()
        smooth.setSurfaces([ledge, ground])
        coarse.setSurfaces([ledge, ground])
        for _ in 0..<3600 { smooth.step(deltaTime: 1.0 / 60.0) }
        for _ in 0..<1800 { coarse.step(deltaTime: 1.0 / 30.0) }

        let a = smooth.totalPileArea
        let b = coarse.totalPileArea
        #expect(a > 500)
        #expect(abs(a - b) / a < 0.2)
    }

    // MARK: Housekeeping

    @Test func theSameSeedGivesTheSameSnowfall() {
        var a = makeSimulation(seed: 7)
        var b = makeSimulation(seed: 7)
        a.setSurfaces([ledge, ground])
        b.setSurfaces([ledge, ground])
        run(&a, seconds: 20)
        run(&b, seconds: 20)

        #expect(a.liveCount == b.liveCount)
        #expect(a.totalPileArea == b.totalPileArea)
        #expect(zip(a.particles, b.particles).allSatisfy { $0.position == $1.position && $0.isAlive == $1.isAlive })
    }

    @Test func differentSeedsGiveDifferentSnowfall() {
        var a = makeSimulation(seed: 7)
        var b = makeSimulation(seed: 8)
        run(&a, seconds: 5)
        run(&b, seconds: 5)
        #expect(!zip(a.particles, b.particles).allSatisfy { $0.position == $1.position })
    }

    @Test func prewarmFillsTheSkyAtOnce() {
        var simulation = makeSimulation()
        simulation.prewarm()
        #expect(simulation.flakeCount == simulation.targetFlakeCount * 7 / 10)
        let heights = simulation.particles.filter(\.isAlive).map(\.position.y)
        #expect(heights.min()! < 200 && heights.max()! > 400)
    }

    @Test func resetClearsEverything() {
        var simulation = simulationWithSnowOnLedge()
        simulation.reset()
        #expect(simulation.liveCount == 0)
        #expect(simulation.flakeCount == 0)
        #expect(simulation.piles.isEmpty)
        #expect(simulation.particles.allSatisfy { !$0.isAlive })

        // And it can start again afterwards.
        run(&simulation, seconds: 2)
        #expect(simulation.liveCount > 0)
    }

    @Test func aSlotReusedByANewParticleGetsANewGeneration() {
        var simulation = makeSimulation()
        simulation.setSurfaces([ground])
        run(&simulation, seconds: 1)
        let slot = simulation.particles.firstIndex(where: \.isAlive)!
        let generation = simulation.particles[slot].generation

        simulation.reset()
        run(&simulation, seconds: 30)

        #expect(simulation.particles[slot].generation > generation)
    }

    @Test func aLongPauseIsTakenAsOneShortStep() {
        var simulation = makeSimulation()
        simulation.prewarm()
        let before = simulation.particles

        // E.g. the first frame after the Mac wakes: flakes must not jump down the screen.
        simulation.step(deltaTime: 30)

        let fastestFlake: CGFloat = 34 + 70 + 6
        for (old, new) in zip(before, simulation.particles)
        where old.isAlive && new.isAlive && old.generation == new.generation {
            #expect(old.position.y - new.position.y <= fastestFlake / 20 + 0.001)
        }
    }
}
