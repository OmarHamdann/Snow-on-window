import AppKit

/// Entry point. Menu-bar-only app: no Dock icon, no main window.
@main
enum SnowdriftApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared

        // A second copy would stack another overlay on every screen.
        if let bundleID = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).count > 1 {
            return
        }

        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}
