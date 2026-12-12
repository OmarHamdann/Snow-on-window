import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 1470, exposed: [0...1470])

@Suite("SnowballBurst")
struct SnowballBurstTests {
    private func pieces(radius: CGFloat = 14, velocity: CGVector, onAnEdge: Bool, seed: UInt64 = 3) -> [SnowballBurst.Piece] {
        var generator = SeededGenerator(seed: seed)
        return SnowballBurst.pieces(radius: radius, velocity: velocity, onAnEdge: onAnEdge, using: &generator)
    }

    @Test func theSnowInABallIsWhatItShowsFromTheSide() {
        #expect(abs(SnowballBurst.snow(inBallOfRadius: 10) - 314.159) < 0.01)
        #expect(SnowballBurst.snow(inBallOfRadius: 30) > SnowballBurst.snow(inBallOfRadius: 29))
    }

    @Test func thePiecesShareOutAllTheSnowAndNoMore() {
        for radius in [CGFloat(5), 8, 14, 22, 30] {
            let lumps = pieces(radius: radius, velocity: CGVector(dx: 300, dy: -500), onAnEdge: true)
            #expect(abs(lumps.reduce(0) { $0 + $1.share } - 1) < 0.0001)
            #expect(lumps.allSatisfy { $0.share > 0 })
            #expect(lumps.count == SnowballBurst.pieceCount(forRadius: radius))
            #expect((8...34).contains(lumps.count))
        }
        #expect(SnowballBurst.pieceCount(forRadius: 30) > SnowballBurst.pieceCount(forRadius: 12))
    }

    @Test func aBallThatBreaksOnAnEdgeSendsNothingDownThroughIt() {
        for seed in UInt64(1)...8 {
            let lumps = pieces(velocity: CGVector(dx: -200, dy: -900), onAnEdge: true, seed: seed)
            #expect(lumps.allSatisfy { $0.velocity.dy > 0 })
            #expect(lumps.allSatisfy { $0.offset.y > 0 })
        }
    }

    @Test func theSnowGoesOnTheWayTheBallWasGoing() {
        let right = pieces(velocity: CGVector(dx: 900, dy: -300), onAnEdge: true)
        let left = pieces(velocity: CGVector(dx: -900, dy: -300), onAnEdge: true)
        #expect(right.reduce(0) { $0 + $1.velocity.dx } / CGFloat(right.count) > 200)
        #expect(left.reduce(0) { $0 + $1.velocity.dx } / CGFloat(left.count) < -200)
    }

    @Test func aHarderLandingThrowsTheSnowHigher() {
        func rise(_ speed: CGFloat) -> CGFloat {
            let lumps = pieces(velocity: CGVector(dx: 0, dy: -speed), onAnEdge: true)
            return lumps.reduce(0) { $0 + $1.velocity.dy } / CGFloat(lumps.count)
        }
        #expect(rise(1500) > rise(400))
    }

    @Test func noPieceLeavesFasterThanTheLimit() {
        for seed in UInt64(1)...8 {
            for onAnEdge in [true, false] {
                let lumps = pieces(velocity: CGVector(dx: 2600, dy: -2600), onAnEdge: onAnEdge, seed: seed)
                #expect(lumps.allSatisfy { hypot($0.velocity.dx, $0.velocity.dy) <= SnowballBurst.fastest + 0.001 })
            }
        }
    }

    @Test func aBallThatBreaksInTheAirBurstsOutAllRound() {
        let lumps = pieces(radius: 20, velocity: CGVector(dx: 100, dy: 0), onAnEdge: false)
        #expect(lumps.contains { $0.velocity.dx < 0 })
        #expect(lumps.contains { $0.velocity.dx > 0 })
        #expect(lumps.contains { $0.offset.y < 0 })
        #expect(lumps.allSatisfy { hypot($0.offset.x, $0.offset.y) <= 20 })
    }

    @Test func theSameSeedBreaksItTheSameWay() {
        let once = pieces(velocity: CGVector(dx: 300, dy: -700), onAnEdge: true, seed: 11)
        let again = pieces(velocity: CGVector(dx: 300, dy: -700), onAnEdge: true, seed: 11)
        #expect(once == again)
    }
}

