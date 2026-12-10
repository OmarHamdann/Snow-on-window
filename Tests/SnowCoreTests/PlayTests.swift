import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

@Suite("SnowmanBuild")
struct SnowmanBuildTests {
    private func makeBuild(at x: CGFloat = 600, bounds: ClosedRange<CGFloat> = 0...1400) -> SnowmanBuild {
        SnowmanBuild(site: CGPoint(x: x, y: 10), startTime: 100, within: bounds)
    }

    @Test func threeBallsEndUpStackedOnTheSite() {
        let build = makeBuild()
        #expect(build.balls.count == 3)
        let end = build.finishTime
        let states = build.balls.indices.map { build.state(of: $0, at: end) }

        // One above the other on the site, biggest at the bottom, each resting on the one below.
        for state in states { #expect(abs(state.center.x - 600) < 0.001) }
        #expect(states[0].radius > states[1].radius)
        #expect(states[1].radius > states[2].radius)
        #expect(abs(states[0].center.y - (10 + states[0].radius)) < 0.001)
        for upper in 1...2 {
            let gap = states[upper].center.y - states[upper - 1].center.y
            let touching = states[upper].radius + states[upper - 1].radius
            #expect(gap < touching, "ball \(upper) should sink a little into the one below")
            #expect(gap > touching * 0.6)
        }
    }

    @Test func aBallGrowsAndTurnsAsItRolls() {
        let build = makeBuild()
        let ball = build.balls[0]
        let early = build.state(of: 0, at: ball.rollStart + 0.2)
        let late = build.state(of: 0, at: ball.rollEnd - 0.05)

        #expect(early.isOut)
        #expect(early.isRolling)
        #expect(late.radius > early.radius * 1.5)
        // Sitting on the ground the whole way.
        #expect(abs(early.center.y - (10 + early.radius)) < 0.001)
        #expect(abs(late.center.y - (10 + late.radius)) < 0.001)
        // It comes from the left, so it rolls to the right, which turns it clockwise.
        #expect(ball.startX < ball.stopX)
        #expect(late.angle < early.angle)
        #expect(late.angle < -3, "over two hundred points it should turn several times")
    }

    @Test func nothingShowsBeforeItsTurn() {
        let build = makeBuild()
        #expect(!build.state(of: 0, at: 99).isOut)
        // The head has not appeared while the bottom ball is still rolling.
        #expect(!build.state(of: 2, at: build.balls[0].rollStart + 0.5).isOut)
        #expect(build.rollingStretches(at: 99).isEmpty)
        #expect(build.rollingStretches(at: build.finishTime).isEmpty)
    }

    @Test func theBallsComeFromAlternateSides() {
        let build = makeBuild()
        #expect(build.balls[0].startX < 600)
        #expect(build.balls[1].startX > 600)
        #expect(build.balls[2].startX < 600)
        let mirrored = SnowmanBuild(site: CGPoint(x: 600, y: 10), startTime: 0, within: 0...1400, startsFromLeft: false)
        #expect(mirrored.balls[0].startX > 600)
    }

    @Test func theUpperBallsHopOverInAnArc() {
        let build = makeBuild()
        let ball = build.balls[1]
        let middle = build.state(of: 1, at: ball.rollEnd + ball.hopDuration / 2)
        let before = build.state(of: 1, at: ball.rollEnd)
        let after = build.state(of: 1, at: ball.settledAt)
        #expect(!middle.isRolling)
        #expect(middle.center.y > before.center.y)
        // Higher in the middle of the hop than a straight line between the two ends.
        #expect(middle.center.y > (before.center.y + after.center.y) / 2 + 10)
        #expect(after.center == ball.restingCenter)
    }

    @Test func nearTheEdgeTheBallsStayOnTheGround() {
        // The site is 40 points from the left end of the ground: nothing can start 200 points to its left.
        let build = makeBuild(at: 40, bounds: 0...1400)
        for ball in build.balls {
            #expect(ball.startX >= 0)
            #expect(ball.startX <= 1400)
            #expect(abs(ball.startX - ball.stopX) > 80, "each ball still has room to roll")
        }
    }

    @Test func rollingBallsSayWhereTheyGatherSnow() throws {
        let build = makeBuild()
        let ball = build.balls[0]
        let time = ball.rollStart + 0.6
        let state = build.state(of: 0, at: time)
        let stretches = build.rollingStretches(at: time)
        let stretch = try #require(stretches.first)
        #expect(stretches.count == 1)
        #expect(stretch.contains(state.center.x))
        #expect(stretch.upperBound - stretch.lowerBound < state.radius * 2)
    }
}

@Suite("Perching")
struct PerchingTests {
    // y points up: the ground is at 0, a window top at 400, a second window's top at 250.
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 1400, exposed: [0...300, 900...1400])
    private let dock = Surface(owner: .dock, y: 70, originX: 300, width: 600, exposed: [300...900])
    private let high = Surface(owner: .window(1), y: 400, originX: 200, width: 500, exposed: [210...450])
    private let low = Surface(owner: .window(2), y: 250, originX: 100, width: 700, exposed: [110...790])
    private var all: [Surface] { [high, low, dock, ground] }

