import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

/// Snowballs and snowmen together, and on windows that are moved the way people really move them.
@Suite("The Dock as a solid block")
struct SolidDockTests {
    private func surfaces(clear: ClosedRange<CGFloat> = 180...1290) -> [Surface] {
        [
            Surface(owner: .window(4), y: 500, originX: 300, width: 400, exposed: [300...700]),
            Surface(owner: .dock, y: 64, originX: 246, width: 978, exposed: [246...1224]),
            Surface(
                owner: .ground, y: 0, originX: 0, width: 1470,
                exposed: [0...clear.lowerBound, clear.upperBound...1470].filter { $0.upperBound > $0.lowerBound }
            ),
        ]
    }

    @Test func theDockEndsHalfwayBetweenItsEdgeAndTheStretchKeptClearForIt() {
        let solid = Perching.withSolidDock(surfaces())
        let dock = solid.first { $0.owner == .dock }
        let ground = solid.first { $0.owner == .ground }
        #expect(dock?.exposed == [213...1257])
        #expect(ground?.exposed == [0...213, 1257...1470])
        // Where it is and how wide it is taken to be are as they were.
        #expect(dock?.originX == 246)
        #expect(dock?.width == 978)
    }

    @Test func nothingIsLeftToFallThroughAnywhereAlongTheBottom() {
        let solid = Perching.withSolidDock(surfaces())
        for x in stride(from: CGFloat(0.5), to: 1470, by: 1) {
            #expect(Perching.landing(below: CGPoint(x: x, y: 400), in: solid, reach: 0) != nil, "nothing under x = \(x)")
        }
        // Before, there was a gap at each end of the Dock.
        #expect(Perching.landing(below: CGPoint(x: 200, y: 400), in: surfaces(), reach: 0) == nil)
    }

    @Test func otherEdgesAreLeftAlone() {
        let before = surfaces()
        let solid = Perching.withSolidDock(before)
        #expect(solid.count == before.count)
        #expect(solid.first { $0.owner == .window(4) } == before.first { $0.owner == .window(4) })
    }

    @Test func aDockThatReachesTheSideOfTheScreenLeavesTheBottomWhatRoomThereIs() {
        // Kept clear all the way to the left side: the floor there starts halfway to the Dock's end.
        let solid = Perching.withSolidDock(surfaces(clear: 0...1290))
        #expect(solid.first { $0.owner == .dock }?.exposed == [123...1257])
        #expect(solid.first { $0.owner == .ground }?.exposed == [0...123, 1257...1470])
    }

    @Test func withoutADockNothingChanges() {
        let plain = [Surface(owner: .ground, y: 0, originX: 0, width: 1470, exposed: [0...1470])]
        #expect(Perching.withSolidDock(plain) == plain)
    }

    @Test func aSnowballBowledOffTheEndOfTheDockLandsBesideItAndStays() {
        let solid = Perching.withSolidDock(surfaces())
        var field = SnowballField()
        field.put(SnowballBody(
            center: CGPoint(x: 1200, y: 64 + 12), velocity: CGVector(dx: 420, dy: 0),
            roll: RolledSnowball(radius: 12), phase: .rolling(on: .dock)
        ), as: "ball")
        var events: [SnowballField.Event] = []
        var time: CGFloat = 0
        for _ in 0..<600 where field.isBusy {
            time += 1.0 / 60.0
            events += field.step(1.0 / 60.0, at: time, surfaces: solid) { _, _ in 0 }
        }
        let ball = field.balls["ball"]
        #expect(events.contains(.rolledOff("ball")))
        #expect(ball?.owner == .ground)
        #expect((ball?.center.x ?? 0) > 1257)
        // Whole: it is not far down from the top of the Dock.
        #expect(!events.contains { if case .broke = $0 { return true } else { return false } })
    }