@Suite("Loose snow in the weather")
struct LooseSnowTests {
    private let size = CGSize(width: 1470, height: 956)
    private let roof = Surface(owner: .window(4), y: 400, originX: 300, width: 800, exposed: [310...1090], ledge: 310...1090)

    private func quietSimulation(seed: UInt64 = 5) -> SnowSimulation {
        var configuration = SnowSimulation.Configuration()
        configuration.flakeDensity = 0
        var simulation = SnowSimulation(size: size, configuration: configuration, seed: seed)
        simulation.setSurfaces([roof, ground])
        return simulation
    }

    private func settle(_ simulation: inout SnowSimulation, for seconds: Double = 4) {
        for _ in 0..<Int(seconds * 30) { simulation.step(deltaTime: 1.0 / 30.0) }
    }

    @Test func theSnowOfABrokenBallComesDownAndSettlesWhereItBroke() {
        var simulation = quietSimulation()
        var generator = SeededGenerator(seed: 9)
        let snow = SnowballBurst.snow(inBallOfRadius: 16)
        let lumps = SnowballBurst.pieces(radius: 16, velocity: CGVector(dx: 60, dy: -500), onAnEdge: true, using: &generator)
        simulation.scatter(area: snow, at: CGPoint(x: 700, y: 400), pieces: lumps)
        #expect(simulation.particles.filter { $0.isAlive && $0.kind == .clump }.count == lumps.count)

        settle(&simulation)
        #expect(!simulation.particles.contains { $0.isAlive })
        // It broke in the middle of a wide window top, so nearly all of it is lying there.
        let lying = simulation.piles[.window(4)]?.pile.totalArea ?? 0
        #expect(lying > snow * 0.8)
        #expect(lying <= snow * 1.001)
    }

    @Test func aBiggerBallLeavesMoreSnow() {
        func lying(afterBreaking radius: CGFloat) -> CGFloat {
            var simulation = quietSimulation()
            var generator = SeededGenerator(seed: 2)
            let lumps = SnowballBurst.pieces(radius: radius, velocity: CGVector(dx: 0, dy: -400), onAnEdge: true, using: &generator)
            simulation.scatter(area: SnowballBurst.snow(inBallOfRadius: radius), at: CGPoint(x: 700, y: 400), pieces: lumps)
            settle(&simulation)
            return simulation.totalPileArea
        }
        #expect(lying(afterBreaking: 24) > lying(afterBreaking: 10) * 3)
    }

    @Test func aMarkIsLeftOnlyWhereOneIsAskedFor() {
        var simulation = quietSimulation()
        let lump = [SnowballBurst.Piece(offset: .zero, velocity: CGVector(dx: 0, dy: 50), share: 1)]
        simulation.scatter(area: 40, at: CGPoint(x: 500, y: 300), pieces: lump)
        let marked = simulation.drainImpacts()
        #expect(marked == [CGPoint(x: 500, y: 300)])
        simulation.scatter(area: 40, at: CGPoint(x: 600, y: 300), pieces: lump, mark: false)
        let unmarked = simulation.drainImpacts()
        #expect(unmarked.isEmpty)
    }

    @Test func nothingScatteredIsNothingInTheAir() {
        var simulation = quietSimulation()
        simulation.scatter(area: 0, at: CGPoint(x: 500, y: 300), pieces: [
            SnowballBurst.Piece(offset: .zero, velocity: .zero, share: 1),
        ])
        #expect(!simulation.particles.contains { $0.isAlive })
    }

    @Test func somethingHeavyLandingKnocksSnowIntoTheAirAndItComesDownAgain() {
        var simulation = quietSimulation()
        simulation.layDown(depth: 12)
        settle(&simulation, for: 3)
        let before = simulation.totalPileArea
        let under = simulation.piles[.window(4)]?.pile.totalArea ?? 0

        let kicked = simulation.kickUp(from: .window(4), stretch: 660...740, share: 0.5, speed: 160)
        #expect(kicked > 100)
        let left = simulation.piles[.window(4)]?.pile.totalArea ?? 0
        #expect(abs((under - left) - kicked) < 1)
        #expect(simulation.particles.contains { $0.isAlive && $0.kind == .clump && $0.velocity.dy > 0 })

        settle(&simulation)
        // It was knocked up from the middle of the window top, and comes down on it again.
        #expect(simulation.totalPileArea > before * 0.97)
    }

