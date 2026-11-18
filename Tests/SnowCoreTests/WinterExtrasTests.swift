import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

@Suite("DockEstimator")
struct DockEstimatorTests {
    private let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)

    private func dock(tiles: Int = 21, tileSize: CGFloat = 46, thickness: CGFloat = 66) -> DockDescription {
        DockDescription(edge: .bottom, isAutoHidden: false, tileSize: tileSize, tileCount: tiles, separatorCount: 2, thickness: thickness)
    }

    @Test func countsEveryKindOfTile() {
        // Finder + 15 kept + 3 recent + 1 folder + Trash.
        let result = DockEstimator.tiles(keptApps: 15, keptFolders: 1, runningAppsNotKept: 1, recentApps: 3, showsRecents: true)
        #expect(result.tiles == 21)
        #expect(result.separators == 2)
    }

    @Test func manyOpenAppsMakeTheMiddleSectionGrow() {
        let result = DockEstimator.tiles(keptApps: 10, keptFolders: 1, runningAppsNotKept: 5, recentApps: 3, showsRecents: true)
        #expect(result.tiles == 1 + 10 + 5 + 1 + 1)
    }

    @Test func withRecentsSwitchedOffOnlyOpenAppsAreAdded() {
        let none = DockEstimator.tiles(keptApps: 10, keptFolders: 0, runningAppsNotKept: 0, recentApps: 3, showsRecents: false)
        #expect(none.tiles == 12)
        #expect(none.separators == 1)
        let two = DockEstimator.tiles(keptApps: 10, keptFolders: 0, runningAppsNotKept: 2, recentApps: 3, showsRecents: false)
        #expect(two.tiles == 14)
    }

    @Test func theDockIsCentredWithItsTopEdgeAboveTheScreenBottom() throws {
        let geometry = try #require(DockEstimator.geometry(for: dock(), screen: screen))
        #expect(abs((geometry.surface.lowerBound + geometry.surface.upperBound) / 2 - 735) < 0.001)
        #expect(abs((geometry.keepClear.lowerBound + geometry.keepClear.upperBound) / 2 - 735) < 0.001)
        #expect(geometry.topY == CGFloat(892))
    }

    @Test func theSurfaceIsNarrowerThanAnyRealDockAndTheClearStretchIsWider() throws {
        let geometry = try #require(DockEstimator.geometry(for: dock(), screen: screen))
        let surface = geometry.surface.upperBound - geometry.surface.lowerBound
        let clear = geometry.keepClear.upperBound - geometry.keepClear.lowerBound
        // A real Dock with 21 tiles of 46 points is somewhere around 1050 to 1150 points wide.
        #expect(surface > 800 && surface < 1040)
        #expect(clear > 1160 && clear <= 1470)
        #expect(geometry.keepClear.lowerBound < geometry.surface.lowerBound)
        #expect(geometry.keepClear.upperBound > geometry.surface.upperBound)
    }

    @Test func aFullDockNeverReachesPastTheScreen() throws {
        let geometry = try #require(DockEstimator.geometry(for: dock(tiles: 60), screen: screen))
        #expect(geometry.surface.lowerBound >= 0 && geometry.surface.upperBound <= 1470)
        #expect(geometry.keepClear.lowerBound >= 0 && geometry.keepClear.upperBound <= 1470)
    }

    @Test func aBiggerDockGivesAWiderSurface() throws {
        let small = try #require(DockEstimator.geometry(for: dock(tiles: 10), screen: screen))
        let large = try #require(DockEstimator.geometry(for: dock(tiles: 20), screen: screen))
        #expect(large.surface.upperBound - large.surface.lowerBound > small.surface.upperBound - small.surface.lowerBound)
    }

    @Test func aHiddenOrSideDockGivesNothing() {
        var hidden = dock()
        hidden.isAutoHidden = true
        #expect(DockEstimator.geometry(for: hidden, screen: screen) == nil)

        var side = dock()
        side.edge = .left
        #expect(DockEstimator.geometry(for: side, screen: screen) == nil)

        // No strip taken out of the screen: the Dock is not on this display.
        #expect(DockEstimator.geometry(for: dock(thickness: 0), screen: screen) == nil)
    }
}

@Suite("Dock surfaces")
struct DockSurfaceTests {
    private let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
    private let dock = DockGeometry(topY: 892, surface: 260...1210, keepClear: 120...1350)

