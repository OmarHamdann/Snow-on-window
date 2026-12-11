import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private func isClose(_ a: CGFloat, _ b: CGFloat, within tolerance: CGFloat = 0.001) -> Bool {
    abs(a - b) <= tolerance
}

/// Icicles under a window that is dragged about. A drag is described by where the top of the
/// window goes; its eave hangs a window's height below.
private struct HangingIce: DraggedUnder {
    var field: IceField
    var windowHeight: CGFloat = 300
    /// Everything that has broken off so far.
    var shards: [IceField.Shard] = []
    private var below: [Surface] = []

    init(seed: UInt64) {
        field = IceField(seed: seed)
    }

    mutating func setSurfaces(_ newSurfaces: [Surface], velocities: [Surface.Owner: CGVector]) {
        below = newSurfaces
        let eaves = newSurfaces.compactMap { surface -> Eave? in
            guard case .window = surface.owner else { return nil }
            return Eave(
                owner: surface.owner, y: surface.y - windowHeight, originX: surface.originX,
                width: surface.width, exposed: surface.exposed
            )
        }
        field.setEaves(eaves, velocities: velocities)
    }

    mutating func step(deltaTime: CGFloat) {
        field.step(deltaTime: deltaTime, growth: { _ in 0 }, melt: 0, surfaces: below)
        shards += field.drainShards()
    }
}

@Suite("Where icicles can hang")
struct EaveTests {
    private let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)

    private func window(_ id: WindowID, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> WindowInfo {
        WindowInfo(id: id, bounds: CGRect(x: x, y: y, width: width, height: height))
    }

    @Test func aWindowWithRoomBelowItHasAnEaveAlongItsBottom() {
        let eaves = EaveComputer.eaves(for: [window(1, 200, 100, 600, 400)], screen: screen)
        // The whole edge but for the rounded corners.
        #expect(eaves == [Eave(owner: .window(1), y: 500, originX: 200, width: 600, exposed: [212...788])])
    }

    @Test func thereIsNoEaveWithoutRoomForAnIcicleOrBehindTheMenuBar() {
        let options = EaveOptions(topInset: 25)
        // Its bottom edge is 26 points above the bottom of the screen, and the longest icicle needs 40.
        #expect(EaveComputer.eaves(for: [window(1, 200, 530, 600, 400)], screen: screen, options: options).isEmpty)
        // Its bottom edge is behind the menu bar.
        #expect(EaveComputer.eaves(for: [window(2, 100, -200, 300, 230)], screen: screen, options: options).isEmpty)
        // It is too narrow to hang anything from.
        #expect(EaveComputer.eaves(for: [window(3, 100, 100, 30, 200)], screen: screen, options: options).isEmpty)
        // With just enough room, there is one.
        #expect(EaveComputer.eaves(for: [window(4, 200, 516, 600, 400)], screen: screen, options: options).count == 1)
    }

    @Test func aWindowPartlyOffTheScreenHasAnEaveOnlyWhereItShows() {
        let eaves = EaveComputer.eaves(for: [window(1, -200, 100, 600, 300)], screen: screen)
        #expect(eaves == [Eave(owner: .window(1), y: 400, originX: -200, width: 600, exposed: [0...388])])
    }

    @Test func aWindowInFrontHidesTheIciclesBehindIt() {
        let back = window(1, 200, 100, 600, 400)
        // In front, and across the room just below the back window's bottom edge.
        let across = EaveComputer.eaves(for: [window(2, 300, 450, 200, 200), back], screen: screen)
        #expect(across.count == 2)
        #expect(across.last == Eave(owner: .window(1), y: 500, originX: 200, width: 600, exposed: [212...298, 502...788]))

        // In front, but wholly above that edge: nothing hangs behind it.
        let above = EaveComputer.eaves(for: [window(2, 300, 150, 200, 300), back], screen: screen)
        #expect(above.last?.exposed == [212...788])

        // Covering the whole of it: the eave is still there, with nothing showing.
        let over = EaveComputer.eaves(for: [window(2, 100, 400, 900, 300), back], screen: screen)
        #expect(over.last == Eave(owner: .window(1), y: 500, originX: 200, width: 600, exposed: []))

        // A window behind hides nothing.
        let behind = EaveComputer.eaves(for: [back, window(2, 300, 450, 200, 200)], screen: screen)
        #expect(behind.first?.exposed == [212...788])
    }

    @Test func theDockHidesWhatWouldHangDownOverIt() {
        let dock = DockGeometry(topY: 880, surface: 420...980, keepClear: 400...1000)
        let options = EaveOptions(dock: dock)
        let low = EaveComputer.eaves(for: [window(1, 300, 500, 900, 360)], screen: screen, options: options)
        #expect(low == [Eave(owner: .window(1), y: 860, originX: 300, width: 900, exposed: [312...400, 1000...1188])])
        // Higher up, the Dock is not in the way.
        let high = EaveComputer.eaves(for: [window(1, 300, 100, 900, 360)], screen: screen, options: options)
        #expect(high.first?.exposed == [312...1188])
    }

    @Test func anEaveIsTurnedIntoItsScreensOwnCoordinates() {
        let eave = Eave(owner: .window(1), y: 500, originX: 300, width: 600, exposed: [312...888])
        let second = CGRect(x: 100, y: 0, width: 1470, height: 956)
        #expect(eave.inScene(of: second) == Eave(owner: .window(1), y: 456, originX: 200, width: 600, exposed: [212...788]))
    }
}