    @Test func thereIsNothingToKnockUpWhereNoSnowLies() {
        var simulation = quietSimulation()
        let fromBareEdge = simulation.kickUp(from: .window(4), stretch: 660...740, share: 0.5, speed: 160)
        let fromNoEdge = simulation.kickUp(from: .window(99), stretch: 0...100, share: 1, speed: 160)
        #expect(fromBareEdge == 0)
        #expect(fromNoEdge == 0)
    }
}

@Suite("SnowballBody")
struct SnowballBodyTests {
    private let dock = Surface(owner: .dock, y: 64, originX: 300, width: 600, exposed: [300...900])

    /// Steps a ball until nothing more happens to it, and returns everything that did.
    private func run(
        _ ball: inout SnowballBody, surfaces: [Surface], for seconds: CGFloat = 6,
        gather: (Surface.Owner, ClosedRange<CGFloat>) -> CGFloat = { _, _ in 0 }
    ) -> [SnowballBody.Event] {
        var events: [SnowballBody.Event] = []
        for _ in 0..<Int(seconds * 120) {
            events += ball.step(1.0 / 120, surfaces: surfaces, gather: gather)
            if case .resting = ball.phase { break }
            if events.contains(where: { if case .broke = $0 { return true } else { return false } }) { break }
        }
        return events
    }

    private func rolling(at speed: CGFloat, radius: CGFloat = 12, x: CGFloat = 200, on surface: Surface = ground) -> SnowballBody {
        var ball = SnowballBody(
            center: CGPoint(x: x, y: surface.y + radius), roll: RolledSnowball(radius: radius), phase: .resting(on: surface.owner)
        )
        ball.shove(at: speed)
        return ball
    }

    private func didBreak(_ events: [SnowballBody.Event]) -> Bool {
        events.contains { if case .broke = $0 { return true } else { return false } }
    }

    @Test func aBallSetDownWithAPushLandsWholeAndRollsOn() {
        var ball = SnowballBody(
            center: CGPoint(x: 300, y: 12 + 15), velocity: CGVector(dx: 300, dy: 0), roll: RolledSnowball(radius: 12)
        )
        let events = run(&ball, surfaces: [ground])
        #expect(!didBreak(events))
        #expect(events.contains { if case .landed(.ground, _, _) = $0 { return true } else { return false } })
        #expect(events.last == .cameToRest(on: .ground))
        // It kept going the way it was let go, some way past where it came down.
        #expect(ball.center.x > 330)
        #expect(ball.center.y == ball.radius)
        #expect(ball.phase == .resting(on: .ground))
    }

    @Test func aBallThatFallsFarBreaksAndOneThatFallsALittleDoesNot() {
        for (height, breaks) in [(CGFloat(30), false), (64, false), (90, false), (110, true), (400, true)] {
            var ball = SnowballBody(center: CGPoint(x: 300, y: height + 10), roll: RolledSnowball(radius: 10))
            let events = run(&ball, surfaces: [ground])
            #expect(didBreak(events) == breaks, "a fall of \(height) points")
        }
    }

    @Test func aBallLetGoByAHandInTheAirBreaksHoweverGentlyItComesDown() {
        var ball = SnowballBody(center: CGPoint(x: 300, y: 10 + 25), roll: RolledSnowball(radius: 10), isFragile: true)
        let events = run(&ball, surfaces: [ground])
        guard case .broke(let owner, let point, let velocity)? = events.last else {
            Issue.record("it should have broken")
            return
        }
        #expect(owner == .ground)
        #expect(point == CGPoint(x: 300, y: 0))
        #expect(velocity.dy < 0)
    }

    @Test func aRollingBallSlowsDownAndStops() {
        var slow = rolling(at: 300)
        var fast = rolling(at: 900)
        _ = run(&slow, surfaces: [ground])
        _ = run(&fast, surfaces: [ground])
        #expect(slow.phase == .resting(on: .ground))
        #expect(fast.phase == .resting(on: .ground))
        #expect(slow.center.x - 200 > 30)
        #expect(slow.center.x - 200 < 120)
        #expect(fast.center.x - 200 > (slow.center.x - 200) * 2)
        #expect(fast.center.x - 200 < 400)
    }

