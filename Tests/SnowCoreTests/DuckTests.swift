import CoreGraphics
import Testing
@testable import SnowCore

@Suite("Ducks on the puddles")
struct DuckTests {
    @Test func theyComeOnlyToWaterThatIsWideEnoughAndStayALittleLonger() {
        #expect(DuckFamily.room(onWaterOfHalfWidth: 20) == nil)
        #expect(DuckFamily.room(onWaterOfHalfWidth: DuckFamily.tooLittleWater - 0.1) == nil)
        #expect(DuckFamily.room(onWaterOfHalfWidth: DuckFamily.tooLittleWater) != nil)
        #expect(DuckFamily.tooLittleWater < DuckFamily.leastWater)
        #expect(DuckFamily.room(onWaterOfHalfWidth: 60) == 45)
    }

    @Test func aWiderPondHasABiggerBrood() {
        #expect(DuckFamily.ducklings(onWaterOfHalfWidth: 33) == 2)
        #expect(DuckFamily.ducklings(onWaterOfHalfWidth: 50) == 3)
        #expect(DuckFamily.ducklings(onWaterOfHalfWidth: 80) == 4)
    }

    @Test func theDuckGoesFromBankToBankAndBack() {
        let room: CGFloat = 30
        let leg = DuckFamily.crossing(room: room)
        #expect(abs(leg - 5) < 0.0001)
        let start = DuckFamily.place(at: 0, room: room)
        #expect(abs(start.x + room) < 0.001)
        #expect(start.facing == 1)
        let middle = DuckFamily.place(at: leg / 2, room: room)
        #expect(abs(middle.x) < 0.001)
        let justBefore = DuckFamily.place(at: leg - 0.01, room: room)
        #expect(justBefore.facing == 1)
        #expect(justBefore.x > room - 0.5)
        let turned = DuckFamily.place(at: leg + 0.01, room: room)
        #expect(turned.facing == -1)
        #expect(turned.x > room - 0.5)
        let home = DuckFamily.place(at: 2 * leg - 0.01, room: room)
        #expect(home.x < -room + 0.5)
        // And round again, the same.
        let again = DuckFamily.place(at: 2 * leg + leg / 2, room: room)
        #expect(abs(again.x - middle.x) < 0.001)
        #expect(again.facing == 1)
    }

    @Test func nobodyEverLeavesTheWater() {
        for room in [CGFloat(8), 17, 45, 69] {
            for step in 0..<400 {
                let time = Double(step) * 0.137
                for gap in [CGFloat(0), DuckFamily.gap(ofDuckling: 0), DuckFamily.gap(ofDuckling: 3)] {
                    let place = DuckFamily.place(at: time, room: room, behind: gap)
                    #expect(place.x >= -room - 0.001 && place.x <= room + 0.001)
                }
            }
        }
    }

    @Test func eachDucklingIsWhereTheDuckWasAMomentAgo() {
        let room: CGFloat = 40
        for index in 0..<4 {
            let gap = DuckFamily.gap(ofDuckling: index)
            let lag = Double(gap / DuckFamily.speed)
            for step in 0..<60 {
                let time = 20 + Double(step) * 0.31
                let duckling = DuckFamily.place(at: time, room: room, behind: gap)
                let duckThen = DuckFamily.place(at: time - lag, room: room)
                #expect(abs(duckling.x - duckThen.x) < 0.001)
                #expect(duckling.facing == duckThen.facing)
            }
        }
        #expect(DuckFamily.gap(ofDuckling: 1) > DuckFamily.gap(ofDuckling: 0))
    }

    @Test func theyCarryOnFromTheSameShareOfTheWayWhenTheWaterChanges() {
        let before = DuckFamily.time(atShare: 0.25, room: 30)
        #expect(abs(before - 2.5) < 0.0001)
        let after = DuckFamily.time(atShare: 0.25, room: 45)
        #expect(abs(after - 3.75) < 0.0001)
        // A quarter of the way round is the middle of the water going right, whatever its width.
        #expect(abs(DuckFamily.place(at: before, room: 30).x) < 0.001)
        #expect(abs(DuckFamily.place(at: after, room: 45).x) < 0.001)
        #expect(abs(DuckFamily.time(atShare: 1.25, room: 30) - before) < 0.0001)
    }
}