    @Test func theDockBecomesASurfaceAndTheGroundKeepsClearOfIt() {
        let surfaces = SurfaceComputer.surfaces(for: [], screen: screen, options: SurfaceOptions(dock: dock))

        #expect(surfaces.map(\.owner) == [.dock, .ground])
        #expect(surfaces[0] == Surface(owner: .dock, y: 892, originX: 260, width: 950, exposed: [260...1210]))
        // Ground snow only to either side, well clear of the Dock's ends.
        #expect(surfaces[1].exposed == [0...120, 1350...1470])
    }

    @Test func aWindowBehindTheDockDoesNotHideItsTopEdge() {
        let behind = window(1, x: 0, y: 30, w: 1470, h: 926)
        let surfaces = SurfaceComputer.surfaces(for: [behind], screen: screen, options: SurfaceOptions(topInset: 30, dock: dock))
        #expect(surfaces.first { $0.owner == .dock }?.exposed == [260...1210])
    }

    @Test func withNoDockTheGroundRunsTheWholeWidth() {
        let surfaces = SurfaceComputer.surfaces(for: [], screen: screen)
        #expect(surfaces.map(\.owner) == [.ground])
        #expect(surfaces[0].exposed == [0...1470])
    }

    @Test func theDockSurfaceConvertsToSceneCoordinates() {
        let surfaces = SurfaceComputer.surfaces(for: [], screen: screen, options: SurfaceOptions(dock: dock))
        let scene = surfaces[0].inScene(of: screen)
        // 892 down from the top is 64 up from the bottom.
        #expect(scene.y == 64)
        #expect(scene.exposed == [260...1210])
    }
}

