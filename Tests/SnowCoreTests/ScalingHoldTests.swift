import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

@Suite("ScalingHold")
struct ScalingHoldTests {
    let home = CGRect(x: 450, y: 356, width: 500, height: 260)
    /// The middle of a 1470 by 956 screen, which is what the system scales windows towards.
    let middle = CGPoint(x: 735, y: 478)

    func window(_ bounds: CGRect, id: WindowID = 7) -> WindowInfo {
        WindowInfo(id: id, ownerPID: 42, layer: 0, bounds: bounds)
    }

    /// `rect` scaled about `point`, in whole points as the window list gives them.
    func scaled(_ rect: CGRect, by scale: CGFloat, about point: CGPoint) -> CGRect {
        CGRect(
            x: (point.x + (rect.minX - point.x) * scale).rounded(),
            y: (point.y + (rect.minY - point.y) * scale).rounded(),
            width: (rect.width * scale).rounded(),
            height: (rect.height * scale).rounded()
        )
    }

    /// A hold that has seen these windows sitting still for a second, which is when the clock reads 1.
    func settledHold(_ windows: [WindowInfo], patience: TimeInterval = 3) -> ScalingHold {
        var hold = ScalingHold(patience: patience)
        _ = hold.steady(windows, at: 0, userIsResizing: false)
        return hold
    }

    @Test func aWindowThatStaysPutIsReportedAsItIs() {
        var hold = settledHold([window(home)])
        #expect(hold.steady([window(home)], at: 1, userIsResizing: false) == [window(home)])
        #expect(!hold.isHolding)
        #expect(hold.nextDeadline == nil)
    }

    @Test func aWindowBeingDraggedIsReportedAsItIs() {
        var hold = settledHold([window(home)])
        // Straight across, and on a slant: all four edges move, the size does not.
        var time = 1.0
        for offset in [CGPoint(x: 40, y: 0), CGPoint(x: 31, y: -17), CGPoint(x: -300, y: 200)] {
            let moved = home.offsetBy(dx: offset.x, dy: offset.y)
            #expect(hold.steady([window(moved)], at: time, userIsResizing: false) == [window(moved)])
            #expect(!hold.isHolding)
            time += 0.04
        }
    }

    @Test func aWindowResizedByAnEdgeOrACornerIsReportedAsItIs() {
        // No button down, as when another app resizes its own window.
        let changes: [CGRect] = [
            CGRect(x: 450, y: 356, width: 460, height: 260),   // right edge
            CGRect(x: 490, y: 356, width: 460, height: 260),   // left edge
            CGRect(x: 450, y: 356, width: 500, height: 200),   // bottom edge
            CGRect(x: 450, y: 356, width: 450, height: 234),   // bottom-right corner, shape kept
            CGRect(x: 500, y: 382, width: 450, height: 234),   // top-left corner, shape kept
        ]
        for change in changes {
            var hold = settledHold([window(home)])
            #expect(hold.steady([window(change)], at: 1, userIsResizing: false) == [window(change)])
            #expect(!hold.isHolding)
        }
    }

    @Test func aWindowBeingScaledIsHeldWhereItWasUntilItIsBack() {
        var hold = settledHold([window(home)])

        // Shrunk towards the middle of the screen in steps, as the system does it.
        var time = 1.0
        for scale in [0.986, 0.95, 0.92, 0.905, 0.9] as [CGFloat] {
            let shrunk = scaled(home, by: scale, about: middle)
            #expect(hold.steady([window(shrunk)], at: time, userIsResizing: false) == [window(home)])
            #expect(hold.isHolding)
            time += 0.04
        }

        // Left like that for a moment, and put back in one go.
        #expect(hold.steady([window(home)], at: time + 0.2, userIsResizing: false) == [window(home)])
        #expect(!hold.isHolding)
        #expect(hold.nextDeadline == nil)
    }

    @Test func aWindowScaledUpIsHeldToo() {
        var hold = settledHold([window(home)])
        let grown = scaled(home, by: 1.08, about: CGPoint(x: home.midX, y: home.midY))
        #expect(hold.steady([window(grown)], at: 1, userIsResizing: false) == [window(home)])
    }

