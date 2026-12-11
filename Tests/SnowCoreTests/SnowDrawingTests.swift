import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private func isClose(_ a: CGFloat, _ b: CGFloat, within tolerance: CGFloat = 0.001) -> Bool {
    abs(a - b) <= tolerance
}

/// A pile with snow lying evenly on it, `depth` points deep.
private func evenPile(width: CGFloat = 200, depth: CGFloat = 8) -> SnowPile {
    var pile = SnowPile(width: width, configuration: .init(columnWidth: 2, maxHeight: 16, unevenness: 0))
    for column in 0..<pile.columnCount {
        // One column at a time, so that it comes out level.
        _ = pile.deposit(area: depth * 2, atLocalX: CGFloat(column) * 2 + 1, within: column..<(column + 1))
    }
    return pile
}

@Suite("Drawing in the snow: a finger pressed into a pile")
struct SnowPressTests {
    @Test func theSnowUnderItTakesItsShape() {
        var pile = evenPile()
        #expect(isClose(pile.height(atLocalX: 100), 8, within: 0.01))
        let done = pile.press(atLocalX: 100, bottom: 2, radius: 6)
        #expect(done.pressed > 0)
        // Lowest in the middle, where it comes down to the bottom of what was pressed in.
        #expect(pile.heights[50] < 2.2)
        #expect(pile.heights[50] >= 2)
        // Shallower towards its sides: the underside of something round.
        #expect(pile.heights[51] > pile.heights[50])
        #expect(pile.heights[52] > pile.heights[51])
        // Well away from it nothing has changed.
        #expect(isClose(pile.heights[20], 8, within: 0.01))
        #expect(isClose(pile.heights[80], 8, within: 0.01))
    }

    @Test func snowIsHeapedUpEitherSideAndNoneIsMade() {
        var pile = evenPile()
        let before = pile.totalArea
        let done = pile.press(atLocalX: 100, bottom: 1, radius: 6)
        // Just beyond the mark it stands higher than it did.
        #expect(pile.heights[46] > 8.1)
        #expect(pile.heights[53] > 8.1)
        // Pressed straight down, the two sides get the same.
        #expect(isClose(pile.heights[46], pile.heights[53], within: 0.01))
        // What was squeezed out is a set share of what was pressed, and the rest packed down.
        #expect(isClose(done.heaped + done.spilled, done.pressed * SnowPile.squeezedShare, within: 0.01))
        #expect(isClose(pile.totalArea, before - done.pressed + done.heaped, within: 0.01))
        #expect(pile.totalArea < before)
    }

    @Test func drawnAlongItPushesMoreSnowAheadThanBehind() {
        var right = evenPile()
        right.press(atLocalX: 100, bottom: 1, radius: 6, push: 1)
        #expect(right.heights[53] > right.heights[46] + 0.2)
        var left = evenPile()
        left.press(atLocalX: 100, bottom: 1, radius: 6, push: -1)
        #expect(left.heights[46] > left.heights[53] + 0.2)
        #expect(isClose(left.heights[46], right.heights[53], within: 0.01))
    }

    @Test func nothingHappensAboveTheSnowOrWhereThereIsNone() {
        var pile = evenPile()
        let before = pile
        // Its lowest point is above the top of the snow.
        #expect(pile.press(atLocalX: 100, bottom: 9, radius: 6).pressed == 0)
        #expect(pile == before)
        var bare = SnowPile(width: 200, configuration: .init(columnWidth: 2, maxHeight: 16, unevenness: 0))
        #expect(bare.press(atLocalX: 100, bottom: 0, radius: 6).pressed == 0)
        #expect(bare.isEmpty)
        // Nonsense is ignored.
        #expect(pile.press(atLocalX: .nan, bottom: 0, radius: 6).pressed == 0)
        #expect(pile.press(atLocalX: 100, bottom: 0, radius: 0).pressed == 0)
    }

    @Test func itNeverPressesBelowTheEdge() {
        var pile = evenPile()
        pile.press(atLocalX: 100, bottom: -30, radius: 6)
        #expect(pile.heights.allSatisfy { $0 >= 0 })
        #expect(pile.heights[50] == 0)
    }

    @Test func aHeapStandsNoHigherThanTheColumnHolds() {
        var pile = evenPile(depth: 15.5)
        let done = pile.press(atLocalX: 100, bottom: 0, radius: 8)
        #expect(pile.heights.allSatisfy { $0 <= 16.0001 })
        // What found no room is reported, so that it can fall as loose snow.
        #expect(done.spilled > 0)
        #expect(isClose(done.heaped + done.spilled, done.pressed * SnowPile.squeezedShare, within: 0.01))
    }

    @Test func atTheEndOfAnEdgeWhatIsSqueezedOutThatWayIsSpilled() {
        var pile = evenPile()
        let done = pile.press(atLocalX: 3, bottom: 1, radius: 6)
        #expect(done.spilled > 0)
        // And only the columns it is allowed are touched.
        var fenced = evenPile()
        let before = fenced.heights
        fenced.press(atLocalX: 100, bottom: 1, radius: 6, within: 48..<52)
        for index in fenced.heights.indices where !(48..<52).contains(index) {
            #expect(fenced.heights[index] == before[index])
        }
    }

