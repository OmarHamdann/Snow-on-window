import CoreGraphics
import Foundation

/// What can be learned about the Dock without asking for any permission: its settings,
/// how many tiles it holds, and how much of the screen it takes up.
public struct DockDescription: Equatable, Sendable {
    public enum Edge: String, Sendable {
        case bottom, left, right
    }

    public var edge: Edge
    public var isAutoHidden: Bool
    /// The size of one icon, in points.
    public var tileSize: CGFloat
    /// Every tile: Finder, kept apps, running and recent apps, folders and the Trash.
    public var tileCount: Int
    public var separatorCount: Int
    /// How deep a strip of the screen the Dock takes up along its edge.
    public var thickness: CGFloat

    public init(edge: Edge, isAutoHidden: Bool, tileSize: CGFloat, tileCount: Int, separatorCount: Int, thickness: CGFloat) {
        self.edge = edge
        self.isAutoHidden = isAutoHidden
        self.tileSize = tileSize
        self.tileCount = tileCount
        self.separatorCount = separatorCount
        self.thickness = thickness
    }
}

/// Works out roughly where the Dock is.
///
/// macOS only tells an app the Dock's exact outline if the user grants Accessibility access. This
/// app does not ask for that. Instead it estimates the Dock's width from its settings, and gives two
/// answers that bracket the truth: a narrow stretch that is surely on the Dock, where snow may
/// settle, and a wide stretch that surely covers it, which is kept clear of ground snow.
public enum DockEstimator {
    /// How many tiles and dividers the Dock is showing.
    ///
    /// - Parameters:
    ///   - keptApps: Apps the user keeps in the Dock.
    ///   - keptFolders: Folders and files kept at the far end.
    ///   - runningAppsNotKept: Apps that are open but not kept in the Dock.
    ///   - recentApps: Recently used apps the Dock remembers.
    ///   - showsRecents: The "Show suggested and recent apps in Dock" setting.
    public static func tiles(
        keptApps: Int,
        keptFolders: Int,
        runningAppsNotKept: Int,
        recentApps: Int,
        showsRecents: Bool
    ) -> (tiles: Int, separators: Int) {
        // The middle section holds open apps that are not kept, topped up with recent ones.
        let middle = showsRecents ? max(runningAppsNotKept, min(recentApps, 3)) : runningAppsNotKept
        let tiles = 1 + max(keptApps, 0) + max(middle, 0) + max(keptFolders, 0) + 1 // Finder first, Trash last.
        return (tiles, 1 + (middle > 0 ? 1 : 0))
    }

    /// - Parameter screen: The screen the Dock is on, in global display coordinates (y down).
    /// - Returns: `nil` when the Dock is hidden or down the side of the screen.
    public static func geometry(for dock: DockDescription, screen: CGRect) -> DockGeometry? {
        guard dock.edge == .bottom, !dock.isAutoHidden,
              dock.thickness >= 24, dock.tileCount > 0, dock.tileSize >= 8 else { return nil }

        let tiles = CGFloat(dock.tileCount)
        let separators = CGFloat(dock.separatorCount)
        // Tiles packed as tightly as they could possibly be, less half a tile at each end.
        let narrow = tiles * (dock.tileSize + 2) + separators * 8 - dock.tileSize
        // Tiles spaced as generously as they could be, plus a tile's margin at each end.
        let wide = tiles * (dock.tileSize * 1.1 + 4) + separators * 14 + dock.tileSize * 1.5

        let surfaceHalf = min(narrow, screen.width - dock.tileSize * 2) / 2
        guard surfaceHalf >= 20 else { return nil }
        let clearHalf = min(wide, screen.width) / 2

        return DockGeometry(
            // Just inside the Dock's top edge, so snow sits on it rather than hovering above.
            topY: screen.maxY - dock.thickness + 2,
            surface: (screen.midX - surfaceHalf)...(screen.midX + surfaceHalf),
            keepClear: (screen.midX - clearHalf)...(screen.midX + clearHalf)
        )
    }
}

/// Something the user has put on the desktop, and where.
public struct PlacedCharacter: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    /// Its bottom-left corner, in the screen coordinates AppKit uses (origin bottom-left of the main screen).
    public var x: Double
    public var y: Double
    /// Which of the available looks it has.
    public var variant: Int
    /// How big it is next to the standard size. Absent for one of the standard size, which is
    /// also how every character saved before sizes existed reads.
    public var scale: Double?
    /// What a snowman has on. Absent for one that wears everything it was made with, which is
    /// also how every snowman saved before they could be undressed reads.
    public var outfit: SnowmanOutfit?

    public init(
        id: String = UUID().uuidString, x: Double, y: Double, variant: Int, scale: Double? = nil,
        outfit: SnowmanOutfit? = nil
    ) {
        self.id = id
        self.x = x
        self.y = y
        self.variant = variant
        self.scale = scale
        self.outfit = outfit
    }

    /// What a snowman is wearing: what was written down, or everything it was made with.
    public var worn: SnowmanOutfit { outfit ?? .complete(variant: variant) }

    public var origin: CGPoint { CGPoint(x: x, y: y) }

    /// Its size next to the standard one: 1 unless it was made bigger or smaller.
    public var relativeSize: CGFloat { CGFloat(scale ?? 1) }

    /// Keeps a character on a screen. If the screen it was on is gone, or it was dragged almost
    /// off the edge, it is brought back into view on the nearest screen.
    public static func visibleOrigin(for origin: CGPoint, size: CGSize, screens: [CGRect]) -> CGPoint {
        guard let first = screens.first else { return origin }
        let frame = CGRect(origin: origin, size: size)
        // Mostly on some screen already: leave it be.
        if screens.contains(where: { $0.intersection(frame).width >= size.width / 2 && $0.intersection(frame).height >= size.height / 2 }) {
            return origin
        }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        func distance(_ screen: CGRect) -> CGFloat {
            let dx = max(screen.minX - center.x, 0, center.x - screen.maxX)
            let dy = max(screen.minY - center.y, 0, center.y - screen.maxY)
            return hypot(dx, dy)
        }
        let nearest = screens.min { distance($0) < distance($1) } ?? first
        return CGPoint(
            x: min(max(origin.x, nearest.minX), max(nearest.maxX - size.width, nearest.minX)),
            y: min(max(origin.y, nearest.minY), max(nearest.maxY - size.height, nearest.minY))
        )
    }
}
