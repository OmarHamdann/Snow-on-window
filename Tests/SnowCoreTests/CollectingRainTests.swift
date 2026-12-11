import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private func isClose(_ a: CGFloat, _ b: CGFloat, within tolerance: CGFloat = 0.001) -> Bool {
    abs(a - b) <= tolerance
}

extension RainWater: DraggedUnder {}

@Suite("A film of water on an edge")
struct WaterFilmTests {
    private func makeFilm() -> WaterFilm {
        WaterFilm(width: 400, seed: 3)
    }

    @Test func aFilmHasAColumnForEveryFewPointsOfItsEdge() {
        let film = makeFilm()
        #expect(film.columnCount == 100)
        #expect(film.isEmpty)
        // No column holds more than a full film, nor less than the shallowest of its swells.
        let full = film.configuration.fullDepth
        let least = full * (1 - film.configuration.unevenness)
        #expect(film.limits.allSatisfy { $0 <= full + 0.0001 && $0 >= least - 0.0001 })
        #expect(film == WaterFilm(width: 400, seed: 3))
    }

    @Test func waterLandsAroundWhereItFell() {
        var film = makeFilm()
        let spare = film.add(8, atLocalX: 200, within: 0..<film.columnCount)
        #expect(isClose(spare, 0))
        #expect(isClose(film.totalArea, 8))
        // Half in the column it fell in, and a quarter on either side.
        #expect(isClose(film.depths[50], 1))
        #expect(isClose(film.depths[49], 0.5))
        #expect(isClose(film.depths[51], 0.5))
        #expect(isClose(film.depth(atLocalX: 201), 1))
        #expect(film.depth(atLocalX: -5) == 0)
        #expect(film.depth(atLocalX: 4000) == 0)
    }

    @Test func aFullFilmShedsWhatLandsOnIt() {
        var film = makeFilm()
        let all = 0..<film.columnCount
        let first = film.add(10_000, atLocalX: 200, within: all)
        // Three columns took all they hold, and the rest ran off.
        #expect(isClose(first, 10_000 - film.totalArea, within: 0.01))
        for column in 49...51 {
            #expect(isClose(film.depths[column], film.limits[column]))
        }
        let second = film.add(50, atLocalX: 200, within: all)
        #expect(isClose(second, 50))
    }

    @Test func waterWithNoEdgeUnderItRunsOff() {
        var film = makeFilm()
        let nowhere = film.add(12, atLocalX: 200, within: 0..<0)
        #expect(nowhere == 12)
        #expect(film.isEmpty)
        // Landing beyond the end of the ledge, it joins the last column that is on it.
        let beyond = film.add(4, atLocalX: 390, within: 10..<60)
        #expect(isClose(beyond, 0))
        #expect(film.depths[59] > 0)
        #expect(film.depths[60] == 0)
        #expect(isClose(film.totalArea, 4))
    }

    @Test func aHeapOfWaterLevelsOutWithoutLosingAny() {
        var film = makeFilm()
        let all = 0..<film.columnCount
        for _ in 0..<3 { film.add(8, atLocalX: 200, within: all) }
        let before = film.totalArea
        let peak = film.depths.max() ?? 0
        let wetBefore = film.depths.filter { $0 > 0.01 }.count

        var runoff: CGFloat = 0
        for _ in 0..<600 { runoff += film.settle(1.0 / 30.0, ledge: all).runoff.total }

        #expect(runoff == 0)
        #expect(isClose(film.totalArea, before))
        #expect((film.depths.max() ?? 0) < peak * 0.6)
        #expect(film.depths.filter { $0 > 0.01 }.count > wetBefore)
        // It stops spreading once it stands barely deeper than a bead of water does.
        #expect((film.depths.max() ?? 0) <= film.configuration.beadDepth + 0.1)
    }

    @Test func waterStandingAboveTheBrimGoesOverTheOpenEnd() {
        var film = makeFilm()
        let all = 0..<film.columnCount
        for _ in 0..<4 { film.add(8, atLocalX: 2, within: all) }
        let before = film.totalArea
        #expect(film.depths[0] > film.configuration.brimDepth)

        var off = WaterFilm.Runoff()
        for _ in 0..<300 {
            let settling = film.settle(1.0 / 30.0, ledge: all)
            off.left += settling.runoff.left
            off.right += settling.runoff.right
        }

        #expect(off.left > 1)
        #expect(off.right == 0)
        // Nothing is made or lost: what left the film is what went over the end.
        #expect(isClose(film.totalArea + off.left, before))
        #expect(film.depths[0] <= film.configuration.brimDepth + 0.05)
    }

