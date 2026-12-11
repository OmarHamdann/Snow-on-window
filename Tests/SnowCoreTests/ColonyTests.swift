import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private func isClose(_ a: CGFloat, _ b: CGFloat, tolerance: CGFloat = 0.001) -> Bool {
    abs(a - b) <= tolerance
}

private func edge(_ owner: Surface.Owner, y: CGFloat, from: CGFloat, to: CGFloat) -> Surface {
    Surface(owner: owner, y: y, originX: from, width: to - from, exposed: [from...to])
}

@Suite("Penguin colony: hopping between windows")
struct PenguinHopTests {
    private let ground = edge(.ground, y: 0, from: 0, to: 1400)

    @Test func aLaunchLandsWhereItWasAimed() {
        let start = CGPoint(x: 100, y: 300)
        for end in [CGPoint(x: 220, y: 340), CGPoint(x: 40, y: 300), CGPoint(x: 180, y: 20)] {
            let thrown = PenguinHopPlanner.launch(from: start, to: end, gravity: 2600, clearance: 24)
            let time = thrown.duration
            let x = start.x + thrown.velocity.dx * time
            let y = start.y + thrown.velocity.dy * time - 2600 * time * time / 2
            #expect(isClose(x, end.x, tolerance: 0.01))
            #expect(isClose(y, end.y, tolerance: 0.01))
            // The top of the jump is 24 above the higher of the two.
            let top = start.y + thrown.velocity.dy * thrown.velocity.dy / (2 * 2600)
            #expect(isClose(top, max(start.y, end.y) + 24, tolerance: 0.01))
        }
    }

    @Test func itHopsAcrossAGapToTheWindowNextDoor() {
        let here = edge(.window(1), y: 400, from: 100, to: 500)
        let there = edge(.window(2), y: 430, from: 560, to: 900)
        let hops = PenguinHopPlanner.hops(from: here, within: 117...483, surfaces: [here, there, ground], floor: 0)
        let across = hops.filter { $0.onto == .window(2) }
        #expect(across.count == 1)
        guard let hop = across.first else { return }
        #expect(isClose(hop.takeoff.x, 483))
        // With both feet on: at least twenty points in from the end of the window.
        #expect(hop.landing.x >= 580 - 0.01)
        #expect(isClose(hop.landing.y, 430))
        // A small step up is landed on its feet.
        #expect(hop.impactSpeed < 560)
    }

    @Test func aLongWayDownIsLandedOnItsBelly() {
        let here = edge(.window(1), y: 400, from: 100, to: 500)
        let hops = PenguinHopPlanner.hops(from: here, within: 117...483, surfaces: [here, ground], floor: 0)
        // Off either end, down to the bottom of the screen.
        #expect(hops.count == 2)
        for hop in hops {
            #expect(hop.onto == .ground)
            #expect(hop.impactSpeed > 560)
            #expect(abs(hop.landing.x - hop.takeoff.x) >= 30)
        }
    }

    @Test func itDoesNotTryWhatIsOutOfReach() {
        let here = edge(.window(1), y: 300, from: 100, to: 500)
        let tooHigh = edge(.window(2), y: 400, from: 540, to: 900)
        let tooFar = edge(.window(3), y: 300, from: 760, to: 1000)
        let hops = PenguinHopPlanner.hops(from: here, within: 117...483, surfaces: [here, tooHigh, tooFar], floor: -2000)
        #expect(hops.isEmpty)
        // Nor further down than it is willing to drop.
        let high = edge(.window(4), y: 900, from: 100, to: 500)
        #expect(PenguinHopPlanner.hops(from: high, within: 117...483, surfaces: [high, ground], floor: 0).isEmpty)
    }

    @Test func aJumpThatSomethingElseWouldCatchIsNotOffered() {
        let here = edge(.window(1), y: 400, from: 100, to: 500)
        // A shelf just below and beyond the end, between it and the window it would aim for.
        let shelf = edge(.window(5), y: 395, from: 505, to: 640)
        let there = edge(.window(2), y: 300, from: 560, to: 900)
        let hops = PenguinHopPlanner.hops(from: here, within: 117...483, surfaces: [here, shelf, there], floor: 0)
        #expect(!hops.contains { $0.onto == .window(2) })
        #expect(hops.contains { $0.onto == .window(5) })
    }

    @Test func nothingIsOfferedOntoAStretchTooShortToStandOn() {
        let here = edge(.window(1), y: 400, from: 100, to: 500)
        let sliver = edge(.window(2), y: 400, from: 540, to: 570)
        #expect(PenguinHopPlanner.hops(from: here, within: 117...483, surfaces: [here, sliver], floor: -2000).isEmpty)
    }
}

