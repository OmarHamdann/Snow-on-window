import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

@Suite("Snowball games: tin cans")
struct TinCanTests {
    @Test func sixCansStandInAPyramid() {
        let frames = KnockGame.frames(for: .tinCans)
        #expect(frames.count == 6)
        // Three on the bottom, two on those, and one on top.
        #expect(frames.filter { $0.minY == 0 }.count == 3)
        let size = KnockGame.pieceSize(of: .tinCans)
        #expect(frames.filter { abs($0.minY - size.height) < 0.001 }.count == 2)
        #expect(frames.filter { abs($0.minY - size.height * 2) < 0.001 }.count == 1)
        // Each can above the bottom row stands over the gap between the two it rests on.
        for index in 3..<6 {
            let below = KnockGame.supports(of: index, in: .tinCans).map { frames[$0] }
            #expect(below.count == 2)
            let gap = (below[0].maxX + below[1].minX) / 2
            #expect(abs(frames[index].midX - gap) < 0.001)
            #expect(abs(frames[index].minY - below[0].maxY) < 0.001)
        }
        // And the whole thing is as wide as its bottom row, about its middle.
        #expect(abs(KnockGame.width(of: .tinCans) - (frames[2].maxX - frames[0].minX)) < 0.001)
        #expect(abs(frames[0].minX + frames[2].maxX) < 0.001)
    }

    @Test func aSnowballTouchesOnlyWhatItReaches() {
        let game = KnockGame(kind: .tinCans)
        let frames = game.kind == .tinCans ? KnockGame.frames(for: .tinCans) : []
        // Square on the top can.
        #expect(game.touched(by: CGPoint(x: frames[5].midX, y: frames[5].midY), radius: 5) == [5])
        // Between the two cans of the middle row, touching both and the one above.
        let between = CGPoint(x: 0, y: frames[3].midY)
        #expect(Set(game.touched(by: between, radius: 6)).isSuperset(of: [3, 4]))
        // Well wide of all of them.
        #expect(game.touched(by: CGPoint(x: 80, y: 20), radius: 9).isEmpty)
        // Just short of the side of the bottom left can, and then just touching it.
        let edge = frames[0].minX
        #expect(game.touched(by: CGPoint(x: edge - 10, y: 8), radius: 9).isEmpty)
        #expect(game.touched(by: CGPoint(x: edge - 8, y: 8), radius: 9) == [0])
    }

    @Test func theTopCanComesOffAlone() {
        var game = KnockGame(kind: .tinCans)
        #expect(game.strike([5]) == [5])
        #expect(game.knocked == 1)
        #expect(game.throwsTaken == 1)
        #expect(!game.isCleared)
    }

    @Test func takingOneFromTheBottomBringsDownWhatStoodOnIt() {
        var game = KnockGame(kind: .tinCans)
        // The bottom left can holds up the left of the middle row, which holds up the top.
        #expect(game.strike([0]) == [0, 3, 5])
        #expect(game.standing == [false, true, true, false, true, false])
        // The bottom middle one holds up both of the middle row.
        var other = KnockGame(kind: .tinCans)
        #expect(other.strike([1]) == [1, 3, 4, 5])
        #expect(other.standing == [true, false, true, false, false, false])
    }

    @Test func aCanAlreadyDownIsNotKnockedAgain() {
        var game = KnockGame(kind: .tinCans)
        game.strike([5])
        #expect(game.touched(by: CGPoint(x: 0, y: 47), radius: 6).isEmpty)
        #expect(game.strike([5]).isEmpty)
        // The snowball was spent all the same.
        #expect(game.throwsTaken == 2)
    }

    @Test func itIsClearedWhenAllSixAreDownAndStandsUpAgainFresh() {
        var game = KnockGame(kind: .tinCans)
        game.strike([1])
        game.miss()
        game.strike([0])
        #expect(!game.isCleared)
        game.strike([2])
        #expect(game.isCleared)
        #expect(game.knocked == 6)
        #expect(game.throwsTaken == 4)
        game.setUp()
        #expect(game.knocked == 0)
        #expect(game.throwsTaken == 0)
        #expect(game.standing == [true, true, true, true, true, true])
    }

    @Test func anOrdinaryMoveOfItsWindowLeavesTheStackStanding() {
        var game = KnockGame(kind: .tinCans)
        // Windows are dragged about at a few hundred points a second, but what stands on them
        // slips by far less than that: the edge carries it along.
        for slip in [0, 20, 60, 120, -150] as [CGFloat] {
            #expect(game.shake(slip: slip).isEmpty, "slip \(slip)")
        }
        #expect(game.knocked == 0)
    }

    @Test func aJerkTakesTheTopFirstAndAHarderOneMore() {
        var game = KnockGame(kind: .tinCans)
        #expect(game.shake(slip: KnockGame.shakeLoose + 10) == [5])
        #expect(game.shake(slip: -(KnockGame.shakeLoose * 1.7)) == [3, 4])
        #expect(game.shake(slip: KnockGame.shakeLoose * 2.5) == [0, 1, 2])
        #expect(game.isCleared)
        // None of that was done with a snowball.
        #expect(game.throwsTaken == 0)
        #expect(game.score == nil)
    }

    @Test func aRoundAShakeHelpedWithIsNotWrittenDown() {
        var game = KnockGame(kind: .tinCans)
        #expect(game.isFair)
        game.shake(slip: KnockGame.shakeLoose + 10)
        #expect(!game.isFair)
        game.strike([1])
        game.strike([0])
        game.strike([2])
        #expect(game.isCleared)
        #expect(game.score == nil)
        // The next round starts clean.
        game.setUp()
        #expect(game.isFair)
        // A shake that takes nothing off spoils nothing.
        game.shake(slip: 40)
        #expect(game.isFair)
        game.strike([0, 1])
        #expect(game.score == nil, "one can is still up")
        game.strike([2])
        #expect(game.score == 2)
    }

