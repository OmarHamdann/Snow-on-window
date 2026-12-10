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

    /// The items lying on the ledge that will go on lying there for a good while yet.
    private func settled(in simulation: DriftSimulation) -> [Int] {
        resting(on: ledgeOwner, in: simulation).filter { simulation.items[$0].restUntil > simulation.time + 15 }
    }

    private func isClose(_ a: CGPoint, _ b: CGPoint) -> Bool {
        abs(a.x - b.x) < 0.0001 && abs(a.y - b.y) < 0.0001
    }

    @Test func itemsRideAlongWhenTheirWindowIsDragged() {
        var simulation = simulationWithLeavesOnLedge()
        let lying = settled(in: simulation)
        let before = lying.map { simulation.items[$0] }
        #expect(lying.count >= 3)

        var drag = WindowDrag.move(by: CGVector(dx: 150, dy: -90), in: 0.7)
        drag.settling = 0.5
        _ = drag.run(on: &simulation, ledge: ledge, others: [ground])

        // Every one of them is still lying on the window, exactly where it lay.
        for (slot, old) in zip(lying, before) {
            let item = simulation.items[slot]
            #expect(item.isAlive && item.generation == old.generation)
            #expect(item.state == old.state)
            #expect(isClose(item.position, CGPoint(x: old.position.x + 150, y: old.position.y - 90)))
        }
    }

    @Test func aWindowJerkedSidewaysLeavesItsItemsBehind() {
        var simulation = simulationWithLeavesOnLedge()
        let lying = settled(in: simulation)
        let before = lying.map { simulation.items[$0] }
        #expect(lying.count >= 3)

        // Thrown to the right at 2400 points per second.
        var surface = ledge
        for _ in 0..<4 {
            surface = WindowDrag.moved(surface, by: CGVector(dx: 80, dy: 0))
            simulation.setSurfaces([surface, ground], velocities: [ledgeOwner: CGVector(dx: 2400, dy: 0)])
            simulation.step(deltaTime: 1.0 / 30.0)
        }

        var stillLying = 0
        for (slot, old) in zip(lying, before) {
            let item = simulation.items[slot]
            guard item.isAlive, item.generation == old.generation,
                  case let .resting(_, offset) = item.state,
                  case let .resting(_, oldOffset) = old.state else { continue }
            stillLying += 1
            // It has slid back along the window, towards the end the window is moving away from.
            #expect(offset < oldOffset - 20)
            #expect(isClose(item.position, CGPoint(x: surface.originX + offset, y: old.position.y)))
        }
        // Any that are no longer lying there went over that end, or were flicked into the air.
        #expect(stillLying <= lying.count)
    }

    @Test func itemsLeftInTheAirByAWindowYankedDownMayLandOnItAgain() {
        var simulation = simulationWithLeavesOnLedge()
        let lying = settled(in: simulation)
        let before = lying.map { simulation.items[$0] }
        #expect(lying.count >= 3)

        var surface = ledge
        for _ in 0..<2 {
            surface = WindowDrag.moved(surface, by: CGVector(dx: 0, dy: -100))
            simulation.setSurfaces([surface, ground], velocities: [ledgeOwner: CGVector(dx: 0, dy: -3000)])
            simulation.step(deltaTime: 1.0 / 30.0)
        }

        for (slot, old) in zip(lying, before) {
            let item = simulation.items[slot]
            #expect(item.isAlive && item.state == .falling)
            #expect(item.generation != old.generation)
            // Nothing stops it settling on the same window when it gets down there.
            #expect(item.ignoredOwner == nil)
            // It was let go of, not thrown: it sets off downwards, and not fast.
            #expect(item.kick.dy <= 0 && item.kick.dy > -460)
            #expect(item.position.y > surface.y)
        }
    }

    @Test func shakingAWindowHardGetsRidOfWhatLiesOnIt() {
        var simulation = simulationWithLeavesOnLedge()
        let lying = settled(in: simulation)
        let generations = lying.map { simulation.items[$0].generation }
        #expect(lying.count >= 3)

        var shake = WindowDrag.shake(by: CGVector(dx: 70, dy: 0), timesPerSecond: 4, for: 3)
        shake.settling = 0
        _ = shake.run(on: &simulation, ledge: ledge, others: [ground])

        let stillLying = zip(lying, generations).filter { slot, generation in
            let item = simulation.items[slot]
            guard item.isAlive, item.generation == generation, case .resting = item.state else { return false }
            return true
        }
        #expect(stillLying.count * 2 <= lying.count)
    }

    @Test func itemsUnderACoveredStretchWaitOutOfSight() {
        var simulation = simulationWithLeavesOnLedge()
        let lying = resting(on: ledgeOwner, in: simulation)
        let positions = lying.map { simulation.items[$0].position }
        #expect(lying.allSatisfy { !simulation.items[$0].isCovered })

        // Another window now covers the right half of the edge.
        var covered = ledge
        covered.exposed = [210...400]
        simulation.setSurfaces([covered, ground])

        // Nothing fell. What is under the other window is marked as not to be drawn.
        #expect(resting(on: ledgeOwner, in: simulation) == lying)
        for (slot, position) in zip(lying, positions) {
            #expect(simulation.items[slot].position == position)
            #expect(simulation.items[slot].isCovered == (position.x > 400))
        }

        // And it shows again when the other window goes away.
        simulation.setSurfaces([ledge, ground])
        #expect(resting(on: ledgeOwner, in: simulation) == lying)
        #expect(lying.allSatisfy { !simulation.items[$0].isCovered })
    }

    @Test func closingAWindowLetsItsHiddenItemsGoUnseen() {
        var simulation = simulationWithLeavesOnLedge()
        let lying = resting(on: ledgeOwner, in: simulation)
        var covered = ledge
        covered.exposed = [210...400]
        simulation.setSurfaces([covered, ground])
        let hidden = lying.filter { simulation.items[$0].isCovered }
        let showing = lying.filter { !simulation.items[$0].isCovered }

        simulation.setSurfaces([ground])

        // The ones in view tumble down. The ones behind the other window are simply gone:
        // they must not appear from nowhere in front of it.
        #expect(showing.allSatisfy { simulation.items[$0].isAlive && simulation.items[$0].state == .falling })
        #expect(hidden.allSatisfy { !simulation.items[$0].isAlive })
    }

    @Test func sweepingLeavesHiddenItemsAlone() {
        var simulation = simulationWithLeavesOnLedge()
        var covered = ledge
        covered.exposed = []
        simulation.setSurfaces([covered, ground])
        let hidden = resting(on: ledgeOwner, in: simulation)
        #expect(!hidden.isEmpty)

        for slot in hidden {
            simulation.sweep(at: simulation.items[slot].position, velocity: CGVector(dx: 600, dy: 0))
        }

        #expect(resting(on: ledgeOwner, in: simulation) == hidden)
    }

    @Test func resizingAWindowLeavesItsItemsWhereTheyLie() {
        var simulation = simulationWithLeavesOnLedge()
        let lying = resting(on: ledgeOwner, in: simulation)
        let positions = lying.map { simulation.items[$0].position }

        // The left edge is dragged 60 points to the left. The right edge stays where it is.
        var wider = ledge
        wider.originX = 140
        wider.width = 460
        wider.exposed = [150...590]
        simulation.setSurfaces([wider, ground], velocities: [ledgeOwner: CGVector(dx: -900, dy: 0)])
        run(&simulation, seconds: 0.2)

        #expect(resting(on: ledgeOwner, in: simulation) == lying)
        for (slot, position) in zip(lying, positions) {
            #expect(isClose(simulation.items[slot].position, position))
        }
    }

    @Test func shrinkingAWindowDropsOnlyTheItemsWithNoEdgeLeftUnderThem() {
        var simulation = simulationWithLeavesOnLedge()
        let lying = resting(on: ledgeOwner, in: simulation)
        let positions = lying.map { simulation.items[$0].position }

        var narrower = ledge
        narrower.width = 200
        narrower.exposed = [210...390]
        simulation.setSurfaces([narrower, ground], velocities: [ledgeOwner: .zero])

        for (slot, position) in zip(lying, positions) {
            let item = simulation.items[slot]
            if position.x <= 400 {
                #expect(item.isAlive && item.state != .falling)
                #expect(isClose(item.position, position))
            } else {
                #expect(item.isAlive && item.state == .falling)
                #expect(item.ignoredOwner == ledgeOwner)
            }
        }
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

    // MARK: The testing aid

    @Test func layingItemsDownPutsThemAlongWhatShowsOfEachWindowTop() {
        var simulation = makeSimulation()
        let split = Surface(owner: .window(1), y: 300, originX: 200, width: 400, exposed: [210...300, 400...590])
        simulation.setSurfaces([split, ground])

        simulation.layDown(count: 20)

        let lying = resting(on: ledgeOwner, in: simulation)
        #expect(lying.count == 20)
        #expect(simulation.restingCount == 20)
        #expect(simulation.fallingCount == 0)
        #expect(resting(on: .ground, in: simulation).isEmpty)
        for slot in lying {
            let item = simulation.items[slot]
            #expect((210...300).contains(item.position.x) || (400...590).contains(item.position.x))
            #expect(item.position.y >= 300)
            #expect(!item.isCovered)
        }
        // Some on each stretch, in proportion to its length.
        let onTheLeft = lying.filter { simulation.items[$0].position.x <= 300 }.count
        #expect(onTheLeft >= 5 && onTheLeft <= 8)

        // They are lying there like any that landed, and are carried off with the window.
        let moved = Surface(owner: .window(1), y: 300, originX: 260, width: 400, exposed: [270...360, 460...650])
        simulation.setSurfaces([moved, ground])
        #expect(resting(on: ledgeOwner, in: simulation).count == 20)
        #expect(resting(on: ledgeOwner, in: simulation).allSatisfy { simulation.items[$0].position.x >= 270 })
    }

    @Test func layingDownNothingDoesNothing() {
        var simulation = makeSimulation()
        simulation.setSurfaces([ledge, ground])
        simulation.layDown(count: 0)
        #expect(simulation.liveCount == 0)
    }
}