    @Test func aWindowWithOneEdgeThroughTheMiddleIsStillSeenToBeScaled() {
        // Its left edge is where the scaling is about, so that edge does not move.
        let beside = CGRect(x: 735, y: 300, width: 400, height: 300)
        var hold = settledHold([window(beside)])
        let shrunk = scaled(beside, by: 0.9, about: middle)
        #expect(shrunk.minX == beside.minX)
        #expect(hold.steady([window(shrunk)], at: 1, userIsResizing: false) == [window(beside)])
    }

    @Test func aFirstStepTooSmallToTellIsMadeGoodOnceItIsPlain() {
        var hold = settledHold([window(home)])
        // One point narrower and no shorter: this could as well be an edge being dragged.
        let first = CGRect(x: 451, y: 356, width: 499, height: 260)
        #expect(hold.steady([window(first)], at: 1, userIsResizing: false) == [window(first)])
        #expect(!hold.isHolding)

        // Now it is plainly being scaled, and it is held where it rested, not where it was a step in.
        let shrunk = scaled(home, by: 0.95, about: middle)
        #expect(hold.steady([window(shrunk)], at: 1.04, userIsResizing: false) == [window(home)])
        #expect(hold.steady([window(scaled(home, by: 0.9, about: middle))], at: 1.08, userIsResizing: false) == [window(home)])

        // So when it is put back there is nothing to put right.
        #expect(hold.steady([window(home)], at: 1.5, userIsResizing: false) == [window(home)])
        #expect(!hold.isHolding)
    }

    @Test func aWindowThatStaysScaledIsTakenAtItsWordOnceItHasSettled() {
        var hold = settledHold([window(home)])
        let shrunk = scaled(home, by: 0.8, about: middle)
        #expect(hold.steady([window(shrunk)], at: 1, userIsResizing: false) == [window(home)])
        #expect(hold.steady([window(shrunk)], at: 1.9, userIsResizing: false) == [window(home)])
        #expect(hold.nextDeadline == 2)
        #expect(hold.steady([window(shrunk)], at: 2, userIsResizing: false) == [window(shrunk)])
        #expect(!hold.isHolding)
        // That is now where it is, and staying there is nothing new.
        #expect(hold.steady([window(shrunk)], at: 5, userIsResizing: false) == [window(shrunk)])
        #expect(!hold.isHolding)
    }

    @Test func aWindowThatSettledScaledCanBeHeldAgainFromThere() {
        var hold = settledHold([window(home)])
        let shrunk = scaled(home, by: 0.8, about: middle)
        _ = hold.steady([window(shrunk)], at: 1, userIsResizing: false)
        #expect(hold.steady([window(shrunk)], at: 2.1, userIsResizing: false) == [window(shrunk)])

        // Much later it is scaled for show from its new size, and that is where it is held.
        let smaller = scaled(shrunk, by: 0.9, about: middle)
        #expect(hold.steady([window(smaller)], at: 10, userIsResizing: false) == [window(shrunk)])
        #expect(hold.steady([window(shrunk)], at: 10.4, userIsResizing: false) == [window(shrunk)])
        #expect(!hold.isHolding)
    }

    @Test func aWindowThatGoesOnChangingIsNotHeldForEver() {
        var hold = settledHold([window(home)], patience: 3)
        // It shrinks a little every tenth of a second, for longer than anything done for show.
        var time = 1.0
        var scale: CGFloat = 0.99
        while time < 3.95 {
            let shrunk = scaled(home, by: scale, about: middle)
            #expect(hold.steady([window(shrunk)], at: time, userIsResizing: false) == [window(home)])
            time += 0.1
            scale -= 0.01
        }
        #expect(hold.nextDeadline == 4)

        // Three seconds in, it is taken at its word, and stays so while it carries on.
        time = 4.0
        for _ in 0..<5 {
            let shrunk = scaled(home, by: scale, about: middle)
            #expect(hold.steady([window(shrunk)], at: time, userIsResizing: false) == [window(shrunk)])
            #expect(!hold.isHolding)
            time += 0.1
            scale -= 0.01
        }
    }

    @Test func aWindowThatArrivesGrowingIsNotHeld() {
        // Out of the Dock: first seen small, and bigger at every reading.
        var hold = ScalingHold()
        let full = home
        let centre = CGPoint(x: 700, y: 900)
        var time = 0.0
        for scale in [0.2, 0.45, 0.7, 0.9, 1.0] as [CGFloat] {
            let growing = scaled(full, by: scale, about: centre)
            #expect(hold.steady([window(growing)], at: time, userIsResizing: false) == [window(growing)])
            #expect(!hold.isHolding)
            time += 0.05
        }
    }

