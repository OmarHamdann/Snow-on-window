import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

@Suite("Dressing a snowman: what it wears")
struct OutfitTests {
    @Test func aNewSnowmanWearsEverythingInItsOwnLook() {
        let outfit = SnowmanOutfit.complete(variant: 2)
        #expect(outfit.isComplete)
        #expect(outfit.hat == 2)
        #expect(outfit.scarf == 2)
        #expect(outfit.worn == SnowmanGarment.allCases)
    }

    @Test func takingAGarmentOffSaysWhichLookItWasAndLeavesTheRest() {
        var outfit = SnowmanOutfit.complete(variant: 1)
        #expect(outfit.remove(.hat) == 1)
        #expect(!outfit.wears(.hat))
        #expect(!outfit.isComplete)
        #expect(outfit.wears(.scarf))
        #expect(outfit.wears(.nose))
        // There is no second hat to take.
        #expect(outfit.remove(.hat) == nil)
        #expect(outfit.remove(.nose) == 0)
        #expect(outfit.worn == [.scarf, .leftArm, .rightArm])
    }

    @Test func aGarmentGoesOnOnlyWhereThereIsNone() {
        var outfit = SnowmanOutfit.complete(variant: 0)
        let refused = outfit.wear(.hat, look: 2)
        #expect(!refused)
        #expect(outfit.hat == 0)

        outfit.remove(.hat)
        let taken = outfit.wear(.hat, look: 2)
        #expect(taken)
        // It keeps the look it had on the snowman it came from.
        #expect(outfit.hat == 2)
        #expect(outfit.isComplete)
    }

    @Test func aStickBecomesAnArmOnTheSideThatHasNone() {
        var outfit = SnowmanOutfit.complete(variant: 0)
        // Both arms on: there is nowhere for another stick.
        #expect(outfit.place(for: .leftArm, onTheRight: false) == nil)

        outfit.remove(.rightArm)
        // Let go over either half, it goes to the side that is bare.
        #expect(outfit.place(for: .leftArm, onTheRight: false) == .rightArm)
        #expect(outfit.place(for: .leftArm, onTheRight: true) == .rightArm)

        outfit.remove(.leftArm)
        #expect(outfit.place(for: .rightArm, onTheRight: false) == .leftArm)
        #expect(outfit.place(for: .leftArm, onTheRight: true) == .rightArm)
    }

    @Test func otherGarmentsHaveOnePlaceEach() {
        var outfit = SnowmanOutfit.complete(variant: 0)
        #expect(outfit.place(for: .scarf, onTheRight: true) == nil)
        outfit.remove(.scarf)
        #expect(outfit.place(for: .scarf, onTheRight: true) == .scarf)
        #expect(outfit.place(for: .scarf, onTheRight: false) == .scarf)
    }

    @Test func whatASnowmanWearsIsSavedWithItAndOldOnesReadAsFullyDressed() throws {
        var outfit = SnowmanOutfit.complete(variant: 1)
        outfit.remove(.hat)
        outfit.remove(.leftArm)
        let dressed = PlacedCharacter(id: "a", x: 10, y: 20, variant: 1, outfit: outfit)
        let data = try JSONEncoder().encode([dressed])
        let back = try JSONDecoder().decode([PlacedCharacter].self, from: data)
        #expect(back == [dressed])
        #expect(back[0].worn == outfit)

        // One written down before there were outfits has no such entry, and wears everything.
        let old = Data(#"[{"id":"b","x":1,"y":2,"variant":2}]"#.utf8)
        let read = try JSONDecoder().decode([PlacedCharacter].self, from: old)
        #expect(read[0].outfit == nil)
        #expect(read[0].worn == .complete(variant: 2))
    }
}

@Suite("Dressing a snowman: taking hold, and what knocks a hat off")
struct DressingTests {
    private func isClose(_ a: CGFloat, _ b: CGFloat, tolerance: CGFloat = 0.001) -> Bool { abs(a - b) <= tolerance }

    private let full = SnowmanOutfit.complete(variant: 0)
    /// The underside of the top hat in the picture.
    private let hatBase: CGFloat = 97.5

    @Test func thePointerTakesHoldOfWhatIsUnderIt() {
        func garment(_ x: CGFloat, _ y: CGFloat) -> SnowmanGarment? {
            SnowmanDressing.garment(at: CGPoint(x: x, y: y), wearing: full, hatBase: hatBase)
        }
        #expect(garment(44, 106) == .hat)
        #expect(garment(52, 86.5) == .nose)
        #expect(garment(36, 76) == .scarf)
        // The end of the scarf that hangs down.
        #expect(garment(52, 64) == .scarf)
        #expect(garment(14, 70) == .leftArm)
        #expect(garment(74, 70) == .rightArm)
    }

    @Test func overTheSnowballsItIsTheSnowmanThatIsPickedUp() {
        func garment(_ x: CGFloat, _ y: CGFloat) -> SnowmanGarment? {
            SnowmanDressing.garment(at: CGPoint(x: x, y: y), wearing: full, hatBase: hatBase)
        }
        // The bottom ball, the middle one away from the scarf, the back of the head.
        #expect(garment(44, 30) == nil)
        #expect(garment(36, 60) == nil)
        #expect(garment(36, 90) == nil)
    }

