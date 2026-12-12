import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

@Suite("Heat")
struct HeatTests {
    private func perch(_ owner: Surface.Owner, _ from: CGFloat, _ to: CGFloat, y: CGFloat = 0) -> AnimalPerch {
        AnimalPerch(owner: owner, x: (from + to) / 2, y: y, stretch: from...to)
    }

    @Test("It is warmest right at a fire, and not warm at all beyond its reach")
    func warmth() {
        let fire = HeatSource.campfire(at: CGPoint(x: 500, y: 60))
        #expect(abs(fire.centre.y - (60 + Heat.campfireHeight)) < 0.001)
        #expect(abs(fire.warmth(at: fire.centre) - 1) < 0.0001)
        #expect(fire.warmth(at: CGPoint(x: 500 + Heat.campfireRadius, y: fire.centre.y)) == 0)
        #expect(fire.warmth(at: CGPoint(x: 900, y: 60)) == 0)
        let near = fire.warmth(at: CGPoint(x: 530, y: fire.centre.y))
        let far = fire.warmth(at: CGPoint(x: 590, y: fire.centre.y))
        #expect(near > far)
        #expect(far > 0)
        // Half way out it is half as warm.
        #expect(abs(HeatSource.share(atDistance: 50, reach: 100) - 0.5) < 0.0001)
        // A fire burning low reaches less far and melts less.
        let low = HeatSource.campfire(at: CGPoint(x: 500, y: 60), low: true)
        #expect(low.radius < fire.radius)
        #expect(low.meltRate < fire.meltRate)
        // With several things warm it is as warm as the warmest makes it.
        let lamp = HeatSource.lamp(at: CGPoint(x: 900, y: 300))
        #expect(abs(Heat.warmth(at: CGPoint(x: 900, y: 300), from: [fire, lamp]) - 1) < 0.0001)
        #expect(Heat.warmth(at: CGPoint(x: 100, y: 800), from: [fire, lamp]) == 0)
        #expect(Heat.warmth(at: .zero, from: []) == 0)
        let moved = lamp.moved(by: CGVector(dx: 10, dy: -20))
        #expect(moved.centre == CGPoint(x: 910, y: 280))
    }

    @Test("A fire makes a snowman sag, and a lamp held to it melts it right down")
    func snowmen() {
        let fire = HeatSource.campfire(at: CGPoint(x: 500, y: 60))
        let beside = Heat.snowmanMelt(at: CGPoint(x: 520, y: 80), from: [fire])
        #expect(beside > 0.3)
        #expect(beside <= Heat.fireSag + 0.0001)
        #expect(beside < SnowmanMelt.slushFrom)
        let further = Heat.snowmanMelt(at: CGPoint(x: 590, y: 80), from: [fire])
        #expect(further > 0)
        #expect(further < beside)
        #expect(Heat.snowmanMelt(at: CGPoint(x: 800, y: 80), from: [fire]) == 0)
        let lamp = HeatSource.lamp(at: CGPoint(x: 300, y: 200))
        #expect(abs(Heat.snowmanMelt(at: CGPoint(x: 300, y: 200), from: [lamp]) - 1) < 0.0001)
        #expect(Heat.snowmanMelt(at: CGPoint(x: 310, y: 205), from: [lamp]) >= SnowmanMelt.slushFrom)
        #expect(Heat.snowmanMelt(at: CGPoint(x: 400, y: 200), from: [lamp]) == 0)
        #expect(Heat.snowmanMelt(at: CGPoint(x: 300, y: 200), from: []) == 0)
    }

