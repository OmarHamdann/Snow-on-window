import CoreGraphics
import Foundation

/// A postcard: a picture of the weather as the app has drawn it, mounted on a white card.
///
/// Nothing in it comes from the screen. The backdrop is the app's own painting; where a window
/// is there is a blank pane, because the app knows where windows are and how big they are and
/// nothing else about them; and the weather is drawn over both from the app's own layers.
public enum Postcard {
    /// How much of the card shows round the picture, in points.
    public static let margin: CGFloat = 16
    /// The wider strip of card under the picture, where the caption is written.
    public static let foot: CGFloat = 46

    /// The size of the whole card, for a picture the size of a screen.
    public static func cardSize(forPicture size: CGSize) -> CGSize {
        CGSize(width: size.width + margin * 2, height: size.height + margin + foot)
    }

    /// Where the bottom-left corner of the picture is on its card, with y pointing up.
    public static let pictureOrigin = CGPoint(x: margin, y: foot)

    /// Where a window is, to be drawn as a pane with nothing in it.
    public struct Pane: Equatable, Sendable {
        /// In points, from the bottom-left corner of the screen, y up.
        public var frame: CGRect
        /// A desktop widget, which has rounder corners than a window and no buttons.
        public var isWidget: Bool

        public init(frame: CGRect, isWidget: Bool = false) {
            self.frame = frame
            self.isWidget = isWidget
        }
    }

    /// The windows on one screen as panes, the one furthest back first, so that drawn in
    /// that order each lies over those behind it.
    /// - Parameters:
    ///   - windows: Front to back, in global display coordinates (y down).
    ///   - screen: The screen in the same coordinates.
    public static func panes(for windows: [WindowInfo], on screen: CGRect) -> [Pane] {
        windows.reversed().compactMap { window in
            let bounds = window.bounds
            guard bounds.width >= 24, bounds.height >= 24, bounds.intersects(screen) else { return nil }
            return Pane(
                frame: CGRect(
                    x: bounds.minX - screen.minX, y: screen.maxY - bounds.maxY,
                    width: bounds.width, height: bounds.height
                ),
                isWidget: window.kind == .widget
            )
        }
    }

    /// The name a postcard made at `date` is saved under, without its ending: the day and the
    /// time to the second, in an order that sorts by when it was made.
    public static func name(at date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(
            format: "Snowdrift %04d-%02d-%02d at %02d.%02d.%02d",
            parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0
        )
    }

    /// A name nothing is saved under yet: `name` itself, or with a number after it.
    /// - Parameter isTaken: Whether something is already saved under a name.
    public static func freeName(_ name: String, isTaken: (String) -> Bool) -> String {
        guard isTaken(name) else { return name }
        var number = 2
        while isTaken("\(name) \(number)"), number < 10_000 { number += 1 }
        return "\(name) \(number)"
    }

    /// Where postcards are kept: a folder of the app's own, beside its paintings.
    public static func defaultDirectory(inApplicationSupport support: URL) -> URL {
        support.appendingPathComponent("Snowdrift", isDirectory: true)
            .appendingPathComponent("Postcards", isDirectory: true)
    }
}
