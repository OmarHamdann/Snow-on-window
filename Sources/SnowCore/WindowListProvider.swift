import CoreGraphics
import Foundation

/// Source of the raw, unfiltered window list, ordered front to back.
public protocol WindowListProviding {
    func currentWindows() -> [WindowInfo]
}

/// Reads window geometry from the window server with `CGWindowListCopyWindowInfo`.
///
/// This is the only place the app asks the system about other apps' windows.
/// It reads the window number, owner PID, layer, bounds and alpha. It never
/// reads `kCGWindowName` and never captures window contents, so macOS shows no
/// permission prompt for it.
public struct CGWindowListProvider: WindowListProviding {
    public init() {}

    public func currentWindows() -> [WindowInfo] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let entries = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as NSArray? else {
            return []
        }

        // The list is read as-is rather than converted to Swift dictionaries: only five values per
        // window are needed, and converting everything roughly doubles the cost of each poll.
        var windows: [WindowInfo] = []
        windows.reserveCapacity(entries.count)
        for case let entry as NSDictionary in entries {
            guard let number = entry[kCGWindowNumber] as? NSNumber,
                  let boundsDictionary = entry[kCGWindowBounds] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary)
            else { continue }

            let pid = (entry[kCGWindowOwnerPID] as? NSNumber)?.int32Value ?? 0
            let layer = (entry[kCGWindowLayer] as? NSNumber)?.intValue ?? 0
            let alpha = (entry[kCGWindowAlpha] as? NSNumber)?.doubleValue ?? 1

            windows.append(WindowInfo(
                id: number.uint32Value,
                ownerPID: pid,
                layer: layer,
                bounds: bounds,
                alpha: alpha
            ))
        }
        return windows
    }

    /// Where one window is at this instant, in global display coordinates, or nil if it is gone.
    ///
    /// The whole list is read too seldom to keep anything drawn on a window while the window is
    /// being dragged, so for those few seconds the one window is asked about in every frame.
    /// This reads its bounds and nothing else.
    public func bounds(of window: WindowID) -> CGRect? {
        guard let entries = CGWindowListCopyWindowInfo([.optionIncludingWindow], window) as NSArray? else {
            return nil
        }
        for case let entry as NSDictionary in entries {
            guard (entry[kCGWindowNumber] as? NSNumber)?.uint32Value == window,
                  let boundsDictionary = entry[kCGWindowBounds] as? NSDictionary else { continue }
            return CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary)
        }
        return nil
    }
}