    @Test func somethingDroppedLandsOnTheFirstEdgeBelowIt() {
        #expect(Perching.landing(below: CGPoint(x: 300, y: 700), in: all)?.owner == .window(1))
        #expect(Perching.landing(below: CGPoint(x: 300, y: 350), in: all)?.owner == .window(2))
        #expect(Perching.landing(below: CGPoint(x: 600, y: 200), in: all)?.owner == .dock)
        #expect(Perching.landing(below: CGPoint(x: 1000, y: 200), in: all)?.owner == .ground)
    }

    @Test func aCoveredStretchOfAnEdgeDoesNotCatchIt() {
        // x = 600 is on the high window, but that part of its top is hidden behind another window.
        #expect(Perching.landing(below: CGPoint(x: 600, y: 700), in: all)?.owner == .window(2))
    }

    @Test func feetJustInsideTheTopOfAWindowStandOnThatWindow() {
        #expect(Perching.landing(below: CGPoint(x: 300, y: 385), in: all)?.owner == .window(1))
        // Well inside it, though, and it drops to the next edge down.
        #expect(Perching.landing(below: CGPoint(x: 300, y: 340), in: all)?.owner == .window(2))
    }

    @Test func withNothingBelowThereIsNowhereToLand() {
        #expect(Perching.landing(below: CGPoint(x: 2000, y: 500), in: all) == nil)
        #expect(Perching.landing(below: CGPoint(x: 300, y: 500), in: []) == nil)
    }

    @Test func exposureRespectsAMargin() {
        #expect(Perching.isExposed(215, on: high))
        #expect(!Perching.isExposed(215, on: high, margin: 20))
        #expect(!Perching.isExposed(600, on: high))
    }
}

@Suite("Snow gathering")
struct SnowScoopTests {
    private let size = CGSize(width: 800, height: 600)
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 800, exposed: [0...800])

    private func snowyGround() -> SnowSimulation {
        var configuration = SnowSimulation.Configuration()
        configuration.flakeArea *= 8
        var simulation = SnowSimulation(size: size, configuration: configuration, seed: 5)
        simulation.setSurfaces([ground])
        for _ in 0..<(60 * 30) { simulation.step(deltaTime: 1.0 / 30.0) }
        return simulation
    }

    @Test func scoopingClearsTheStretchAndReportsWhatItTook() throws {
        var simulation = snowyGround()
        let pile = try #require(simulation.piles[.ground]).pile
        let columns = pile.columnRange(forLocalRange: 300...400)
        let there = pile.area(in: [columns])
        let total = pile.totalArea
        #expect(there > 50)

        let revision = try #require(simulation.piles[.ground]).revision
        let taken = simulation.scoop(from: .ground, stretch: 300...400)
        let after = try #require(simulation.piles[.ground])

        #expect(abs(taken - there) < 0.01)
        #expect(after.pile.area(in: [columns]) == 0)
        #expect(abs(after.pile.totalArea - (total - taken)) < 0.01)
        #expect(after.revision > revision, "the renderer is told the pile changed")
    }

    @Test func scoopingBareGroundOrAMissingPileTakesNothing() {
        var simulation = snowyGround()
        simulation.scoop(from: .ground, stretch: 300...400)
        let again = simulation.scoop(from: .ground, stretch: 300...400)
        #expect(again == 0)
        let missing = simulation.scoop(from: .dock, stretch: 300...400)
        #expect(missing == 0)
        let offTheEnd = simulation.scoop(from: .ground, stretch: 2000...2100)
        #expect(offTheEnd == 0)
    }
}