    @Test func dryingLowersTheWaterEverywhere() {
        var film = makeFilm()
        let all = 0..<film.columnCount
        film.add(8, atLocalX: 100, within: all)
        film.add(8, atLocalX: 300, within: all)
        let before = film.totalArea

        // Six wet columns, each a quarter of a point lower.
        let gone = film.dry(by: 0.25)
        #expect(isClose(gone, 6 * 0.25 * 4))
        #expect(isClose(film.totalArea, before - gone))

        let nothing = film.dry(by: 0)
        #expect(nothing == 0)
        film.dry(by: 10)
        #expect(film.isEmpty)
    }

    @Test func jerkedSidewaysTheWaterSlidesAlongAndOverTheEnd() {
        var film = makeFilm()
        let all = 0..<film.columnCount
        film.add(8, atLocalX: 380, within: all) // Columns 94, 95 and 96.
        let before = film.totalArea

        // Two columns along, it is all still there.
        var off = film.shift(by: 2, keeping: all)
        #expect(off.total == 0)
        #expect(isClose(film.depths[97], 1))
        #expect(isClose(film.totalArea, before))

        // Three more, and the two leading columns have gone over the right-hand end.
        off = film.shift(by: 3, keeping: all)
        #expect(isClose(off.right, (1 + 0.5) * 4))
        #expect(off.left == 0)
        #expect(isClose(film.totalArea + off.right, before))

        // The other way, far enough, and the rest goes over the left-hand end.
        off = film.shift(by: -200, keeping: all)
        #expect(isClose(off.left, 0.5 * 4))
        #expect(film.isEmpty)
    }

    @Test func onAnEdgeThatChangedLengthTheWaterStaysWhereItWasOnTheScreen() {
        var film = makeFilm()
        film.add(8, atLocalX: 200, within: 0..<film.columnCount) // Columns 49, 50 and 51.

        // The left end moved 40 points to the right and the edge is now 300 long: the water is
        // ten columns nearer the left end.
        let narrower = film.refitted(toWidth: 300, movedBy: -10, keeping: 0...300, seed: 3)
        #expect(narrower.film.columnCount == 75)
        #expect(narrower.runoff.total == 0)
        #expect(isClose(narrower.film.depths[40], 1))
        #expect(isClose(narrower.film.totalArea, film.totalArea))

        // An edge that no longer reaches under the water lets it go, over whichever end it was beyond.
        let short = film.refitted(toWidth: 160, movedBy: 0, keeping: 0...160, seed: 3)
        #expect(isClose(short.runoff.right, film.totalArea))
        #expect(short.film.isEmpty)
        let gone = film.refitted(toWidth: 300, movedBy: -60, keeping: 0...300, seed: 3)
        #expect(isClose(gone.runoff.left, film.totalArea))
        #expect(gone.film.isEmpty)
    }
}

@Suite("Puddles on the ground")
struct GroundPuddleTests {
    private let width: CGFloat = 1470

    @Test func theHollowsLieWithinTheGroundAndApart() {
        for seed in 1...8 as ClosedRange<UInt64> {
            let puddles = GroundPuddles(width: width, seed: seed)
            #expect(puddles.hollows.count >= 3)
            #expect(puddles.isEmpty)
            var previousEnd: CGFloat = 0
            for hollow in puddles.hollows {
                #expect(hollow.center - hollow.halfWidth >= previousEnd)
                #expect(hollow.center + hollow.halfWidth < width)
                #expect(isClose(hollow.capacity, hollow.halfWidth * 4.5))
                previousEnd = hollow.center + hollow.halfWidth
            }
            #expect(puddles == GroundPuddles(width: width, seed: seed))
        }
    }

