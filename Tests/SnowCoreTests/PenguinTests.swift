import CoreGraphics
import Testing
@testable import SnowCore

private func isClose(_ a: CGFloat, _ b: CGFloat, tolerance: CGFloat = 0.001) -> Bool {
    abs(a - b) <= tolerance
}

@Suite("Penguin: what it does by itself")
struct PenguinMindTests {
    private let habits = PenguinMind.Habits()

    @Test func afterAWalkItStopsForABreather() {
        var generator = SeededGenerator(seed: 1)
        for _ in 0..<50 {
            let act = PenguinMind.next(
                at: 300, within: 0...800, after: .walk(to: 300, pace: 30), using: &generator
            )
            guard case .stand(let seconds) = act else {
                Issue.record("after a walk it \(act)")
                continue
            }
            #expect(habits.breather.contains(seconds))
        }
    }

    @Test func itNeverDoesTheSameFidgetTwiceRunning() {
        var generator = SeededGenerator(seed: 2)
        for _ in 0..<300 {
            if case .flap = PenguinMind.next(at: 300, within: 0...800, after: .flap(seconds: 1), using: &generator) {
                Issue.record("flapped twice running")
            }
            #expect(PenguinMind.next(at: 300, within: 0...800, after: .turn, using: &generator) != .turn)
        }
    }

    @Test func leftToItselfItDoesALittleOfEverything() {
        var generator = SeededGenerator(seed: 3)
        var walks = 0, stands = 0, flaps = 0, turns = 0
        var last: PenguinMind.Act?
        var x: CGFloat = 400
        for _ in 0..<600 {
            let act = PenguinMind.next(at: x, within: 0...800, after: last, using: &generator)
            switch act {
            case .walk(let goal, let pace):
                walks += 1
                #expect((0...800).contains(goal))
                #expect(abs(goal - x) >= habits.shortestWalk - 0.001)
                #expect(abs(goal - x) <= habits.longestWalk + 0.001)
                #expect(habits.pace.contains(pace))
                x = goal
            case .stand(let seconds):
                stands += 1
                #expect(seconds >= habits.breather.lowerBound && seconds <= habits.pause.upperBound)
            case .flap(let seconds):
                flaps += 1
                #expect(habits.flap.contains(seconds))
            case .turn:
                turns += 1
            }
            last = act
        }
        #expect(walks > 100)
        #expect(stands > walks)
        #expect(flaps > 10)
        #expect(turns > 5)
    }

    @Test func withNowhereToGoItStaysWhereItIs() {
        var generator = SeededGenerator(seed: 4)
        for _ in 0..<200 {
            if case .walk = PenguinMind.next(at: 300, within: nil, after: nil, using: &generator) {
                Issue.record("walked with nothing to walk on")
            }
            // Hemmed in closer than it would bother to walk.
            if case .walk = PenguinMind.next(at: 300, within: 280...320, after: nil, using: &generator) {
                Issue.record("walked with no room")
            }
        }
    }

    @Test func atTheEndOfItsEdgeItWalksBackTheOtherWay() {
        var generator = SeededGenerator(seed: 5)
        var walked = 0
        for _ in 0..<200 {
            if case .walk(let goal, _) = PenguinMind.next(at: 790, within: 0...800, after: nil, using: &generator) {
                #expect(goal < 790 - 35)
                walked += 1
            }
        }
        #expect(walked > 50)
    }

    @Test func itGoesMoreOftenToTheSideWithMoreRoom() {
        var generator = SeededGenerator(seed: 6)
        var left = 0, right = 0
        for _ in 0..<600 {
            if let goal = PenguinMind.destination(from: 100, within: 0...800, habits: habits, using: &generator) {
                if goal < 100 { left += 1 } else { right += 1 }
            }
        }
        // A hundred points of room one way, more than it ever walks the other.
        #expect(left > 30)
        #expect(right > left * 2)
    }
}

@Suite("Penguin: where it can walk")
struct PenguinGroundTests {
    private let ledge = Surface(owner: .window(1), y: 300, originX: 200, width: 400, exposed: [210...590])