@Suite("Snow extras")
struct SnowExtrasTests {
    private let size = CGSize(width: 800, height: 600)
    private let dockSurface = Surface(owner: .dock, y: 64, originX: 150, width: 500, exposed: [150...650])
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 800, exposed: [0...90, 710...800])

    private func makeSimulation(seed: UInt64 = 21) -> SnowSimulation {
        SnowSimulation(size: size, seed: seed)
    }

    private func run(_ simulation: inout SnowSimulation, seconds: Double) {
        for _ in 0..<Int(seconds * 30) { simulation.step(deltaTime: 1.0 / 30.0) }
    }

    /// Snow that has been falling long enough to lie deep on the Dock.
    private func simulationWithSnowOnTheDock() -> SnowSimulation {
        var simulation = makeSimulation()
        simulation.configuration.flakeArea *= 6
        simulation.setSurfaces([dockSurface, ground])
        run(&simulation, seconds: 60)
        return simulation
    }

    // MARK: The Dock

    @Test func everythingThatReachesTheDockSettlesOnIt() throws {
        var simulation = makeSimulation()
        // Even with nothing landing on window tops, the Dock still catches snow.
        simulation.configuration.windowLandingChance = 0
        simulation.setSurfaces([dockSurface, ground])
        run(&simulation, seconds: 40)

        let pile = try #require(simulation.piles[.dock]).pile
        #expect(pile.totalArea > 50)
        #expect(pile.heights.max()! <= simulation.configuration.dockPile.maxHeight)
    }

    @Test func noGroundSnowBuildsUpUnderTheDock() throws {
        let simulation = simulationWithSnowOnTheDock()
        let groundPile = try #require(simulation.piles[.ground]).pile
        // Columns between x = 90 and x = 710 are kept clear.
        #expect(groundPile.area(in: [23..<177]) == 0)
        #expect(groundPile.totalArea > 0)
    }

    @Test func fullnessGoesFromBareToDeep() {
        var simulation = makeSimulation()
        simulation.setSurfaces([dockSurface, ground])
        #expect(simulation.fullness(of: .dock) == 0)

        let deep = simulationWithSnowOnTheDock()
        #expect(deep.fullness(of: .dock) > 0.4)
        #expect(deep.fullness(of: .dock) <= 1)
    }

    // MARK: The snowplough

    @Test func theSnowploughClearsTheDockFromEndToEnd() throws {
        var simulation = simulationWithSnowOnTheDock()
        let before = try #require(simulation.piles[.dock]).pile.totalArea
        #expect(before > 500)
        // Stop the snow so what is left afterwards is only what the plough missed.
        simulation.configuration.flakeDensity = 0
        run(&simulation, seconds: 25)

        let sent = simulation.sendPlough()
        #expect(sent)
        let plough = try #require(simulation.plough)
        #expect(plough.owner == .dock)
        #expect(abs(plough.toX - plough.fromX) > 500)

        run(&simulation, seconds: Double(plough.duration) + 1)

        #expect(simulation.plough == nil)
        #expect(try #require(simulation.piles[.dock]).pile.totalArea < before * 0.02)
    }

    @Test func theSnowploughClearsOnlyWhatItHasPassed() throws {
        var simulation = simulationWithSnowOnTheDock()
        simulation.configuration.flakeDensity = 0
        run(&simulation, seconds: 25)
        let sent = simulation.sendPlough()
        #expect(sent)
        let plough = try #require(simulation.plough)

        // Halfway along.
        run(&simulation, seconds: Double(plough.duration) / 2)
        let blade = try #require(simulation.plough).x(at: simulation.time)
        let pile = try #require(simulation.piles[.dock]).pile
        let column = Int((blade - 150) / 4)
        let (behind, ahead): (Range<Int>, Range<Int>) = plough.toX > plough.fromX
            ? (0..<max(column - 2, 0), min(column + 6, 125)..<125)
            : (min(column + 2, 125)..<125, 0..<max(column - 6, 0))
        #expect(pile.area(in: [behind]) < 1)
        #expect(pile.area(in: [ahead]) > 100)
    }

    @Test func takingAStretchOutOfColumnRanges() {
        #expect(SnowSimulation.removing(nil, from: [0..<10]) == [0..<10])
        #expect(SnowSimulation.removing(3..<6, from: [0..<10]) == [0..<3, 6..<10])
        #expect(SnowSimulation.removing(0..<4, from: [0..<10, 20..<30]) == [4..<10, 20..<30])
        #expect(SnowSimulation.removing(5..<25, from: [0..<10, 20..<30]) == [0..<5, 25..<30])
        #expect(SnowSimulation.removing(0..<40, from: [0..<10, 20..<30]).isEmpty)
        #expect(SnowSimulation.removing(12..<15, from: [0..<10, 20..<30]) == [0..<10, 20..<30])
    }

    @Test func theSnowItPushesOffFallsClearOfTheDock() throws {
        var simulation = simulationWithSnowOnTheDock()
        let sent = simulation.sendPlough()
        #expect(sent)
        run(&simulation, seconds: 1)
        let thrown = simulation.particles.filter { $0.isAlive && $0.kind == .clump && $0.ignoredOwner == .dock }
        #expect(!thrown.isEmpty)
        // Thrown upward, to fall away in front of the Dock.
        #expect(thrown.contains { $0.velocity.dy > 100 })
    }

    @Test func onlyOneSnowploughIsOutAtATime() {
        var simulation = simulationWithSnowOnTheDock()
        let sent = simulation.sendPlough()
        #expect(sent)
        let sentAgain = simulation.sendPlough()
        #expect(!sentAgain)
    }

    @Test func thereIsNoSnowploughWithoutADock() {
        var simulation = makeSimulation()
        simulation.setSurfaces([Surface(owner: .ground, y: 0, originX: 0, width: 800, exposed: [0...800])])
        let sentAgain = simulation.sendPlough()
        #expect(!sentAgain)
        #expect(simulation.plough == nil)
    }

    @Test func theSnowploughGoesHomeIfTheDockDisappears() {
        var simulation = simulationWithSnowOnTheDock()
        let sent = simulation.sendPlough()
        #expect(sent)
        simulation.setSurfaces([ground])
        run(&simulation, seconds: 0.2)
        #expect(simulation.plough == nil)
    }

    // MARK: Snowballs

    @Test func aSnowballFliesAnArcToWhereItWasAimed() throws {
        var simulation = makeSimulation()
        simulation.setSurfaces([ground])
        let target = CGPoint(x: 400, y: 350)

        simulation.throwSnowball(to: target)

        let found = simulation.particles.firstIndex { $0.isAlive && $0.kind == .snowball }
        let slot = try #require(found)
        let ball = simulation.particles[slot]
        #expect(ball.position.y < 0) // Thrown from below the screen.

        // Its path ends exactly on the target, after rising above it on the way.
        let path = simulation.futurePath(ofSlot: slot, interval: 1.0 / 60.0)
        let end = try #require(path.last)
        #expect(abs(end.x - target.x) < 0.001)
        #expect(abs(end.y - target.y) < 0.001)
        #expect(path.count >= 30 && path.count <= 40)
        // It peaks above the target and comes down onto it.
        #expect(path.map(\.y).max()! > target.y + 20)
        #expect(path[path.count - 2].y > end.y)
    }

    @Test func aSnowballBurstsIntoLooseSnowWhereItLands() throws {
        var simulation = makeSimulation()
        simulation.configuration.flakeDensity = 0
        simulation.setSurfaces([Surface(owner: .ground, y: 0, originX: 0, width: 800, exposed: [0...800])])
        let target = CGPoint(x: 400, y: 350)
        simulation.throwSnowball(to: target)

        run(&simulation, seconds: 0.4)
        #expect(simulation.particles.contains { $0.isAlive && $0.kind == .snowball })
        let early = simulation.drainImpacts()
        #expect(early.isEmpty)

        run(&simulation, seconds: 0.3)
        #expect(!simulation.particles.contains { $0.isAlive && $0.kind == .snowball })
        let pieces = simulation.particles.filter { $0.isAlive && $0.kind == .clump }
        #expect(pieces.count == 12)
        #expect(pieces.allSatisfy { hypot($0.origin.x - 400, $0.origin.y - 350) < 8 })

        // The renderer is told where, once.
        let impacts = simulation.drainImpacts()
        #expect(impacts.count == 1)
        #expect(abs(impacts[0].x - 400) < 0.001 && abs(impacts[0].y - 350) < 0.001)
        let late = simulation.drainImpacts()
        #expect(late.isEmpty)

        // The loose snow falls and ends up on the ground.
        run(&simulation, seconds: 4)
        #expect(simulation.liveCount == 0)
        #expect((simulation.piles[.ground]?.pile.totalArea ?? 0) > 20)
    }

    @Test func aSnowballFliesOverWindowsWithoutLandingOnThem() {
        var simulation = makeSimulation()
        simulation.configuration.flakeDensity = 0
        let ledge = Surface(owner: .window(1), y: 200, originX: 100, width: 600, exposed: [110...690])
        simulation.setSurfaces([ledge])
        simulation.throwSnowball(to: CGPoint(x: 400, y: 450))

        run(&simulation, seconds: 0.45)
        // Still in flight although it has crossed the window's top edge on the way up and over.
        #expect(simulation.particles.contains { $0.isAlive && $0.kind == .snowball })
        #expect((simulation.piles[.window(1)]?.pile.totalArea ?? 0) == 0)
    }

    @Test func resetSendsTheSnowploughHomeAndForgetsImpacts() {
        var simulation = simulationWithSnowOnTheDock()
        let sent = simulation.sendPlough()
        #expect(sent)
        simulation.throwSnowball(to: CGPoint(x: 300, y: 300))
        run(&simulation, seconds: 0.6)

        simulation.reset()

        #expect(simulation.plough == nil)
        let leftover = simulation.drainImpacts()
        #expect(leftover.isEmpty)
        #expect(simulation.liveCount == 0)
    }
}

