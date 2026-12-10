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

    // MARK: Snow on a window that moves

    /// The ledge with its resting stretch marked, as the app passes it: the edge less its corners.
    private var cornered: Surface {
        Surface(owner: ledgeOwner, y: 300, originX: 200, width: 400, exposed: [210...590], ledge: 210...590)
    }

    /// Snow lying a hand deep along the ledge, under a clear sky, with nothing in the air.
    private func simulationWithSnowLaidOnLedge(
        configure: (inout SnowSimulation.Configuration) -> Void = { _ in }
    ) -> SnowSimulation {
        var simulation = makeSimulation {
            $0.flakeDensity = 0
            configure(&$0)
        }
        simulation.setSurfaces([cornered, ground])
        simulation.layDown(depth: 12)
        // The ends slump to their natural shape and what spills from them reaches the ground.
        run(&simulation, seconds: 6)
        precondition(simulation.liveCount == 0)
        return simulation
    }

    private func snow(on owner: Surface.Owner, in simulation: SnowSimulation) -> CGFloat {
        simulation.piles[owner]?.pile.totalArea ?? 0
    }

    /// Carries the ledge along at a steady `velocity`, read once a step, and leaves it where it gets to.
    private func carry(
        _ surface: Surface, at velocity: CGVector, steps: Int, in simulation: inout SnowSimulation
    ) -> Surface {
        var surface = surface
        for _ in 0..<steps {
            surface = WindowDrag.moved(surface, by: CGVector(dx: velocity.dx / 30, dy: velocity.dy / 30))
            simulation.setSurfaces([surface, ground], velocities: [ledgeOwner: velocity])
            simulation.step(deltaTime: 1.0 / 30.0)
        }
        return surface
    }

    /// Steps on with the windows left alone. `watch` sees the simulation after every step.
    private func wait(_ seconds: Double, in simulation: inout SnowSimulation, watch: (SnowSimulation) -> Void) {
        for _ in 0..<Int(seconds * 30) {
            simulation.step(deltaTime: 1.0 / 30.0)
            watch(simulation)
        }
    }

    @Test func aWindowDraggedAtAnEverydayPaceKeepsAllItsSnow() throws {
        var simulation = simulationWithSnowLaidOnLedge()
        let before = try #require(simulation.piles[ledgeOwner]).pile

        var airborne = 0
        let drag = WindowDrag.move(by: CGVector(dx: 180, dy: -120), in: 0.7)
        let moved = drag.run(on: &simulation, ledge: cornered, others: [ground]) { simulation, _ in
            airborne = max(airborne, simulation.liveCount)
        }

        let state = try #require(simulation.piles[ledgeOwner])
        // Not a flake of it fell, and it lies on the window exactly as it did.
        #expect(airborne == 0)
        #expect(state.pile.heights == before.heights)
        #expect(state.surface == moved)
        #expect(moved.originX == 380 && moved.y == 180)
    }

    @Test func howFarAWindowGoesMakesNoDifferenceOnlyHowHardItIsJerked() throws {
        var simulation = simulationWithSnowLaidOnLedge()
        let before = snow(on: ledgeOwner, in: simulation)

        // Right across the scene and back, three times over, never hurrying.
        for _ in 0..<3 {
            let there = WindowDrag.move(by: CGVector(dx: 190, dy: 0), in: 0.9)
            let far = there.run(on: &simulation, ledge: cornered, others: [ground])
            var back = WindowDrag.move(by: CGVector(dx: -190, dy: 0), in: 0.9)
            back.settling = 0.5
            _ = back.run(on: &simulation, ledge: far, others: [ground])
        }

        #expect(snow(on: ledgeOwner, in: simulation) == before)
    }

    @Test func aWindowJerkedSidewaysLeavesItsSnowBehindToSlideOffTheTrailingEnd() throws {
        // With nothing shaken loose, whatever comes off has slid off an end.
        var simulation = simulationWithSnowLaidOnLedge { $0.maxLooseRate = 0 }
        let before = snow(on: ledgeOwner, in: simulation)

        // The window is thrown to the right at 2400 points per second, and keeps going.
        var surface = cornered
        var fresh: [SnowParticle] = []
        for _ in 0..<5 {
            surface = WindowDrag.moved(surface, by: CGVector(dx: 80, dy: 0))
            simulation.setSurfaces([surface, ground], velocities: [ledgeOwner: CGVector(dx: 2400, dy: 0)])
            let known = clumpSlots(in: simulation)
            simulation.step(deltaTime: 1.0 / 30.0)
            for slot in clumpSlots(in: simulation).subtracting(known) {
                let clump = simulation.particles[slot]
                fresh.append(clump)
                // Off the left end, the end the window is moving away from.
                #expect(clump.origin.x < surface.exposed[0].lowerBound + 4)
                // Dropping off the end, or still going the way the window went but nothing like
                // as fast: it was left behind.
                #expect(clump.velocity.dx > -60 && clump.velocity.dx < 1500)
            }
        }

        #expect(!fresh.isEmpty)
        let state = try #require(simulation.piles[ledgeOwner])
        #expect(state.isInMotion)
        #expect(state.pile.totalArea < before * 0.97)
        #expect(state.pile.totalArea > before * 0.3)
        // The far end of the ledge has been bared: the snow is that much further back along it.
        #expect(state.pile.area(in: [130..<147]) == 0)
    }

    @Test func aWindowStoppedDeadSlidesItsSnowOffTheFront() throws {
        var simulation = simulationWithSnowLaidOnLedge {
            $0.maxLooseRate = 0
            $0.grip = RestingLoad.Grip(holding: 6000, sliding: 4500, clinging: 6000)
        }
        let before = snow(on: ledgeOwner, in: simulation)

        // Brought up to speed gently, moving left, so that nothing slips on the way.
        var surface = cornered
        for speed in stride(from: CGFloat(100), through: 900, by: 100) {
            surface = carry(surface, at: CGVector(dx: -speed, dy: 0), steps: 1, in: &simulation)
        }
        surface = carry(surface, at: CGVector(dx: -900, dy: 0), steps: 1, in: &simulation)
        #expect(snow(on: ledgeOwner, in: simulation) == before)
        #expect(simulation.liveCount == 0)

        // And then it simply stops.
        var fresh: [Int: SnowParticle] = [:]
        wait(1, in: &simulation) { simulation in
            for slot in simulation.particles.indices where simulation.particles[slot].isAlive {
                fresh[slot] = simulation.particles[slot]
            }
        }

        // The snow carried on the way the window had been going, and went off that end of it.
        let after = snow(on: ledgeOwner, in: simulation)
        #expect(after < before * 0.97)
        #expect(after > before * 0.5)
        #expect(!fresh.isEmpty)
        #expect(fresh.values.allSatisfy { $0.origin.x < surface.exposed[0].lowerBound + 4 })
        #expect(fresh.values.allSatisfy { $0.velocity.dx < 30 })
    }

    @Test func aWindowThatHasComeToRestIsNoLongerCarried() throws {
        var simulation = simulationWithSnowLaidOnLedge()
        var drag = WindowDrag.move(by: CGVector(dx: 150, dy: 0), in: 0.5)
        drag.settling = 0
        let moved = drag.run(on: &simulation, ledge: cornered, others: [ground])
        #expect(try #require(simulation.piles[ledgeOwner]).isInMotion)

        run(&simulation, seconds: 1)

        let state = try #require(simulation.piles[ledgeOwner])
        #expect(!state.isInMotion)
        #expect(state.load.isAtRest)
        #expect(state.surface == moved)
    }

    @Test func snowLeftHangingByAWindowYankedDownComesBackDownOnIt() throws {
        var simulation = simulationWithSnowLaidOnLedge()
        let before = snow(on: ledgeOwner, in: simulation)

        var least = before
        var most = 0
        var highest: CGFloat = 0
        let drag = WindowDrag.move(by: CGVector(dx: 0, dy: -220), in: 0.16)
        let lowered = drag.run(on: &simulation, ledge: cornered, others: [ground]) { simulation, _ in
            least = min(least, simulation.piles[.window(1)]?.pile.totalArea ?? 0)
            let hanging = simulation.particles.filter { $0.isAlive && $0.kind == .clump }
            most = max(most, hanging.count)
            highest = max(highest, hanging.map(\.position.y).max() ?? 0)
        }

        // A good part of the pile was left in the air, well above where the window ended up.
        #expect(least < before * 0.8)
        #expect(most > 20)
        #expect(highest > lowered.y + 60)
        // And nearly all of it came down on the window again.
        #expect(snow(on: ledgeOwner, in: simulation) > before * 0.95)
        #expect(simulation.liveCount == 0)
    }

    @Test func aWindowStoppedOnItsWayUpTossesItsSnowWhichLandsBack() throws {
        var simulation = simulationWithSnowLaidOnLedge()
        let before = snow(on: ledgeOwner, in: simulation)

        // Going up at 1800 points per second until the very last reading, then not at all.
        let raised = carry(cornered, at: CGVector(dx: 0, dy: 1800), steps: 4, in: &simulation)
        #expect(snow(on: ledgeOwner, in: simulation) == before)

        var least = before
        var highest: CGFloat = 0
        wait(3, in: &simulation) { simulation in
            least = min(least, simulation.piles[.window(1)]?.pile.totalArea ?? 0)
            for clump in simulation.particles where clump.isAlive && clump.kind == .clump {
                highest = max(highest, clump.position.y)
            }
        }

        #expect(least < before * 0.9)
        // A hop above the window, not a fountain.
        #expect(highest > raised.y + 15)
        #expect(highest < raised.y + 100)
        #expect(snow(on: ledgeOwner, in: simulation) > before * 0.95)
        #expect(simulation.liveCount == 0)
    }

    @Test func aWindowComingUpCatchesTheSnowItComesUpUnder() throws {
        var simulation = simulationWithSnowLaidOnLedge()
        let before = snow(on: ledgeOwner, in: simulation)

        // Yanked down, leaving most of its snow in the air.
        var down = WindowDrag.move(by: CGVector(dx: 0, dy: -220), in: 0.16)
        down.settling = 0
        _ = down.run(on: &simulation, ledge: cornered, others: [ground])
        #expect(snow(on: ledgeOwner, in: simulation) < before * 0.8)
        #expect(!clumps(in: simulation).isEmpty)

        // And straight back up through it, to above where it started.
        var raised = cornered
        raised.y += 30
        simulation.setSurfaces([raised, ground], velocities: [ledgeOwner: CGVector(dx: 0, dy: 6000)])

        // Whatever was in the air over the window is lying on it again.
        #expect(snow(on: ledgeOwner, in: simulation) > before * 0.9)
        let stillOverIt = clumps(in: simulation).filter { $0.position.x > 210 && $0.position.x < 590 }
        #expect(stillOverIt.allSatisfy { $0.position.y > raised.y })
    }

    @Test func aLotOfSnowComingDownAtOnceAllSettles() throws {
        var simulation = simulationWithSnowLaidOnLedge()
        let before = snow(on: ledgeOwner, in: simulation)

        // Stopped hard enough to throw most of the pile into the air together.
        _ = carry(cornered, at: CGVector(dx: 0, dy: 2400), steps: 3, in: &simulation)
        var least = before
        wait(3, in: &simulation) { simulation in
            least = min(least, simulation.piles[.window(1)]?.pile.totalArea ?? 0)
        }

        #expect(least < before * 0.5)
        // The pile rises to meet the last of it, and none of it slips through.
        #expect(snow(on: ledgeOwner, in: simulation) > before * 0.95)
    }

    // MARK: Snow on a window that changes

    @Test func resizingAWindowKeepsItsSnowWhereTheEdgeStillIs() throws {
        var simulation = simulationWithSnowOnLedge()
        let before = try #require(simulation.piles[ledgeOwner]).pile
        let alreadyFalling = clumpSlots(in: simulation)

        var wider = ledge
        wider.width = 520
        wider.exposed = [210...710]
        simulation.setSurfaces([wider, ground], velocities: [ledgeOwner: .zero])

        let state = try #require(simulation.piles[ledgeOwner])
        #expect(state.pile.columnCount == 130)
        #expect(Array(state.pile.heights[0..<100]) == before.heights)
        #expect(clumpSlots(in: simulation).subtracting(alreadyFalling).isEmpty)
    }

    @Test func shrinkingAWindowDropsOnlyTheSnowWithNoEdgeLeftUnderIt() throws {
        var simulation = simulationWithSnowOnLedge()
        let before = try #require(simulation.piles[ledgeOwner]).pile
        let alreadyFalling = clumpSlots(in: simulation)

        var narrower = ledge
        narrower.width = 240
        narrower.exposed = [210...430]
        simulation.setSurfaces([narrower, ground], velocities: [ledgeOwner: .zero])

        let state = try #require(simulation.piles[ledgeOwner])
        #expect(state.pile.columnCount == 60)
        #expect(state.pile.heights == Array(before.heights[0..<60]))
        let fresh = clumpSlots(in: simulation).subtracting(alreadyFalling).map { simulation.particles[$0] }
        #expect(!fresh.isEmpty)
        // It falls from beyond the new end of the window, and will not land on the window again.
        #expect(fresh.allSatisfy { $0.position.x > 436 && $0.ignoredOwner == ledgeOwner })
    }

    @Test func draggingAWindowsLeftEdgeLeavesTheSnowWhereItIsOnTheScreen() throws {
        var simulation = simulationWithSnowOnLedge()
        let before = try #require(simulation.piles[ledgeOwner]).pile

        // The left edge is dragged 60 points to the right. The right edge stays where it is.
        var trimmed = ledge
        trimmed.originX = 260
        trimmed.width = 340
        trimmed.exposed = [270...590]
        simulation.setSurfaces([trimmed, ground], velocities: [ledgeOwner: CGVector(dx: 900, dy: 0)])

        let state = try #require(simulation.piles[ledgeOwner])
        #expect(state.pile.columnCount == 85)
        for index in 0..<85 { #expect(state.pile.heights[index] == before.heights[index + 15]) }
        // Only a change of length: nothing was jerked from under the snow.
        #expect(state.load.isAtRest)
        run(&simulation, seconds: 0.2)
        #expect(try #require(simulation.piles[ledgeOwner]).load.isAtRest)
    }

    @Test func snowUnderACoveredStretchStaysAndWaits() throws {
        var simulation = simulationWithSnowLaidOnLedge()
        let before = try #require(simulation.piles[ledgeOwner]).pile

        // Another window now covers the right half of the edge.
        var covered = cornered
        covered.exposed = [210...400]
        simulation.setSurfaces([covered, ground])
        run(&simulation, seconds: 5)

        // Nothing fell, not even where the snow now ends in mid-air against the other window.
        var state = try #require(simulation.piles[ledgeOwner])
        #expect(state.pile.heights == before.heights)
        #expect(simulation.liveCount == 0)

        // And it is all still there when the other window goes away.
        simulation.setSurfaces([cornered, ground])
        run(&simulation, seconds: 2)
        state = try #require(simulation.piles[ledgeOwner])
        #expect(state.pile.heights == before.heights)
    }

    @Test func nothingLandsOnAStretchThatIsCovered() throws {
        var simulation = simulationWithSnowOnLedge(seconds: 30)
        var covered = ledge
        covered.exposed = [210...400]
        simulation.setSurfaces([covered, ground])
        let state = try #require(simulation.piles[ledgeOwner])
        let hidden = state.pile.area(in: [50..<100])
        let showing = state.pile.area(in: [0..<50])

        run(&simulation, seconds: 30)

        let after = try #require(simulation.piles[ledgeOwner]).pile
        #expect(after.area(in: [50..<100]) == hidden)
        #expect(after.area(in: [0..<50]) > showing)
    }

    @Test func aWindowWhollyBehindAnotherKeepsItsSnow() throws {
        var simulation = simulationWithSnowOnLedge(seconds: 30)
        let before = try #require(simulation.piles[ledgeOwner]).pile

        var buried = ledge
        buried.exposed = []
        simulation.setSurfaces([buried, ground])
        run(&simulation, seconds: 20)

        #expect(try #require(simulation.piles[ledgeOwner]).pile.heights == before.heights)
    }

    @Test func closingAWindowDropsOnlyTheSnowThatCouldBeSeen() throws {
        var simulation = simulationWithSnowLaidOnLedge()
        var covered = cornered
        covered.exposed = [210...400]
        simulation.setSurfaces([covered, ground])

        simulation.setSurfaces([ground])

        #expect(simulation.piles[ledgeOwner] == nil)
        let falling = clumps(in: simulation)
        #expect(!falling.isEmpty)
        #expect(falling.allSatisfy { $0.position.x < 406 })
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