    @Test func rainRunsIntoTheHollowItLandsNear() throws {
        var puddles = GroundPuddles(width: width, seed: 4)
        let hollow = try #require(puddles.hollows.first)
        let taken = puddles.add(10, at: hollow.center + hollow.halfWidth * 0.5)
        #expect(taken)
        #expect(isClose(puddles.hollows[0].volume, 10))

        // Away from every hollow the ground soaks it up.
        let between = try #require(stride(from: CGFloat(0), to: width, by: 1).first { x in
            !puddles.hollows.contains { abs(x - $0.center) <= $0.catchment }
        })
        let soaked = puddles.add(10, at: between)
        #expect(!soaked)
        #expect(isClose(puddles.totalVolume, 10))
    }

    @Test func aPuddleStartsSmallSpreadsAsItFillsAndHoldsNoMoreThanItsHollow() throws {
        var puddles = GroundPuddles(width: width, seed: 4)
        let hollow = try #require(puddles.hollows.first)
        #expect(hollow.shownHalfWidth == 0)

        let revision = puddles.revision
        var last: CGFloat = 0
        for _ in 0..<40 {
            puddles.add(hollow.capacity / 20, at: hollow.center)
            let shown = puddles.hollows[0].shownHalfWidth
            #expect(shown >= last)
            last = shown
        }

        #expect(isClose(puddles.hollows[0].volume, hollow.capacity))
        #expect(isClose(puddles.hollows[0].fill, 1))
        #expect(isClose(last, hollow.halfWidth))
        #expect(puddles.revision > revision)
        #expect(!puddles.isEmpty)
    }

    @Test func aPuddleThatFillsOrDriesALittleAtATimeIsStillSeenToChange() throws {
        var puddles = GroundPuddles(width: width, seed: 4)
        let hollow = try #require(puddles.hollows.first)
        // Whoever draws the puddles draws them afresh when the revision changes, and not
        // otherwise. So what is on the screen is the width as it was at the last change.
        var revision = puddles.revision
        var drawn: CGFloat = 0
        var worst: CGFloat = 0
        func look(_ puddles: GroundPuddles) {
            if puddles.revision != revision {
                revision = puddles.revision
                drawn = puddles.hollows[0].shownHalfWidth
            }
            worst = max(worst, abs(puddles.hollows[0].shownHalfWidth - drawn))
        }
        // Rain: thousands of drops, none of which widens it by as much as could be seen.
        for _ in 0..<4000 {
            puddles.add(hollow.capacity / 4000, at: hollow.center)
            look(puddles)
        }
        #expect(isClose(puddles.hollows[0].fill, 1))
        #expect(worst <= 0.2501, "drawn \(worst) points out while filling")
        #expect(abs(drawn - hollow.halfWidth) <= 0.2501)

        // And drying, as slowly.
        worst = 0
        for _ in 0..<4000 {
            puddles.dry(byShare: 1.0 / 3900)
            look(puddles)
        }
        #expect(puddles.isEmpty)
        #expect(worst <= 0.2501, "drawn \(worst) points out while drying")
        #expect(drawn == 0)
    }

    @Test func withTheDockAlongTheBottomEachStripBesideItHasAHollowOfItsOwn() {
        // What is left of the ground on a 1470-point screen with the Dock in the middle.
        let strips: [ClosedRange<CGFloat>] = [0...113, 1356...1470]
        for seed in 1...12 as ClosedRange<UInt64> {
            var puddles = GroundPuddles(width: width, seed: seed)
            puddles.setExposed(strips)
            #expect(puddles.stretches == strips)
            for strip in strips {
                let inside = puddles.hollows.filter { strip.contains($0.center) }
                #expect(!inside.isEmpty)
                for hollow in inside {
                    // The whole puddle lies in the strip, clear of its ends, and is worth seeing.
                    #expect(hollow.center - hollow.halfWidth >= strip.lowerBound + GroundPuddles.endMargin - 0.001)
                    #expect(hollow.center + hollow.halfWidth <= strip.upperBound - GroundPuddles.endMargin + 0.001)
                    #expect(hollow.halfWidth >= GroundPuddles.smallestHalfWidth)
                }
            }
            #expect(puddles.hollows.allSatisfy { hollow in strips.contains { $0.contains(hollow.center) } })
        }
    }

    @Test func aStripTooShortForAPuddleHasNone() {
        var puddles = GroundPuddles(width: width, seed: 3)
        puddles.setExposed([0...50, 1300...1470])
        #expect(!puddles.hollows.isEmpty)
        #expect(puddles.hollows.allSatisfy { $0.center > 1300 })
        // Rain landing on the short strip is soaked up.
        let taken = puddles.add(10, at: 25)
        #expect(!taken)

        puddles.setExposed([])
        #expect(puddles.hollows.isEmpty)
        #expect(puddles.isEmpty)
    }

    @Test func whenTheGroundInSightChangesThePuddlesAreAsFullAsBefore() {
        var puddles = GroundPuddles(width: width, seed: 4)
        puddles.fill(toShare: 0.5)
        let revision = puddles.revision

        // The Dock comes up.
        puddles.setExposed([0...113, 1356...1470])
        #expect(puddles.revision > revision)
        #expect(!puddles.hollows.isEmpty)
        #expect(puddles.hollows.allSatisfy { isClose($0.fill, 0.5) })

        // Told the same again, nothing changes.
        let settled = puddles
        puddles.setExposed([0...113, 1356...1470])
        #expect(puddles == settled)

        // And it goes away again: the hollows are the ones there were to begin with.
        puddles.setExposed([0...width])
        #expect(puddles.hollows.map(\.center) == GroundPuddles(width: width, seed: 4).hollows.map(\.center))
        #expect(puddles.hollows.allSatisfy { isClose($0.fill, 0.5) })
    }

    @Test func puddlesDryUpAltogether() {
        var puddles = GroundPuddles(width: width, seed: 4)
        puddles.fill(toShare: 1)
        puddles.dry(byShare: 0.5)
        #expect(puddles.hollows.allSatisfy { isClose($0.fill, 0.5) })
        #expect(!puddles.isEmpty)
        puddles.dry(byShare: 0.6)
        #expect(puddles.isEmpty)
        #expect(puddles.totalVolume == 0)
    }
}

