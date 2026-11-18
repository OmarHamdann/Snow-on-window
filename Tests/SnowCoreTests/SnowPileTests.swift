import CoreGraphics
import Testing
@testable import SnowCore

private func isClose(_ a: CGFloat, _ b: CGFloat, tolerance: CGFloat = 0.001) -> Bool {
    abs(a - b) <= tolerance
}

@Suite("SnowPile")
struct SnowPileTests {
    private let walled = SnowPile.Configuration(columnWidth: 4, maxHeight: 28, maxSlope: 0.6, edgeHeight: .infinity)
    private let open = SnowPile.Configuration(columnWidth: 4, maxHeight: 28, maxSlope: 0.6, edgeHeight: 2.5)
    private let flat = SnowPile.Configuration(columnWidth: 4, maxHeight: 28, unevenness: 0, edgeHeight: .infinity)

    @Test func hasOneColumnPerColumnWidth() {
        #expect(SnowPile(width: 400, configuration: open).columnCount == 100)
        #expect(SnowPile(width: 401, configuration: open).columnCount == 101)
        #expect(SnowPile(width: 0, configuration: open).columnCount == 1)
    }

    @Test func aDepositAddsExactlyTheSnowGiven() {
        var pile = SnowPile(width: 400, configuration: open)
        let accepted = pile.deposit(area: 16, atLocalX: 200)
        #expect(accepted)
        #expect(isClose(pile.totalArea, 16))
    }

    @Test func aDepositAtTheEndKeepsAllItsSnowOnThePile() {
        var pile = SnowPile(width: 400, configuration: open)
        let accepted = pile.deposit(area: 16, atLocalX: 1)
        #expect(accepted)
        #expect(isClose(pile.totalArea, 16))
    }

    @Test func aDepositStaysInsideTheColumnsAllowed() {
        var pile = SnowPile(width: 400, configuration: open)
        let accepted = pile.deposit(area: 16, atLocalX: 82, within: 20..<40)
        #expect(accepted)
        #expect(isClose(pile.area(in: [20..<40]), 16))
        #expect(pile.area(in: [0..<20, 40..<100]) == 0)
    }

    @Test func aFullColumnRefusesMoreSnow() {
        var pile = SnowPile(width: 400, configuration: open)
        var accepted = 0
        while pile.deposit(area: 16, atLocalX: 200) { accepted += 1 }
        #expect(accepted > 0)
        #expect(pile.heights.max()! <= open.maxHeight)
        let before = pile.totalArea
        let acceptedWhenFull = pile.deposit(area: 16, atLocalX: 200)
        #expect(!acceptedWhenFull)
        #expect(pile.totalArea == before)
    }

    @Test func aFullPileHasAnUnevenTopWithinItsLimits() {
        let pile = SnowPile(width: 1200, configuration: open, seed: 3)
        let lowest = open.maxHeight * (1 - open.unevenness)
        #expect(pile.limits.count == pile.columnCount)
        #expect(pile.limits.allSatisfy { $0 >= lowest - 0.001 && $0 <= open.maxHeight + 0.001 })
        // It really does vary, and smoothly: neighbouring columns differ by a fraction of a point.
        #expect(pile.limits.max()! - pile.limits.min()! > 3)
        #expect(zip(pile.limits, pile.limits.dropFirst()).allSatisfy { abs($0 - $1) < 1 })
    }

    @Test func theUnevenTopIsRepeatableAndDiffersBetweenPiles() {
        #expect(SnowPile(width: 400, configuration: open, seed: 5).limits == SnowPile(width: 400, configuration: open, seed: 5).limits)
        #expect(SnowPile(width: 400, configuration: open, seed: 5).limits != SnowPile(width: 400, configuration: open, seed: 6).limits)
    }

    @Test func unevennessCanBeSwitchedOff() {
        #expect(SnowPile(width: 400, configuration: flat).limits.allSatisfy { $0 == 28 })
    }

    @Test func heightIsInterpolatedBetweenColumns() {
        var pile = SnowPile(width: 40, configuration: walled)
        // 64 over a 5-column kernel centred on column 5 puts 6 points of snow on the centre column.
        _ = pile.deposit(area: 64, atLocalX: 22)
        #expect(isClose(pile.height(atLocalX: 22), 6))
        #expect(isClose(pile.height(atLocalX: 24), (pile.heights[5] + pile.heights[6]) / 2))
        #expect(pile.height(atLocalX: -100) == pile.heights[0])
        #expect(pile.height(atLocalX: 9999) == pile.heights[9])
    }

    @Test func columnRangeCoversOnlyWholeColumnsInside() {
        let pile = SnowPile(width: 400, configuration: open)
        #expect(pile.columnRange(forLocalRange: 0...400) == 0..<100)
        #expect(pile.columnRange(forLocalRange: 10...390) == 3..<97)
        #expect(pile.columnRange(forLocalRange: -50...20) == 0..<5)
        #expect(pile.columnRange(forLocalRange: 500...600).isEmpty)
    }

    // MARK: Relaxing