    @Test func itKeepsItsWholeBodyOnTheVisiblePartOfItsEdge() {
        let range = PenguinGround.range(at: 400, on: ledge, halfWidth: 17)
        #expect(range == 227...573)
    }

    @Test func aWindowInFrontCutsItsWalkShort() {
        var partly = ledge
        partly.exposed = [210...380, 460...590]
        #expect(PenguinGround.range(at: 300, on: partly, halfWidth: 17) == 227...363)
        #expect(PenguinGround.range(at: 500, on: partly, halfWidth: 17) == 477...573)
        // Standing where the edge is covered, it has nowhere to walk.
        #expect(PenguinGround.range(at: 420, on: partly, halfWidth: 17) == nil)
    }

    @Test func itStopsShortOfWhateverElseStandsThere() {
        let snowman = CGFloat(480)...CGFloat(530)
        let snowball = CGFloat(250)...CGFloat(276)
        let range = PenguinGround.range(at: 400, on: ledge, halfWidth: 17, obstacles: [snowman, snowball])
        #expect(range == 293...463)
    }

    @Test func somethingItIsStandingInsideDoesNotFenceItIn() {
        let around = CGFloat(380)...CGFloat(420)
        #expect(PenguinGround.range(at: 400, on: ledge, halfWidth: 17, obstacles: [around]) == 227...573)
    }

    @Test func hemmedInOnBothSidesItHasNowhereToGo() {
        let range = PenguinGround.range(
            at: 400, on: ledge, halfWidth: 17, obstacles: [CGFloat(360)...CGFloat(390), CGFloat(410)...CGFloat(440)]
        )
        #expect(range == nil)
    }

    @Test func itStaysOffTheRoundedCornersOfAWindow() {
        var cornered = ledge
        cornered.exposed = [200...600]
        cornered.ledge = 215...585
        #expect(PenguinGround.range(at: 400, on: cornered, halfWidth: 17) == 232...568)
    }
}

@Suite("Penguin: sliding on its belly")
struct PenguinSlideTests {
    @Test func itSlowsSteadilyToAStop() {
        let slide = PenguinSlide(from: 100, velocity: 420, friction: 420, within: 0...800)
        // Half a second to stop from 420 at 420 a second each second, covering 210 points.
        #expect(isClose(slide.duration, 1))
        #expect(isClose(slide.to, 310))
        #expect(!slide.goesOver)
        #expect(slide.leavingSpeed == 0)
        #expect(isClose(slide.startRatio, 2))
        #expect(isClose(slide.position(at: 0), 100))
        #expect(isClose(slide.position(at: 1), 310))
        // Fast at first: most of the way in the first half.
        #expect(isClose(slide.position(at: 0.5), 100 + 210 * 0.75))
        // And it stays where it stopped.
        #expect(isClose(slide.position(at: 5), 310))
        #expect(isClose(slide.position(at: -1), 100))
    }

    @Test func toTheLeftItIsTheSameTheOtherWayRound() {
        let slide = PenguinSlide(from: 500, velocity: -420, friction: 420, within: 0...800)
        #expect(isClose(slide.to, 290))
        #expect(isClose(slide.duration, 1))
        #expect(isClose(slide.position(at: 0.5), 500 - 210 * 0.75))
        #expect(!slide.goesOver)
    }

    @Test func withNotEnoughRoomItGoesOverTheEndStillMoving() {
        let slide = PenguinSlide(from: 700, velocity: 420, friction: 420, within: 0...800)
        #expect(slide.goesOver)
        #expect(isClose(slide.to, 800))
        // What it has left is what the hundred points did not take: v² = 420² − 2·420·100.
        #expect(isClose(slide.leavingSpeed, (420.0 * 420 - 2 * 420 * 100).squareRoot()))
        #expect(isClose(slide.position(at: slide.duration), 800))
        #expect(slide.duration < 1)
        #expect(slide.startRatio > 1 && slide.startRatio < 2)

        let leftward = PenguinSlide(from: 60, velocity: -420, friction: 420, within: 0...800)
        #expect(leftward.goesOver)
        #expect(isClose(leftward.to, 0))
        #expect(leftward.leavingSpeed < 0)
    }

