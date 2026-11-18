import AppKit

/// One screen's frame in the two coordinate systems the app has to bridge, and how to tell it from other screens.
///
/// AppKit places screens with the origin at the bottom-left of the primary
/// display and y growing upward. The window server reports window bounds with
/// the origin at the top-left of the primary display and y growing downward.
struct ScreenGeometry: Equatable {
    /// AppKit coordinates; used to position the overlay window.
    let frame: CGRect
    /// Global display coordinates; the space window bounds are reported in.
    let displayFrame: CGRect
    /// Height of the menu bar on this screen (0 when it is hidden or on another display).
    let topInset: CGFloat
    /// The system's own identifier for the display. It stays the same when the display is
    /// unplugged and plugged back in, so a per-screen choice is remembered.
    let identifier: String
    /// The display's name as the system shows it, for the menu.
    let name: String

    init(screen: NSScreen) {
        frame = screen.frame
        topInset = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
        name = screen.localizedName

        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            let displayID = CGDirectDisplayID(number.uint32Value)
            displayFrame = CGDisplayBounds(displayID)
            if let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() {
                identifier = CFUUIDCreateString(nil, uuid) as String
            } else {
                identifier = "display-\(number.uint32Value)"
            }
        } else {
            let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
            displayFrame = CGRect(
                x: screen.frame.minX,
                y: primaryHeight - screen.frame.maxY,
                width: screen.frame.width,
                height: screen.frame.height
            )
            identifier = screen.localizedName
        }
    }

    static func allDisplayFrames() -> [CGRect] {
        NSScreen.screens.map { ScreenGeometry(screen: $0).displayFrame }
    }
}