    @Test func aSteepHeapSlumpsToTheStableSlopeWithoutLosingSnow() {
        var pile = SnowPile(width: 400, configuration: walled)
        for _ in 0..<12 { _ = pile.deposit(area: 30, atLocalX: 200) }
        let before = pile.totalArea

        for _ in 0..<400 { _ = pile.relax(exposed: [0..<pile.columnCount]) }

        let maxStep = walled.maxSlope * walled.columnWidth
        let steepest = zip(pile.heights, pile.heights.dropFirst()).map { abs($0 - $1) }.max()!
        #expect(steepest <= maxStep + 0.05)
        #expect(isClose(pile.totalArea, before, tolerance: 0.01))
    }

    @Test func aGentlePileIsLeftAlone() {
        var pile = SnowPile(width: 400, configuration: walled)
        _ = pile.deposit(area: 16, atLocalX: 200)
        let before = pile.heights

        let result = pile.relax(exposed: [0..<pile.columnCount])

        #expect(result.moved == 0)
        #expect(result.spills.isEmpty)
        #expect(pile.heights == before)
    }

    @Test func snowPiledAtAnOpenEndDropsOffAndIsAccountedFor() {
        var pile = SnowPile(width: 400, configuration: open)
        for _ in 0..<10 { _ = pile.deposit(area: 30, atLocalX: 2) }
        let before = pile.totalArea

        var spilled: CGFloat = 0
        var directions = Set<CGFloat>()
        for _ in 0..<400 {
            let result = pile.relax(exposed: [0..<pile.columnCount])
            for spill in result.spills {
                spilled += spill.area
                directions.insert(spill.direction)
            }
        }

        #expect(spilled > 0)
        #expect(directions == [-1])
        #expect(pile.heights[0] <= open.edgeHeight + 0.05)
        #expect(isClose(pile.totalArea + spilled, before, tolerance: 0.01))
    }

    @Test func wallsHoldSnowAtTheEnds() {
        var pile = SnowPile(width: 400, configuration: walled)
        for _ in 0..<10 { _ = pile.deposit(area: 30, atLocalX: 2) }
        var spills = 0
        for _ in 0..<200 { spills += pile.relax(exposed: [0..<pile.columnCount]).spills.count }
        #expect(spills == 0)
    }

    @Test func snowDoesNotCreepIntoColumnsThatAreNotExposed() {
        var pile = SnowPile(width: 400, configuration: open)
        for _ in 0..<12 { _ = pile.deposit(area: 30, atLocalX: 158, within: 20..<40) }
        for _ in 0..<200 { _ = pile.relax(exposed: [20..<40]) }
        #expect(pile.area(in: [0..<20, 40..<100]) == 0)
    }

    // MARK: Shedding

    @Test func sheddingEverythingEmptiesThePileAndConservesSnow() {
        var pile = SnowPile(width: 400, configuration: open)
        for x in stride(from: CGFloat(20), to: 380, by: 7) { _ = pile.deposit(area: 22, atLocalX: x) }
        let before = pile.totalArea

        let clumps = pile.shed(fraction: 1, clumpArea: 14)

        #expect(pile.isEmpty)
        #expect(!clumps.isEmpty)
        #expect(isClose(clumps.reduce(0) { $0 + $1.area }, before, tolerance: 0.01))
        #expect(clumps.allSatisfy { $0.localX >= 0 && $0.localX <= 400 && $0.height >= 0 })
    }

    @Test func sheddingAShareLeavesTheRest() {
        var pile = SnowPile(width: 400, configuration: open)
        for x in stride(from: CGFloat(20), to: 380, by: 7) { _ = pile.deposit(area: 22, atLocalX: x) }
        let before = pile.totalArea

        let clumps = pile.shed(fraction: 0.3, clumpArea: 14)

        #expect(isClose(pile.totalArea, before * 0.7, tolerance: 0.01))
        #expect(isClose(clumps.reduce(0) { $0 + $1.area }, before * 0.3, tolerance: 0.01))
    }

    @Test func sheddingCanBeLimitedToSomeColumns() {
        var pile = SnowPile(width: 400, configuration: open)
        for x in stride(from: CGFloat(20), to: 380, by: 7) { _ = pile.deposit(area: 22, atLocalX: x) }
        let kept = pile.area(in: [0..<50])

        _ = pile.shed(fraction: 1, in: [50..<100], clumpArea: 14)

        #expect(pile.area(in: [50..<100]) == 0)
        #expect(isClose(pile.area(in: [0..<50]), kept))
    }

    @Test func biggerClumpsMeanFewerOfThem() {
        var a = SnowPile(width: 400, configuration: open)
        for x in stride(from: CGFloat(20), to: 380, by: 7) { _ = a.deposit(area: 22, atLocalX: x) }
        var b = a

        let small = a.shed(fraction: 1, clumpArea: 14)
        let large = b.shed(fraction: 1, clumpArea: 140)

        #expect(large.count < small.count)
        #expect(large.count <= 10)
    }

    @Test func sheddingAnEmptyPileGivesNothing() {
        var pile = SnowPile(width: 400, configuration: open)
        #expect(pile.shed(fraction: 1, clumpArea: 14).isEmpty)
    }
}