@Suite("MeteorShower")
struct MeteorShowerTests {
    private let size = CGSize(width: 1470, height: 956)
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 1470, exposed: [0...1470])
    private let roof = Surface(owner: .window(7), y: 500, originX: 300, width: 800, exposed: [310...1090])

    private func collect(_ shower: inout MeteorShower, seconds: Double) -> [Meteor] {
        var all: [Meteor] = []
        for _ in 0..<Int(seconds * 10) { all += shower.step(deltaTime: 0.1) }
        return all
    }

    @Test func starsArriveAtAboutTheExpectedRate() {
        var shower = MeteorShower(size: size, seed: 3)
        shower.limit = 100
        let meteors = collect(&shower, seconds: 300)
        // One every 1.5 seconds on average.
        #expect(meteors.count > 150)
        #expect(meteors.count < 250)

        var busier = MeteorShower(size: size, seed: 3)
        busier.limit = 100
        busier.intensity = 2
        #expect(collect(&busier, seconds: 300).count > meteors.count * 3 / 2)
    }

    @Test func noStarsAtZeroIntensityAndNeverMoreThanTheLimitAtOnce() {
        var none = MeteorShower(size: size, seed: 3)
        none.intensity = 0
        #expect(collect(&none, seconds: 60).isEmpty)

        var crowded = MeteorShower(size: size, seed: 4)
        crowded.intensity = 50
        crowded.limit = 3
        var flying: [Meteor] = []
        for _ in 0..<600 {
            flying += crowded.step(deltaTime: 0.05)
            flying.removeAll { $0.endTime <= crowded.time }
            #expect(flying.count <= 3)
        }
    }

    @Test func everyStarComesDownAndTravelsTheWayTheSettingSays() {
        var right = MeteorShower(size: size, seed: 9)
        right.setDrift(0.6)
        for meteor in collect(&right, seconds: 60) {
            #expect(meteor.end.y < meteor.start.y)
            #expect(meteor.end.x > meteor.start.x)
            #expect(meteor.duration > 0.1)
            #expect(meteor.position(at: meteor.startTime) == meteor.start)
            #expect(meteor.position(at: meteor.endTime + 5) == meteor.end)
        }
        var left = MeteorShower(size: size, seed: 9)
        left.setDrift(-0.6)
        for meteor in collect(&left, seconds: 60) { #expect(meteor.end.x < meteor.start.x) }
    }

    @Test func aStrongerSettingFlattensThePaths() {
        func meanSlope(_ drift: CGFloat) -> CGFloat {
            var shower = MeteorShower(size: size, seed: 12)
            shower.setDrift(drift)
            let meteors = collect(&shower, seconds: 120)
            return meteors.map { abs(sin($0.heading)) }.reduce(0, +) / CGFloat(max(meteors.count, 1))
        }
        #expect(meanSlope(0.05) > meanSlope(1) + 0.2)
    }

    @Test func starsThatReachAnEdgeBurstThereAndTheOthersBurnOut() {
        var shower = MeteorShower(size: size, seed: 21)
        shower.setSurfaces([roof, ground])
        shower.limit = 100
        let meteors = collect(&shower, seconds: 240)
        let struck = meteors.filter { $0.struck != nil }
        let burnt = meteors.filter { $0.struck == nil }
        #expect(!struck.isEmpty)
        #expect(!burnt.isEmpty)

        for meteor in struck {
            #expect(!meteor.sparks.isEmpty)
            let height: CGFloat = meteor.struck == .ground ? 0 : 500
            #expect(abs(meteor.end.y - height) < 0.001)
            if meteor.struck == .window(7) { #expect((310...1090).contains(meteor.end.x)) }
            // Sparks are thrown upward off the edge.
            for spark in meteor.sparks { #expect(spark.velocity.dy > 0) }
        }
        for meteor in burnt { #expect(meteor.sparks.isEmpty) }
        #expect(struck.contains { $0.struck == .window(7) })
    }

    @Test func aStarStrikesTheFirstEdgeItReachesUnlessItPassesInFront() throws {
        let direction = CGVector(dx: 0.6, dy: -0.8)
        let start = CGPoint(x: 400, y: 900)
        let first = try #require(MeteorShower.firstStrike(
            from: start, direction: direction, reach: 2000, surfaces: [ground, roof]
        ) { _ in true })
        #expect(first.owner == .window(7))
        #expect(abs(first.point.x - 700) < 0.001)

        // Passing in front of the window, it carries on to the ground.
        let second = try #require(MeteorShower.firstStrike(
            from: start, direction: direction, reach: 2000, surfaces: [ground, roof]
        ) { $0 == .ground })
        #expect(second.owner == .ground)

        // Too short a flight reaches nothing, and a star going up lands on nothing.
        #expect(MeteorShower.firstStrike(from: start, direction: direction, reach: 100, surfaces: [ground, roof]) { _ in true } == nil)
        #expect(MeteorShower.firstStrike(
            from: start, direction: CGVector(dx: 0.6, dy: 0.8), reach: 2000, surfaces: [ground, roof]
        ) { _ in true } == nil)
    }

    @Test func sparksFlyOutAndFall() {
        let spark = Meteor.Spark(velocity: CGVector(dx: 100, dy: 200), life: 0.6, size: 4)
        let origin = CGPoint(x: 50, y: 500)
        let early = Meteor.sparkPosition(spark, from: origin, age: 0.1, gravity: 520)
        let late = Meteor.sparkPosition(spark, from: origin, age: 1.0, gravity: 520)
        #expect(early.y > origin.y)
        #expect(late.y < origin.y)
        #expect(late.x > early.x)
    }
}