    @Test("The campfire is laid on the Dock, as near the middle as there is room")
    func whereTheFireGoes() {
        let dock = perch(.dock, 260, 1210, y: 64)
        let ground = perch(.ground, 10, 230)
        let window = perch(.window(4), 300, 900, y: 500)
        let place = Heat.campfirePlace(among: [window, ground, dock], dockMiddle: 735, screenMiddle: 735)
        #expect(place?.owner == .dock)
        #expect(abs((place?.x ?? 0) - 735) < 0.001)

        // Something stands in the middle: it goes beside that, clear of it.
        let snowman: [(owner: Surface.Owner, across: ClosedRange<CGFloat>)] = [(.dock, 700...770)]
        let beside = Heat.campfirePlace(among: [dock], dockMiddle: 735, screenMiddle: 735, avoiding: snowman)
        #expect(beside?.owner == .dock)
        let x = beside?.x ?? 0
        #expect(x <= 700 - Heat.campfireRoom / 2 + 0.001 || x >= 770 + Heat.campfireRoom / 2 - 0.001)
        #expect(abs(x - 735) < 80)

        // Something on another edge is not in its way.
        let elsewhere: [(owner: Surface.Owner, across: ClosedRange<CGFloat>)] = [(.ground, 700...770)]
        let still = Heat.campfirePlace(among: [dock], dockMiddle: 735, screenMiddle: 735, avoiding: elsewhere)
        #expect(abs((still?.x ?? 0) - 735) < 0.001)
    }

    @Test("With no Dock, or no room on it, the fire is laid at the bottom of the screen")
    func noDock() {
        let ground = perch(.ground, 10, 1460)
        let noDock = Heat.campfirePlace(among: [ground], dockMiddle: nil, screenMiddle: 735)
        #expect(noDock?.owner == .ground)
        #expect(abs((noDock?.x ?? 0) - 735) < 0.001)

        // A Dock with only a sliver showing has no room for it.
        let sliver = perch(.dock, 600, 640, y: 64)
        let onTheGround = Heat.campfirePlace(among: [sliver, ground], dockMiddle: 620, screenMiddle: 735)
        #expect(onTheGround?.owner == .ground)

        // The ground only shows beside the Dock: it goes there, as near the middle as it can.
        let strip = perch(.ground, 10, 230)
        let beside = Heat.campfirePlace(among: [strip], dockMiddle: nil, screenMiddle: 735)
        #expect(beside?.owner == .ground)
        #expect(abs((beside?.x ?? 0) - (230 - Heat.campfireRoom / 2)) < 0.001)

        // Nowhere at all.
        #expect(Heat.campfirePlace(among: [], dockMiddle: nil, screenMiddle: 735) == nil)
        #expect(Heat.campfirePlace(among: [perch(.ground, 0, 40)], dockMiddle: nil, screenMiddle: 735) == nil)
    }

    @Test("Penguins that come to the fire stand on both sides of it, clear of it and of each other")
    func seats() {
        #expect(Heat.seat(0) < 0)
        #expect(Heat.seat(1) > 0)
        #expect(abs(Heat.seat(0) + Heat.seat(1)) < 0.001)
        #expect(Heat.seat(2) < Heat.seat(0))
        #expect(Heat.seat(3) > Heat.seat(1))
        let seats = (0..<6).map { Heat.seat($0) }.sorted()
        for (before, after) in zip(seats, seats.dropFirst()) {
            #expect(after - before >= 28)
        }
        let nearest = seats.map { abs($0) }.min() ?? 0
        #expect(nearest > Heat.campfireWidth / 2 + 14)
    }

    /// A pile with snow lying evenly on it, `depth` points deep.
    private func evenPile(width: CGFloat = 400, depth: CGFloat = 10) -> SnowPile {
        var pile = SnowPile(width: width, configuration: .init(columnWidth: 2, maxHeight: 28, unevenness: 0))
        for column in 0..<pile.columnCount {
            _ = pile.deposit(area: depth * 2, atLocalX: CGFloat(column) * 2 + 1, within: column..<(column + 1))
        }
        return pile
    }