@Suite("A row of icicles")
struct IcicleRowTests {
    private func makeRow(seed: UInt64 = 9) -> IcicleRow {
        IcicleRow(width: 600, seed: seed)
    }

    private func fullRow(seed: UInt64 = 9) -> IcicleRow {
        var row = makeRow(seed: seed)
        row.grow(10_000, rate: 100)
        return row
    }

    @Test func theRowIsLaidOutOnceFromItsSeed() {
        for seed in 1...6 as ClosedRange<UInt64> {
            let row = makeRow(seed: seed)
            #expect(row == makeRow(seed: seed))
            #expect(row.icicles.count >= 15)
            #expect(row.isBare)
            var previous: CGFloat = 0
            for icicle in row.icicles {
                // Clear of both corners, in order along the eave, and of a sensible size.
                #expect(icicle.x >= row.configuration.endInset && icicle.x <= 600 - row.configuration.endInset)
                #expect(icicle.x > previous)
                #expect(icicle.fullLength >= row.configuration.shortest && icicle.fullLength <= row.configuration.longest)
                #expect(icicle.length == 0)
                previous = icicle.x
            }
        }
        #expect(makeRow(seed: 1) != makeRow(seed: 2))
    }

    @Test func iciclesLengthenTowardsTheirFullLengthAndNoFurther() {
        var row = makeRow()
        let revision = row.revision
        row.grow(20, rate: 1)
        #expect(row.icicles.allSatisfy { $0.length > 0 && $0.length <= $0.fullLength })
        #expect(row.longestNow > 2)
        #expect(row.revision > revision)
        #expect(!row.isBare)

        // In twice the snowfall they grow twice as fast.
        var heavier = makeRow()
        heavier.grow(20, rate: 2)
        #expect(heavier.totalLength > row.totalLength)

        row.grow(10_000, rate: 100)
        #expect(row.icicles.allSatisfy { isClose($0.length, $0.fullLength) })
        let length = row.totalLength
        row.grow(100, rate: 1)
        #expect(row.totalLength == length)
    }

    @Test func anIcicleThickensAsItLengthens() {
        var icicle = Icicle(x: 100, fullLength: 30, fullWidth: 6, pace: 1, lean: 0)
        #expect(isClose(icicle.width, 6 * 0.45))
        icicle.length = 15
        #expect(isClose(icicle.width, 6 * (0.45 + 0.55 * 0.5)))
        icicle.length = 30
        #expect(isClose(icicle.width, 6))
    }

