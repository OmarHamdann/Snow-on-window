import CoreGraphics
import Foundation

/// What was lying on one edge when it was last written down.
public struct KeptPile: Codable, Equatable, Sendable {
    /// What the edge belongs to: "dock", "ground", or "window 1234".
    public var owner: String
    /// How long the edge was, in points. What lay on it is put back only on an edge that is
    /// still that long.
    public var width: Double
    /// How wide each column of it is.
    public var columnWidth: Double
    /// How deep it stood in each column, from the left end, in points.
    public var heights: [Double]
    /// Where the edge's left end was on its screen, and how high up. A window that has come
    /// back under a new number (the Mac was restarted) is known again by these.
    public var originX: Double?
    public var y: Double?

    public init(
        owner: String, width: Double, columnWidth: Double, heights: [Double],
        originX: Double? = nil, y: Double? = nil
    ) {
        self.owner = owner
        self.width = width
        self.columnWidth = columnWidth
        self.heights = heights
        self.originX = originX
        self.y = y
    }

    /// Whether it lay on a window, not on the Dock or the ground.
    public var isWindow: Bool { owner.hasPrefix("window ") }

    /// Whether the edge it lay on was in this very spot.
    public func sat(atX x: Double, y: Double) -> Bool {
        guard let originX, let height = self.y else { return false }
        return abs(originX - x) <= 2 && abs(height - y) <= 2
    }

    /// The name an edge is written down under.
    public static func name(of owner: Surface.Owner) -> String {
        switch owner {
        case .dock: return "dock"
        case .ground: return "ground"
        case .window(let id): return "window \(id)"
        }
    }

    /// The deepest it stood anywhere along the edge.
    public var deepest: Double { heights.max() ?? 0 }
}

/// Everything that was lying on one screen.
public struct KeptScreen: Codable, Equatable, Sendable {
    /// Which screen: where it is on the desktop and how big, as text.
    public var screen: String
    public var piles: [KeptPile]

    public init(screen: String, piles: [KeptPile]) {
        self.screen = screen
        self.piles = piles
    }
}

/// What the app writes down about what is lying, so that it is still lying when the app is
/// opened again.
public struct SnowMemory: Codable, Equatable, Sendable {
    public var savedAt: Date
    /// The kind of weather it was: what is put back is put back only into the same weather.
    public var kind: String
    public var screens: [KeptScreen]

    public init(savedAt: Date, kind: EffectKind, screens: [KeptScreen]) {
        self.savedAt = savedAt
        self.kind = kind.rawValue
        self.screens = screens
    }

    /// Snow nobody has looked at for longer than this is not put back: three days.
    public static let keepsFor: TimeInterval = 3 * 86400

    /// How deep the snow gets in a second while nobody is looking, at the ordinary strength,
    /// in points: a little under one a minute, so that half an hour's sleep leaves a window
    /// about full and a few minutes leave a dusting.
    public static let fallRate = 0.015

    /// However long it was, no more than this much time's worth comes down at once: by then
    /// everything is as deep as it gets anyway.
    public static let longestFall: TimeInterval = 4 * 3600

    /// The kinds of weather whose leavings are kept: what falls and lies in heaps.
    public static func keeps(_ kind: EffectKind) -> Bool {
        kind == .snow || kind == .sleet || kind == .sandstorm
    }

    /// Whether what was written down is still to be put back: it was the same weather, and
    /// not too long ago. A clock that has been put back makes it look as though it was written
    /// in the future, and that is not believed either.
    public func isFresh(at date: Date, in kind: EffectKind) -> Bool {
        let age = date.timeIntervalSince(savedAt)
        return self.kind == kind.rawValue && Self.keeps(kind) && age >= -60 && age <= Self.keepsFor
    }

    /// How much deeper everything is after a time in which it went on falling unseen, in points.
    /// - Parameter intensity: How hard it is falling, as the Intensity setting has it.
    public static func fallen(in seconds: TimeInterval, intensity: Double) -> CGFloat {
        guard seconds > 0, intensity > 0 else { return 0 }
        return CGFloat(min(seconds, longestFall) * fallRate * min(intensity, 3))
    }

    public var isEmpty: Bool {
        !screens.contains { $0.piles.contains { $0.deepest > 0.05 } }
    }
}