@Suite("PointerWatch")
struct PointerWatchTests {
    @Test func aRestingPointerIsNoticedAfterItHasRestedLongEnough() {
        var watch = PointerWatch()
        watch.update(position: CGPoint(x: 100, y: 100), at: 0)
        watch.update(position: CGPoint(x: 103, y: 99), at: 1)
        #expect(watch.restingPlace(after: 2) == nil)
        watch.update(position: CGPoint(x: 101, y: 102), at: 2.5)
        #expect(watch.stillFor == 2.5)
        #expect(watch.restingPlace(after: 2) == CGPoint(x: 100, y: 100))
    }

    @Test func movingAwayStartsTheCountAgain() {
        var watch = PointerWatch()
        watch.update(position: CGPoint(x: 100, y: 100), at: 0)
        watch.update(position: CGPoint(x: 100, y: 100), at: 3)
        watch.update(position: CGPoint(x: 400, y: 100), at: 3.5)
        #expect(watch.stillFor == 0)
        #expect(watch.restingPlace(after: 2) == nil)
        #expect(watch.speed == 600)
        #expect(watch.velocity.dx == 600)
    }

    @Test func aPointerOnAnotherScreenIsNotResting() {
        var watch = PointerWatch()
        watch.update(position: CGPoint(x: 100, y: 100), at: 0)
        watch.update(position: CGPoint(x: 100, y: 100), at: 5)
        watch.update(position: nil, at: 6)
        #expect(watch.restingPlace(after: 2) == nil)
        #expect(watch.speed == 0)
        // Coming back counts from when it came back.
        watch.update(position: CGPoint(x: 100, y: 100), at: 7)
        #expect(watch.stillFor == 0)
        #expect(watch.speed == 0)
    }

    @Test func theNearestFirefliesAreChosenNearestFirst() {
        var swarm = FireflySwarm(size: CGSize(width: 1400, height: 900), seed: 8)
        swarm.setCount(30)
        let point = swarm.fireflies[4].position(at: 10)
        let chosen = swarm.nearest(to: point, count: 5, within: 400) { _ in 10 }
        #expect(chosen.first == 4)
        #expect(chosen.count <= 5)
        #expect(Set(chosen).count == chosen.count)
        let distances = chosen.map { index -> CGFloat in
            let position = swarm.fireflies[index].position(at: 10)
            return hypot(position.x - point.x, position.y - point.y)
        }
        #expect(distances == distances.sorted())
        for distance in distances { #expect(distance <= 400) }
        #expect(swarm.nearest(to: point, count: 0, within: 400) { _ in 10 }.isEmpty)
    }
}

@Suite("Drift sweeping")
struct DriftSweepTests {
    private let size = CGSize(width: 800, height: 600)
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 800, exposed: [0...800])

    private func leavesOnTheGround() -> DriftSimulation {
        var simulation = DriftSimulation(size: size, style: .leaves, seed: 11)
        simulation.setSurfaces([ground])
        for _ in 0..<(90 * 30) { simulation.step(deltaTime: 1.0 / 30.0) }
        return simulation
    }

    private func restingSlots(_ simulation: DriftSimulation) -> [Int] {
        simulation.items.indices.filter {
            guard simulation.items[$0].isAlive, case .resting = simulation.items[$0].state else { return false }
            return true
        }
    }

    @Test func aPassingPointerFlicksUpWhatLiesNearItAndLeavesTheRest() throws {
        var simulation = leavesOnTheGround()
        let resting = restingSlots(simulation)
        let slot = try #require(resting.first)
        let spot = simulation.items[slot].position
        let far = resting.filter { abs(simulation.items[$0].position.x - spot.x) > 80 }
        #expect(!far.isEmpty)
        let generation = simulation.items[slot].generation
        let restingBefore = simulation.restingCount

        let moved = simulation.sweep(at: CGPoint(x: spot.x - 5, y: spot.y + 4), velocity: CGVector(dx: 500, dy: 0))
        #expect(moved >= 1)
        #expect(simulation.items[slot].state == .falling)
        #expect(simulation.items[slot].generation != generation, "the renderer gives it a new path")
        #expect(simulation.restingCount == restingBefore - moved)
        for other in far {
            if case .resting = simulation.items[other].state { continue }
            Issue.record("a leaf far from the pointer was moved")
        }

        // It goes up and along the way the pointer was going, then comes down again.
        let soon = simulation.position(ofSlot: slot, at: simulation.time + 0.3)
        #expect(soon.x > spot.x + 20)
        #expect(soon.y > spot.y)
        let later = simulation.position(ofSlot: slot, at: simulation.time + 8)
        #expect(later.y < spot.y)
    }