    @Test func whatIsNotWornCannotBeTakenHoldOf() {
        var outfit = full
        outfit.remove(.hat)
        outfit.remove(.nose)
        outfit.remove(.rightArm)
        #expect(SnowmanDressing.garment(at: CGPoint(x: 44, y: 106), wearing: outfit, hatBase: hatBase) == nil)
        #expect(SnowmanDressing.garment(at: CGPoint(x: 52, y: 86.5), wearing: outfit, hatBase: hatBase) == nil)
        #expect(SnowmanDressing.garment(at: CGPoint(x: 74, y: 70), wearing: outfit, hatBase: hatBase) == nil)
        #expect(SnowmanDressing.garment(at: CGPoint(x: 14, y: 70), wearing: outfit, hatBase: hatBase) == .leftArm)
    }

    @Test func aSnowballOnTheHeadIsAHitOnTheHeadAndOneOnTheBodyIsNot() {
        #expect(SnowmanDressing.hitsHead(at: CGPoint(x: 44, y: 88), radius: 13))
        #expect(SnowmanDressing.hitsHead(at: CGPoint(x: 60, y: 100), radius: 13))
        #expect(!SnowmanDressing.hitsHead(at: CGPoint(x: 44, y: 40), radius: 13))
        // Wide of it altogether.
        #expect(!SnowmanDressing.hitsHead(at: CGPoint(x: 90, y: 90), radius: 13))
    }

    @Test func aBlowOnTheHeadTakesTheHatAndOneOnTheBodyOnlyIfItIsVeryHard() {
        let head = CGPoint(x: 44, y: 90)
        let body = CGPoint(x: 44, y: 40)
        #expect(SnowmanDressing.knocksHatOff(at: head, radius: 12, speed: 500))
        // Too gentle to do anything.
        #expect(!SnowmanDressing.knocksHatOff(at: head, radius: 12, speed: 300))
        #expect(!SnowmanDressing.knocksHatOff(at: body, radius: 12, speed: 900))
        #expect(SnowmanDressing.knocksHatOff(at: body, radius: 12, speed: 1700))
    }

    @Test func everyGarmentCanBeTakenHoldOfWhereItsHandleIs() {
        for look in 0..<3 {
            let base: CGFloat = [97.5, 93.5, 95.5][look]
            let outfit = SnowmanOutfit.complete(variant: look)
            for garment in SnowmanGarment.allCases {
                let handle = SnowmanDressing.handle(of: garment, hatBase: base)
                #expect(SnowmanDressing.garment(at: handle, wearing: outfit, hatBase: base) == garment)
            }
        }
    }

    @Test func somethingTossedGoesUpAndComesDownAndStopsAtTheSideOfTheScreen() {
        let start = CGPoint(x: 500, y: 300)
        let toss = CGVector(dx: 300, dy: 270)
        let sides: ClosedRange<CGFloat> = 0...600
        let early = SnowmanDressing.flight(from: start, at: toss, after: 0.2, sides: sides)
        #expect(early.x > start.x)
        #expect(early.y > start.y)
        // It is back level with where it started after twice the time it took to stop rising.
        let level = SnowmanDressing.flight(from: start, at: toss, after: 2 * 270 / SnowmanDressing.gravity, sides: sides)
        #expect(isClose(level.y, start.y))
        // And it never passes the side of the screen.
        let late = SnowmanDressing.flight(from: start, at: toss, after: 1.5, sides: sides)
        #expect(late.x == 600)
        #expect(late.y < start.y)
    }

    @Test func aHatThatSlidesOffGoesTheWayTheSnowmanLeans() {
        #expect(SnowmanDressing.hatFlight(slidingOffAt: 0.4).dx > 0)
        #expect(SnowmanDressing.hatFlight(slidingOffAt: -0.4).dx < 0)
        // Leaning that far is most of the way to going over, and well past losing the snow off its hat.
        #expect(SnowmanDressing.hatLosingLean < SnowmanBalance.Rules().tippingAngle)
        #expect(SnowmanDressing.hatLosingLean > 0.2)
    }

    @Test func aKnockedHatGoesTheWayTheBlowWasGoingAndUp() {
        let right = SnowmanDressing.hatFlight(knockedBy: CGVector(dx: 800, dy: -200))
        #expect(right.dx > 0)
        #expect(right.dy > 0)
        let left = SnowmanDressing.hatFlight(knockedBy: CGVector(dx: -800, dy: -200))
        #expect(left.dx == -right.dx)
        // However hard the blow, the hat stays in sight; however soft, it still leaves the head.
        #expect(SnowmanDressing.hatFlight(knockedBy: CGVector(dx: 9000, dy: 0)).dx <= 380)
        #expect(SnowmanDressing.hatFlight(knockedBy: CGVector(dx: 10, dy: 0)).dx >= 140)
    }

    @Test func aSquallBlowsAHatDownwind() {
        #expect(SnowmanDressing.hatFlight(blownBy: 160).dx > 0)
        #expect(SnowmanDressing.hatFlight(blownBy: -160).dx < 0)
        #expect(SnowmanDressing.hatFlight(blownBy: 160).dy > 0)
    }

    @Test func aSquallTakesAHatOnlyNowAndThenAndNeverWhileItIsLight() {
        // Below half strength, never.
        #expect(!SnowmanDressing.squallTakesHat(strength: 0.4, roll: 0))
        // At its height: about one time in eight.
        #expect(SnowmanDressing.squallTakesHat(strength: 1, roll: 0.05))
        #expect(!SnowmanDressing.squallTakesHat(strength: 1, roll: 0.2))
        // And never more than one time in five, however hard it blows.
        #expect(!SnowmanDressing.squallTakesHat(strength: 5, roll: 0.21))
    }
}