    @Test func drawingAlongLeavesAFurrowWithARidgeAtItsEnd() {
        var pile = evenPile()
        // The pointer drawn from 60 to 140, a few points at a time.
        var x: CGFloat = 60
        while x <= 140 {
            pile.press(atLocalX: x, bottom: 2, radius: 5, push: 1)
            x += 3
        }
        // A furrow all the way along.
        for column in 31...69 { #expect(pile.heights[column] < 6.5, "column \(column)") }
        // And the snow ploughed along has piled up where it stopped.
        let ahead = pile.heights[71...74].max() ?? 0
        #expect(ahead > 9.5)
        // Behind where it started there is a smaller heap.
        let behind = pile.heights[24...27].max() ?? 0
        #expect(behind > 8)
        #expect(ahead > behind)
    }
}

@Suite("Drawing in the snow: the pointer in whatever snow has settled")
struct SnowDrawingTests {
    private let size = CGSize(width: 800, height: 600)
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 800, exposed: [0...800])
    /// A window top a third of the way up, of which only the left half can be seen.
    private let ledge = Surface(owner: .window(7), y: 200, originX: 100, width: 400, exposed: [100...300])

    private func snowy(_ surfaces: [Surface]) -> SnowSimulation {
        var configuration = SnowSimulation.Configuration()
        configuration.flakeArea *= 8
        var simulation = SnowSimulation(size: size, configuration: configuration, seed: 5)
        simulation.setSurfaces(surfaces)
        for _ in 0..<(60 * 30) { simulation.step(deltaTime: 1.0 / 30.0) }
        return simulation
    }

    @Test func aFingerInTheSnowLeavesItsMark() throws {
        var simulation = snowy([ground])
        let before = try #require(simulation.piles[.ground])
        let depth = before.pile.height(atLocalX: 400)
        #expect(depth > 3)

        // Its tip one point above the ground: its middle is a radius higher.
        let pressed = simulation.press(at: CGPoint(x: 400, y: 1 + 4), radius: 4, push: 0)
        let after = try #require(simulation.piles[.ground])
        #expect(pressed > 0)
        #expect(after.pile.height(atLocalX: 400) < depth - 1)
        #expect(after.pile.totalArea < before.pile.totalArea)
        #expect(after.revision > before.revision, "the renderer is told the pile changed")
        #expect(after.disturbance > before.disturbance, "and that it should be redrawn at once")
    }

    @Test func aboveTheSnowOrAwayFromItNothingIsTouched() throws {
        var simulation = snowy([ground])
        let before = try #require(simulation.piles[.ground])
        // Well above the top of the snow.
        #expect(simulation.press(at: CGPoint(x: 400, y: 120), radius: 4, push: 0) == 0)
        // Off the end of the ground altogether.
        #expect(simulation.press(at: CGPoint(x: 2000, y: 4), radius: 4, push: 0) == 0)
        let after = try #require(simulation.piles[.ground])
        #expect(after.pile == before.pile)
        #expect(after.revision == before.revision)
    }

    @Test func onlySnowThatCanBeSeenIsMarked() throws {
        var simulation = snowy([ground, ledge])
        let before = try #require(simulation.piles[.window(7)])
        #expect(before.pile.height(atLocalX: 100) > 2, "snow lies on the part that shows")
        // Under the window that covers the right half of the edge, the pointer is over that
        // window, not in the snow.
        #expect(simulation.press(at: CGPoint(x: 400, y: 204), radius: 4, push: 0) == 0)
        #expect(try #require(simulation.piles[.window(7)]).pile == before.pile)
        // On the part that shows it leaves its mark, and the ground far below is not touched.
        let groundBefore = try #require(simulation.piles[.ground]).pile
        #expect(simulation.press(at: CGPoint(x: 200, y: 204), radius: 4, push: 1) > 0)
        #expect(try #require(simulation.piles[.window(7)]).pile != before.pile)
        #expect(try #require(simulation.piles[.ground]).pile == groundBefore)
    }

    @Test func drawnAlongTheSnowItLeavesAFurrowThatStays() throws {
        var simulation = snowy([ground])
        let depth = try #require(simulation.piles[.ground]).pile.height(atLocalX: 400)
        var x: CGFloat = 300
        while x <= 500 {
            simulation.press(at: CGPoint(x: x, y: 1 + 4), radius: 4, push: 1)
            x += 3
        }
        // A few seconds on, with the snow free to slump, the furrow is still there.
        for _ in 0..<90 { simulation.step(deltaTime: 1.0 / 30.0) }
        let pile = try #require(simulation.piles[.ground]).pile
        for spot in stride(from: CGFloat(320), through: 480, by: 20) {
            #expect(pile.height(atLocalX: spot) < depth - 0.8, "at \(spot)")
        }
        #expect(pile.height(atLocalX: 200) > depth - 1.5, "away from it the snow lies as it did")
    }
}
