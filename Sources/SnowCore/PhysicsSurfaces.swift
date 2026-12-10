import CoreGraphics
import Foundation

/// A horizontal edge that snow can settle on: the top of a window, or the bottom of a screen.
///
/// The same shape is used in two coordinate spaces. `SurfaceComputer` produces
/// surfaces in global display coordinates (y down); `inScene(of:)` converts
/// them to a screen's scene coordinates (origin bottom-left, y up), which is
/// what `SnowSimulation` works in.
public struct Surface: Equatable, Sendable {
    public enum Owner: Hashable, Sendable {
        case window(WindowID)
        /// The top of the Dock.
        case dock
        /// The bottom of the screen.
        case ground
    }

    public var owner: Owner
    /// Height of the edge.
    public var y: CGFloat
    /// Left end of the owner's full edge, even where it is off-screen. Pile column 0 starts here.
    public var originX: CGFloat
    /// Full width of the owner's edge.
    public var width: CGFloat
    /// Parts of the edge that are on this screen and not covered by a window in front. Sorted, non-overlapping.
    /// Empty when the whole edge is out of sight: it is still there, and what lies on it waits.
    public var exposed: [ClosedRange<CGFloat>]
    /// The stretch of the edge things can lie on, whether or not it can be seen: a window's top less
    /// its rounded corners. Nil means the whole edge.
    public var ledge: ClosedRange<CGFloat>?

    public init(
        owner: Owner, y: CGFloat, originX: CGFloat, width: CGFloat,
        exposed: [ClosedRange<CGFloat>], ledge: ClosedRange<CGFloat>? = nil
    ) {
        self.owner = owner
        self.y = y
        self.originX = originX
        self.width = width
        self.exposed = exposed
        self.ledge = ledge
    }

    /// The stretch of the edge things can lie on, seen or not.
    public var support: ClosedRange<CGFloat> {
        ledge ?? originX...(originX + width)
    }

    /// Converts from global display coordinates to the scene coordinates of `screen`.
    public func inScene(of screen: CGRect) -> Surface {
        Surface(
            owner: owner,
            y: screen.maxY - y,
            originX: originX - screen.minX,
            width: width,
            exposed: exposed.map { ($0.lowerBound - screen.minX)...($0.upperBound - screen.minX) },
            ledge: ledge.map { ($0.lowerBound - screen.minX)...($0.upperBound - screen.minX) }
        )
    }
}

/// Where the Dock sits on a screen, in global display coordinates (y down).
public struct DockGeometry: Equatable, Sendable {
    /// The Dock's top edge.
    public var topY: CGFloat
    /// The stretch of that edge things may settle on.
    public var surface: ClosedRange<CGFloat>
    /// A wider stretch of the screen's bottom edge that is kept clear, so nothing piles up over the Dock's icons.
    public var keepClear: ClosedRange<CGFloat>

    public init(topY: CGFloat, surface: ClosedRange<CGFloat>, keepClear: ClosedRange<CGFloat>) {
        self.topY = topY
        self.surface = surface
        self.keepClear = keepClear
    }
}

public struct SurfaceOptions: Equatable, Sendable {
    /// Height of the menu bar. Edges at or above its bottom are skipped: a pile there would be hidden behind it.
    public var topInset: CGFloat
    /// Exposed stretches narrower than this are dropped.
    public var minimumSegmentWidth: CGFloat
    /// Kept clear at each end of a window's top edge, where the corner curves away.
    public var standardCornerInset: CGFloat
    public var widgetCornerInset: CGFloat
    public var includesGround: Bool
    /// The Dock on this screen, if it is showing along the bottom.
    public var dock: DockGeometry?

    public init(
        topInset: CGFloat = 0,
        minimumSegmentWidth: CGFloat = 12,
        standardCornerInset: CGFloat = 10,
        widgetCornerInset: CGFloat = 20,
        includesGround: Bool = true,
        dock: DockGeometry? = nil
    ) {
        self.topInset = topInset
        self.minimumSegmentWidth = minimumSegmentWidth
        self.standardCornerInset = standardCornerInset
        self.widgetCornerInset = widgetCornerInset
        self.includesGround = includesGround
        self.dock = dock
    }
}

