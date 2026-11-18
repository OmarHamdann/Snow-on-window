import CoreGraphics
import Foundation

/// A window that exists in both snapshots but whose frame differs.
public struct WindowChange: Equatable, Sendable {
    public let old: WindowInfo
    public let new: WindowInfo

    public init(old: WindowInfo, new: WindowInfo) {
        self.old = old
        self.new = new
    }

    /// How far the window's top-left corner travelled, in global display coordinates (y down).
    public var delta: CGVector {
        CGVector(dx: new.bounds.minX - old.bounds.minX, dy: new.bounds.minY - old.bounds.minY)
    }
}

/// What changed between two window lists.
public struct WindowDiff: Equatable, Sendable {
    public var added: [WindowInfo] = []
    public var removed: [WindowInfo] = []
    /// Same size, different position.
    public var moved: [WindowChange] = []
    /// Different size (the position may have changed too).
    public var resized: [WindowChange] = []
    /// The stacking of windows that exist in both lists changed, or one of them changed layer.
    public var orderChanged = false

    public init() {}

    public var isEmpty: Bool {
        added.isEmpty && removed.isEmpty && moved.isEmpty && resized.isEmpty && !orderChanged
    }
}

public enum WindowDiffer {
    /// Compares two front-to-back window lists.
    public static func diff(from old: [WindowInfo], to new: [WindowInfo]) -> WindowDiff {
        var diff = WindowDiff()

        var oldByID: [WindowID: WindowInfo] = [:]
        oldByID.reserveCapacity(old.count)
        for window in old { oldByID[window.id] = window }

        var newIDs = Set<WindowID>()
        newIDs.reserveCapacity(new.count)

        for window in new {
            newIDs.insert(window.id)
            guard let previous = oldByID[window.id] else {
                diff.added.append(window)
                continue
            }
            if previous.bounds.size != window.bounds.size {
                diff.resized.append(WindowChange(old: previous, new: window))
            } else if previous.bounds.origin != window.bounds.origin {
                diff.moved.append(WindowChange(old: previous, new: window))
            }
            if previous.layer != window.layer || previous.kind != window.kind {
                diff.orderChanged = true
            }
        }

        for window in old where !newIDs.contains(window.id) {
            diff.removed.append(window)
        }

        if !diff.orderChanged {
            // Stacking only matters among windows present in both lists.
            let oldOrder = old.lazy.map(\.id).filter { newIDs.contains($0) }
            let newOrder = new.lazy.map(\.id).filter { oldByID[$0] != nil }
            diff.orderChanged = !oldOrder.elementsEqual(newOrder)
        }

        return diff
    }
}