    @Test func aSweptLeafComesToRestAgain() throws {
        var simulation = leavesOnTheGround()
        // One lying well away from the ends of the ground, so it cannot be flicked off the screen.
        let slot = try #require(restingSlots(simulation).first { (300...600).contains(simulation.items[$0].position.x) })
        let spot = simulation.items[slot].position
        simulation.sweep(at: spot, velocity: CGVector(dx: -400, dy: 0))
        #expect(simulation.items[slot].state == .falling)
        let generation = simulation.items[slot].generation

        for _ in 0..<(8 * 30) { simulation.step(deltaTime: 1.0 / 30.0) }
        let item = simulation.items[slot]
        #expect(item.isAlive)
        #expect(item.generation == generation, "it is the same leaf, on the same flight")
        guard case .resting(let owner, _) = item.state else {
            Issue.record("the leaf should have settled on the ground again")
            return
        }
        #expect(owner == .ground)
        #expect(item.position.x < spot.x - 20)
    }

    @Test func aStillPointerSweepsNothing() {
        var simulation = leavesOnTheGround()
        let spot = simulation.items[restingSlots(simulation)[0]].position
        let moved = simulation.sweep(at: spot, velocity: .zero)
        #expect(moved == 0)
    }

    @Test func theFuturePathOfASweptLeafFollowsItsFlight() throws {
        var simulation = leavesOnTheGround()
        let slot = try #require(restingSlots(simulation).first)
        simulation.sweep(at: simulation.items[slot].position, velocity: CGVector(dx: 300, dy: 100))
        let path = simulation.futurePath(ofSlot: slot, interval: 0.1)
        #expect(path.count > 10)
        #expect(path[0] == simulation.items[slot].position)
        #expect(path[3] == simulation.position(ofSlot: slot, at: simulation.time + 0.3))
        // Up first, down at the end.
        #expect(path[2].y > path[0].y)
        #expect(path[path.count - 1].y < path[0].y)
    }
}

@Suite("RolledSnowball")
struct RolledSnowballTests {
    @Test func itGrowsAsItGathersSnowAndStopsAtFullSize() {
        var ball = RolledSnowball()
        #expect(ball.radius == RolledSnowball.startRadius)
        // Three hundred points over snow ten points deep.
        for _ in 0..<30 { ball.roll(by: 10, gathering: 100) }
        #expect(ball.radius > 22)
        #expect(ball.radius < 28)
        #expect(!ball.isFullSize)

        for _ in 0..<200 { ball.roll(by: 10, gathering: 100) }
        #expect(ball.isFullSize)
        #expect(ball.radius == RolledSnowball.maxRadius)
    }

    @Test func onBareGroundItStillGrowsALittle() {
        var ball = RolledSnowball()
        for _ in 0..<30 { ball.roll(by: 10, gathering: 0) }
        #expect(ball.radius > RolledSnowball.startRadius + 3)
        #expect(ball.radius < 16)
    }

    @Test func rollingEitherWayGrowsItButTurnsItOppositeWays() {
        var right = RolledSnowball()
        var left = RolledSnowball()
        right.roll(by: 40, gathering: 50)
        left.roll(by: -40, gathering: 50)
        #expect(right.radius == left.radius)
        #expect(right.radius > RolledSnowball.startRadius)
        #expect(right.angle < 0)
        #expect(left.angle == -right.angle)
    }

    @Test func aBiggerBallTurnsMoreSlowly() {
        var small = RolledSnowball(radius: 10)
        var big = RolledSnowball(radius: 30)
        small.roll(by: 30, gathering: 0)
        big.roll(by: 30, gathering: 0)
        #expect(abs(small.angle) > abs(big.angle) * 2.5)
        // A full-size ball keeps turning but grows no more.
        #expect(big.radius == RolledSnowball.maxRadius)
    }

    @Test func itsTrackCoversTheGroundItRolledOver() {
        let ball = RolledSnowball(radius: 20)
        let track = ball.track(from: 100, to: 160)
        #expect(track.lowerBound == 86)
        #expect(track.upperBound == 174)
        #expect(ball.track(from: 160, to: 100) == track)
    }
}

@Suite("SnowballStack")
struct SnowballStackTests {
    @Test func aBallMayRestOnOneItsOwnSizeOrBigger() {
        #expect(SnowballStack.canRest(15, on: 25))
        #expect(SnowballStack.canRest(25, on: 25))
        #expect(SnowballStack.canRest(26, on: 25))
        #expect(!SnowballStack.canRest(30, on: 20))
    }

