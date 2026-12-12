import AppKit
import SnowCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppDelegate.makeSettings()
    private var overlays: OverlayManager?
    private var menuBar: MenuBarController?
    private var wallpapers: WallpaperManager?
    private var settingsWindow: SettingsWindowController?
    private var almanacWindow: AlmanacWindowController?
    private var languageObserver: NSObjectProtocol?
    private let hotKeys = HotKeys()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The language comes first: everything made below takes its words from it.
        Localizer.shared.use(settings.language)
        languageObserver = NotificationCenter.default.addObserver(
            forName: Settings.didChangeNotification, object: settings, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Localizer.shared.use(self.settings.language)
                self.updateHotKeys()
            }
        }

        let overlays = OverlayManager(settings: settings)
        let winter = WinterMenuActions(
            isSnowing: { [weak overlays] in overlays?.isSnowing ?? false },
            snowmanCount: { [weak overlays] in overlays?.snowmanCount ?? 0 },
            perform: { [weak overlays] action in
                // Chosen with its keys while the menu is open, it is the shortcut, and goes where
                // the pointer is. Chosen with the mouse, the pointer is up at the menu.
                let byKey = NSApp.currentEvent?.type == .keyDown
                overlays?.perform(action, at: byKey ? NSEvent.mouseLocation : nil)
            },
            removeAllSnowmen: { [weak overlays] in overlays?.removeAllSnowmen() },
            penguinCount: { [weak overlays] in overlays?.penguinCount ?? 0 },
            canAddPenguin: { [weak overlays] in overlays?.canAddPenguin ?? false },
            removeAllPenguins: { [weak overlays] in overlays?.removeAllPenguins() },
            play: { [weak overlays] command in overlays?.perform(command) },
            canPlay: { [weak overlays] command in overlays?.canPerform(command) ?? false },
            canSendFlyBy: { [weak overlays] in overlays?.canSendFlyBy ?? false },
            canSavePostcard: { [weak overlays] in overlays?.canSavePostcard ?? false },
            chooseScene: { [weak overlays] scene in overlays?.choose(scene) }
        )
        let hotKeys = hotKeys
        let settingsWindow = SettingsWindowController(
            settings: settings,
            status: { [weak overlays] in overlays?.status ?? .unavailable },
            winter: winter,
            weather: overlays.realWeather,
            shortcutProblems: { ShortcutAction.allCases.filter { hotKeys.refused[$0] != nil } }
        )
        let almanacWindow = AlmanacWindowController(
            almanac: { [weak overlays] in overlays?.almanac ?? Almanac() },
            tonight: { [weak overlays] in overlays?.skyLine },
            coming: { [weak overlays] in overlays?.skyComing ?? [] },
            clear: { [weak overlays] in overlays?.clearAlmanac() }
        )
        overlays.onAlmanacChange = { [weak almanacWindow] in almanacWindow?.almanacDidChange() }
        let menuBar = MenuBarController(
            settings: settings,
            status: { [weak overlays] in overlays?.status ?? .unavailable },
            winter: winter,
            weather: overlays.realWeather,
            openSettings: { [weak settingsWindow] in settingsWindow?.show() },
            openAlmanac: { [weak almanacWindow] in almanacWindow?.show() },
            skyLine: { [weak overlays] in overlays?.skyLine }
        )
        overlays.onStatusChange = { [weak self, weak menuBar, weak settingsWindow] in
            // First, so the settings window is told of any shortcut macOS would not hand over.
            self?.updateHotKeys()
            menuBar?.refresh()
            settingsWindow?.statusDidChange()
        }
        hotKeys.onPress = { [weak overlays] action in
            // Snowballs and snowmen go where the pointer is.
            overlays?.perform(action, at: NSEvent.mouseLocation)
        }
        overlays.onDebugCommand = { [weak self] command in self?.handleDebugCommand(command) ?? false }
        self.overlays = overlays
        self.menuBar = menuBar
        self.settingsWindow = settingsWindow
        self.almanacWindow = almanacWindow
        NSApp.mainMenu = makeMainMenu()
        overlays.start()
        updateHotKeys()

        let wallpapers = WallpaperManager(settings: settings)
        self.wallpapers = wallpapers
        // While real weather is matched, the paintings keep the town's real sunrise and sunset.
        wallpapers.sunTimes = overlays.sunTimes
        overlays.onSunTimesChange = { [weak wallpapers] sun in wallpapers?.sunTimes = sun }
        wallpapers.start()
    }

    /// Registers the keyboard shortcuts that can do something just now: the one that switches the
    /// weather on and off whenever shortcuts are wanted, and the winter ones only while it snows,
    /// so that their keys are left to other apps the rest of the time.
    private func updateHotKeys() {
        var wanted: Set<ShortcutAction> = []
        if settings.keyboardShortcuts, let overlays {
            let snowing = overlays.isSnowing
            wanted = Set(ShortcutAction.allCases.filter { !$0.needsSnow || snowing })
        }
        hotKeys.set(wanted, modifiers: settings.shortcutKeys)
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
        case "sky" where parts.count == 2, "moon" where parts.count == 2:
            // "sky=dusk" paints the wallpaper as at dusk whatever the clock says (dawn, day, dusk,
            // night; "sky=clock" goes back to the clock), and "moon=14" gives the night its moon:
            // 0 is new, 14 full.
            guard let wallpapers else { return true }
            let southern = Hemisphere.isSouthern(regionCode: Locale.current.region?.identifier)
            let now = SkyLook.at(Date(), calendar: .current, southern: southern)
            var look = wallpapers.debugSky ?? now
            if parts[0] == "moon" {
                look.moonStep = ((Int(parts[1]) ?? 0) % MoonPhase.steps + MoonPhase.steps) % MoonPhase.steps
                wallpapers.debugSky = look
            } else if let part = DayPart(rawValue: parts[1]) {
                look.part = part
                wallpapers.debugSky = look
            } else {
                wallpapers.debugSky = nil
            }
            let shown = wallpapers.debugSky
            say("sky: \(shown.map { "\($0.part.rawValue), moon \($0.moonStep) of \(MoonPhase.steps)" } ?? "by the clock: \(now.part.rawValue), moon \(now.moonStep) of \(MoonPhase.steps)")")
            return true
        case "hotkeys":
            hotKeys.debugLines().forEach(say)
            return true
        case "quit" where parts.count == 1:
            // As Quit in the menu does it, so that what is kept on quitting is kept.
            say("quit: quitting")
            NSApp.terminate(nil)
            return true
        case "hotkey" where parts.count == 2:
            // "hotkey=throwSnowball": as if its keys had been pressed, with the pointer where it is.
            guard let action = ShortcutAction(rawValue: parts[1]) else {
                say("hotkey \(parts[1]): no such shortcut")
                return true
            }
            hotKeys.debugPress(action)
            say("hotkey \(parts[1]): pressed")
            return true
        case "find" where parts.count == 2:
            // "find=Berlin": the settings window searches for that town, as though it had been
            // typed there. It goes on the internet unless SNOWDRIFT_PLACES_FILE gives the answer.
            settingsWindow?.debugFind(parts[1])
            say("find: looking for \(parts[1])")
            return true
        case "almanac" where parts.count == 2 && parts[1] == "show":
            almanacWindow?.show()
            return true
        case "almanac" where parts.count == 2 && parts[1] == "close":
            almanacWindow?.close()
            return true
        case "almanac" where parts.count == 2 && parts[1] == "shot":
            guard let folder = ProcessInfo.processInfo.environment["SNOWDRIFT_SNAPSHOT_DIR"],
                  let shot = almanacWindow?.debugSnapshot() else {
                say("almanac: no picture (is SNOWDRIFT_SNAPSHOT_DIR set?)")
                return true
            }
            let directory = URL(fileURLWithPath: folder, isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let name = "almanac-\(Localizer.shared.language.rawValue).png"
            DebugTools.writePNG(shot.image, to: directory.appendingPathComponent(name), backdrop: shot.backdrop)
            say("almanac: saved \(name), \(shot.image.width)x\(shot.image.height)")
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
        hotKeys.stop()
        overlays?.stop()
        wallpapers?.stop()
    }
}