    @Test func itsSpeedAtTheStartIsWhatTheCurveSaysItIs() {
        for (velocity, limits) in [(CGFloat(420), CGFloat(0)...CGFloat(800)), (300, 0...330), (-650, 100...800)] {
            let slide = PenguinSlide(from: 300, velocity: velocity, friction: 420, within: limits)
            let moment: CGFloat = 0.0001
            let measured = (slide.position(at: moment) - slide.position(at: 0)) / moment
            #expect(isClose(measured, velocity, tolerance: 0.1))
            // The same thing, as a renderer is told it: start speed over average speed.
            let average = (slide.to - slide.from) / slide.duration
            #expect(isClose(slide.startRatio, velocity / average, tolerance: 0.0001))
        }
    }

    @Test func oneThatIsNotMovingStaysPut() {
        let slide = PenguinSlide(from: 300, velocity: 0, within: 0...800)
        #expect(slide.to == 300)
        #expect(slide.duration == 0)
        #expect(!slide.goesOver)
        #expect(slide.startRatio == 1)
        // Right at the end of its edge and still: it does not go over.
        #expect(!PenguinSlide(from: 800, velocity: 0, within: 0...800).goesOver)
        // Right at the end and moving outward: it goes straight over, with all its speed.
        let over = PenguinSlide(from: 800, velocity: 200, within: 0...800)
        #expect(over.goesOver)
        #expect(isClose(over.leavingSpeed, 200))
        #expect(over.duration == 0)
    }
}