    @Test func aBallRollsAsFarToTheLeftAsToTheRight() {
        var right = rolling(at: 500, x: 700)
        var left = rolling(at: -500, x: 700)
        _ = run(&right, surfaces: [ground])
        _ = run(&left, surfaces: [ground])
        #expect(abs((right.center.x - 700) + (left.center.x - 700)) < 0.01)
        // Rolling to the right turns it clockwise.
        #expect(right.roll.angle < 0)
        #expect(left.roll.angle > 0)
    }

    @Test func aRollingBallPicksUpTheSnowItPassesOverAndIsSlowedByIt() {
        var bare = rolling(at: 700)
        var snowy = rolling(at: 700)
        _ = run(&bare, surfaces: [ground])
        var gathered: CGFloat = 0
        _ = run(&snowy, surfaces: [ground]) { owner, stretch in
            #expect(owner == .ground)
            // Snow ten points deep all the way along.
            let snow = (stretch.upperBound - stretch.lowerBound) * 10 * 0.05
            gathered += snow
            return snow
        }
        #expect(gathered > 0)
        #expect(snowy.radius > bare.radius)
        #expect(snowy.center.x < bare.center.x)
    }

    @Test func aFullSizeBallLeavesTheSnowWhereItIs() {
        var ball = rolling(at: 600, radius: RolledSnowball.maxRadius)
        var asked = false
        _ = run(&ball, surfaces: [ground]) { _, _ in
            asked = true
            return 50
        }
        #expect(!asked)
        #expect(ball.radius == RolledSnowball.maxRadius)
    }

    @Test func aBallRollsOffTheEndOfTheDockAndLandsWholeOnTheBottomOfTheScreen() {
        var ball = rolling(at: 500, x: 850, on: dock)
        let events = run(&ball, surfaces: [dock, ground])
        #expect(events.contains(.rolledOff(.dock)))
        #expect(!didBreak(events))
        #expect(ball.phase == .resting(on: .ground))
        #expect(ball.center.x > 900)
        #expect(ball.center.y == ball.radius)
    }

    @Test func aBallThatRollsOffAHighWindowBreaksOnWhatIsBelow() {
        let roof = Surface(owner: .window(2), y: 500, originX: 300, width: 400, exposed: [310...690])
        var ball = rolling(at: 400, x: 660, on: roof)
        let events = run(&ball, surfaces: [roof, ground])
        #expect(events.first == .rolledOff(.window(2)))
        guard case .broke(let owner, let point, _)? = events.last else {
            Issue.record("it should have broken")
            return
        }
        #expect(owner == .ground)
        // It left the window going sideways, so it comes down some way out from the end of it.
        #expect(point.x > 720)
    }

    @Test func theSideOfTheScreenTurnsABallBack() {
        var ball = rolling(at: 1400, x: 1300)
        var furthest: CGFloat = 0
        for _ in 0..<1200 {
            _ = ball.step(1.0 / 120, surfaces: [ground])
            furthest = max(furthest, ball.center.x)
        }
        #expect(furthest <= 1470)
        #expect(furthest > 1440)
        #expect(ball.phase == .resting(on: .ground))
        // It came back off the side, more slowly than it went in.
        #expect(ball.center.x < furthest - 3)
    }

    @Test func aBallRollsDownOntoALowerScreenNextDoor() {
        let high = Surface(owner: .ground, y: 200, originX: 0, width: 800, exposed: [0...800])
        let low = Surface(owner: .ground, y: 150, originX: 800, width: 800, exposed: [800...1600])
        var ball = rolling(at: 500, x: 750, on: high)
        let events = run(&ball, surfaces: [high, low])
        #expect(events.contains(.rolledOff(.ground)))
        #expect(ball.phase == .resting(on: .ground))
        #expect(ball.center.y == 150 + ball.radius)
        #expect(ball.center.x > 800)
    }

    @Test func aHigherScreenNextDoorIsAWall() {
        let low = Surface(owner: .ground, y: 150, originX: 0, width: 800, exposed: [0...800])
        let high = Surface(owner: .ground, y: 200, originX: 800, width: 800, exposed: [800...1600])
        var ball = rolling(at: 500, x: 750, on: low)
        let events = run(&ball, surfaces: [low, high])
        #expect(!events.contains(.rolledOff(.ground)))
        #expect(ball.center.x <= 800)
        #expect(ball.center.y == 150 + ball.radius)
    }