    @Test func aHeldWindowThatDoesSomethingElseIsLetGo() {
        var hold = settledHold([window(home)])
        _ = hold.steady([window(scaled(home, by: 0.9, about: middle))], at: 1, userIsResizing: false)
        #expect(hold.isHolding)
        // It ends up somewhere it could not have been scaled to: the same size, further along.
        let elsewhere = home.offsetBy(dx: 300, dy: 0)
        #expect(hold.steady([window(elsewhere)], at: 1.04, userIsResizing: false) == [window(elsewhere)])
        #expect(!hold.isHolding)
    }

    @Test func aChangeOfSizeWithAButtonDownIsTheUsersDoing() {
        var hold = settledHold([window(home)])
        let shrunk = scaled(home, by: 0.9, about: CGPoint(x: home.midX, y: home.midY))
        #expect(hold.steady([window(shrunk)], at: 1, userIsResizing: true) == [window(shrunk)])
        #expect(!hold.isHolding)
        // Nor is it held on the reading that comes just after the button is let go.
        let smaller = scaled(home, by: 0.85, about: CGPoint(x: home.midX, y: home.midY))
        #expect(hold.steady([window(smaller)], at: 1.04, userIsResizing: false) == [window(smaller)])
        #expect(!hold.isHolding)
    }

    @Test func pressingAButtonLetsAHeldWindowGo() {
        var hold = settledHold([window(home)])
        let shrunk = scaled(home, by: 0.9, about: middle)
        _ = hold.steady([window(shrunk)], at: 1, userIsResizing: false)
        #expect(hold.steady([window(shrunk)], at: 1.04, userIsResizing: true) == [window(shrunk)])
        #expect(!hold.isHolding)
    }

    @Test func aHoldLastsThroughTimeTheClockStoodStill() {
        // The caller's clock stands still while the windows are not watched (Mission Control is
        // showing and the weather is hidden), however long that is.
        var hold = settledHold([window(home)])
        let shrunk = scaled(home, by: 0.6, about: middle)
        #expect(hold.steady([window(shrunk)], at: 1, userIsResizing: false) == [window(home)])
        // Watching starts again a tenth of a second later by that clock, with the window on its way back.
        let returning = scaled(home, by: 0.9, about: middle)
        #expect(hold.steady([window(returning)], at: 1.1, userIsResizing: false) == [window(home)])
        #expect(hold.steady([window(home)], at: 1.14, userIsResizing: false) == [window(home)])
        #expect(!hold.isHolding)
    }

    @Test func eachWindowIsJudgedOnItsOwnAndTheOrderIsKept() {
        let other = CGRect(x: 100, y: 100, width: 300, height: 200)
        var hold = settledHold([window(other, id: 1), window(home, id: 2)])

        let dragged = other.offsetBy(dx: 25, dy: 4)
        let shrunk = scaled(home, by: 0.9, about: middle)
        let result = hold.steady([window(dragged, id: 1), window(shrunk, id: 2)], at: 1, userIsResizing: false)
        #expect(result == [window(dragged, id: 1), window(home, id: 2)])
    }

    @Test func everythingElseAboutAHeldWindowIsPassedOn() {
        let before = WindowInfo(id: 9, ownerPID: 11, layer: 3, bounds: home, alpha: 0.8, kind: .widget)
        var hold = settledHold([before])
        let during = WindowInfo(
            id: 9, ownerPID: 11, layer: 3, bounds: scaled(home, by: 0.9, about: middle), alpha: 0.5, kind: .widget
        )
        let result = hold.steady([during], at: 1, userIsResizing: false)
        #expect(result == [WindowInfo(id: 9, ownerPID: 11, layer: 3, bounds: home, alpha: 0.5, kind: .widget)])
    }

    @Test func aWindowThatClosesWhileHeldIsForgotten() {
        var hold = settledHold([window(home)])
        _ = hold.steady([window(scaled(home, by: 0.9, about: middle))], at: 1, userIsResizing: false)
        #expect(hold.steady([], at: 1.04, userIsResizing: false).isEmpty)
        #expect(!hold.isHolding)
        // A new window that happens to get the same number starts afresh.
        let shrunk = scaled(home, by: 0.9, about: middle)
        #expect(hold.steady([window(shrunk)], at: 2, userIsResizing: false) == [window(shrunk)])
    }
}