    @Test func eachBallSinksALittleIntoTheOneBelow() {
        let heights = SnowballStack.centerHeights(for: [25, 18, 13])
        #expect(heights.count == 3)
        #expect(heights[0] == 25)
        #expect(heights[1] > 25)
        #expect(heights[1] - heights[0] < 25 + 18)
        #expect(heights[2] - heights[1] < 18 + 13)
        #expect(SnowballStack.height(of: [25, 18, 13]) == heights[2] + 13)
        #expect(SnowballStack.height(of: [20]) == 40)
        #expect(SnowballStack.height(of: []) == 0)
    }

    @Test func aBallLetGoOverAStackLandsOnIt() {
        let top = CGPoint(x: 500, y: 300)
        // Directly above, from any height.
        #expect(SnowballStack.lands(ballAt: CGPoint(x: 500, y: 330), radius: 15, onStackWithTop: top, topRadius: 25))
        #expect(SnowballStack.lands(ballAt: CGPoint(x: 512, y: 600), radius: 15, onStackWithTop: top, topRadius: 25))
        // Overlapping the top a little still counts.
        #expect(SnowballStack.lands(ballAt: CGPoint(x: 500, y: 305), radius: 15, onStackWithTop: top, topRadius: 25))
        // Off to one side, or let go beside the stack lower down, it does not.
        #expect(!SnowballStack.lands(ballAt: CGPoint(x: 540, y: 330), radius: 15, onStackWithTop: top, topRadius: 25))
        #expect(!SnowballStack.lands(ballAt: CGPoint(x: 500, y: 270), radius: 15, onStackWithTop: top, topRadius: 25))
    }

    @Test func theBottomBallSetsTheSnowmansSize() {
        #expect(SnowballStack.snowmanScale(for: [25, 18, 13]) == 1)
        #expect(SnowballStack.snowmanScale(for: [30, 20, 14]) == 1.2)
        // Within limits, so a snowman is never a speck or a giant.
        #expect(SnowballStack.snowmanScale(for: [8, 8, 8]) == 0.55)
        #expect(SnowballStack.snowmanScale(for: []) == 1)
    }
}

@Suite("Rolling along an edge")
struct RollingSurfaceTests {
    private let dock = Surface(owner: .dock, y: 70, originX: 300, width: 600, exposed: [300...900])
    private let roof = Surface(owner: .window(4), y: 400, originX: 200, width: 500, exposed: [210...450])

    @Test func aBallHeldNearAnEdgeRollsOnIt() {
        let surfaces = [roof, dock]
        // Exactly on it, a little above, and a little below.
        #expect(Perching.rollingSurface(under: CGPoint(x: 500, y: 90), radius: 20, in: surfaces)?.owner == .dock)
        #expect(Perching.rollingSurface(under: CGPoint(x: 500, y: 125), radius: 20, in: surfaces)?.owner == .dock)
        #expect(Perching.rollingSurface(under: CGPoint(x: 500, y: 80), radius: 20, in: surfaces)?.owner == .dock)
        #expect(Perching.rollingSurface(under: CGPoint(x: 300, y: 425), radius: 20, in: surfaces)?.owner == .window(4))
    }

    @Test func pulledClearItComesAway() {
        let surfaces = [roof, dock]
        #expect(Perching.rollingSurface(under: CGPoint(x: 500, y: 200), radius: 20, in: surfaces) == nil)
        #expect(Perching.rollingSurface(under: CGPoint(x: 500, y: 40), radius: 20, in: surfaces) == nil)
        // Past the end of the edge, or over a part of it that is covered.
        #expect(Perching.rollingSurface(under: CGPoint(x: 950, y: 90), radius: 20, in: surfaces) == nil)
        #expect(Perching.rollingSurface(under: CGPoint(x: 600, y: 420), radius: 20, in: surfaces) == nil)
    }
}

@Suite("PlacedCharacter sizes")
struct PlacedCharacterSizeTests {
    @Test func aCharacterSavedBeforeSizesExistedIsStandardSize() throws {
        let old = #"[{"id":"A","x":10,"y":20,"variant":2}]"#
        let decoded = try JSONDecoder().decode([PlacedCharacter].self, from: Data(old.utf8))
        #expect(decoded.count == 1)
        #expect(decoded[0].scale == nil)
        #expect(decoded[0].relativeSize == 1)
        #expect(decoded[0].variant == 2)
    }