    @Test func aBallWhoseEdgeHasGoneIsInTheAir() {
        let roof = Surface(owner: .window(2), y: 300, originX: 300, width: 400, exposed: [310...690])
        var ball = rolling(at: 100, x: 500, on: roof)
        let events = ball.step(1.0 / 60, surfaces: [ground])
        #expect(events == [.rolledOff(.window(2))])
        #expect(ball.isAirborne)
    }

    @Test func aBallLyingStillIsLeftAlone() {
        var ball = rolling(at: 0)
        #expect(ball.phase == .resting(on: .ground))
        let before = ball
        let happened = ball.step(1.0 / 60, surfaces: [ground]) + ball.step(0, surfaces: [ground])
        #expect(happened.isEmpty)
        #expect(ball == before)
    }

    @Test func aBallGoesWithALedgeThatSetsOffGentlyAndIsLeftBehindByAJerk() {
        var gentle = rolling(at: 0)
        // The ledge gains a thousand points a second over half a second.
        for _ in 0..<60 { gentle.ledgeChangedSpeed(by: 1000.0 / 60, over: 1.0 / 120) }
        #expect(gentle.phase == .resting(on: .ground))

        var jerked = rolling(at: 0)
        // And here over a fortieth of a second.
        for _ in 0..<3 { jerked.ledgeChangedSpeed(by: 1000.0 / 3, over: 1.0 / 120) }
        #expect(jerked.phase == .rolling(on: .ground))
        // The ledge went right, so along the ledge the ball rolls left, but not as fast as the ledge left it.
        #expect(jerked.velocity.dx < -100)
        #expect(jerked.velocity.dx > -1000)
    }

    @Test func onceItIsRollingEveryChangeInTheLedgesSpeedTellsOnIt() {
        var ball = rolling(at: 200)
        ball.ledgeChangedSpeed(by: 70, over: 1.0 / 120)
        #expect(abs(ball.velocity.dx - (200 - 70 * ball.rules.inertia)) < 0.001)
        var flying = SnowballBody(center: CGPoint(x: 0, y: 300), roll: RolledSnowball())
        flying.ledgeChangedSpeed(by: 5000, over: 1.0 / 120)
        #expect(flying.velocity == .zero)
    }

    @Test func aBallComingDownOnAMovingLedgeIsJudgedByHowFastTheyMeet() {
        // Falling at 700 points a second onto a ledge dropping away at 300: they meet at 400.
        let roof = Surface(owner: .window(2), y: 300, originX: 0, width: 800, exposed: [0...800])
        var ball = SnowballBody(
            center: CGPoint(x: 400, y: 300 + 10 + 4), velocity: CGVector(dx: 0, dy: -700), roll: RolledSnowball(radius: 10)
        )
        var events: [SnowballBody.Event] = []
        for _ in 0..<5 where events.isEmpty {
            events = ball.step(1.0 / 120, surfaces: [roof], ledgeVelocity: { _ in CGVector(dx: 0, dy: -300) })
        }
        #expect(!didBreak(events))
        #expect(!events.isEmpty)
    }

    @Test func twoBallsThatBumpShareOutTheirSpeedByWeight() {
        // Equal weights: the one that was moving all but stops, and the other goes on.
        let equal = SnowballBody.afterBump(400, 0, weights: (100, 100), bounce: 0.25)
        #expect(abs(equal.0 - 150) < 0.001)
        #expect(abs(equal.1 - 250) < 0.001)
        // What they have between them is the same before and after.
        let uneven = SnowballBody.afterBump(500, -100, weights: (900, 64), bounce: 0.25)
        #expect(abs((900 * uneven.0 + 64 * uneven.1) - (900 * 500 + 64 * -100)) < 0.001)
        // The small one is sent flying; the big one hardly notices.
        #expect(uneven.1 > 500)
        #expect(uneven.0 > 400)
        // They part more slowly than they met.
        #expect(uneven.1 - uneven.0 < 600)
        #expect(uneven.1 - uneven.0 > 0)
    }
}