@Suite("Penguin: falling")
struct PenguinFallTests {
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 800, exposed: [0...800])
    private let ledge = Surface(owner: .window(1), y: 300, originX: 200, width: 400, exposed: [210...590])

    @Test func letGoItFallsToTheFirstThingBelow() {
        let fall = PenguinFall(from: CGPoint(x: 400, y: 500), gravity: 2600, surfaces: [ledge, ground], floor: 0)
        #expect(fall.onto == .window(1))
        #expect(fall.landing == CGPoint(x: 400, y: 300))
        #expect(isClose(fall.duration, (2 * 200.0 / 2600).squareRoot()))
        #expect(isClose(fall.impactSpeed, 2600 * fall.duration))
        #expect(isClose(fall.drop, 200))
        #expect(fall.riseTime == 0)
        #expect(fall.top == CGPoint(x: 400, y: 500))
        // Halfway through the time it has gone a quarter of the way.
        #expect(isClose(fall.position(at: fall.duration / 2).y, 450))
        #expect(isClose(fall.position(at: fall.duration).y, 300))
    }

    @Test func besideTheWindowItFallsToTheGround() {
        let fall = PenguinFall(from: CGPoint(x: 100, y: 500), surfaces: [ledge, ground], floor: 0)
        #expect(fall.onto == .ground)
        #expect(fall.landing == CGPoint(x: 100, y: 0))
    }

    @Test func whereTheEdgeIsCoveredItFallsPast() {
        var partly = ledge
        partly.exposed = [210...380]
        let fall = PenguinFall(from: CGPoint(x: 450, y: 500), surfaces: [partly, ground], floor: 0)
        #expect(fall.onto == .ground)
    }

    @Test func theEdgeItHasJustLeftDoesNotCatchIt() {
        // Its feet are at the very height of the window top it slid off the end of.
        let fall = PenguinFall(
            from: CGPoint(x: 590, y: 300), velocity: CGVector(dx: 150, dy: 0), surfaces: [ledge, ground], floor: 0
        )
        #expect(fall.onto == .ground)
        #expect(fall.landing.x > 590)
        #expect(isClose(fall.landing.x, 590 + 150 * fall.duration))
        // Even with no speed at all, it goes down and not nowhere.
        let still = PenguinFall(from: CGPoint(x: 400, y: 300), surfaces: [ledge, ground], floor: 0)
        #expect(still.onto == .ground)
        #expect(still.duration > 0.3)
    }

    @Test func thrownUpItRisesAndComesBackDown() {
        let fall = PenguinFall(
            from: CGPoint(x: 400, y: 300), velocity: CGVector(dx: 0, dy: 520), gravity: 2600, surfaces: [ledge, ground], floor: 0
        )
        // Back onto the edge it was thrown up from.
        #expect(fall.onto == .window(1))
        #expect(isClose(fall.riseTime, 0.2))
        #expect(isClose(fall.top.y, 300 + 520 * 520 / (2 * 2600)))
        #expect(isClose(fall.duration, 0.4))
        #expect(isClose(fall.impactSpeed, 520))
        #expect(isClose(fall.drop, 52))
    }

    @Test func thrownHighEnoughItLandsOnSomethingAboveWhereItStarted() {
        let fall = PenguinFall(
            from: CGPoint(x: 400, y: 200), velocity: CGVector(dx: 0, dy: 900), gravity: 2600, surfaces: [ledge, ground], floor: 0
        )
        // It gets about 156 points up, clears the window top 100 above it, and comes down on that.
        #expect(fall.onto == .window(1))
        #expect(fall.landing.y == 300)
        #expect(fall.top.y > 300)
        // Not thrown hard enough, it comes back down past where it began.
        let weak = PenguinFall(
            from: CGPoint(x: 400, y: 200), velocity: CGVector(dx: 0, dy: 500), gravity: 2600, surfaces: [ledge, ground], floor: 0
        )
        #expect(weak.onto == .ground)
    }

    @Test func thrownSidewaysItLandsWhereItComesDown() {
        let fall = PenguinFall(
            from: CGPoint(x: 100, y: 500), velocity: CGVector(dx: 600, dy: 0), gravity: 2600, surfaces: [ledge, ground], floor: 0
        )
        // By the height of the window top it is over the window.
        #expect(fall.onto == .window(1))
        #expect(isClose(fall.landing.x, 100 + 600 * fall.duration))
        #expect((210...590).contains(fall.landing.x))
        // From further along it is past the far end by then, and carries on to the ground.
        let past = PenguinFall(
            from: CGPoint(x: 300, y: 500), velocity: CGVector(dx: 780, dy: 0), gravity: 2600, surfaces: [ledge, ground], floor: 0
        )
        #expect(past.onto == .ground)
        #expect(past.landing.x > 590)
        // And thrown clean off the end of everything, nothing catches it.
        let gone = PenguinFall(
            from: CGPoint(x: 100, y: 500), velocity: CGVector(dx: 1400, dy: 0), gravity: 2600, surfaces: [ledge, ground], floor: 0
        )
        #expect(gone.onto == nil)
    }

    @Test func withNothingUnderItItStopsAtTheFloor() {
        let fall = PenguinFall(from: CGPoint(x: 400, y: 500), gravity: 2600, surfaces: [], floor: 40)
        #expect(fall.onto == nil)
        #expect(fall.landing == CGPoint(x: 400, y: 40))
        #expect(isClose(fall.duration, (2 * 460.0 / 2600).squareRoot()))
        // Already below the floor, it stays where it is.
        let under = PenguinFall(from: CGPoint(x: 400, y: 10), surfaces: [], floor: 40)
        #expect(under.duration == 0)
        #expect(under.landing.y == 10)
    }

    @Test func aThrowIsKeptOnItsScreen() {
        let start = CGPoint(x: 700, y: 400)
        let hard = CGVector(dx: 1500, dy: 300)
        let kept = PenguinFall.confined(hard, from: start, within: 20...780, floor: 0, gravity: 2600)
        #expect(kept.dy == 300)
        #expect(kept.dx > 0 && kept.dx < 1500)
        let fall = PenguinFall(from: start, velocity: kept, gravity: 2600, surfaces: [ground], floor: 0)
        #expect(fall.landing.x <= 780.001)
        #expect(fall.landing.x > 770)

        // To the left as well.
        let other = PenguinFall.confined(CGVector(dx: -1500, dy: 0), from: CGPoint(x: 100, y: 400), within: 20...780, floor: 0)
        let left = PenguinFall(from: CGPoint(x: 100, y: 400), velocity: other, surfaces: [ground], floor: 0)
        #expect(left.landing.x >= 19.999)

        // A gentle throw is left as it was.
        let gentle = CGVector(dx: 120, dy: 100)
        #expect(PenguinFall.confined(gentle, from: CGPoint(x: 400, y: 400), within: 20...780, floor: 0) == gentle)
    }
}

