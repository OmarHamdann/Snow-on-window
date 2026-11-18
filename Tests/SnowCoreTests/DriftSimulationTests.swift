import CoreGraphics
import Testing
@testable import SnowCore

@Suite("DriftSimulation")
struct DriftSimulationTests {
    private let size = CGSize(width: 800, height: 600)
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 800, exposed: [0...800])
    private let ledgeOwner = Surface.Owner.window(1)
    private let ledge = Surface(owner: .window(1), y: 300, originX: 200, width: 400, exposed: [210...590])

    private func makeSimulation(style: DriftStyle = .leaves, seed: UInt64 = 11) -> DriftSimulation {
        DriftSimulation(size: size, style: style, seed: seed)
    }

    private func run(_ simulation: inout DriftSimulation, seconds: Double) {
        for _ in 0..<Int(seconds * 30) { simulation.step(deltaTime: 1.0 / 30.0) }
    }

    private func resting(on owner: Surface.Owner, in simulation: DriftSimulation) -> [Int] {
        simulation.items.indices.filter {
            guard simulation.items[$0].isAlive, case let .resting(itemOwner, _) = simulation.items[$0].state else { return false }
            return itemOwner == owner
        }
    }

    /// Leaves that have been falling long enough for some to be lying on the ledge.
    private func simulationWithLeavesOnLedge() -> DriftSimulation {
        var simulation = makeSimulation()
        simulation.setSurfaces([ledge, ground])
        run(&simulation, seconds: 90)
        return simulation
    }

    // MARK: Falling and settling

    @Test func itemsDriftDownAndSettleOnTheGround() {
        var simulation = makeSimulation()
        simulation.setSurfaces([ground])
        run(&simulation, seconds: 60)

        let lying = resting(on: .ground, in: simulation)
        #expect(!lying.isEmpty)
        #expect(lying.allSatisfy { simulation.items[$0].position.y >= 0 && simulation.items[$0].position.y < 8 })
        #expect(simulation.restingCount == lying.count)
        #expect(simulation.fallingCount > 0)
        #expect(simulation.fallingCount <= simulation.targetCount)
    }

    @Test func itemsSettleOnAWindowTopOnlyWhereItIsExposed() {
        let simulation = simulationWithLeavesOnLedge()
        let lying = resting(on: ledgeOwner, in: simulation)
        #expect(!lying.isEmpty)
        #expect(lying.allSatisfy { (210...590).contains(simulation.items[$0].position.x) })
        #expect(lying.allSatisfy { abs(simulation.items[$0].position.y - 300) < 8 })
    }

    @Test func settledItemsFadeAfterAWhile() {
        var style = DriftStyle.leaves
        style.restDuration = 2...3
        var simulation = makeSimulation(style: style)
        simulation.setSurfaces([ledge, ground])
        run(&simulation, seconds: 30)
        #expect(simulation.restingCount > 0)

        // Stop new arrivals, let the air clear, then give the last to land time to fade.
        simulation.intensity = 0
        run(&simulation, seconds: 30)
        #expect(simulation.liveCount == 0)
    }

    @Test func aSurfaceHoldsOnlySoManyItems() {
        var style = DriftStyle.sakura
        style.restSpacing = 40
        style.restDuration = 10_000...10_000
        var simulation = makeSimulation(style: style)
        simulation.setSurfaces([ledge, ground])
        run(&simulation, seconds: 240)

        // 380 points of exposed edge at 40 points each.
        #expect(resting(on: ledgeOwner, in: simulation).count == 9)
        #expect(resting(on: .ground, in: simulation).count == 20)
    }

    @Test func itemsMeantForTheForegroundFallPastWindows() {
        var style = DriftStyle.leaves
        style.windowLandingChance = 0
        var simulation = makeSimulation(style: style)
        simulation.setSurfaces([ledge, ground])
        run(&simulation, seconds: 60)
        #expect(resting(on: ledgeOwner, in: simulation).isEmpty)
        #expect(!resting(on: .ground, in: simulation).isEmpty)
    }

    @Test func theDockCatchesEverythingOverIt() {
        var style = DriftStyle.leaves
        style.windowLandingChance = 0
        var simulation = makeSimulation(style: style)
        let dock = Surface(owner: .dock, y: 64, originX: 150, width: 500, exposed: [150...650])
        let sides = Surface(owner: .ground, y: 0, originX: 0, width: 800, exposed: [0...90, 710...800])
        simulation.setSurfaces([dock, sides])
        run(&simulation, seconds: 60)

        // Even with nothing settling on window tops, leaves lie on the Dock.
        #expect(!resting(on: .dock, in: simulation).isEmpty)
        #expect(resting(on: .dock, in: simulation).allSatisfy { (150...650).contains(simulation.items[$0].position.x) })
    }

    // MARK: Disturbing what has settled

    @Test func closingAWindowSendsItsItemsTumbling() {
        var simulation = simulationWithLeavesOnLedge()
        let lying = resting(on: ledgeOwner, in: simulation)
        let before = lying.map { simulation.items[$0] }
        #expect(!lying.isEmpty)

        simulation.setSurfaces([ground])

        #expect(resting(on: ledgeOwner, in: simulation).isEmpty)
        for (slot, old) in zip(lying, before) {
            let item = simulation.items[slot]
            #expect(item.isAlive && item.state == .falling)
            // It starts a new fall from exactly where it lay, and will not settle straight back.
            #expect(item.origin == old.position)
            #expect(item.generation != old.generation)
            #expect(item.ignoredOwner == ledgeOwner)
        }
    }

    @Test func nudgingAWindowShakesSomeOffAndCarriesTheRest() {
        var simulation = simulationWithLeavesOnLedge()
        let lying = resting(on: ledgeOwner, in: simulation)
        let before = lying.map { simulation.items[$0].position }
        #expect(lying.count >= 4)

        var moved = ledge
        moved.originX += 6
        moved.exposed = [216...596]
        simulation.setSurfaces([moved, ground], velocities: [ledgeOwner: CGVector(dx: 60, dy: 0)])

        let still = Set(resting(on: ledgeOwner, in: simulation))
        #expect(!still.isEmpty)
        #expect(still.count < lying.count)
        for (slot, old) in zip(lying, before) where still.contains(slot) {
            #expect(abs(simulation.items[slot].position.x - (old.x + 6)) < 0.0001)
        }
    }

    @Test func flingingAWindowShakesEverythingOff() {
        var simulation = simulationWithLeavesOnLedge()
        var moved = ledge
        moved.originX += 120
        moved.exposed = [330...710]
        simulation.setSurfaces([moved, ground], velocities: [ledgeOwner: CGVector(dx: 2400, dy: 0)])
        #expect(resting(on: ledgeOwner, in: simulation).isEmpty)
    }

    @Test func itemsUnderANewlyCoveredStretchFall() {
        var simulation = simulationWithLeavesOnLedge()
        var covered = ledge
        covered.exposed = [210...400]
        simulation.setSurfaces([covered, ground])

        let lying = resting(on: ledgeOwner, in: simulation)
        #expect(lying.allSatisfy { simulation.items[$0].position.x <= 400 })
    }

    @Test func itemsOnTheGroundAreLeftAloneWhenWindowsChange() {
        var simulation = simulationWithLeavesOnLedge()
        let before = resting(on: .ground, in: simulation)
        simulation.setSurfaces([ground])
        #expect(resting(on: .ground, in: simulation) == before)
    }

    // MARK: Paths and wind

    @Test func aFallingItemsFuturePathIsWhereItActuallyGoes() throws {
        var simulation = makeSimulation()
        simulation.prewarm()
        let high = simulation.items.firstIndex { $0.isAlive && $0.position.y > 450 }
        let slot = try #require(high)
        let path = simulation.futurePath(ofSlot: slot, interval: 0.25, maxSamples: 9)
        #expect(path.count == 9)

        for step in 1...60 {
            simulation.step(deltaTime: 1.0 / 30.0)
            guard step * 2 % 15 == 0 else { continue }
            let expected = path[step * 2 / 15]
            #expect(abs(simulation.items[slot].position.x - expected.x) < 0.000001)
            #expect(abs(simulation.items[slot].position.y - expected.y) < 0.000001)
        }
    }

    @Test func aSettledItemHasNoFuturePath() throws {
        let simulation = simulationWithLeavesOnLedge()
        let slot = try #require(resting(on: .ground, in: simulation).first)
        #expect(simulation.futurePath(ofSlot: slot, interval: 0.25).isEmpty)
    }

    @Test func changingTheWindLeavesItemsWhereTheyAreButOnANewCourse() {
        var simulation = makeSimulation(style: .sakura)
        simulation.prewarm()
        run(&simulation, seconds: 2)
        var calm = simulation
        let before = simulation.items

        simulation.setWind(120)

        for (old, new) in zip(before, simulation.items) where old.isAlive {
            #expect(old.position == new.position)
            #expect(old.generation != new.generation)
        }

        // Two seconds on, the same items are well downwind of where they would have been.
        run(&simulation, seconds: 2)
        run(&calm, seconds: 2)
        var shifts: [CGFloat] = []
        for (windy, still) in zip(simulation.items, calm.items)
        where windy.isAlive && still.isAlive && windy.birthTime <= 2.01 && still.birthTime < 2.01 && windy.variant == still.variant {
            shifts.append(windy.position.x - still.position.x)
        }
        #expect(shifts.count > 10)
        #expect(shifts.reduce(0, +) / CGFloat(shifts.count) > 150)
    }

    @Test func aStrongWindBringsItemsInFromTheUpwindSide() {
        var simulation = makeSimulation(style: .sakura)
        simulation.setWind(160)
        simulation.setSurfaces([ground])
        run(&simulation, seconds: 30)

        let fromTheSide = simulation.items.filter { $0.isAlive && $0.origin.x < 0 && $0.origin.y < 590 }
        #expect(fromTheSide.count > 5)
        // And the upwind half of the screen is not left bare.
        let upwindHalf = simulation.items.filter { $0.isAlive && $0.state == .falling && $0.position.x < 400 }
        #expect(upwindHalf.count > simulation.fallingCount / 5)
    }

    // MARK: Housekeeping

    @Test func theSameSeedGivesTheSameFall() {
        var a = makeSimulation(seed: 3)
        var b = makeSimulation(seed: 3)
        a.setSurfaces([ledge, ground])
        b.setSurfaces([ledge, ground])
        run(&a, seconds: 30)
        run(&b, seconds: 30)
        #expect(a.liveCount == b.liveCount)
        #expect(zip(a.items, b.items).allSatisfy { $0.position == $1.position && $0.state == $1.state })
    }

    @Test func intensityAndTheLimitSetHowManyAreInTheAir() {
        var simulation = makeSimulation(style: .sakura)
        let normal = simulation.targetCount
        #expect(normal == 53)
        simulation.intensity = 2
        #expect(simulation.targetCount == normal * 2)
        simulation.itemLimit = 40
        #expect(simulation.targetCount == 40)
        simulation.intensity = 0
        #expect(simulation.targetCount == 0)
    }

    @Test func resetClearsEverything() {
        var simulation = simulationWithLeavesOnLedge()
        simulation.reset()
        #expect(simulation.liveCount == 0)
        #expect(simulation.items.allSatisfy { !$0.isAlive })
        run(&simulation, seconds: 2)
        #expect(simulation.fallingCount > 0)
    }
}