@Suite("PlacedCharacter")
struct PlacedCharacterTests {
    private let main = CGRect(x: 0, y: 0, width: 1470, height: 956)
    private let side = CGRect(x: 1470, y: 0, width: 1920, height: 1080)
    private let size = CGSize(width: 84, height: 110)

    @Test func aCharacterOnAScreenStaysWhereItIs() {
        let origin = CGPoint(x: 600, y: 70)
        #expect(PlacedCharacter.visibleOrigin(for: origin, size: size, screens: [main, side]) == origin)
        let onSide = CGPoint(x: 2500, y: 400)
        #expect(PlacedCharacter.visibleOrigin(for: onSide, size: size, screens: [main, side]) == onSide)
    }

    @Test func aCharacterWhoseScreenWasUnpluggedComesBackIntoView() {
        let onSide = CGPoint(x: 2500, y: 400)
        let moved = PlacedCharacter.visibleOrigin(for: onSide, size: size, screens: [main])
        #expect(main.contains(CGRect(origin: moved, size: size)))
        // It comes in at the nearest edge, at the same height.
        #expect(moved == CGPoint(x: 1470 - 84, y: 400))
    }

    @Test func aCharacterDraggedMostlyOffTheEdgeIsPulledBack() {
        let moved = PlacedCharacter.visibleOrigin(for: CGPoint(x: -70, y: -100), size: size, screens: [main])
        #expect(moved == CGPoint(x: 0, y: 0))
    }

    @Test func aCharacterHalfOverTheEdgeIsAllowed() {
        let origin = CGPoint(x: -30, y: 70)
        #expect(PlacedCharacter.visibleOrigin(for: origin, size: size, screens: [main]) == origin)
    }

    @Test func withNoScreensNothingIsChanged() {
        let origin = CGPoint(x: 5000, y: 5000)
        #expect(PlacedCharacter.visibleOrigin(for: origin, size: size, screens: []) == origin)
    }

    @Test func aCharacterSurvivesBeingSavedAndLoaded() throws {
        let original = PlacedCharacter(id: "snowman-1", x: 412.5, y: 66, variant: 2)
        let data = try JSONEncoder().encode([original])
        #expect(try JSONDecoder().decode([PlacedCharacter].self, from: data) == [original])
    }
}