@Suite("Penguin colony: huddling, sleeping, sliding, tracks, the chick")
struct PenguinColonyTests {
    @Test func theyHuddleOnlyInABlizzard() {
        #expect(!PenguinColony.isBlizzard(snowfall: 0))
        #expect(!PenguinColony.isBlizzard(snowfall: 1))
        #expect(PenguinColony.isBlizzard(snowfall: 1.5))
        #expect(PenguinColony.isBlizzard(snowfall: 2))
    }

    @Test func aHuddleIsARowAboutTheirMiddleInTheOrderTheyWereIn() {
        let places = PenguinColony.huddle([500, 100, 300], within: 0...1000)
        // Their middle is 300, and they stand thirty apart.
        #expect(isClose(places[1], 270))
        #expect(isClose(places[2], 300))
        #expect(isClose(places[0], 330))
    }

    @Test func aHuddleStaysOnTheEdge() {
        let places = PenguinColony.huddle([20, 40, 60], within: 30...400)
        #expect(isClose(places.min() ?? 0, 30))
        #expect(isClose(places.max() ?? 0, 90))
        // On a stretch too short for them they pack closer, and still fit.
        let tight = PenguinColony.huddle([10, 20, 30, 40], within: 0...60)
        #expect(isClose(tight.min() ?? -1, 0))
        #expect(isClose(tight.max() ?? -1, 60))
        #expect(isClose(tight.sorted()[1] - tight.sorted()[0], 20))
    }

    @Test func aHuddleGivenItsMiddleStaysPutWhileTheyShuffle() {
        // One has set off for its place and the others have not: the row is where it was.
        let first = PenguinColony.huddle([500, 100, 300], about: 300, within: nil)
        let later = PenguinColony.huddle([330, 100, 300], about: 300, within: nil)
        #expect(first == [330, 270, 300])
        #expect(later == first)
        // Left to find its own middle, it would have drifted after the one that moved.
        #expect(PenguinColony.huddle([330, 100, 300], within: nil) != first)
    }

    @Test func oneAloneStaysWhereItIs() {
        #expect(PenguinColony.huddle([123], within: 0...400) == [123])
        #expect(PenguinColony.huddle([], within: nil).isEmpty)
    }

    @Test func bedtimeIsFromNineAtNightToSixInTheMorning() {
        for hour in [21, 22, 23, 0, 3, 5] { #expect(PenguinColony.isBedtime(hour: hour)) }
        for hour in [6, 7, 12, 18, 20] { #expect(!PenguinColony.isBedtime(hour: hour)) }
    }

    @Test func aSlideForFunStopsShortOfTheEnd() {
        #expect(PenguinColony.slideSpeed(room: 60, friction: 420) == nil)
        for room: CGFloat in [90, 150, 400, 2000] {
            guard let speed = PenguinColony.slideSpeed(room: room, friction: 420) else {
                Issue.record("no slide with \(room) points of room")
                continue
            }
            #expect(speed <= 340)
            let slide = PenguinSlide(from: 0, velocity: speed, friction: 420, within: 0...room)
            #expect(!slide.goesOver)
            #expect(slide.to <= room * 0.81)
        }
    }

    @Test func footprintsFallOnTheSameSpotsWhicheverWayItWalks() {
        let out = PenguinColony.footprints(from: 100, to: 140)
        let back = PenguinColony.footprints(from: 140, to: 100)
        #expect(out == back)
        #expect(out == [108, 117, 126, 135])
        // A shuffle on the spot leaves none.
        #expect(PenguinColony.footprints(from: 100, to: 103).isEmpty)
    }

    @Test func aChickKeepsALittleWayBehindTheGrownOne() {
        // The grown one faces right, so behind it is to its left.
        #expect(PenguinColony.chickGoal(chick: 100, parent: 400, facing: 1, within: 0...1000) == 370)
        #expect(PenguinColony.chickGoal(chick: 700, parent: 400, facing: -1, within: 0...1000) == 430)
        // Close by already: it stays where it is.
        #expect(PenguinColony.chickGoal(chick: 380, parent: 400, facing: 1, within: 0...1000) == nil)
        #expect(PenguinColony.chickGoal(chick: 425, parent: 400, facing: 1, within: 0...1000) == nil)
    }

    @Test func aChickWithNoRoomBehindGoesInFront() {
        // The grown one is at the left end of the edge, facing right.
        let goal = PenguinColony.chickGoal(chick: 300, parent: 20, facing: 1, within: 17...600)
        #expect(goal == 50)
    }
}