    @Test func meltingShortensEveryOneAndSaysHowMuchWent() {
        var row = fullRow()
        let lengths = row.icicles.map(\.length)
        let gone = row.melt(by: 3)
        #expect(isClose(gone, lengths.reduce(0) { $0 + min($1, 3) }))
        #expect(isClose(row.totalLength, lengths.reduce(0, +) - gone))

        row.melt(by: 100)
        #expect(row.totalLength == 0)
        #expect(row.isBare)
        let nothing = row.melt(by: 5)
        #expect(nothing == 0)
    }

    @Test func snappedOffTheyLeaveStubs() {
        var row = fullRow()
        let lengths = row.icicles.map(\.length)
        let revision = row.revision
        let pieces = row.snap()

        // Every one long enough to break did, a point and a half from its root.
        #expect(pieces.count == lengths.filter { $0 > 3.5 }.count)
        #expect(isClose(pieces.reduce(0) { $0 + $1.length }, lengths.filter { $0 > 3.5 }.reduce(0) { $0 + $1 - 1.5 }))
        #expect(row.icicles.allSatisfy { $0.length <= 3.5 })
        #expect(row.revision > revision)

        let again = row.snap()
        #expect(again.isEmpty)
    }

    @Test func aGentleJerkBreaksNoneAHarderOneTheWeakestAndAViolentOneAll() {
        var row = fullRow()
        let breakable = row.icicles.filter { $0.length > 3.5 }.count
        let pull = row.configuration.snapPull

        let gentle = row.snap(over: row.configuration.gentlestBreak * 0.99)
        #expect(gentle.isEmpty)

        // Each one stands what its length and its hold let it: exactly those too weak for this jerk go.
        let weak = row.icicles.filter { $0.length > 3.5 && row.strength(of: $0) <= pull * 0.8 }
        let sound = row.icicles.filter { $0.length > 3.5 && row.strength(of: $0) > pull * 0.8 }
        let hard = row.snap(over: pull * 0.8)
        #expect(hard.count == weak.count)
        #expect(!hard.isEmpty)
        #expect(hard.count < breakable)
        // It is the long ones that go first.
        let brokenLength = weak.reduce(0) { $0 + $1.length } / CGFloat(max(weak.count, 1))
        let keptLength = sound.reduce(0) { $0 + $1.length } / CGFloat(max(sound.count, 1))
        #expect(brokenLength > keptLength)

        let violent = row.snap(over: pull * 3)
        #expect(hard.count + violent.count == breakable)
    }

    @Test func aLongIcicleBreaksMoreEasilyThanAShortOne() {
        let row = makeRow()
        var long = Icicle(x: 100, fullLength: 34, fullWidth: 6, pace: 1, lean: 0)
        long.length = 34
        var short = long
        short.length = 6
        #expect(row.strength(of: long) < row.strength(of: short))
        #expect(isClose(row.strength(of: long), row.configuration.snapPull * 0.6))
        // The weakest there can be, full grown and poorly frozen on, stands the gentlest jerk that breaks anything.
        long.hold = 0.75
        #expect(isClose(row.strength(of: long), row.configuration.gentlestBreak))
    }

    @Test func jerksThatNearlyBreakAnIcicleWeakenItUntilItGoes() {
        var once = fullRow()
        var often = fullRow()
        let pull = once.configuration.snapPull * 0.55

        let atOnce = once.snap(over: pull, lasting: 0.03).count
        var inAll = 0
        for _ in 0..<60 { inAll += often.snap(over: pull, lasting: 0.03).count }
        #expect(inAll > atOnce)
        // Those the jerk came nowhere near breaking are as sound as ever.
        #expect(often.icicles.filter { $0.length > 3.5 }.allSatisfy { $0.wear == 0 })
        #expect(!often.icicles.filter { $0.length > 3.5 }.isEmpty)
    }

    @Test func aWeakenedIcicleFreezesFirmAgainAsItGrows() {
        var row = fullRow()
        let pull = row.configuration.snapPull * 0.55
        for _ in 0..<3 { _ = row.snap(over: pull, lasting: 0.03) }
        #expect(row.icicles.contains { $0.wear > 0 })

        row.grow(10, rate: 1)
        #expect(row.icicles.allSatisfy { $0.wear == 0 })

        // And a jerk too gentle to break anything weakens nothing, however long it goes on.
        let pieces = row.snap(over: row.configuration.gentlestBreak * 0.99, lasting: 10)
        #expect(pieces.isEmpty)
        #expect(row.icicles.allSatisfy { $0.wear == 0 })
    }