@Suite("CarriedLedge")
struct CarriedLedgeTests {
    @Test func itFollowsALedgeThatMovesSteadilyAndComesToRestWithIt() {
        var ledge = CarriedLedge(at: 0)
        var time: CGFloat = 0
        for step in 0..<120 {
            if step % 4 == 0 { ledge.read(CGVector(dx: 900, dy: -200), at: time) }
            time += 1.0 / 120
            ledge.advance(by: 1.0 / 120, to: time)
        }
        #expect(abs(ledge.velocity.dx - 900) < 5)
        #expect(abs(ledge.velocity.dy + 200) < 2)
        #expect(!ledge.isAtRest)

        // The readings stop: the window has been let go.
        for _ in 0..<240 {
            time += 1.0 / 120
            ledge.advance(by: 1.0 / 120, to: time)
        }
        #expect(ledge.isAtRest)
        #expect(ledge.velocity == .zero)
    }

    @Test func itsSpeedNeverJumps() {
        var ledge = CarriedLedge(at: 0)
        ledge.read(CGVector(dx: 2000, dy: 0), at: 0)
        var largest: CGFloat = 0
        var total: CGFloat = 0
        for step in 1...60 {
            let time = CGFloat(step) / 120
            if step % 4 == 0 { ledge.read(CGVector(dx: 2000, dy: 0), at: time) }
            let change = ledge.advance(by: 1.0 / 120, to: time)
            largest = max(largest, abs(change.dx))
            total += change.dx
        }
        // A reading that says two thousand points a second out of nowhere is taken up over several steps.
        #expect(largest < 120)
        #expect(abs(total - ledge.velocity.dx) < 0.001)
    }
}

@Suite("SnowmanBalance")
struct SnowmanBalanceTests {
    private let shape = SnowmanBuild.Shape()
    private var weight: CGFloat { shape.radii.reduce(0) { $0 + $1 * $1 } }

    /// The furthest it leans in the next few seconds, and whether it went over.
    private func rock(_ balance: inout SnowmanBalance, for seconds: CGFloat = 4) -> (lean: CGFloat, wentOver: Bool) {
        var lean: CGFloat = 0
        for _ in 0..<Int(seconds * 60) {
            if balance.step(1.0 / 60) { return (max(lean, abs(balance.tilt)), true) }
            lean = max(lean, abs(balance.tilt))
        }
        return (lean, false)
    }

    @Test func itStandsStillUntilSomethingDisturbsIt() {
        var balance = SnowmanBalance()
        #expect(balance.isStill)
        let wentOver = balance.step(1.0 / 60)
        #expect(!wentOver)
        #expect(balance.isStill)
        #expect(balance.tilt == 0)
    }

    @Test func nudgedItRocksBackAndForthAndComesToRestUpright() {
        var balance = SnowmanBalance()
        balance.nudge(by: 3)
        var swings = 0
        var last: CGFloat = 0
        var lean: CGFloat = 0
        for _ in 0..<600 {
            let wentOver = balance.step(1.0 / 60)
            #expect(!wentOver)
            if balance.tilt * last < 0 { swings += 1 }
            if balance.tilt != 0 { last = balance.tilt }
            lean = max(lean, abs(balance.tilt))
        }
        #expect(swings >= 2)
        #expect(lean > 0.1)
        #expect(lean < balance.rules.tippingAngle)
        #expect(balance.isStill)
    }

    @Test func aLedgeThatSetsOffToTheRightLeavesItLeaningLeft() {
        var balance = SnowmanBalance()
        balance.ledgeChangedSpeed(by: 600)
        _ = balance.step(1.0 / 60)
        #expect(balance.tilt < 0)
    }

    @Test func pushedHardEnoughItGoesOverAndStaysOver() {
        var balance = SnowmanBalance()
        balance.nudge(by: 12)
        let outcome = rock(&balance)
        #expect(outcome.wentOver)
        #expect(balance.hasToppled)
        #expect(abs(balance.tilt) >= balance.rules.tippingAngle)
        // Nothing moves it any more.
        let after = balance
        balance.nudge(by: -30)
        balance.ledgeChangedSpeed(by: 4000)
        balance.knock(byBallOfRadius: 30, velocity: CGVector(dx: -2000, dy: 0), atHeight: 1, weight: weight)
        let wentOverAgain = balance.step(1.0 / 60)
        #expect(!wentOverAgain)
        #expect(balance == after)
        #expect(!balance.isStill)
    }

