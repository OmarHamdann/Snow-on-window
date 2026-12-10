import CoreGraphics
import Testing
@testable import SnowCore

@Suite("SurfaceComputer")
struct SurfaceComputerTests {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    private func windowSurfaces(_ windows: [WindowInfo], screen: CGRect? = nil, topInset: CGFloat = 0) -> [Surface] {
        SurfaceComputer.surfaces(
            for: windows,
            screen: screen ?? self.screen,
            options: SurfaceOptions(topInset: topInset, includesGround: false)
        )
    }

    // MARK: Basics

    @Test func aLoneWindowGivesItsTopEdgeAndTheGround() {
        let surfaces = SurfaceComputer.surfaces(for: [window(1, x: 100, y: 200, w: 600, h: 400)], screen: screen)

        #expect(surfaces.count == 2)
        #expect(surfaces[0] == Surface(
            owner: .window(1), y: 200, originX: 100, width: 600, exposed: [110...690], ledge: 110...690
        ))
        #expect(surfaces[1] == Surface(owner: .ground, y: 900, originX: 0, width: 1440, exposed: [0...1440]))
    }

    @Test func noWindowsStillGivesTheGround() {
        let surfaces = SurfaceComputer.surfaces(for: [], screen: screen)
        #expect(surfaces.map(\.owner) == [.ground])
    }

    @Test func theGroundCanBeLeftOut() {
        #expect(windowSurfaces([]).isEmpty)
    }

    @Test func surfacesComeFrontToBack() {
        let surfaces = windowSurfaces([window(2, x: 800, y: 300), window(1, x: 100, y: 200)])
        #expect(surfaces.map(\.owner) == [.window(2), .window(1)])
    }

    // MARK: Occlusion

    @Test func aWindowInFrontSplitsTheEdgeBehindIt() {
        let front = window(1, x: 300, y: 200, w: 200, h: 300)
        let back = window(2, x: 100, y: 300, w: 800, h: 400)
        let surfaces = windowSurfaces([front, back])

        let backSurface = surfaces.first { $0.owner == .window(2) }
        #expect(backSurface?.exposed == [110...300, 500...890])
        // The pile's columns still start at the window's real left edge.
        #expect(backSurface?.originX == 100)
        #expect(backSurface?.width == 800)
    }

    @Test func aFullyCoveredEdgeIsStillThereWithNothingShowing() {
        let front = window(1, x: 0, y: 100, w: 1440, h: 700)
        let back = window(2, x: 200, y: 300, w: 400, h: 200)
        let surfaces = windowSurfaces([front, back])

        #expect(surfaces.map(\.owner) == [.window(1), .window(2)])
        // Nothing can land on it, but what already lies there has nowhere to go, and waits.
        let hidden = surfaces.first { $0.owner == .window(2) }
        #expect(hidden?.exposed == [])
        #expect(hidden?.ledge == 210...590)
    }

    @Test func theLedgeIsTheWholeEdgeLessItsCornersWhateverCoversIt() {
        let front = window(1, x: 300, y: 200, w: 200, h: 300)
        let back = window(2, x: 100, y: 300, w: 800, h: 400)
        let surfaces = windowSurfaces([front, back])

        #expect(surfaces.first { $0.owner == .window(2) }?.ledge == 110...890)
        #expect(surfaces.first { $0.owner == .window(1) }?.ledge == 310...490)
    }

    @Test func aWindowBehindNeverHidesTheOneInFront() {
        let front = window(1, x: 200, y: 300, w: 400, h: 200)
        let back = window(2, x: 0, y: 100, w: 1440, h: 700)
        let surfaces = windowSurfaces([front, back])
        #expect(surfaces.first { $0.owner == .window(1) }?.exposed == [210...590])
    }

    @Test func aFrontWindowThatStartsBelowTheEdgeDoesNotHideIt() {
        let front = window(1, x: 300, y: 400, w: 200, h: 200)
        let back = window(2, x: 100, y: 300, w: 800, h: 400)
        #expect(windowSurfaces([front, back]).first { $0.owner == .window(2) }?.exposed == [110...890])
    }

    @Test func aFrontWindowThatEndsAboveTheEdgeDoesNotHideIt() {
        let front = window(1, x: 300, y: 100, w: 200, h: 150)
        let back = window(2, x: 100, y: 300, w: 800, h: 400)
        #expect(windowSurfaces([front, back]).first { $0.owner == .window(2) }?.exposed == [110...890])
    }

    @Test func aFrontWindowWithTheSameTopEdgeHidesTheOverlap() {
        let front = window(1, x: 300, y: 300, w: 200, h: 200)
        let back = window(2, x: 100, y: 300, w: 800, h: 400)
        #expect(windowSurfaces([front, back]).first { $0.owner == .window(2) }?.exposed == [110...300, 500...890])
    }

    @Test func severalFrontWindowsCutSeveralGaps() {
        let a = window(1, x: 200, y: 250, w: 100, h: 200)
        let b = window(2, x: 600, y: 250, w: 100, h: 200)
        let back = window(3, x: 100, y: 300, w: 800, h: 400)
        #expect(windowSurfaces([a, b, back]).first { $0.owner == .window(3) }?.exposed == [110...200, 300...600, 700...890])
    }

    @Test func sliversTooNarrowForSnowDoNotCountAsShowing() {
        // Leaves 5 points showing at the left end of the back window's usable edge.
        let front = window(1, x: 115, y: 250, w: 900, h: 200)
        let back = window(2, x: 100, y: 300, w: 800, h: 400)
        let surfaces = windowSurfaces([front, back])
        #expect(surfaces.map(\.owner) == [.window(1), .window(2)])
        #expect(surfaces.last?.exposed == [])
    }

    // MARK: Screen bounds

    @Test func theEdgeIsClippedToTheScreen() {
        let surfaces = windowSurfaces([window(1, x: -200, y: 200, w: 600, h: 300)])
        #expect(surfaces.first?.exposed == [0...390])
        #expect(surfaces.first?.originX == -200)
        #expect(surfaces.first?.width == 600)
        // The part that is off the screen is still edge, and what lies on it stays lying on it.
        #expect(surfaces.first?.ledge == -190...390)
    }

    @Test func aWindowSpanningTwoScreensGivesEachItsShare() {
        let right = CGRect(x: 1440, y: 0, width: 1440, height: 900)
        let spanning = window(1, x: 1300, y: 200, w: 400, h: 300)

        #expect(windowSurfaces([spanning]).first?.exposed == [1310...1440])
        #expect(windowSurfaces([spanning], screen: right).first?.exposed == [1440...1690])
    }

    @Test func aWindowOnAnotherScreenGivesNothingHere() {
        let right = CGRect(x: 1440, y: 0, width: 1440, height: 900)
        #expect(windowSurfaces([window(1, x: 100, y: 200)], screen: right).isEmpty)
    }

    @Test func anEdgeAboveTheScreenGivesNothing() {
        // Screen arranged lower than its neighbour: the window's top is above this screen's top.
        let lower = CGRect(x: 1920, y: 50, width: 1470, height: 956)
        #expect(windowSurfaces([window(1, x: 2000, y: 20, w: 600, h: 400)], screen: lower).isEmpty)
    }

    @Test func anEdgeAtTheVeryBottomGivesNothing() {
        #expect(windowSurfaces([window(1, x: 100, y: 898, w: 600, h: 300)]).isEmpty)
    }

    // MARK: Menu bar and corners

    @Test func aWindowTuckedUnderTheMenuBarGivesNothing() {
        // A maximised window: its top edge is the bottom of the menu bar, so a pile would be hidden.
        #expect(windowSurfaces([window(1, x: 0, y: 30, w: 1440, h: 870)], topInset: 30).isEmpty)
        #expect(windowSurfaces([window(1, x: 0, y: 60, w: 1440, h: 840)], topInset: 30).count == 1)
    }

    @Test func aWindowAtTheTopOfAScreenWithNoMenuBarGivesNothing() {
        #expect(windowSurfaces([window(1, x: 0, y: 0, w: 1440, h: 900)]).isEmpty)
    }

    @Test func widgetsKeepSnowFurtherFromTheirRounderCorners() {
        let widget = window(1, x: 8, y: 218, w: 180, h: 180, kind: .widget)
        #expect(windowSurfaces([widget]).first?.exposed == [28...168])
        #expect(windowSurfaces([widget]).first?.ledge == 28...168)
    }

    // MARK: Coordinate conversion

    @Test func convertsToSceneCoordinatesOfAScreenThatIsNotAtTheOrigin() {
        let display = CGRect(x: 1920, y: 50, width: 1470, height: 956)
        let surface = Surface(owner: .window(1), y: 250, originX: 2000, width: 600, exposed: [2010...2590])

        let scene = surface.inScene(of: display)

        // 250 down from the global top is 756 up from this screen's bottom edge (50 + 956 - 250).
        #expect(scene == Surface(owner: .window(1), y: 756, originX: 80, width: 600, exposed: [90...670]))
    }

    @Test func theLedgeIsConvertedAlongWithTheRest() {
        let display = CGRect(x: 1920, y: 50, width: 1470, height: 956)
        let surface = Surface(owner: .window(1), y: 250, originX: 2000, width: 600, exposed: [], ledge: 2010...2590)

        let scene = surface.inScene(of: display)

        #expect(scene.ledge == 90...670)
        #expect(scene.support == 90...670)
    }

    @Test func anEdgeWithNoLedgeGivenIsAllLedge() {
        let dock = Surface(owner: .dock, y: 80, originX: 300, width: 500, exposed: [300...800])
        #expect(dock.support == 300...800)
    }

    @Test func theGroundSitsAtTheBottomOfTheScene() {
        let display = CGRect(x: 1920, y: 50, width: 1470, height: 956)
        let ground = SurfaceComputer.surfaces(for: [], screen: display).last?.inScene(of: display)
        #expect(ground == Surface(owner: .ground, y: 0, originX: 0, width: 1470, exposed: [0...1470]))
    }

    // MARK: Range subtraction

    @Test func subtractingNothingLeavesTheWholeRange() {
        #expect(SurfaceComputer.subtract([], from: 0...100) == [0...100])
    }

    @Test func overlappingCutsMerge() {
        #expect(SurfaceComputer.subtract([20...50, 40...70], from: 0...100) == [0...20, 70...100])
    }

    @Test func cutsAreAppliedInAnyOrder() {
        #expect(SurfaceComputer.subtract([60...80, 10...30], from: 0...100) == [0...10, 30...60, 80...100])
    }

    @Test func cutsReachingPastTheEndsTrimThem() {
        #expect(SurfaceComputer.subtract([-50...10, 90...200], from: 0...100) == [10...90])
    }

    @Test func aCutCoveringEverythingLeavesNothing() {
        #expect(SurfaceComputer.subtract([-10...110], from: 0...100).isEmpty)
    }

    @Test func cutsOutsideTheRangeAreIgnored() {
        #expect(SurfaceComputer.subtract([-30...(-10), 120...150], from: 0...100) == [0...100])
    }
}
