import AppKit
import SnowCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppDelegate.makeSettings()
    private var overlays: OverlayManager?
    private var menuBar: MenuBarController?
    private var wallpapers: WallpaperManager?
    private var settingsWindow: SettingsWindowController?
    private var languageObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The language comes first: everything made below takes its words from it.
        Localizer.shared.use(settings.language)
        languageObserver = NotificationCenter.default.addObserver(
            forName: Settings.didChangeNotification, object: settings, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Localizer.shared.use(self.settings.language)
            }
        }

        let overlays = OverlayManager(settings: settings)
        let winter = WinterMenuActions(
            isSnowing: { [weak overlays] in overlays?.isSnowing ?? false },
            snowmanCount: { [weak overlays] in overlays?.snowmanCount ?? 0 },
            addSnowman: { [weak overlays] in overlays?.addSnowman() },
            removeAllSnowmen: { [weak overlays] in overlays?.removeAllSnowmen() },
            sendSnowplough: { [weak overlays] in overlays?.sendSnowplough() },
            sendSleigh: { [weak overlays] in overlays?.sendSleigh() }
        )
        let settingsWindow = SettingsWindowController(
            settings: settings,
            status: { [weak overlays] in overlays?.status ?? .unavailable },
            winter: winter
        )
        let menuBar = MenuBarController(
            settings: settings,
            status: { [weak overlays] in overlays?.status ?? .unavailable },
            winter: winter,
            openSettings: { [weak settingsWindow] in settingsWindow?.show() }
        )
        overlays.onStatusChange = { [weak menuBar, weak settingsWindow] in
            menuBar?.refresh()
            settingsWindow?.statusDidChange()
        }
        overlays.onDebugCommand = { [weak self] command in self?.handleDebugCommand(command) ?? false }
        self.overlays = overlays
        self.menuBar = menuBar
        self.settingsWindow = settingsWindow
        NSApp.mainMenu = makeMainMenu()
        overlays.start()

        let wallpapers = WallpaperManager(settings: settings)
        self.wallpapers = wallpapers
        wallpapers.start()
    }

    /// Testing aid: SNOWDRIFT_DEFAULTS_SUITE=name keeps settings in a separate store, so trying
    /// things out never touches the real preferences.
    private static func makeSettings() -> Settings {
        if let suite = ProcessInfo.processInfo.environment["SNOWDRIFT_DEFAULTS_SUITE"],
           let defaults = UserDefaults(suiteName: suite) {
            return Settings(defaults: defaults)
        }
        return Settings()
    }

    /// The app has no menu bar of its own to look at, but while its settings window is in front the
    /// usual keys should still work: Command-W to close it, Command-Q to quit. Those keys are
    /// looked up in this menu, which is never shown.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let settingsItem = NSMenuItem(
            title: L10n.text("menu.settings", "Settings…"), action: #selector(showSettings), keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(NSMenuItem(
            title: L10n.text("menu.quit", "Quit Snowdrift"),
            action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
        ))
        appItem.submenu = appMenu
        main.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu()
        fileMenu.addItem(NSMenuItem(
            title: L10n.text("menu.closeWindow", "Close Window"),
            action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"
        ))
        fileItem.submenu = fileMenu
        main.addItem(fileItem)
        return main
    }

    @objc private func showSettings() {
        settingsWindow?.show()
    }

    /// Developer aid: the `SNOWDRIFT_SWITCH` commands about language, the menu and the settings window.
    private func handleDebugCommand(_ command: String) -> Bool {
        func say(_ line: String) {
            FileHandle.standardError.write(Data((line + "\n").utf8))
        }
        let parts = command.split(separator: "=").map(String.init)

        switch parts.first {
        case "language" where parts.count == 2:
            let choice: AppLanguage.Preference? = ["ar": .arabic, "en": .english, "system": .system][parts[1]]
            if let choice { settings.language = choice }
            say("language: asked for \(parts[1]), using \(Localizer.shared.language.rawValue)")
            return true
        case "menu":
            menuBar?.debugLines().forEach(say)
            return true
        case "settings" where parts.count == 1:
            settingsWindow?.show()
            return true
        case "settings" where parts[1] == "close":
            settingsWindow?.close()
            return true
        case "settings" where parts[1] == "shot":
            guard let folder = ProcessInfo.processInfo.environment["SNOWDRIFT_SNAPSHOT_DIR"],
                  let shot = settingsWindow?.debugSnapshot() else {
                say("settings: no picture (is SNOWDRIFT_SNAPSHOT_DIR set?)")
                return true
            }
            let directory = URL(fileURLWithPath: folder, isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let name = "settings-\(Localizer.shared.language.rawValue).png"
            DebugTools.writePNG(shot.image, to: directory.appendingPathComponent(name), backdrop: shot.backdrop)
            say("settings: saved \(name), \(shot.image.width)x\(shot.image.height)")
            return true
        default:
            return false
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        overlays?.stop()
        wallpapers?.stop()
    }
}
