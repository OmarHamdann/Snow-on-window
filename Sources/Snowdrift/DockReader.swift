import AppKit
import SnowCore

/// Reads what macOS will tell any app about the Dock, with no permission needed.
///
/// Three sources: how much of the screen's edge the Dock takes up (from the screen's usable area),
/// the Dock's own settings (icon size, side, auto-hide), and how many apps are kept in it or open.
/// Only numbers and app identifiers are read, and none of it leaves the Mac. The Dock's exact
/// outline would need Accessibility access, which this app does not ask for; `DockEstimator` works
/// from these numbers instead.
@MainActor
enum DockReader {
    /// The Dock as it sits on `screen`, or `nil` if it is not on that screen.
    static func describe(on screen: NSScreen) -> DockDescription? {
        let frame = screen.frame
        let visible = screen.visibleFrame
        let bottom = visible.minY - frame.minY
        let left = visible.minX - frame.minX
        let right = frame.maxX - visible.maxX

        let settings = UserDefaults(suiteName: "com.apple.dock")
        let edge: DockDescription.Edge
        switch settings?.string(forKey: "orientation") {
        case "left": edge = .left
        case "right": edge = .right
        default: edge = .bottom
        }
        let thickness: CGFloat
        switch edge {
        case .bottom: thickness = bottom
        case .left: thickness = left
        case .right: thickness = right
        }
        // No strip is taken out of this screen's edge: the Dock is hidden, or on another display.
        guard thickness > 0 else { return nil }

        let keptApps = settings?.array(forKey: "persistent-apps") ?? []
        let keptFolders = settings?.array(forKey: "persistent-others") ?? []
        let recentApps = settings?.array(forKey: "recent-apps") ?? []
        let showsRecents = settings?.object(forKey: "show-recents") as? Bool ?? true

        // Open apps that are not kept in the Dock get a tile of their own while they run.
        let keptIdentifiers = Set(keptApps.compactMap { entry -> String? in
            let tile = (entry as? [String: Any])?["tile-data"] as? [String: Any]
            return tile?["bundle-identifier"] as? String
        })
        let runningNotKept = NSWorkspace.shared.runningApplications.filter { app in
            guard app.activationPolicy == .regular, let identifier = app.bundleIdentifier else { return false }
            return identifier != "com.apple.finder" && !keptIdentifiers.contains(identifier)
        }.count

        let count = DockEstimator.tiles(
            keptApps: keptApps.count,
            keptFolders: keptFolders.count,
            runningAppsNotKept: runningNotKept,
            recentApps: recentApps.count,
            showsRecents: showsRecents
        )
        let tileSize = settings?.object(forKey: "tilesize") as? Double ?? 48

        return DockDescription(
            edge: edge,
            isAutoHidden: settings?.bool(forKey: "autohide") ?? false,
            tileSize: CGFloat(tileSize),
            tileCount: count.tiles,
            separatorCount: count.separators,
            thickness: thickness
        )
    }
}