    @Test func aSizeSurvivesBeingSaved() throws {
        let small = PlacedCharacter(x: 1, y: 2, variant: 0, scale: 0.7)
        let data = try JSONEncoder().encode([small])
        let back = try JSONDecoder().decode([PlacedCharacter].self, from: data)
        #expect(back == [small])
        #expect(abs(back[0].relativeSize - 0.7) < 0.0001)
    }
}

@Suite("SnowSweep")
struct SnowSweepTests {
    private let dock = Surface(owner: .dock, y: 70, originX: 300, width: 600, exposed: [300...900])

    @Test func thePointerIsInTheSnowOnlyWhereTheSnowIs() {
        // Snow ten points deep: from the edge up to a little above the top of the snow.
        #expect(SnowSweep.isInSnow(CGPoint(x: 500, y: 74), on: dock, depth: 10))
        #expect(SnowSweep.isInSnow(CGPoint(x: 500, y: 85), on: dock, depth: 10))
        #expect(!SnowSweep.isInSnow(CGPoint(x: 500, y: 95), on: dock, depth: 10))
        // Deep snow reaches higher.
        #expect(SnowSweep.isInSnow(CGPoint(x: 500, y: 95), on: dock, depth: 24))
        // Below the edge is inside the Dock, not in the snow; and past the end of the edge is off it.
        #expect(!SnowSweep.isInSnow(CGPoint(x: 500, y: 60), on: dock, depth: 10))
        #expect(!SnowSweep.isInSnow(CGPoint(x: 950, y: 74), on: dock, depth: 10))
    }

    @Test func aThinPatchDoesNotBreakASweepButCannotStartOne() {
        // Just above the edge still counts where the snow is thin or missing, so a sweep carries across.
        #expect(SnowSweep.isInSnow(CGPoint(x: 500, y: 76), on: dock, depth: 0.5))
        #expect(SnowSweep.isInSnow(CGPoint(x: 500, y: 76), on: dock, depth: 0))
        #expect(!SnowSweep.isInSnow(CGPoint(x: 500, y: 90), on: dock, depth: 0.5))
        // A sweep begins only where there is snow to see.
        #expect(!SnowSweep.canStartSweep(depth: 0.5))
        #expect(SnowSweep.canStartSweep(depth: 1.5))
    }

    @Test func aPointerMovingIntoABallPushesIt() {
        let ball = CGPoint(x: 500, y: 90)   // radius 20, sitting on the edge at 70
        // Reaching its left side, moving right; and its right side, moving left.
        #expect(SnowSweep.pushes(from: CGPoint(x: 470, y: 85), to: CGPoint(x: 478, y: 85), ballAt: ball, radius: 20))
        #expect(SnowSweep.pushes(from: CGPoint(x: 530, y: 85), to: CGPoint(x: 522, y: 85), ballAt: ball, radius: 20))
        // Moving away from it, standing still, still short of it, or passing over the top of it.
        #expect(!SnowSweep.pushes(from: CGPoint(x: 478, y: 85), to: CGPoint(x: 470, y: 85), ballAt: ball, radius: 20))
        #expect(!SnowSweep.pushes(from: CGPoint(x: 478, y: 85), to: CGPoint(x: 478, y: 85), ballAt: ball, radius: 20))
        #expect(!SnowSweep.pushes(from: CGPoint(x: 400, y: 85), to: CGPoint(x: 420, y: 85), ballAt: ball, radius: 20))
        #expect(!SnowSweep.pushes(from: CGPoint(x: 470, y: 140), to: CGPoint(x: 478, y: 140), ballAt: ball, radius: 20))
    }

    @Test func aFastPointerStillPushesABallItHasJumpedPast() {
        // A new ball five points across; the pointer covers thirty between looks and lands beyond it.
        let small = CGPoint(x: 507, y: 75)
        #expect(SnowSweep.pushes(from: CGPoint(x: 500, y: 74), to: CGPoint(x: 530, y: 74), ballAt: small, radius: 5))
        // But a ball that was already well behind it is not dragged along.
        #expect(!SnowSweep.pushes(from: CGPoint(x: 540, y: 74), to: CGPoint(x: 570, y: 74), ballAt: small, radius: 5))
    }

    @Test func aPushedBallStaysJustAheadOfThePointer() {
        #expect(SnowSweep.pushedCenterX(from: CGPoint(x: 470, y: 85), to: CGPoint(x: 480, y: 85), radius: 20) == 502)
        #expect(SnowSweep.pushedCenterX(from: CGPoint(x: 530, y: 85), to: CGPoint(x: 520, y: 85), radius: 20) == 498)
    }
}