    @Test func aBigBallThrownHardBringsItDownAndASmallOneOnlyRocksIt() {
        var small = SnowmanBalance()
        small.knock(byBallOfRadius: 8, velocity: CGVector(dx: 1500, dy: 0), atHeight: 0.9, weight: weight)
        let rocked = rock(&small)
        #expect(!rocked.wentOver)
        #expect(rocked.lean > 0.02)
        #expect(rocked.lean < 0.15)

        var big = SnowmanBalance()
        big.knock(byBallOfRadius: 30, velocity: CGVector(dx: 1500, dy: 0), atHeight: 0.9, weight: weight)
        #expect(rock(&big).wentOver)
        // It falls away from the blow.
        #expect(big.tilt > 0)
    }

    @Test func theSameBlowTipsItMoreHigherUpAndMoreTheHeavierTheBall() {
        func lean(radius: CGFloat, height: CGFloat, weight: CGFloat) -> CGFloat {
            var balance = SnowmanBalance()
            balance.knock(byBallOfRadius: radius, velocity: CGVector(dx: -700, dy: 0), atHeight: height, weight: weight)
            return rock(&balance).lean
        }
        #expect(lean(radius: 14, height: 0.9, weight: weight) > lean(radius: 14, height: 0.2, weight: weight))
        #expect(lean(radius: 18, height: 0.5, weight: weight) > lean(radius: 12, height: 0.5, weight: weight))
        // A bigger snowman is harder to shift.
        #expect(lean(radius: 14, height: 0.5, weight: weight * 1.5) < lean(radius: 14, height: 0.5, weight: weight))
    }

    @Test func rockingNeverTakesItsBaseBelowWhatItStandsOn() {
        var balance = SnowmanBalance()
        balance.nudge(by: 6)
        for _ in 0..<240 {
            _ = balance.step(1.0 / 60)
            // The bottom ball rolls along the edge: its middle stays one radius above it.
            #expect(abs(balance.offset(ofBallAtHeight: 25, base: 25).y - 25) < 0.0001)
            // And the head is never lower than it would be lying flat.
            #expect(balance.offset(ofBallAtHeight: 81, base: 25).y > 25)
        }
    }

    @Test func standingUprightItsSnowballsAreWhereTheyWereBuilt() {
        let balance = SnowmanBalance()
        let pieces = balance.pieces(
            feet: CGPoint(x: 500, y: 64), radii: shape.radii, heights: shape.heights, on: .dock
        )
        #expect(pieces.count == 3)
        for (index, piece) in pieces.enumerated() {
            #expect(piece.center == CGPoint(x: 500, y: 64 + shape.heights[index]))
            #expect(piece.radius == shape.radii[index])
            #expect(piece.velocity == .zero)
            #expect(!piece.isFragile)
        }
        #expect(pieces[0].phase == .rolling(on: .dock))
        #expect(pieces[1].isAirborne)
        #expect(pieces[2].isAirborne)
    }

    @Test func goingOverItsSnowballsFlyTheWayItFellAndTheTopOneFastest() {
        var balance = SnowmanBalance()
        balance.nudge(by: 12)
        #expect(rock(&balance).wentOver)
        let pieces = balance.pieces(feet: CGPoint(x: 500, y: 0), radii: shape.radii, heights: shape.heights, on: .ground)
        #expect(pieces[0].velocity.dx > 0)
        #expect(pieces[1].velocity.dx > pieces[0].velocity.dx)
        #expect(pieces[2].velocity.dx > pieces[1].velocity.dx)
        #expect(pieces[2].center.x > pieces[1].center.x)
        #expect(pieces[1].center.x > pieces[0].center.x)
        // The bottom one stays on the edge; the others are coming down.
        #expect(pieces[0].center.y == 25)
        #expect(pieces[0].velocity.dy == 0)
        #expect(pieces[2].velocity.dy < 0)
        // A stack of two comes apart the same way.
        let two = balance.pieces(feet: .zero, radii: [20, 14], heights: SnowballStack.centerHeights(for: [20, 14]), on: nil)
        #expect(two.count == 2)
        #expect(two[0].isAirborne)
    }
}

