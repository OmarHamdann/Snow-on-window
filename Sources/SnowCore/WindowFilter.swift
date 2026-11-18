import CoreGraphics
import Foundation

/// Decides which entries of the raw window list are worth tracking, and what kind they are.
///
/// The decision uses geometry and stacking layer only, never the owning app's
/// name, so it behaves the same in every system language.
public struct WindowFilter: Sendable {
    /// Windows owned by this process are dropped (the overlay must not track itself).
    public var excludedPID: Int32?
    /// Layers treated as ordinary windows: normal (0) up to utility panels, below the Dock.
    public var standardLayers: ClosedRange<Int>
    /// Layers treated as desktop widgets: above the desktop icons, below normal windows.
    public var widgetLayers: Range<Int>
    public var minimumSize: CGSize
    public var minimumAlpha: Double

    public init(
        excludedPID: Int32? = nil,
        standardLayers: ClosedRange<Int> = 0...19,
        widgetLayers: Range<Int> = WindowFilter.defaultWidgetLayers,
        minimumSize: CGSize = CGSize(width: 48, height: 24),
        minimumAlpha: Double = 0.05
    ) {
        self.excludedPID = excludedPID
        self.standardLayers = standardLayers
        self.widgetLayers = widgetLayers
        self.minimumSize = minimumSize
        self.minimumAlpha = minimumAlpha
    }

    public static var defaultWidgetLayers: Range<Int> {
        let desktopIcons = Int(CGWindowLevelForKey(.desktopIconWindow))
        return (desktopIcons + 1)..<0
    }

    /// Returns the window with its `kind` filled in, or `nil` if it should be ignored.
    public func classify(_ window: WindowInfo, screens: [CGRect]) -> WindowInfo? {
        if let excludedPID, window.ownerPID == excludedPID { return nil }
        guard window.alpha >= minimumAlpha else { return nil }
        guard window.bounds.width >= minimumSize.width,
              window.bounds.height >= minimumSize.height else { return nil }

        var result = window
        if standardLayers.contains(window.layer) {
            result.kind = .standard
            return result
        }
        if widgetLayers.contains(window.layer) {
            // The system also keeps screen-wide backdrop strips on these layers; a widget never spans a screen.
            let spansAScreen = screens.contains { window.bounds.width >= $0.width - 1 }
            guard !spansAScreen else { return nil }
            result.kind = .widget
            return result
        }
        return nil
    }

    public func apply(to windows: [WindowInfo], screens: [CGRect]) -> [WindowInfo] {
        windows.compactMap { classify($0, screens: screens) }
    }
}