@Suite("Rain that collects")
struct RainWaterTests {
    private let size = CGSize(width: 1470, height: 956)
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 1470, exposed: [0...1470])
    private let ledge = Surface(
        owner: .window(1), y: 600, originX: 400, width: 600, exposed: [410...990], ledge: 410...990
    )
    /// A second window, lower down and in front, under the first one's right-hand corner.
    private let lower = Surface(
        owner: .window(2), y: 300, originX: 900, width: 400, exposed: [910...1290], ledge: 910...1290
    )

    private func makeWater(seed: UInt64 = 1, surfaces: [Surface]? = nil) -> RainWater {
        var water = RainWater(size: size, seed: seed)
        water.setSurfaces(surfaces ?? [ledge, ground])
        return water
    }

    /// Water lying on the window top, no deeper than the brim, and left until it is still.
    private func settledWater(seed: UInt64) -> RainWater {
        var water = makeWater(seed: seed)
        water.layDown(depth: 1.2)
        for _ in 0..<150 { water.step(deltaTime: 1.0 / 30.0) }
        _ = water.drainDrops()
        return water
    }

    private func onTheWindow(_ water: RainWater) -> CGFloat {
        water.films[.window(1)]?.film.totalArea ?? 0
    }

    @Test func rainCollectsWhereItLands() {
        var water = makeWater()
        #expect(water.isDry)
        water.rain([(owner: .window(1), x: 700, rate: 3)], for: 2)
        // A lane brings its drops a second, each with a drop's worth of water.
        #expect(isClose(water.totalFilmArea, water.configuration.dropArea * 3 * 2))
        #expect(water.depth(on: .window(1), at: 700) > 0)
        #expect(water.depth(on: .window(1), at: 500) == 0)
        #expect(!water.isDry)
    }

    @Test func onTheGroundOnlyAShareOfTheRainGathersAndOnlyInTheHollows() throws {
        var water = makeWater()
        let hollow = try #require(water.puddles.hollows.first)
        water.rain([(owner: .ground, x: hollow.center, rate: 5)], for: 4)
        let expected = water.configuration.dropArea * 5 * 4 * water.configuration.groundShare
        #expect(isClose(water.puddles.totalVolume, expected))
        #expect(water.totalFilmArea == 0)
    }

    @Test func aFullTopShedsItsRainFromTheCornersAndTheDripsLandBelow() {
        var water = makeWater(surfaces: [ledge, lower, ground])
        let lanes = stride(from: CGFloat(420), through: 980, by: 20).map {
            (owner: Surface.Owner.window(1), x: $0, rate: CGFloat(6))
        }
        var drops: [RainWater.Drop] = []
        var deepest: CGFloat = 0
        var earlier: CGFloat = 0
        for step in 0..<(60 * 30) {
            water.rain(lanes, for: 1.0 / 30.0)
            water.step(deltaTime: 1.0 / 30.0)
            drops += water.drainDrops()
            deepest = max(deepest, water.films[.window(1)]?.film.depths.max() ?? 0)
            if step == 40 * 30 { earlier = onTheWindow(water) }
        }

        // The top filled and then held steady: as much runs off as rains on.
        #expect(deepest <= water.configuration.windowFilm.fullDepth + 0.0001)
        #expect(earlier > 600)
        #expect(abs(onTheWindow(water) - earlier) < earlier * 0.06)

        // Drips leave from just beside its two corners, and from nowhere else.
        let fromTheTop = drops.filter { $0.start.y > 500 }
        let left = fromTheTop.filter { $0.start.x < 400 }
        let right = fromTheTop.filter { $0.start.x > 1000 }
        #expect(left.count > 20)
        #expect(right.count > 20)
        #expect(left.count + right.count == fromTheTop.count)
        #expect(fromTheTop.allSatisfy { $0.start.y == 598 && $0.area > 0 })

        // On the left there is only the ground below. On the right the lower window is in the way.
        #expect(left.allSatisfy { $0.lands && $0.end.y == 0 })
        #expect(right.allSatisfy { $0.lands && $0.end.y == 300 && (910...1290).contains($0.end.x) })
        #expect(left.allSatisfy { isClose($0.duration, (2 * 598 / 1700 as CGFloat).squareRoot(), within: 0.001) })
        #expect((water.films[.window(2)]?.film.totalArea ?? 0) > 50)
    }

    @Test func frozenWaterTakesNoRainAndRidesItsWindowWhateverIsDoneToIt() {
        var water = settledWater(seed: 3)
        water.isFrozen = true
        let held = water.totalFilmArea
        let puddled = water.puddles.totalVolume
        #expect(held > 100)

        water.rain([(owner: .window(1), x: 700, rate: 50), (owner: .ground, x: 700, rate: 50)], for: 5)
        water.land(40, on: .window(1), at: 700)
        #expect(water.totalFilmArea == held)
        #expect(water.puddles.totalVolume == puddled)

        var shake = WindowDrag.shake(by: CGVector(dx: 80, dy: 0), timesPerSecond: 4, for: 2)
        shake.settling = 1
        shake.run(on: &water, ledge: ledge, others: [ground])
        let spilled = water.drainDrops()
        #expect(water.totalFilmArea == held)
        #expect(spilled.isEmpty)
        #expect(!water.hasMotion)
    }

    @Test func whenTheRainHasStoppedEverythingDries() {
        var water = makeWater()
        water.layDown(depth: 2)
        let wet = water.totalFilmArea
        #expect(wet > 500)
        #expect(!water.puddles.isEmpty)

        water.isDrying = true
        for _ in 0..<(13 * 20) { water.step(deltaTime: 1.0 / 20.0) }
        // Part of the way through, part of it has gone.
        #expect(water.totalFilmArea < wet * 0.7)
        #expect(water.totalFilmArea > wet * 0.25)

        for _ in 0..<(30 * 20) { water.step(deltaTime: 1.0 / 20.0) }
        _ = water.drainDrops()
        #expect(water.isDry)
        #expect(water.films.isEmpty)
        #expect(water.puddles.isEmpty)
    }

    @Test func anEverydayDragCarriesTheWaterAlong() {
        let drags: [WindowDrag] = [
            .move(by: CGVector(dx: 300, dy: 0), in: 1.2),
            .move(by: CGVector(dx: 400, dy: 0), in: 0.6),
            .move(by: CGVector(dx: -390, dy: 0), in: 0.9),
            .move(by: CGVector(dx: 0, dy: -300), in: 0.5),
            .move(by: CGVector(dx: 0, dy: 300), in: 0.5),
            .move(by: CGVector(dx: 300, dy: -200), in: 0.6),
        ]
        for seed in 1...4 as ClosedRange<UInt64> {
            for var drag in drags {
                var water = settledWater(seed: seed)
                let before = onTheWindow(water)
                drag.seed = seed
                let moved = drag.run(on: &water, ledge: ledge, others: [ground])
                #expect(onTheWindow(water) > before * 0.995)
                // It lies where it lay, measured along the window.
                let middle = water.depth(on: .window(1), at: moved.originX + 300)
                #expect(middle > 0.5)
            }
        }
    }

    @Test func aHardShakeSpillsWaterOverTheEnds() {
        for seed in 1...4 as ClosedRange<UInt64> {
            var water = settledWater(seed: seed)
            let before = onTheWindow(water)
            var shake = WindowDrag.shake(by: CGVector(dx: 80, dy: 0), timesPerSecond: 4, for: 4)
            shake.seed = seed
            var spilled: [RainWater.Drop] = []
            var copy = water
            shake.run(on: &copy, ledge: ledge, others: [ground])
            water = copy
            spilled = water.drainDrops()

            #expect(onTheWindow(water) < before * 0.92)
            #expect(onTheWindow(water) > before * 0.4)
            #expect(spilled.count > 3)
            // What was thrown off came down on the ground, not back on the window.
            #expect(spilled.allSatisfy { $0.area > 0 })
            #expect(spilled.contains { $0.lands && $0.end.y == 0 })
        }
    }

    @Test func aWindowThatClosesLetsItsWaterFall() {
        var water = settledWater(seed: 2)
        let held = water.totalFilmArea
        water.setSurfaces([ground])
        #expect(water.films[.window(1)] == nil)

        let drops = water.drainDrops()
        #expect(!drops.isEmpty)
        #expect(isClose(drops.reduce(0) { $0 + $1.area }, held, within: 0.01))
        #expect(drops.allSatisfy { $0.lands && $0.end.y == 0 && (410...990).contains($0.start.x) })
    }

    @Test func aFallingDropComesDownOnTheFirstEdgeBelowIt() {
        let surfaces = [ledge, lower, ground]
        let corner = CGPoint(x: 1001.5, y: 598)

        let straight = RainWater.landing(
            from: corner, velocity: .zero, gravity: 1700, surfaces: surfaces, ignoring: .window(1), bottom: -20
        )
        #expect(straight.owner == .window(2))
        #expect(straight.point == CGPoint(x: 1001.5, y: 300))
        #expect(isClose(straight.time, (2 * 298 / 1700 as CGFloat).squareRoot()))

        // Thrown sideways it comes down further along, and thrown hard enough it clears the lower window.
        let along = RainWater.landing(
            from: corner, velocity: CGVector(dx: 400, dy: 0), gravity: 1700, surfaces: surfaces, ignoring: .window(1), bottom: -20
        )
        #expect(along.owner == .window(2))
        #expect(isClose(along.point.x, 1001.5 + 400 * straight.time))
        let past = RainWater.landing(
            from: corner, velocity: CGVector(dx: 500, dy: 0), gravity: 1700, surfaces: surfaces, ignoring: .window(1), bottom: -20
        )
        #expect(past.owner == .ground)
        #expect(past.point.y == 0)

        // Thrown upward first, it goes over the top of its arc and takes longer.
        let lobbed = RainWater.landing(
            from: corner, velocity: CGVector(dx: 0, dy: 200), gravity: 1700, surfaces: surfaces, ignoring: .window(1), bottom: -20
        )
        #expect(lobbed.owner == .window(2))
        #expect(lobbed.time > straight.time + 0.1)

        // It cannot come down on the edge it has just left.
        let leaving = RainWater.landing(
            from: CGPoint(x: 700, y: 601), velocity: .zero, gravity: 1700, surfaces: [ledge, ground], ignoring: .window(1), bottom: -20
        )
        #expect(leaving.owner == .ground)

        // With nothing below, it is followed off the bottom of the screen.
        let lost = RainWater.landing(
            from: CGPoint(x: 200, y: 598), velocity: .zero, gravity: 1700, surfaces: [ledge], ignoring: nil, bottom: -20
        )
        #expect(lost.owner == nil)
        #expect(lost.point == CGPoint(x: 200, y: -20))
    }
}
