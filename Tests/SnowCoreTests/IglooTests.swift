import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

@Suite("Igloo: what it is built of")
struct IglooBlockTests {
    @Test func theDomeIsWidestAtItsFootAndClosesAtTheTop() {
        #expect(Igloo.halfWidth(at: 0) == Igloo.width / 2)
        #expect(Igloo.halfWidth(at: -5) == Igloo.width / 2)
        #expect(Igloo.halfWidth(at: Igloo.height) == 0)
        #expect(Igloo.halfWidth(at: Igloo.height + 5) == 0)
        var last = Igloo.halfWidth(at: 0)
        for step in 1...20 {
            let half = Igloo.halfWidth(at: Igloo.height * CGFloat(step) / 20)
            #expect(half < last)
            last = half
        }
    }

    @Test func theBlocksMakeFiveCoursesThatCoverTheDome() {
        let blocks = Igloo.blocks()
        #expect(Set(blocks.map { $0.course }) == [0, 1, 2, 3, 4])
        for course in 0..<5 {
            let row = blocks.filter { $0.course == course }.sorted { $0.frame.minX < $1.frame.minX }
            let bottom = CGFloat(course) * Igloo.courseHeight
            let half = Igloo.halfWidth(at: bottom)
            // Side by side with no gaps, from one side of the dome to the other.
            #expect(abs(row[0].frame.minX - (Igloo.width / 2 - half)) < 0.001)
            #expect(abs(row[row.count - 1].frame.maxX - (Igloo.width / 2 + half)) < 0.001)
            for index in 1..<row.count {
                #expect(abs(row[index].frame.minX - row[index - 1].frame.maxX) < 0.001)
            }
            for block in row {
                #expect(abs(block.frame.minY - bottom) < 0.001)
                #expect(block.frame.maxY <= Igloo.height + 0.001)
            }
        }
    }

    @Test func noJointStandsOverTheJointBelow() {
        let blocks = Igloo.blocks()
        for course in 1..<5 {
            let below = blocks.filter { $0.course == course - 1 }.sorted { $0.frame.minX < $1.frame.minX }
                .dropLast().map { $0.frame.maxX }
            let row = blocks.filter { $0.course == course }.sorted { $0.frame.minX < $1.frame.minX }
            // The joints inside this course, not its two outer ends.
            for block in row.dropLast() {
                let joint = block.frame.maxX
                let nearest = below.map { abs($0 - joint) }.min() ?? 100
                #expect(nearest > 2.5, "course \(course) has a joint at \(joint) over one below")
            }
        }
    }

    @Test func itIsBuiltFromTheBottomUpAndEachCourseFromItsEndsIn() {
        let blocks = Igloo.blocks()
        // In the order given, the courses never go down, and the times never go back.
        for index in 1..<blocks.count {
            #expect(blocks[index].course >= blocks[index - 1].course)
            #expect(blocks[index].laidAt > blocks[index - 1].laidAt)
        }
        #expect(blocks[0].laidAt > 0)
        #expect(blocks[blocks.count - 1].laidAt < Igloo.buildTime)
        // The bottom course begins with its two outer blocks.
        let first = blocks[0].frame
        let second = blocks[1].frame
        #expect(first.minX < 1)
        #expect(second.maxX > Igloo.width - 1)
        // And the door fits in the wall.
        #expect(Igloo.doorWidth < Igloo.width / 2)
        #expect(Igloo.doorHeight < Igloo.height)
    }
}

@Suite("Igloo: where it can stand, and when it is used")
struct IglooSiteTests {
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 1400, exposed: [0...300, 500...1400])

    @Test func itStandsWhereItIsWantedIfThereIsRoom() {
        #expect(Igloo.site(near: 900, on: ground) == 900)
    }

    @Test func itKeepsWhollyWithinWhatCanBeSeen() throws {
        // Wanted right at the end of the screen: it stands half its room in from there.
        #expect(try #require(Igloo.site(near: 1395, on: ground)) == 1400 - Igloo.room / 2)
        // Wanted where a window covers the ground: it goes to the nearer stretch that shows.
        #expect(try #require(Igloo.site(near: 480, on: ground)) == 500 + Igloo.room / 2)
        #expect(try #require(Igloo.site(near: 320, on: ground)) == 300 - Igloo.room / 2)
    }

    @Test func itKeepsClearOfWhatStandsThere() throws {
        // A snowman at 880...940: the igloo goes to one side of it, whichever is nearer.
        let spot = try #require(Igloo.site(near: 900, on: ground, avoiding: [880...940]))
        #expect(spot == 880 - Igloo.room / 2)
        let other = try #require(Igloo.site(near: 930, on: ground, avoiding: [880...940]))
        #expect(other == 940 + Igloo.room / 2)
    }

    @Test func withNoRoomAnywhereThereIsNoSite() {
        let narrow = Surface(owner: .dock, y: 60, originX: 400, width: 100, exposed: [400...500])
        #expect(Igloo.site(near: 450, on: narrow) == nil)
        // Room enough in all, but a snowman in the middle of it.
        let crowded = Surface(owner: .dock, y: 60, originX: 400, width: 200, exposed: [400...600])
        #expect(Igloo.site(near: 500, on: crowded) != nil)
        #expect(Igloo.site(near: 500, on: crowded, avoiding: [480...520]) == nil)
        let hidden = Surface(owner: .ground, y: 0, originX: 0, width: 1400, exposed: [])
        #expect(Igloo.site(near: 500, on: hidden) == nil)
    }

    @Test func penguinsGoIndoorsAtNightAndInABlizzard() {
        #expect(Igloo.isShelterTime(isNight: true, snowfall: 0))
        #expect(Igloo.isShelterTime(isNight: true, snowfall: 1))
        #expect(!Igloo.isShelterTime(isNight: false, snowfall: 1))
        #expect(!Igloo.isShelterTime(isNight: false, snowfall: 0))
        // A blizzard is whatever the colony takes for one.
        var heavy: CGFloat = 0
        while !PenguinColony.isBlizzard(snowfall: heavy), heavy < 10 { heavy += 0.1 }
        #expect(heavy < 10)
        #expect(Igloo.isShelterTime(isNight: false, snowfall: heavy))
    }
}