    @Test func underAnEaveThatChangedLengthEachStaysWhereItWas() {
        var row = fullRow()
        let before = row.icicles
        // The left end of the eave moved 60 points to the right, and it is now 500 long.
        row.refit(toWidth: 500, shiftedBy: -60)
        let inset = row.configuration.endInset
        let expected = before.filter { $0.x - 60 >= inset && $0.x - 60 <= 500 - inset }
        #expect(row.icicles.count == expected.count)
        #expect(row.icicles.count < before.count)
        for (now, was) in zip(row.icicles, expected) {
            #expect(isClose(now.x, was.x - 60))
            #expect(now.length == was.length)
        }
    }
}

@Suite("Icicles under windows")
struct IceFieldTests {
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 1470, exposed: [0...1470])
    private let ledge = Surface(
        owner: .window(1), y: 600, originX: 400, width: 600, exposed: [410...990], ledge: 410...990
    )

    /// A window with full-grown icicles all along its underside.
    private func fullGrown(seed: UInt64) -> HangingIce {
        var ice = HangingIce(seed: seed)
        ice.setSurfaces([ledge, ground], velocities: [:])
        ice.field.layDown(share: 1)
        return ice
    }

    /// How many are long enough to break.
    private func breakable(_ ice: HangingIce) -> Int {
        ice.field.rows[.window(1)]?.row.icicles.filter { $0.length > 3.5 }.count ?? 0
    }

    @Test func iciclesGrowOnlyUnderTheWindowsTheyAreToldTo() throws {
        let eaves = [
            Eave(owner: .window(1), y: 300, originX: 400, width: 600, exposed: [412...988]),
            Eave(owner: .window(2), y: 500, originX: 100, width: 250, exposed: [112...338]),
        ]
        var field = IceField(seed: 4)
        field.setEaves(eaves)
        #expect(field.isBare)
        for _ in 0..<(60 * 20) { field.step(deltaTime: 1.0 / 20.0, growth: { $0 == .window(1) ? 1 : 0 }) }

        #expect(field.rows[.window(2)] == nil)
        let row = try #require(field.rows[.window(1)]?.row)
        #expect(!row.isBare)
        // A minute of ordinary snowfall starts them, and is nowhere near enough to grow them right out.
        #expect(row.longestNow > 4)
        #expect(row.longestNow < row.configuration.longest * 0.6)

        // In heavier snow they grow faster.
        var heavier = IceField(seed: 4)
        heavier.setEaves(eaves)
        for _ in 0..<(60 * 20) { heavier.step(deltaTime: 1.0 / 20.0, growth: { $0 == .window(1) ? 2 : 0 }) }
        #expect(heavier.totalLength > field.totalLength * 1.3)
    }

    @Test func anEverydayDragLeavesEveryIcicleHanging() {
        let drags: [WindowDrag] = [
            .move(by: CGVector(dx: 300, dy: 0), in: 1.2),
            .move(by: CGVector(dx: 400, dy: 0), in: 0.6),
            .move(by: CGVector(dx: -390, dy: 0), in: 0.9),
            .move(by: CGVector(dx: 0, dy: -300), in: 0.5),
            .move(by: CGVector(dx: 0, dy: 300), in: 0.5),
            .move(by: CGVector(dx: 300, dy: -200), in: 0.6),
            .shake(by: CGVector(dx: 40, dy: 0), timesPerSecond: 2, for: 2),
        ]
        for seed in 1...6 as ClosedRange<UInt64> {
            for var drag in drags {
                var ice = fullGrown(seed: seed)
                let before = ice.field.totalLength
                drag.seed = seed
                let moved = drag.run(on: &ice, ledge: ledge, others: [ground])

                #expect(ice.shards.isEmpty)
                #expect(ice.field.totalLength == before)
                // They went with their window, and have come to rest with it.
                #expect(ice.field.rows[.window(1)]?.eave.originX == moved.originX)
                #expect(ice.field.rows[.window(1)]?.eave.y == moved.y - 300)
                #expect(ice.field.rows[.window(1)]?.isInMotion == false)
            }
        }
    }

    @Test func aBriskDragBreaksOnlyAFewAndThoseTheLongest() {
        var hanging = 0
        var broken = 0
        var brokenLength: CGFloat = 0
        var keptLength: CGFloat = 0
        for seed in 1...8 as ClosedRange<UInt64> {
            var ice = fullGrown(seed: seed)
            let count = breakable(ice)
            var drag = WindowDrag.move(by: CGVector(dx: 450, dy: 0), in: 0.33)
            drag.seed = seed
            drag.run(on: &ice, ledge: ledge, others: [ground])

            // Never all at once: most of them are still hanging.
            #expect(ice.shards.count * 2 < count)
            #expect(breakable(ice) == count - ice.shards.count)
            hanging += count
            broken += ice.shards.count
            brokenLength += ice.shards.reduce(0) { $0 + $1.length + 1.5 }
            keptLength += ice.field.rows[.window(1)]?.row.icicles.filter { $0.length > 3.5 }.reduce(0) { $0 + $1.length } ?? 0
        }
        #expect(broken > 0)
        #expect(broken * 10 < hanging * 3)
        #expect(brokenLength / CGFloat(broken) > keptLength / CGFloat(hanging - broken))
    }

    @Test func aHardShakeBringsMostOfThemDownAndALongerOneNearlyAll() {
        for seed in 1...8 as ClosedRange<UInt64> {
            var briefly = fullGrown(seed: seed)
            let count = Double(breakable(briefly))
            var one = WindowDrag.shake(by: CGVector(dx: 80, dy: 0), timesPerSecond: 4, for: 1)
            one.seed = seed
            one.run(on: &briefly, ledge: ledge, others: [ground])

            var longer = fullGrown(seed: seed)
            var four = WindowDrag.shake(by: CGVector(dx: 80, dy: 0), timesPerSecond: 4, for: 4)
            four.seed = seed
            four.run(on: &longer, ledge: ledge, others: [ground])

            #expect(Double(briefly.shards.count) > count * 0.4)
            #expect(longer.shards.count >= briefly.shards.count)
            #expect(Double(longer.shards.count) > count * 0.9)
        }
    }

    @Test func aWindowShakenUpAndDownLosesThemToo() {
        var hanging = 0
        var broken = 0
        for seed in 1...8 as ClosedRange<UInt64> {
            var ice = fullGrown(seed: seed)
            hanging += breakable(ice)
            var shake = WindowDrag.shake(by: CGVector(dx: 0, dy: 60), timesPerSecond: 4, for: 2)
            shake.seed = seed
            shake.run(on: &ice, ledge: ledge, others: [ground])
            broken += ice.shards.count
        }
        #expect(broken * 4 > hanging)
    }

    @Test func whatBreaksOffFallsOntoWhateverIsBelow() {
        var ice = fullGrown(seed: 2)
        let count = breakable(ice)
        var shake = WindowDrag.shake(by: CGVector(dx: 80, dy: 0), timesPerSecond: 4, for: 4)
        shake.seed = 2
        shake.run(on: &ice, ledge: ledge, others: [ground])

        #expect(!ice.shards.isEmpty)
        // What is left of each is a stub.
        #expect(breakable(ice) == count - ice.shards.count)
        for shard in ice.shards {
            // It hung from the eave, and took some time to come down.
            #expect(shard.root.y == 300)
            #expect(shard.length > 2)
            #expect(shard.width > 0)
            #expect(shard.duration > 0.3)
            if shard.lands {
                #expect(shard.landing.y == 0)
                #expect((0...1470).contains(shard.landing.x))
            } else {
                // Thrown clear of the screen.
                #expect(shard.landing.y == -40)
            }
        }
        #expect(ice.shards.contains { $0.lands })
        // A window thrown about never flings them faster sideways than they could plausibly go.
        #expect(ice.shards.allSatisfy { abs($0.velocity.dx) <= 600 * 1.1 + 25 })
    }

    @Test func inAThawTheyDripAndShortenUntilTheyAreGone() throws {
        var field = IceField(seed: 5)
        field.setEaves([Eave(owner: .window(1), y: 300, originX: 400, width: 600, exposed: [412...988])])
        field.layDown(share: 1)
        let longest = try #require(field.rows[.window(1)]?.row.longestNow)

        var drips: [IceField.Drip] = []
        for _ in 0..<(5 * 20) {
            // Nothing grows while it is thawing, whatever the snow on top is doing.
            field.step(deltaTime: 1.0 / 20.0, growth: { _ in 1 }, melt: 2, surfaces: [ground])
            drips += field.drainDrips()
        }
        // Five seconds at two points a second.
        #expect(isClose(field.rows[.window(1)]?.row.longestNow ?? 0, longest - 10, within: 0.01))
        #expect(drips.count >= 4)
        // A drip leaves the tip of an icicle and falls straight down.
        #expect(drips.allSatisfy { $0.start.y < 300 && $0.end.y == 0 && $0.lands && $0.start.x == $0.end.x && $0.duration > 0 })

        for _ in 0..<(20 * 20) { field.step(deltaTime: 1.0 / 20.0, growth: { _ in 0 }, melt: 2, surfaces: [ground]) }
        #expect(field.rows.isEmpty)
        #expect(field.isBare)
    }

    @Test func aWindowThatClosesTakesItsIciclesWithIt() {
        var ice = fullGrown(seed: 1)
        #expect(!ice.field.isBare)
        ice.setSurfaces([ground], velocities: [:])
        #expect(ice.field.rows.isEmpty)
        #expect(ice.field.totalLength == 0)
    }

    @Test func underAWindowThatChangesSizeTheyStayWhereTheyHangOnTheScreen() throws {
        var field = IceField(seed: 6)
        field.setEaves([Eave(owner: .window(1), y: 300, originX: 400, width: 600, exposed: [412...988])])
        field.layDown(share: 1)
        let before = try #require(field.rows[.window(1)])
        let places = before.row.icicles.map { 400 + $0.x }

        // The window's left edge is dragged 100 points to the right.
        field.setEaves(
            [Eave(owner: .window(1), y: 300, originX: 500, width: 500, exposed: [512...988])],
            velocities: [.window(1): CGVector(dx: 300, dy: 0)]
        )
        let after = try #require(field.rows[.window(1)])
        let kept = after.row.icicles.map { 500 + $0.x }

        // Each one still there is where it was, and those the window no longer reaches over have gone.
        #expect(kept.count == places.filter { $0 >= 514 }.count)
        #expect(kept.count < places.count)
        #expect(kept.allSatisfy { place in places.contains { isClose($0, place) } })
        #expect(after.disturbance > before.disturbance)

        // Changing size is not a jerk, and breaks nothing.
        #expect(!after.isInMotion)
        for _ in 0..<20 { field.step(deltaTime: 1.0 / 20.0, growth: { _ in 0 }) }
        let shards = field.drainShards()
        #expect(shards.isEmpty)
    }
}