    @Test func theHeartOfAThrownSnowballTakesTwoThrowsAtBestToClearTheCans() {
        let frames = KnockGame.frames(for: .tinCans)
        let radius = KnockGame.thrownRadius
        // Square on the middle of the bottom row: it cannot reach the cans either side.
        let middle = KnockGame(kind: .tinCans).touched(by: CGPoint(x: frames[1].midX, y: frames[1].midY), radius: radius)
        #expect(middle == [1])
        // Tried all over the stack, two points apart: no single throw has all six down.
        var fewestLeft = 6
        for x in stride(from: CGFloat(-40), through: 40, by: 2) {
            for y in stride(from: CGFloat(-6), through: 66, by: 2) {
                var game = KnockGame(kind: .tinCans)
                let hit = game.touched(by: CGPoint(x: x, y: y), radius: radius)
                guard !hit.isEmpty else { continue }
                game.strike(hit)
                fewestLeft = min(fewestLeft, game.count - game.knocked)
            }
        }
        #expect(fewestLeft == 1)
        // Where two of the bottom row meet, one throw leaves a single can, and a second clears it.
        var game = KnockGame(kind: .tinCans)
        let joint = CGPoint(x: (frames[0].maxX + frames[1].minX) / 2, y: 8)
        #expect(game.strike(game.touched(by: joint, radius: radius)) == [0, 1, 3, 4, 5])
        game.strike(game.touched(by: CGPoint(x: frames[2].midX, y: 8), radius: radius))
        #expect(game.score == 2)
    }
}

@Suite("Snowball games: ice skittles, and the score")
struct SkittleTests {
    @Test func fiveSkittlesStandInARow() {
        let frames = KnockGame.frames(for: .skittles)
        #expect(frames.count == 5)
        #expect(frames.allSatisfy { $0.minY == 0 })
        for index in 1..<5 {
            // Apart, with a gap between each and the next.
            #expect(frames[index].minX > frames[index - 1].maxX + 2)
        }
        #expect(abs(frames[2].midX) < 0.001)
        for index in 0..<5 { #expect(KnockGame.supports(of: index, in: .skittles).isEmpty) }
    }

    @Test func aSkittleFallsAloneAndTheRestStand() {
        var game = KnockGame(kind: .skittles)
        #expect(game.strike([2]) == [2])
        #expect(game.standing == [true, true, false, true, true])
        // A ball as big as two skittles are apart takes two at once.
        let frames = KnockGame.frames(for: .skittles)
        let between = CGPoint(x: (frames[0].maxX + frames[1].minX) / 2, y: 10)
        #expect(game.touched(by: between, radius: 5) == [0, 1])
    }

    @Test func skittlesTakeAHarderJerkThanCansAndGoFromTheEndTheySlipTowards() {
        var game = KnockGame(kind: .skittles)
        #expect(game.shake(slip: KnockGame.shakeLoose * 1.2).isEmpty)
        // Slipping to the right: the rightmost goes.
        #expect(game.shake(slip: KnockGame.shakeLoose * 1.6) == [4])
        // The other way, and harder: two from the left-hand end.
        #expect(game.shake(slip: -(KnockGame.shakeLoose * 3.1)) == [0, 1])
    }

    @Test func aBallRollingThroughIsCountedOnce() {
        var game = KnockGame(kind: .skittles)
        game.strike([0])
        game.strike([1], counting: false)
        game.strike([2], counting: false)
        #expect(game.knocked == 3)
        #expect(game.throwsTaken == 1)
    }

    @Test func aSnowballCountsOnlyIfItWasMeantForTheSet() {
        #expect(KnockGame.isAimed(CGPoint(x: 0, y: 20)))
        #expect(KnockGame.isAimed(CGPoint(x: -60, y: 80)))
        // Every piece of either set is well inside what counts.
        for kind in KnockGame.Kind.allCases {
            for frame in KnockGame.frames(for: kind) {
                #expect(KnockGame.isAimed(CGPoint(x: frame.minX - 8, y: frame.midY)))
                #expect(KnockGame.isAimed(CGPoint(x: frame.maxX + 8, y: frame.maxY + 8)))
            }
        }
        // One thrown at something a little way off is not held against the player.
        #expect(!KnockGame.isAimed(CGPoint(x: 110, y: 20)))
        #expect(!KnockGame.isAimed(CGPoint(x: 400, y: 20)))
        #expect(!KnockGame.isAimed(CGPoint(x: 0, y: 400)))
        #expect(!KnockGame.isAimed(CGPoint(x: 0, y: -200)))
    }

    @Test func fewerSnowballsIsBetter() {
        #expect(KnockGame.isBetter(4, than: nil))
        #expect(KnockGame.isBetter(4, than: 0), "nothing recorded yet")
        #expect(KnockGame.isBetter(3, than: 4))
        #expect(!KnockGame.isBetter(4, than: 4))
        #expect(!KnockGame.isBetter(5, than: 4))
        #expect(!KnockGame.isBetter(0, than: nil), "cleared by a shaken window, not by snowballs")
    }

    @Test func aRollingBallSlowsWithEachSkittleAndStopsBeingAbleToKnock() {
        var speed: CGFloat = 400
        var down = 0
        while speed >= KnockGame.knockingSpeed, down < 5 {
            down += 1
            speed *= KnockGame.speedKept
        }
        // Bowled briskly it can take all five; a gentle push takes only some.
        #expect(down == 5)
        speed = 100
        down = 0
        while speed >= KnockGame.knockingSpeed, down < 5 {
            down += 1
            speed *= KnockGame.speedKept
        }
        #expect(down == 2)
    }
}