public enum SurfaceComputer {
    /// Works out where snow can land on one screen.
    ///
    /// - Parameters:
    ///   - windows: Tracked windows, front to back, in global display coordinates.
    ///   - screen: The screen's frame in the same coordinates.
    /// - Returns: Window surfaces front to back, then the Dock, then the ground. Global display coordinates.
    ///   A window whose top edge is on this screen but entirely hidden behind others is included,
    ///   with nothing exposed: nothing can land on it, but what already lies there stays put.
    public static func surfaces(
        for windows: [WindowInfo],
        screen: CGRect,
        options: SurfaceOptions = SurfaceOptions()
    ) -> [Surface] {
        var result: [Surface] = []

        for (index, window) in windows.enumerated() {
            let bounds = window.bounds
            let edgeY = bounds.minY

            // Needs room above the edge for a pile, and must be on this screen.
            guard edgeY > screen.minY + options.topInset + 1, edgeY < screen.maxY - 4 else { continue }

            let inset = window.kind == .widget ? options.widgetCornerInset : options.standardCornerInset
            let lower = max(bounds.minX + inset, screen.minX)
            let upper = min(bounds.maxX - inset, screen.maxX)
            guard upper - lower >= options.minimumSegmentWidth else { continue }

            // Any window in front that covers the edge line hides that stretch of it.
            var cuts: [ClosedRange<CGFloat>] = []
            for occluder in windows[..<index] {
                let other = occluder.bounds
                guard other.minY <= edgeY, other.maxY > edgeY,
                      other.maxX > lower, other.minX < upper else { continue }
                cuts.append(other.minX...other.maxX)
            }

            let exposed = subtract(cuts, from: lower...upper)
                .filter { $0.upperBound - $0.lowerBound >= options.minimumSegmentWidth }

            result.append(Surface(
                owner: .window(window.id),
                y: edgeY,
                originX: bounds.minX,
                width: bounds.width,
                exposed: exposed,
                ledge: (bounds.minX + inset)...(bounds.maxX - inset)
            ))
        }

        // The Dock is drawn above every window, so its top edge is never covered.
        var groundCuts: [ClosedRange<CGFloat>] = []
        if let dock = options.dock, dock.topY > screen.minY, dock.topY < screen.maxY {
            let lower = max(dock.surface.lowerBound, screen.minX)
            let upper = min(dock.surface.upperBound, screen.maxX)
            if upper - lower >= options.minimumSegmentWidth {
                result.append(Surface(
                    owner: .dock,
                    y: dock.topY,
                    originX: dock.surface.lowerBound,
                    width: dock.surface.upperBound - dock.surface.lowerBound,
                    exposed: [lower...upper]
                ))
            }
            groundCuts.append(dock.keepClear)
        }

        if options.includesGround {
            result.append(Surface(
                owner: .ground,
                y: screen.maxY,
                originX: screen.minX,
                width: screen.width,
                exposed: subtract(groundCuts, from: screen.minX...screen.maxX)
                    .filter { $0.upperBound - $0.lowerBound >= options.minimumSegmentWidth }
            ))
        }

        return result
    }

    /// Removes `cuts` from `range`, returning what is left in ascending order.
    public static func subtract(
        _ cuts: [ClosedRange<CGFloat>],
        from range: ClosedRange<CGFloat>
    ) -> [ClosedRange<CGFloat>] {
        var remaining: [ClosedRange<CGFloat>] = []
        var cursor = range.lowerBound

        for cut in cuts.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if cut.upperBound <= cursor { continue }
            if cut.lowerBound >= range.upperBound { break }
            if cut.lowerBound > cursor {
                remaining.append(cursor...cut.lowerBound)
            }
            cursor = max(cursor, cut.upperBound)
            if cursor >= range.upperBound { break }
        }

        if cursor < range.upperBound {
            remaining.append(cursor...range.upperBound)
        }
        return remaining
    }
}