@Suite("Frost in the corners")
struct FrostTests {
    private let extent = CGSize(width: 300, height: 220)

    @Test func thePatternIsWorkedOutOnceFromItsSeed() {
        #expect(FrostPattern(extent: extent, seed: 3) == FrostPattern(extent: extent, seed: 3))
        #expect(FrostPattern(extent: extent, seed: 3) != FrostPattern(extent: extent, seed: 4))
    }

    @Test func itFansOutFromTheCornerAndStaysWithinItsReach() {
        for seed in 1...6 as ClosedRange<UInt64> {
            let pattern = FrostPattern(extent: extent, seed: seed)
            // A handful of stems, feathered with branches, and the longer branches with twigs.
            #expect((3...7).contains(pattern.strokes.filter { $0.order == 0 }.count))
            #expect(pattern.strokes.filter { $0.order == 1 }.count > 20)
            #expect(pattern.strokes.contains { $0.order == 2 })
            #expect(pattern.strokes.allSatisfy { (0...2).contains($0.order) && $0.points.count > 1 && $0.length > 0 })

            // Every stem starts in the corner itself.
            #expect(pattern.strokes.filter { $0.order == 0 }.allSatisfy { $0.points[0] == .zero && $0.reach == 0 })

            // Nothing strays outside a quarter of an oval as wide and as tall as its reach.
            for stroke in pattern.strokes {
                for point in stroke.points {
                    let across = point.x / extent.width
                    let up = point.y / extent.height
                    #expect(point.x >= 0 && point.y >= 0 && across * across + up * up <= 1.0001)
                }
            }
        }
    }

