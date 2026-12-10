import AppKit

/// Entry point. Menu-bar-only app: no Dock icon, no main window.
@main
enum SnowdriftApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared

        // A second copy would stack another overlay on every screen. The one exception is a copy
        // started for testing with its own settings store (SNOWDRIFT_DEFAULTS_SUITE), which may run
        // beside the real one without touching its settings.
        let isTestCopy = ProcessInfo.processInfo.environment["SNOWDRIFT_DEFAULTS_SUITE"] != nil
        if !isTestCopy, let bundleID = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).count > 1 {
            return
        }

        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}