    @Test func aSnowballRolledAlongTheBottomComesBackOffTheSideOfTheDock() {
        let solid = Perching.withSolidDock(surfaces())
        var field = SnowballField()
        field.put(SnowballBody(
            center: CGPoint(x: 120, y: 12), velocity: CGVector(dx: 700, dy: 0),
            roll: RolledSnowball(radius: 12), phase: .rolling(on: .ground)
        ), as: "ball")
        var time: CGFloat = 0
        var furthest: CGFloat = 0
        for _ in 0..<600 where field.isBusy {
            time += 1.0 / 60.0
            _ = field.step(1.0 / 60.0, at: time, surfaces: solid) { _, _ in 0 }
            furthest = max(furthest, field.balls["ball"]?.center.x ?? 0)
        }
        #expect(furthest <= 213.5)
        #expect(field.balls["ball"]?.owner == .ground)
        #expect((field.balls["ball"]?.center.x ?? 999) < 213)
    }
}

@Suite("SnowballField")
struct SnowballFieldTests {
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 1470, exposed: [0...1470])
    private let ledge = Surface(
        owner: .window(1), y: 500, originX: 400, width: 600, exposed: [410...990], ledge: 410...990
    )

    private func thrown(radius: CGFloat, from point: CGPoint, velocity: CGVector, fragile: Bool = true) -> SnowballBody {
        SnowballBody(center: point, velocity: velocity, roll: RolledSnowball(radius: radius), isFragile: fragile)
    }

    private func snowman(at x: CGFloat = 700, scale: CGFloat = 1) -> SnowballField.Stander {
        .snowman(feet: CGPoint(x: x, y: 0), scale: scale, on: .ground)
    }

    private func broke(_ events: [SnowballField.Event], _ id: String) -> Bool {
        events.contains { if case .broke(id, _, _, _, _) = $0 { return true } else { return false } }
    }

    private func wasStruck(_ events: [SnowballField.Event], _ id: String) -> Bool {
        events.contains { if case .struck(id, _, _, _) = $0 { return true } else { return false } }
    }

    // MARK: Rest

    @Test func aFieldWhereNothingMovesIsNotBusy() {
        var carried = CarriedField(surfaces: [ground])
        #expect(!carried.field.isBusy)
        carried.field.put(CarriedField.ball(radius: 12, at: 300, on: ground), as: "ball")
        carried.field.stand(snowman(), as: "man")
        #expect(!carried.field.isBusy)
        carried.run(for: 1)
        #expect(carried.events.isEmpty)
        #expect(carried.field.balls["ball"]?.center == CGPoint(x: 300, y: 12))
        #expect(carried.field.standers["man"]?.balance.isStill == true)
    }

    @Test func itIsBusyWhileSomethingRollsAndRestsWhenItStops() {
        var carried = CarriedField(surfaces: [ground])
        var ball = CarriedField.ball(radius: 12, at: 300, on: ground)
        ball.shove(at: 400)
        carried.field.put(ball, as: "ball")
        #expect(carried.field.isBusy)
        carried.run(for: 3)
        #expect(!carried.field.isBusy)
        #expect(carried.events == [.cameToRest("ball")])
    }

    @Test func aLedgeWithNothingOnItShakesNothing() {
        var carried = CarriedField(surfaces: [ledge, ground])
        carried.field.put(CarriedField.ball(radius: 12, at: 300, on: ground), as: "ball")
        carried.field.ledgeMoved(.window(1), at: CGVector(dx: 2500, dy: 0), time: 0)
        #expect(!carried.field.isBusy)
        #expect(carried.field.velocity(of: .window(1)) == .zero)
    }

    @Test func takingThingsOutLeavesNothingBehind() {
        var field = SnowballField()
        field.put(CarriedField.ball(radius: 12, at: 300, on: ground), as: "ball")
        field.stand(snowman(), as: "man")
        #expect(field.removeBall("ball")?.radius == 12)
        #expect(field.removeBall("ball") == nil)
        #expect(field.removeStander("man") != nil)
        #expect(field.removeStander("man") == nil)
        #expect(field.balls.isEmpty)
        #expect(field.standers.isEmpty)
        field.put(CarriedField.ball(radius: 12, at: 300, on: ground), as: "ball")
        field.removeAll()
        #expect(field.balls.isEmpty)
        #expect(!field.isBusy)
    }

    // MARK: A window moved the way one usually moves one

    private struct Ride {
        /// The furthest the snowman leaned, and whether it went over.
        var lean: CGFloat = 0
        var wentOver = false
        /// The furthest the ball got from its spot on the window while still on it.
        var slip: CGFloat = 0
        /// Whether the ball was still on the window, and whole, at the end.
        var ballStayed = false
        var events: [SnowballField.Event] = []
    }

    private func ride(_ drag: WindowDrag, seed: UInt64) -> Ride {
        var carried = CarriedField(surfaces: [ledge, ground])
        carried.field.stand(.snowman(feet: CGPoint(x: 600, y: 500), scale: 1, on: .window(1)), as: "man")
        carried.field.put(CarriedField.ball(radius: 12, at: 800, on: ledge), as: "ball")
        var drag = drag
        drag.seed = seed
        var result = Ride()
        drag.run(on: &carried, ledge: ledge, others: [ground]) { now, _ in
            if let man = now.field.standers["man"] { result.lean = max(result.lean, abs(man.balance.tilt)) }
            if let ball = now.field.balls["ball"], ball.owner == .window(1), let window = now.surfaces.first {
                result.slip = max(result.slip, abs(ball.center.x - window.originX - 400))
            }
        }
        result.wentOver = carried.field.standers["man"] == nil
        result.ballStayed = carried.field.balls["ball"]?.owner == .window(1)
        result.events = carried.events
        return result
    }

    @Test func anEverydayDragLeavesASnowballWhereItLiesAndASnowmanStanding() {
        let drags: [(name: String, drag: WindowDrag)] = [
            ("slowly sideways", .move(by: CGVector(dx: 300, dy: 0), in: 1.2)),
            ("sideways", .move(by: CGVector(dx: 400, dy: 0), in: 0.6)),
            ("right across", .move(by: CGVector(dx: -390, dy: 0), in: 0.9)),
            ("down", .move(by: CGVector(dx: 0, dy: -300), in: 0.5)),
            ("up", .move(by: CGVector(dx: 0, dy: 300), in: 0.5)),
            ("across and down", .move(by: CGVector(dx: 300, dy: -200), in: 0.6)),
            ("quickly", .move(by: CGVector(dx: 400, dy: 0), in: 0.45)),
            ("a long way", .move(by: CGVector(dx: 800, dy: 0), in: 0.8)),
            ("a little wiggle", .shake(by: CGVector(dx: 15, dy: 0), timesPerSecond: 1.5, for: 2)),
            ("a wiggle", .shake(by: CGVector(dx: 40, dy: 0), timesPerSecond: 2, for: 2)),
        ]
        for (name, drag) in drags {
            for seed in UInt64(1)...6 {
                let result = ride(drag, seed: seed)
                #expect(!result.wentOver, "dragged \(name)")
                #expect(result.lean < 0.3, "dragged \(name)")
                #expect(result.ballStayed, "dragged \(name)")
                #expect(result.slip < 0.5, "dragged \(name)")
                #expect(result.events.isEmpty, "dragged \(name)")
            }
        }
    }

    @Test func aSnowmanRocksWhenItsWindowIsMovedSidewaysAndNotWhenItGoesStraightUpOrDown() {
        for seed in UInt64(1)...4 {
            #expect(ride(.move(by: CGVector(dx: 400, dy: 0), in: 0.6), seed: seed).lean > 0.06)
            #expect(ride(.move(by: CGVector(dx: 0, dy: -300), in: 0.5), seed: seed).lean < 0.01)
        }
    }

    @Test func theHarderAWindowIsMovedTheMoreItsSnowmanRocks() {
        func lean(_ seconds: Double) -> CGFloat {
            (UInt64(1)...4).map { ride(.move(by: CGVector(dx: 400, dy: 0), in: seconds), seed: $0).lean }.reduce(0, +) / 4
        }
        #expect(lean(1.2) < lean(0.8))
        #expect(lean(0.8) < lean(0.5))
    }

    @Test func aFlickLeavesASnowballBehindButTheSnowmanKeepsItsFeet() {
        var leftBehind = 0
        for seed in UInt64(1)...8 {
            let result = ride(.move(by: CGVector(dx: 450, dy: 0), in: 0.22), seed: seed)
            if result.slip > 30 || !result.ballStayed { leftBehind += 1 }
            #expect(!result.wentOver)
            #expect(result.lean > 0.2)
        }
        #expect(leftBehind >= 6)
    }

    @Test func rockingAWindowInTimeWithItsSnowmanBringsTheSnowmanDown() {
        for seed in UInt64(1)...4 {
            let result = ride(.shake(by: CGVector(dx: 170, dy: 0), timesPerSecond: 2, for: 3), seed: seed)
            #expect(result.wentOver)
            #expect(result.events.contains(.toppled("man", into: ["man/0", "man/1", "man/2"])))
        }
    }

    @Test func aBallThatRollsOffAMovingWindowTakesTheWindowsSpeedWithIt() {
        var carried = CarriedField(surfaces: [ledge, ground])
        carried.field.put(CarriedField.ball(radius: 12, at: 960, on: ledge), as: "ball")
        // The window gathers speed gently, to six hundred points a second leftwards, and the ball
        // rides along. Then the ball is given a push to the right, towards the end of the window.
        var time: CGFloat = 0
        func move(at speed: CGFloat) {
            carried.field.ledgeMoved(.window(1), at: CGVector(dx: speed, dy: 0), time: time)
            time += 1.0 / 30
            carried.events += carried.field.step(1.0 / 30, at: time, surfaces: [ledge, ground])
        }
        for step in 1...30 { move(at: -20 * CGFloat(step)) }
        #expect(carried.field.balls["ball"]?.phase == .resting(on: .window(1)))
        // The steadied speed runs a little behind a window that is still gathering speed.
        #expect(abs(carried.field.velocity(of: .window(1)).dx + 600) < 110)

        carried.field.change(ball: "ball") { $0.shove(at: 220) }
        for _ in 0..<12 where carried.field.balls["ball"]?.isAirborne == false { move(at: -600) }

        // Rolling right at two hundred or so along a window going left at six hundred, it leaves
        // the end of the window going left.
        let flying = carried.field.balls["ball"]
        #expect(carried.events.contains(.rolledOff("ball")))
        #expect(flying?.isAirborne == true)
        #expect((flying?.velocity.dx ?? 0) < -250)
        #expect((flying?.velocity.dx ?? 0) > -520)
    }

    @Test func aBallLyingOnAWindowThatIsJerkedAwayIsLeftBehind() {
        var carried = CarriedField(surfaces: [ledge, ground])
        carried.field.put(CarriedField.ball(radius: 12, at: 700, on: ledge), as: "ball")
        // From nothing to twenty-five hundred points a second, at once.
        var time: CGFloat = 0
        for _ in 0..<6 {
            carried.field.ledgeMoved(.window(1), at: CGVector(dx: 2500, dy: 0), time: time)
            time += 1.0 / 30
            _ = carried.field.step(1.0 / 30, at: time, surfaces: [ledge, ground])
        }
        // Along the window it is rolling backwards, having been left behind by most of the jerk.
        let ball = carried.field.balls["ball"]
        #expect(ball?.phase == .rolling(on: .window(1)))
        #expect((ball?.velocity.dx ?? 0) < -500)
    }

    // MARK: Snowballs meeting

    @Test func aSnowballBowledIntoAnotherSetsItRollingAndTheyEndUpApart() {
        var carried = CarriedField(surfaces: [ground])
        var bowled = CarriedField.ball(radius: 14, at: 300, on: ground)
        bowled.shove(at: 700)
        carried.field.put(bowled, as: "bowled")
        carried.field.put(CarriedField.ball(radius: 14, at: 380, on: ground), as: "lying")
        carried.run(for: 4)

        #expect(carried.events.contains { if case .bumped("bowled", "lying", _) = $0 { return true } else { return false } })
        guard let first = carried.field.balls["bowled"], let second = carried.field.balls["lying"] else {
            Issue.record("both balls should still be there")
            return
        }
        #expect(!carried.field.isBusy)
        // The one that was lying still has been sent on, further than the one that hit it went
        // after they met: snow is soft, and most of the blow goes into the ball in front.
        let meetingPlace = 380 - SnowballField.touchingDistance(14, 14)
        #expect(second.center.x > 420)
        #expect(second.center.x - 380 > first.center.x - meetingPlace)
        #expect(second.center.x - first.center.x >= SnowballField.touchingDistance(first.radius, second.radius) - 0.5)
    }

    @Test func aSmallSnowballBouncesOffABigOne() {
        var carried = CarriedField(surfaces: [ground])
        var small = CarriedField.ball(radius: 7, at: 300, on: ground)
        small.shove(at: 600)
        carried.field.put(small, as: "small")
        carried.field.put(CarriedField.ball(radius: 30, at: 400, on: ground), as: "big")
        var turnedBack = false
        for _ in 0..<240 {
            carried.step(deltaTime: 1.0 / 60)
            if (carried.field.balls["small"]?.velocity.dx ?? 0) < 0 { turnedBack = true }
        }
        #expect(turnedBack)
        // The big one barely moved.
        #expect(abs((carried.field.balls["big"]?.center.x ?? 0) - 400) < 12)
    }

    @Test func snowballsSetDownOnTopOfEachOtherEaseApart() {
        var carried = CarriedField(surfaces: [ground])
        carried.field.put(CarriedField.ball(radius: 12, at: 500, on: ground), as: "one")
        carried.field.put(CarriedField.ball(radius: 12, at: 506, on: ground), as: "other")
        // Nothing is moving, so somebody has to look: the field is stepped once, as it is when a ball is put down.
        carried.run(for: 3)
        let one = carried.field.balls["one"]!
        let other = carried.field.balls["other"]!
        #expect(other.center.x - one.center.x >= 23.5)
        #expect(!carried.field.isBusy)
    }

    @Test func snowballsOnDifferentEdgesPassEachOtherBy() {
        var carried = CarriedField(surfaces: [ledge, ground])
        var low = CarriedField.ball(radius: 12, at: 600, on: ground)
        low.shove(at: 500)
        carried.field.put(low, as: "low")
        carried.field.put(CarriedField.ball(radius: 12, at: 640, on: ledge), as: "high")
        carried.run(for: 3)
        #expect(carried.field.balls["high"]?.center == CGPoint(x: 640, y: 512))
        #expect(!carried.events.contains { if case .bumped = $0 { return true } else { return false } })
    }

    // MARK: Snowballs and snowmen

    @Test func aBigSnowballThrownHardAtASnowmansHeadBringsItDown() {
        var carried = CarriedField(surfaces: [ground])
        carried.field.stand(snowman(), as: "man")
        carried.field.put(
            thrown(radius: 28, from: CGPoint(x: 560, y: 86), velocity: CGVector(dx: 1500, dy: 60)), as: "ball", launchedAt: -1
        )
        carried.run(for: 4)

        #expect(wasStruck(carried.events, "man"))
        #expect(broke(carried.events, "ball"))
        #expect(carried.events.contains(.toppled("man", into: ["man/0", "man/1", "man/2"])))
        #expect(carried.field.standers.isEmpty)
        // It comes apart into the three snowballs it was made of, which come to rest whole on the ground.
        let shape = SnowmanBuild.Shape()
        #expect(carried.field.balls.count == 3)
        for (index, name) in ["man/0", "man/1", "man/2"].enumerated() {
            let piece = carried.field.balls[name]
            #expect(piece?.phase == .resting(on: .ground))
            #expect(abs((piece?.radius ?? 0) - shape.radii[index]) < 1.5)
            // It fell away from the blow.
            #expect((piece?.center.x ?? 0) > 700)
        }
        #expect(!carried.field.isBusy)
        // Whole and apart: no two of them are in the same place.
        let pieces = carried.field.balls.values.sorted { $0.center.x < $1.center.x }
        for (one, other) in zip(pieces, pieces.dropFirst()) {
            #expect(other.center.x - one.center.x >= SnowballField.touchingDistance(one.radius, other.radius) - 0.5)
        }
    }

    @Test func aSmallSnowballOnlyRocksASnowmanAndBreaksOnIt() {
        var carried = CarriedField(surfaces: [ground])
        carried.field.stand(snowman(), as: "man")
        carried.field.put(
            thrown(radius: 8, from: CGPoint(x: 560, y: 86), velocity: CGVector(dx: 1500, dy: 60)), as: "ball", launchedAt: -1
        )
        var lean: CGFloat = 0
        for _ in 0..<240 {
            carried.step(deltaTime: 1.0 / 60)
            lean = max(lean, carried.field.standers["man"]?.balance.tilt ?? 0)
        }
        #expect(wasStruck(carried.events, "man"))
        #expect(broke(carried.events, "ball"))
        #expect(lean > 0.02)
        #expect(lean < 0.2)
        #expect(carried.field.standers["man"]?.balance.isStill == true)
        #expect(carried.field.balls.isEmpty)
    }

    @Test func aSmallerSnowmanIsEasierToBringDown() {
        func falls(scale: CGFloat) -> Bool {
            var carried = CarriedField(surfaces: [ground])
            carried.field.stand(snowman(scale: scale), as: "man")
            let head = 81 * scale
            carried.field.put(
                thrown(radius: 16, from: CGPoint(x: 580, y: head + 3), velocity: CGVector(dx: 1300, dy: 40)),
                as: "ball", launchedAt: -1
            )
            carried.run(for: 3)
            return carried.field.standers["man"] == nil
        }
        #expect(falls(scale: 0.6))
        #expect(!falls(scale: 1.25))
    }

    @Test func aSnowballJustLetFlyHitsNothingUntilItHasLeftTheHand() {
        var carried = CarriedField(surfaces: [ground])
        carried.field.stand(snowman(), as: "man")
        // Let go right against the snowman, going away from it.
        carried.field.put(
            thrown(radius: 10, from: CGPoint(x: 715, y: 60), velocity: CGVector(dx: 900, dy: 500)),
            as: "ball", launchedAt: carried.time
        )
        carried.run(for: 0.05)
        #expect(!wasStruck(carried.events, "man"))
        #expect(carried.field.balls["ball"] != nil)
    }

    @Test func aSnowballBowledAtASnowmanRocksItAndComesBackOffIt() {
        var carried = CarriedField(surfaces: [ground])
        carried.field.stand(snowman(), as: "man")
        var ball = CarriedField.ball(radius: 22, at: 560, on: ground)
        ball.shove(at: 900)
        carried.field.put(ball, as: "ball")
        var lean: CGFloat = 0
        for _ in 0..<300 {
            carried.step(deltaTime: 1.0 / 60)
            lean = max(lean, carried.field.standers["man"]?.balance.tilt ?? 0)
        }
        #expect(wasStruck(carried.events, "man"))
        #expect(lean > 0.05)
        #expect(carried.field.standers["man"] != nil)
        // The ball is whole, and has come to rest clear of the snowman on the side it came from.
        let rested = carried.field.balls["ball"]
        #expect(rested?.phase == .resting(on: .ground))
        #expect((rested?.center.x ?? 1000) <= 700 - SnowballField.touchingDistance(rested?.radius ?? 0, 25) + 0.5)
        #expect(!carried.field.isBusy)
    }

    @Test func aSnowballSetDownInsideASnowmanEasesClearOfIt() {
        var carried = CarriedField(surfaces: [ground])
        carried.field.stand(snowman(), as: "man")
        carried.field.put(CarriedField.ball(radius: 10, at: 712, on: ground), as: "ball")
        carried.run(for: 1)
        #expect((carried.field.balls["ball"]?.center.x ?? 0) >= 700 + SnowballField.touchingDistance(10, 25) - 0.5)
        #expect(carried.field.standers["man"]?.balance.isStill == true)
        #expect(!wasStruck(carried.events, "man"))
    }

    // MARK: Stacking

    @Test func aSnowballLobbedGentlyOntoAnotherStaysOnTop() {
        var carried = CarriedField(surfaces: [ground])
        carried.field.put(CarriedField.ball(radius: 20, at: 600, on: ground), as: "base")
        carried.field.put(
            thrown(radius: 14, from: CGPoint(x: 598, y: 40 + 14 + 30), velocity: CGVector(dx: 10, dy: -80)),
            as: "top", launchedAt: -1
        )
        carried.run(for: 1)

        #expect(carried.events.contains(.stacked("top", onto: "base")))
        #expect(carried.field.balls.isEmpty)
        let stack = carried.field.standers["base"]
        #expect(stack?.radii == [20, 14])
        #expect(stack?.feet == CGPoint(x: 600, y: 0))
        #expect(stack?.owner == .ground)
        #expect(stack?.canTakeAnother == true)
        #expect(!broke(carried.events, "top"))
    }

    @Test func aThirdSnowballOnAStackMakesThree() {
        var carried = CarriedField(surfaces: [ground])
        carried.field.stand(.stack(feet: CGPoint(x: 600, y: 0), radii: [22, 16], on: .ground), as: "stack")
        let top = carried.field.standers["stack"]!.height
        carried.field.put(
            thrown(radius: 11, from: CGPoint(x: 601, y: top + 11 + 25), velocity: CGVector(dx: 0, dy: -60)),
            as: "head", launchedAt: -1
        )
        carried.run(for: 1)
        #expect(carried.events.contains(.stacked("head", onto: "stack")))
        #expect(carried.field.standers["stack"]?.radii == [22, 16, 11])
        #expect(carried.field.standers["stack"]?.canTakeAnother == false)
        #expect(carried.field.standers["stack"]?.heights == SnowballStack.centerHeights(for: [22, 16, 11]))
    }

    @Test func aSnowballTooBigForWhatIsUnderItBreaksOnIt() {
        var carried = CarriedField(surfaces: [ground])
        carried.field.put(CarriedField.ball(radius: 10, at: 600, on: ground), as: "base")
        carried.field.put(
            thrown(radius: 22, from: CGPoint(x: 600, y: 20 + 22 + 30), velocity: CGVector(dx: 0, dy: -80)),
            as: "top", launchedAt: -1
        )
        carried.run(for: 2)
        #expect(broke(carried.events, "top"))
        #expect(!carried.events.contains(.stacked("top", onto: "base")))
        // It was not thrown hard, so the one underneath is still there.
        #expect(carried.field.balls["base"] != nil)
        #expect(carried.field.standers.isEmpty)
    }

    @Test func aSnowballThrownHardAtAnotherBreaksThemBoth() {
        var carried = CarriedField(surfaces: [ground])
        carried.field.put(CarriedField.ball(radius: 14, at: 600, on: ground), as: "lying")
        carried.field.put(
            thrown(radius: 12, from: CGPoint(x: 480, y: 18), velocity: CGVector(dx: 1400, dy: 30)), as: "thrown", launchedAt: -1
        )
        carried.run(for: 1)
        #expect(broke(carried.events, "thrown"))
        #expect(broke(carried.events, "lying"))
        #expect(carried.field.balls.isEmpty)
    }

    @Test func aSnowmanIsFinishedAndTakesNoMoreSnowballs() {
        var carried = CarriedField(surfaces: [ground])
        carried.field.stand(snowman(), as: "man")
        let top = carried.field.standers["man"]!.height
        carried.field.put(
            thrown(radius: 8, from: CGPoint(x: 700, y: top + 8 + 25), velocity: CGVector(dx: 0, dy: -60)),
            as: "ball", launchedAt: -1
        )
        carried.run(for: 1)
        #expect(broke(carried.events, "ball"))
        #expect(carried.field.standers["man"]?.radii.count == 3)
    }

    // MARK: Going over

    @Test func aStackOfTwoComesApartWhenItGoesOver() {
        var carried = CarriedField(surfaces: [ground])
        carried.field.stand(.stack(feet: CGPoint(x: 600, y: 0), radii: [20, 14], on: .ground), as: "stack")
        carried.field.nudge("stack", by: -14)
        carried.run(for: 4)
        #expect(carried.events.contains(.toppled("stack", into: ["stack/0", "stack/1"])))
        #expect(carried.field.standers.isEmpty)
        #expect(carried.field.balls.count == 2)
        // Pushed over to the left, both end up to the left of where it stood.
        #expect(carried.field.balls.values.allSatisfy { $0.center.x < 600 && $0.phase == .resting(on: .ground) })
    }

    @Test func aSnowmanThatGoesOverAtTheEndOfAWindowLosesSnowballsOverTheEdge() {
        var carried = CarriedField(surfaces: [ledge, ground])
        carried.field.stand(.snowman(feet: CGPoint(x: 960, y: 500), scale: 1, on: .window(1)), as: "man")
        carried.field.nudge("man", by: 13)
        carried.run(for: 5)
        #expect(carried.field.standers.isEmpty)
        // Whatever went over the end fell five hundred points and broke on the bottom of the screen.
        let lost = ["man/0", "man/1", "man/2"].filter { broke(carried.events, $0) }
        #expect(!lost.isEmpty)
        for event in carried.events {
            if case .broke(_, _, let point, _, let onAnEdge) = event {
                #expect(point.y == 0)
                #expect(point.x > 990)
                #expect(onAnEdge)
            }
        }
        #expect(carried.field.balls.count == 3 - lost.count)
        #expect(!carried.field.isBusy)
    }

    // MARK: Hit from outside

    @Test func aSnowballFromTheWeatherRocksASnowmanItHitsAndShovesABallLyingThere() {
        var carried = CarriedField(surfaces: [ground])
        carried.field.stand(snowman(), as: "man")
        carried.field.put(CarriedField.ball(radius: 12, at: 300, on: ground), as: "ball")

        let missed = carried.field.strike(at: CGPoint(x: 900, y: 300), radius: 10, velocity: CGVector(dx: 300, dy: 900))
        #expect(missed.isEmpty)
        #expect(!carried.field.isBusy)

        let hit = carried.field.strike(at: CGPoint(x: 704, y: 78), radius: 10, velocity: CGVector(dx: -500, dy: 900))
        #expect(wasStruck(hit, "man"))
        #expect(carried.field.isBusy)
        carried.step(deltaTime: 1.0 / 60)
        // Hit from the right, it leans left.
        #expect((carried.field.standers["man"]?.balance.tilt ?? 0) < 0)

        _ = carried.field.strike(at: CGPoint(x: 296, y: 10), radius: 10, velocity: CGVector(dx: 600, dy: 200))
        #expect(carried.field.balls["ball"]?.phase == .rolling(on: .ground))
        #expect((carried.field.balls["ball"]?.velocity.dx ?? 0) > 100)
    }

    // MARK: Being carried

    @Test func whatIsCarriedGoesWhereItIsTaken() {
        var field = SnowballField()
        field.put(CarriedField.ball(radius: 12, at: 300, on: ground), as: "ball")
        field.stand(snowman(), as: "man")
        field.shift("ball", by: CGVector(dx: 20, dy: -5))
        field.shift("man", by: CGVector(dx: -7, dy: 3))
        field.shift("nobody", by: CGVector(dx: 100, dy: 100))
        #expect(field.balls["ball"]?.center == CGPoint(x: 320, y: 7))
        #expect(field.standers["man"]?.feet == CGPoint(x: 693, y: 3))

        field.nudge("man", by: 2)
        field.place(stander: "man", feet: CGPoint(x: 100, y: 64), on: .dock)
        #expect(field.standers["man"]?.feet == CGPoint(x: 100, y: 64))
        #expect(field.standers["man"]?.owner == .dock)
        // Moving it does not stop it rocking.
        #expect(field.standers["man"]?.balance.isStill == false)

        field.change(ball: "ball") { $0.shove(at: 250) }
        #expect(field.balls["ball"]?.velocity.dx == 250)
    }

    @Test func howOftenTheClockIsMovedMakesLittleDifference() {
        func rest(stepping interval: CGFloat) -> CGFloat {
            var field = SnowballField()
            var ball = CarriedField.ball(radius: 12, at: 300, on: ground)
            ball.shove(at: 800)
            field.put(ball, as: "ball")
            var time: CGFloat = 0
            while field.isBusy, time < 10 {
                time += interval
                _ = field.step(interval, at: time, surfaces: [ground])
            }
            return field.balls["ball"]?.center.x ?? 0
        }
        #expect(abs(rest(stepping: 1.0 / 60) - rest(stepping: 1.0 / 30)) < 1)
        #expect(abs(rest(stepping: 1.0 / 60) - rest(stepping: 1.0 / 120)) < 1)
    }
}