    @Test func itsStrokesAreInTheOrderFrostGrows() {
        let pattern = FrostPattern(extent: extent, seed: 5)
        var previous: CGFloat = 0
        for stroke in pattern.strokes {
            #expect(stroke.reach >= previous)
            // A branch or a twig is counted from where it leaves what it grows from.
            if stroke.order > 0 {
                #expect(isClose(stroke.reach, hypot(stroke.points[0].x, stroke.points[0].y)))
            }
            previous = stroke.reach
        }
        #expect(pattern.furthestReach == previous)
        #expect(pattern.furthestReach > 100)
    }

    @Test func cutIntoBandsItLosesNothingAndEachBandLiesFurtherOut() {
        let pattern = FrostPattern(extent: extent, seed: 5)
        let bands = pattern.bands(6)
        #expect(bands.count == 6)
        #expect(bands.allSatisfy { !$0.isEmpty })

        func band(of reach: CGFloat) -> Int {
            min(max(Int(reach / pattern.furthestReach * 6), 0), 5)
        }
        for (index, strokes) in bands.enumerated() {
            #expect(strokes.allSatisfy { band(of: $0.reach) == index })
        }

        // Branches and twigs go whole into the band they start in.
        let feathers = pattern.strokes.filter { $0.order > 0 }
        #expect(bands.joined().filter { $0.order > 0 }.count == feathers.count)
        // Stems are cut where they cross from one band into the next, and none of their length is lost.
        let stems = pattern.strokes.filter { $0.order == 0 }
        let pieces = bands.joined().filter { $0.order == 0 }
        #expect(pieces.count > stems.count)
        #expect(isClose(pieces.reduce(0) { $0 + $1.length }, stems.reduce(0) { $0 + $1.length }, within: 0.01))

        // Asked for no bands, it gives the whole pattern as one.
        #expect(pattern.bands(0).count == 1)
    }

