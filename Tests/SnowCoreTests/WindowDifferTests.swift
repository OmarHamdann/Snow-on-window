import CoreGraphics
import Testing
@testable import SnowCore

/// Shorthand for a window with only the fields a test cares about.
func window(
    _ id: WindowID,
    x: CGFloat = 0,
    y: CGFloat = 100,
    w: CGFloat = 400,
    h: CGFloat = 300,
    layer: Int = 0,
    pid: Int32 = 100,
    alpha: Double = 1,
    kind: WindowInfo.Kind = .standard
) -> WindowInfo {
    WindowInfo(id: id, ownerPID: pid, layer: layer, bounds: CGRect(x: x, y: y, width: w, height: h), alpha: alpha, kind: kind)
}

@Suite("WindowDiffer")
struct WindowDifferTests {
    @Test func identicalListsProduceAnEmptyDiff() {
        let windows = [window(1), window(2, x: 500)]
        let diff = WindowDiffer.diff(from: windows, to: windows)
        #expect(diff.isEmpty)
    }

    @Test func twoEmptyListsProduceAnEmptyDiff() {
        #expect(WindowDiffer.diff(from: [], to: []).isEmpty)
    }

    @Test func reportsAnAddedWindow() {
        let diff = WindowDiffer.diff(from: [window(1)], to: [window(2, x: 500), window(1)])
        #expect(diff.added.map(\.id) == [2])
        #expect(diff.removed.isEmpty)
        #expect(diff.moved.isEmpty)
        #expect(diff.resized.isEmpty)
        #expect(!diff.orderChanged)
    }

    @Test func reportsARemovedWindowWithItsLastKnownFrame() {
        let gone = window(2, x: 500, y: 240)
        let diff = WindowDiffer.diff(from: [window(1), gone], to: [window(1)])
        #expect(diff.removed == [gone])
        #expect(diff.added.isEmpty)
        #expect(!diff.orderChanged)
    }

    @Test func reportsAMoveWithItsDelta() {
        let diff = WindowDiffer.diff(from: [window(1, x: 100, y: 100)], to: [window(1, x: 130, y: 85)])
        #expect(diff.moved.count == 1)
        #expect(diff.moved.first?.delta == CGVector(dx: 30, dy: -15))
        #expect(diff.resized.isEmpty)
    }

    @Test func reportsAResizeSeparatelyFromAMove() {
        let diff = WindowDiffer.diff(from: [window(1, w: 400, h: 300)], to: [window(1, w: 520, h: 300)])
        #expect(diff.resized.count == 1)
        #expect(diff.moved.isEmpty)
    }

    @Test func aResizeThatAlsoShiftsTheOriginIsReportedOnceAsAResize() {
        // Dragging the left edge changes both the origin and the width.
        let diff = WindowDiffer.diff(from: [window(1, x: 100, w: 400)], to: [window(1, x: 60, w: 440)])
        #expect(diff.resized.count == 1)
        #expect(diff.resized.first?.delta == CGVector(dx: -40, dy: 0))
        #expect(diff.moved.isEmpty)
    }

    @Test func reportsRestacking() {
        let a = window(1), b = window(2, x: 500)
        let diff = WindowDiffer.diff(from: [a, b], to: [b, a])
        #expect(diff.orderChanged)
        #expect(diff.added.isEmpty && diff.removed.isEmpty && diff.moved.isEmpty && diff.resized.isEmpty)
        #expect(!diff.isEmpty)
    }

    @Test func addingAndRemovingWindowsIsNotRestacking() {
        let a = window(1), b = window(2, x: 500), c = window(3, x: 900), d = window(4, x: 50)
        // b closes, d opens in front; a and c keep their relative order.
        let diff = WindowDiffer.diff(from: [a, b, c], to: [d, a, c])
        #expect(diff.added.map(\.id) == [4])
        #expect(diff.removed.map(\.id) == [2])
        #expect(!diff.orderChanged)
    }

    @Test func aLayerChangeCountsAsRestacking() {
        let diff = WindowDiffer.diff(from: [window(1, layer: 0)], to: [window(1, layer: 3)])
        #expect(diff.orderChanged)
    }

    @Test func reportsSeveralKindsOfChangeAtOnce() {
        let old = [window(1, x: 0), window(2, x: 500), window(3, x: 900)]
        let new = [window(4, x: 20), window(1, x: 40), window(2, x: 500, w: 300)]
        let diff = WindowDiffer.diff(from: old, to: new)
        #expect(diff.added.map(\.id) == [4])
        #expect(diff.removed.map(\.id) == [3])
        #expect(diff.moved.map(\.new.id) == [1])
        #expect(diff.resized.map(\.new.id) == [2])
        #expect(!diff.orderChanged)
    }
}