    @Test("Snow lying near something warm melts, most right beside it")
    func aPileMelts() {
        var pile = evenPile()
        let before = pile.totalArea
        let gone = pile.warm(atLocalX: 200, above: 10, radius: 60, depth: 3)
        #expect(gone > 0)
        #expect(abs(before - pile.totalArea - gone) < 0.001)
        #expect(pile.height(atLocalX: 200) < 7.5)
        #expect(pile.height(atLocalX: 230) > pile.height(atLocalX: 200))
        #expect(abs(pile.height(atLocalX: 290) - 10) < 0.001)
        #expect(abs(pile.height(atLocalX: 20) - 10) < 0.001)
        // Nothing melts below nothing.
        let all = pile.warm(atLocalX: 200, above: 5, radius: 60, depth: 500)
        #expect(all > 0)
        #expect(pile.height(atLocalX: 200) == 0)
        // And something warm far above does nothing.
        var other = evenPile()
        #expect(other.warm(atLocalX: 200, above: 300, radius: 60, depth: 3) == 0)
        #expect(other.warm(atLocalX: 200, above: 10, radius: 0, depth: 3) == 0)
        #expect(other.warm(atLocalX: 200, above: 10, radius: 60, depth: 0) == 0)
    }

    @Test("A fire keeps the snow round it melted, and the meltwater drips")
    func aFireInTheSnow() {
        var configuration = SnowSimulation.Configuration()
        configuration.intensity = 0
        configuration.icicles = false
        var simulation = SnowSimulation(size: CGSize(width: 1000, height: 600), configuration: configuration, seed: 11)
        let ledge = Surface(owner: .window(1), y: 300, originX: 200, width: 600, exposed: [200...800])
        simulation.setSurfaces([ledge])
        simulation.layDown(depth: 12)
        let before = simulation.piles[.window(1)]?.pile.totalArea ?? 0
        #expect(before > 0)
        let awayBefore = simulation.piles[.window(1)]?.pile.height(atLocalX: 40) ?? 0
        simulation.heat = [HeatSource.campfire(at: CGPoint(x: 500, y: 300))]
        var drips = 0
        for _ in 0..<300 {
            simulation.step(deltaTime: 1.0 / 30)
            drips += simulation.drainMeltDrips().count
        }
        let now = simulation.piles[.window(1)]?.pile.totalArea ?? 0
        #expect(now < before - 300)
        let beside = simulation.piles[.window(1)]?.pile.height(atLocalX: 300) ?? 99
        #expect(beside < 1)
        // Out of its reach the snow lies as it did.
        let away = simulation.piles[.window(1)]?.pile.height(atLocalX: 40) ?? 0
        #expect(abs(away - awayBefore) < 1.5)
        #expect(away > 6)
        #expect(drips > 0)

        // With the fire out, nothing more melts.
        simulation.heat = []
        let after = simulation.piles[.window(1)]?.pile.totalArea ?? 0
        for _ in 0..<90 { simulation.step(deltaTime: 1.0 / 30) }
        let later = simulation.piles[.window(1)]?.pile.totalArea ?? 0
        #expect(abs(later - after) < 30)
    }

    @Test("Sand takes no notice of a fire")
    func sandDoesNotMelt() {
        var configuration = SnowSimulation.Configuration()
        configuration.traits = SnowCondition.sand.traits
        configuration.intensity = 0
        configuration.icicles = false
        var simulation = SnowSimulation(size: CGSize(width: 1000, height: 600), configuration: configuration, seed: 12)
        let ledge = Surface(owner: .window(1), y: 300, originX: 200, width: 600, exposed: [200...800])
        simulation.setSurfaces([ledge])
        simulation.layDown(depth: 6)
        let before = simulation.piles[.window(1)]?.pile.height(atLocalX: 300) ?? 0
        #expect(before > 0)
        simulation.heat = [HeatSource.campfire(at: CGPoint(x: 500, y: 300))]
        for _ in 0..<60 { simulation.step(deltaTime: 1.0 / 30) }
        let after = simulation.piles[.window(1)]?.pile.height(atLocalX: 300) ?? 0
        #expect(abs(after - before) < 0.8)
    }
}