    @Test func onlyAHeavyFallFrostsTheGlass() {
        #expect(Frost.cover(forIntensity: 0.4) == 0)
        #expect(Frost.cover(forIntensity: 1) == 0)
        #expect(Frost.cover(forIntensity: 1.15) == 0)
        #expect(isClose(Frost.cover(forIntensity: 1.45), 0.5))
        #expect(isClose(Frost.cover(forIntensity: 1.75), 1))
        #expect(Frost.cover(forIntensity: 2.5) == 1)
        var previous: CGFloat = 0
        for step in 0...30 {
            let cover = Frost.cover(forIntensity: Double(step) * 0.1)
            #expect(cover >= previous)
            previous = cover
        }
    }

    @Test func frostFormsSlowlyAndGoesFaster() {
        // Eighty seconds to frost right over, forty to clear in the cold, and twelve in a thaw.
        #expect(isClose(Frost.advance(0, towards: 1, by: 8), 0.1))
        #expect(isClose(Frost.advance(1, towards: 0, by: 8), 0.8))
        #expect(isClose(Frost.advance(1, towards: 0, by: 6, thawing: true), 0.5))
        // It stops where it was going.
        #expect(Frost.advance(0.95, towards: 1, by: 80) == 1)
        #expect(Frost.advance(0.1, towards: 0, by: 100) == 0)
        #expect(Frost.advance(0.3, towards: 0.5, by: 1000) == 0.5)
        #expect(Frost.advance(0.3, towards: 0.3, by: 5) == 0.3)
        #expect(Frost.advance(0.3, towards: 1, by: 0) == 0.3)
    }
}