@Suite("Penguin: hit by a snowball")
struct PenguinKnockTests {
    private let feet = CGPoint(x: 400, y: 300)

    @Test func aSnowballTouchesItOnlyWhenItIsUpAgainstIt() {
        // Rolling along the same edge, a ball of radius 13 has its middle 13 points up.
        #expect(PenguinKnock.touches(feet: feet, ball: CGPoint(x: 375, y: 313), radius: 13))
        #expect(!PenguinKnock.touches(feet: feet, ball: CGPoint(x: 360, y: 313), radius: 13))
        // One coming down on its head.
        #expect(PenguinKnock.touches(feet: feet, ball: CGPoint(x: 402, y: 360), radius: 13))
        #expect(!PenguinKnock.touches(feet: feet, ball: CGPoint(x: 402, y: 380), radius: 13))
        // A bigger ball reaches it from further off.
        #expect(PenguinKnock.touches(feet: feet, ball: CGPoint(x: 360, y: 325), radius: 25))
    }

    @Test func aSlowSnowballLeavesItOnItsFeet() {
        let slow = PenguinKnock.slideSpeed(
            feet: feet, ball: CGPoint(x: 375, y: 313), radius: 13, velocity: CGVector(dx: 100, dy: 0)
        )
        #expect(slow == nil)
    }

    @Test func aFastOneBowlsItOverTheWayTheBallWasGoing() {
        let right = PenguinKnock.slideSpeed(
            feet: feet, ball: CGPoint(x: 375, y: 313), radius: 13, velocity: CGVector(dx: 500, dy: 0)
        )
        #expect(right == 225)
        // From the other side it goes the other way, even though the ball is to its right.
        let left = PenguinKnock.slideSpeed(
            feet: feet, ball: CGPoint(x: 425, y: 313), radius: 13, velocity: CGVector(dx: -500, dy: 0)
        )
        #expect(left == -225)
    }

    @Test func aBiggerOrFasterBallSendsItFurtherWithinLimits() {
        func speed(_ radius: CGFloat, _ velocity: CGFloat) -> CGFloat {
            PenguinKnock.slideSpeed(
                feet: feet, ball: CGPoint(x: 370, y: 300 + radius), radius: radius, velocity: CGVector(dx: velocity, dy: 0)
            ) ?? 0
        }
        #expect(speed(18, 500) > speed(13, 500))
        #expect(speed(13, 800) > speed(13, 500))
        #expect(speed(8, 500) < speed(13, 500))
        // Never so gently that it barely moves, and never off across the whole screen.
        #expect(speed(6, 150) == 110)
        #expect(speed(25, 2600) == 560)
    }

    @Test func oneDroppedStraightOnItSendsItAwayFromTheBall() {
        let fromTheLeft = PenguinKnock.slideSpeed(
            feet: feet, ball: CGPoint(x: 392, y: 360), radius: 13, velocity: CGVector(dx: 0, dy: -700)
        )
        #expect((fromTheLeft ?? 0) > 0)
        let fromTheRight = PenguinKnock.slideSpeed(
            feet: feet, ball: CGPoint(x: 408, y: 360), radius: 13, velocity: CGVector(dx: 10, dy: -700)
        )
        #expect((fromTheRight ?? 0) < 0)
    }
}