@Suite("Shortcuts")
struct ShortcutTests {
    @Test func everyActionHasAKeyOfItsOwn() {
        let actions = ShortcutAction.allCases
        #expect(Set(actions.map(\.keyCode)).count == actions.count)
        #expect(Set(actions.map(\.key)).count == actions.count)
        #expect(Set(actions.map(\.rawValue)).count == actions.count)
    }

    @Test func theKeyCodesAreThoseOfTheLettersShown() {
        // Where each letter sits on an ANSI keyboard, which is what macOS registers a shortcut by.
        let codes: [Character: UInt32] = [
            "A": 0, "S": 1, "D": 2, "F": 3, "H": 4, "G": 5, "C": 8, "V": 9, "B": 11, "W": 13, "E": 14, "R": 15,
            "T": 17, "O": 31, "U": 32, "P": 35, "L": 37, "K": 40, "N": 45, "M": 46,
        ]
        for action in ShortcutAction.allCases {
            #expect(codes[action.key] == action.keyCode, "\(action)")
        }
    }

    @Test func aShortcutIsWrittenTheWayMacOSWritesThem() {
        #expect(ShortcutModifiers.controlOption.label(for: .throwSnowball) == "⌃⌥S")
        #expect(ShortcutModifiers.controlOptionShift.label(for: .buildSnowman) == "⌃⌥⇧B")
        #expect(ShortcutModifiers.controlOptionCommand.label(for: .toggleWeather) == "⌃⌥⌘W")
        for modifiers in ShortcutModifiers.allCases {
            // Every set includes Control, which macOS requires of a shortcut that works everywhere.
            #expect(modifiers.symbols.hasPrefix("⌃⌥"))
        }
        #expect(ShortcutModifiers.controlOptionShift.usesShift)
        #expect(!ShortcutModifiers.controlOptionShift.usesCommand)
        #expect(ShortcutModifiers.controlOptionCommand.usesCommand)
        #expect(!ShortcutModifiers.controlOption.usesShift)
    }

    @Test func theWeatherAndTheFlyBysNeedNoSnow() {
        // Switching the weather on or off, and moving on to the next scene, work whatever the weather.
        #expect(!ShortcutAction.toggleWeather.needsSnow)
        #expect(!ShortcutAction.nextScene.needsSnow)
        // Something flies past in most kinds of weather, not only in the snow.
        #expect(!ShortcutAction.sendFlyBy.needsSnow)
        #expect(!ShortcutAction.postcard.needsSnow)
        // There is glass to breathe on whatever the weather.
        #expect(!ShortcutAction.breatheOnGlass.needsSnow)
        // And birds to scatter crumbs for in most of it.
        #expect(!ShortcutAction.scatterCrumbs.needsSnow)
        // A whirlwind, a paper plane, soap bubbles, dandelion seeds, the campfire and the warm
        // lamp are for any weather too.
        #expect(!ShortcutAction.sendWhirlwind.needsSnow)
        #expect(!ShortcutAction.throwPaperPlane.needsSnow)
        #expect(!ShortcutAction.lightCampfire.needsSnow)
        // Building takes snowballs, and snowballs take snow.
        #expect(ShortcutAction.buildWithSnowballs.needsSnow)
        let whateverTheWeather: Set<ShortcutAction> = [
            .toggleWeather, .nextScene, .sendFlyBy, .postcard, .breatheOnGlass, .scatterCrumbs,
            .sendWhirlwind, .throwPaperPlane, .blowBubbles, .blowDandelion, .lightCampfire, .warmLamp,
        ]
        for action in ShortcutAction.allCases where !whateverTheWeather.contains(action) {
            #expect(action.needsSnow, "\(action)")
        }
    }

    @Test func theShortcutsThatNeedSnowComeLastInTheList() {
        // The note under the list in Settings says "the last eight".
        let winter = Array(ShortcutAction.allCases.suffix(8))
        #expect(winter == [
            .throwSnowball, .snowballFlurry, .rollSnowball, .buildSnowman, .buildWithSnowballs,
            .addPenguin, .sendSnowplough, .clearSnow,
        ])
        let allNeedSnow = winter.allSatisfy { $0.needsSnow }
        #expect(allNeedSnow)
        let theRest = ShortcutAction.allCases.dropLast(8).filter { $0.needsSnow }
        #expect(theRest.isEmpty)
        #expect(Array(ShortcutAction.allCases.prefix(2)) == [.toggleWeather, .nextScene])
    }
}