@Suite("ThrownSnowball")
struct ThrownSnowballTests {
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 1400, exposed: [0...1400])
    private let roof = Surface(owner: .window(3), y: 300, originX: 400, width: 400, exposed: [410...790])

    private func fly(_ ball: inout ThrownSnowball, surfaces: [Surface]) -> ThrownSnowball.Outcome {
        for _ in 0..<600 {
            let outcome = ball.step(1.0 / 60, surfaces: surfaces)
            if outcome != .flying { return outcome }
        }
        return .flying
    }

    @Test func aBallThrownUpComesDownOnTheEdgeBelow() {
        // Thrown hard enough to rise well above the window's top, 200 points higher up.
        var ball = ThrownSnowball(center: CGPoint(x: 200, y: 100), velocity: CGVector(dx: 300, dy: 1100), radius: 15)
        let outcome = fly(&ball, surfaces: [roof, ground])
        guard case .landed(let owner, let point, let speed) = outcome else {
            Issue.record("the ball should have landed")
            return
        }
        // Thrown from the left of the window toward it, it comes down on the window's top.
        #expect(owner == .window(3))
        #expect(point.y == 300)
        #expect((410...790).contains(point.x))
        #expect(speed > 300)
        #expect(ball.center.y == 315)
    }

    @Test func goingUpItPassesAnEdgeAndLandsOnItOnTheWayDown() {
        // Starts below the window's top, directly under it.
        var ball = ThrownSnowball(center: CGPoint(x: 600, y: 200), velocity: CGVector(dx: 0, dy: 900), radius: 15)
        var highest: CGFloat = 0
        var outcome = ThrownSnowball.Outcome.flying
        for _ in 0..<600 where outcome == .flying {
            outcome = ball.step(1.0 / 60, surfaces: [roof, ground])
            highest = max(highest, ball.center.y)
        }
        #expect(highest > 350)
        #expect(outcome == .landed(on: .window(3), at: CGPoint(x: 600, y: 300), speed: ball.speed))
    }

    @Test func aBallThatMissesEveryEdgeKeepsFalling() {
        var ball = ThrownSnowball(center: CGPoint(x: 2000, y: 100), velocity: CGVector(dx: 100, dy: 0), radius: 15)
        #expect(fly(&ball, surfaces: [roof, ground]) == .flying)
        #expect(ball.center.y < -1000)
    }

    @Test func howFastItWasLetGoComesFromTheLastMoments() {
        // Moving right at 1000 points a second, sampled every hundredth of a second.
        let swing = (0...12).map { (time: Double($0) * 0.01, point: CGPoint(x: Double($0) * 10, y: 50)) }
        let velocity = ThrownSnowball.releaseVelocity(from: swing)
        #expect(abs(velocity.dx - 1000) < 1)
        #expect(abs(velocity.dy) < 1)

        // A hand that swung and then held still for a moment has not thrown anything.
        var paused = swing
        paused.append((time: 0.5, point: CGPoint(x: 120, y: 50)))
        #expect(ThrownSnowball.releaseVelocity(from: paused) == .zero)
        #expect(ThrownSnowball.releaseVelocity(from: []) == .zero)
    }
}

@Suite("SnowballDrop")
struct SnowballDropTests {
    @Test("A snowball let go in the air breaks where it lands")
    func droppedFromAHeightBreaks() {
        #expect(SnowballDrop.breaks(fallingFrom: 60))
        #expect(SnowballDrop.breaks(fallingFrom: 400))
        #expect(SnowballDrop.breaks(fallingFrom: SnowballDrop.settingDownHeight + 1))
    }

    @Test("A snowball set down stays whole")
    func setDownStaysWhole() {
        #expect(!SnowballDrop.breaks(fallingFrom: 0))
        #expect(!SnowballDrop.breaks(fallingFrom: 1.5))
        #expect(!SnowballDrop.breaks(fallingFrom: SnowballDrop.settingDownHeight))
    }

    @Test("A single ball lifted clear of an edge is always high enough to break")
    func liftedClearOfAnEdgeBreaks() throws {
        // While a single ball is within reach of an edge it stays on the edge and rolls. The moment
        // it comes away it is further up than a ball can be set down from, so there is no height
        // at which a ball in the hand is neither rolling nor breakable.
        let edge = Surface(owner: .ground, y: 100, originX: 0, width: 800, exposed: [0...800])
        let radius: CGFloat = 12
        var lowestFree: CGFloat?
        for lift in stride(from: CGFloat(0), through: 120, by: 1) {
            let center = CGPoint(x: 400, y: edge.y + radius + lift)
            if Perching.rollingSurface(under: center, radius: radius, in: [edge]) == nil {
                lowestFree = lift
                break
            }
        }
        let free = try #require(lowestFree)
        #expect(SnowballDrop.breaks(fallingFrom: free))
    }
}
