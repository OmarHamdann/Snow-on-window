import CoreGraphics
import Foundation

/// Identifier the window server assigns to a window (`CGWindowID`).
public typealias WindowID = UInt32

/// Geometry-only description of an on-screen window.
///
/// Only position, size, stacking layer and opacity are recorded. Window titles
/// and pixels are never requested, which is why no Screen Recording permission
/// is needed.
public struct WindowInfo: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable {
        /// An ordinary app window (document, panel, utility window).
        case standard
        /// A desktop widget: sits above the wallpaper, below every app window.
        case widget
    }

    public let id: WindowID
    public let ownerPID: Int32
    public let layer: Int
    /// Global display coordinates: origin at the top-left of the primary display, y grows downward.
    public let bounds: CGRect
    public let alpha: Double
    public var kind: Kind

    public init(
        id: WindowID,
        ownerPID: Int32 = 0,
        layer: Int = 0,
        bounds: CGRect,
        alpha: Double = 1,
        kind: Kind = .standard
    ) {
        self.id = id
        self.ownerPID = ownerPID
        self.layer = layer
        self.bounds = bounds
        self.alpha = alpha
        self.kind = kind
    }
}

/// The filtered window list at one moment, ordered front to back.
public struct WindowSnapshot: Sendable {
    public var windows: [WindowInfo]
    /// When the snapshot was taken (monotonic seconds).
    public var timestamp: TimeInterval
    /// Time since the poll before this one. Used to turn a position delta into a velocity.
    public var elapsed: TimeInterval

    public init(windows: [WindowInfo] = [], timestamp: TimeInterval = 0, elapsed: TimeInterval = 0) {
        self.windows = windows
        self.timestamp = timestamp
        self.elapsed = elapsed
    }
}
