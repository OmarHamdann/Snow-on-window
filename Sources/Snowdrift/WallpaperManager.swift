import AppKit
import SnowCore

/// The real desktop: asks macOS which picture a screen shows, and changes it.
///
/// macOS needs no permission for either. It keeps a wallpaper for each Space and only lets an app
/// change the one in view, which is why `WallpaperManager` looks again whenever the Space changes.
final class SystemDesktop: WallpaperDesktop {
    private let library: WallpaperLibrary
    private let settings: Settings

    init(library: WallpaperLibrary, settings: Settings) {
        self.library = library
        self.settings = settings
    }

    @MainActor
    private static func screen(_ identifier: String) -> NSScreen? {
        NSScreen.screens.first { ScreenGeometry(screen: $0).identifier == identifier }
    }

    func wallpaper(onScreen identifier: String) -> URL? {
        MainActor.assumeIsolated {
            Self.screen(identifier).flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }
        }
    }

    func setWallpaper(_ url: URL, onScreen identifier: String) -> Bool {
        MainActor.assumeIsolated {
            guard let screen = Self.screen(identifier) else { return false }
            let workspace = NSWorkspace.shared

            var options: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
            if library.contains(url) {
                // About to cover the user's picture: note how it was fitted, so it can go back the same way.
                if let current = workspace.desktopImageURL(for: screen), !library.contains(current),
                   let fit = workspace.desktopImageOptions(for: screen) {
                    let scaling = (fit[.imageScaling] as? NSNumber)?.intValue ?? Int(NSImageScaling.scaleProportionallyUpOrDown.rawValue)
                    let clipping = (fit[.allowClipping] as? NSNumber)?.boolValue ?? true
                    var fits = settings.originalWallpaperFits
                    fits[identifier] = [scaling, clipping ? 1 : 0]
                    settings.originalWallpaperFits = fits
                }
                // A painting always fills the screen.
                options[.imageScaling] = NSNumber(value: NSImageScaling.scaleProportionallyUpOrDown.rawValue)
                options[.allowClipping] = NSNumber(value: true)
            } else if let fit = settings.originalWallpaperFits[identifier], fit.count == 2 {
                options[.imageScaling] = NSNumber(value: fit[0])
                options[.allowClipping] = NSNumber(value: fit[1] != 0)
            }

            do {
                try workspace.setDesktopImageURL(url, for: screen, options: options)
                return true
            } catch {
                NSLog("Snowdrift: could not set the wallpaper: %@", String(describing: error))
                return false
            }
        }
    }
}

/// Testing aid: reads the real wallpaper but only pretends to change it, saying what it would have done.
final class DryRunDesktop: WallpaperDesktop {
    private let real: WallpaperDesktop
    private var pretend: [String: URL] = [:]

    init(reading real: WallpaperDesktop) {
        self.real = real
    }

    func wallpaper(onScreen identifier: String) -> URL? {
        pretend[identifier] ?? real.wallpaper(onScreen: identifier)
    }

    func setWallpaper(_ url: URL, onScreen identifier: String) -> Bool {
        pretend[identifier] = url
        let place = url.deletingLastPathComponent().lastPathComponent
        FileHandle.standardError.write(Data("[wallpaper dry run] would show \(place)/\(url.lastPathComponent)\n".utf8))
        return true
    }
}

/// Keeps the desktop picture in step with the weather, when the user has asked for that.
///
/// The paintings are made the first time they are needed, at each screen's own size, and kept in
/// the app's folder in Application Support. The user's own wallpaper is remembered before the
/// first painting goes up, and put back when the option is switched off, when the weather is
/// switched off, and when the app quits.
@MainActor
final class WallpaperManager {
    private let settings: Settings
    private let library: WallpaperLibrary
    private let desktop: WallpaperDesktop
    private let switcher: WallpaperSwitcher
    /// Paintings being made right now, so the same one is not started twice.
    private var inProgress = Set<URL>()
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []

    init(settings: Settings) {
        self.settings = settings
        let environment = ProcessInfo.processInfo.environment

        // Testing aid: SNOWDRIFT_SUPPORT_DIR keeps the paintings somewhere other than Application Support.
        let directory: URL
        if let override = environment["SNOWDRIFT_SUPPORT_DIR"] {
            directory = URL(fileURLWithPath: override, isDirectory: true).appendingPathComponent("Wallpapers", isDirectory: true)
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            directory = WallpaperLibrary.defaultDirectory(inApplicationSupport: support)
        }
        library = WallpaperLibrary(directory: directory)

        let system = SystemDesktop(library: library, settings: settings)
        // Testing aid: SNOWDRIFT_WALLPAPER_DRY_RUN=1 goes through every step except changing the real wallpaper.
        desktop = environment["SNOWDRIFT_WALLPAPER_DRY_RUN"] == "1" ? DryRunDesktop(reading: system) : system
        switcher = WallpaperSwitcher(desktop: desktop, library: library, originals: settings.originalWallpapers)
        switcher.onOriginalsChange = { [settings] originals in settings.originalWallpapers = originals }
    }

    func start() {
        observe(NotificationCenter.default, Settings.didChangeNotification, object: settings)
        observe(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification)
        // Each Space has its own wallpaper, and only the one in view can be changed.
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification)
        reconcile()
    }

    /// The app is quitting: put the user's own pictures back.
    func stop() {
        observers.forEach { $0.center.removeObserver($0.token) }
        observers.removeAll()
        switcher.reconcile(screens: screens().map(\.identifier), wanted: [:])
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, object: AnyObject? = nil) {
        let token = center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reconcile() }
        }
        observers.append((center, token))
    }

    private func screens() -> [(identifier: String, pixelSize: CGSize)] {
        NSScreen.screens.map { screen in
            (ScreenGeometry(screen: screen).identifier,
             WallpaperLibrary.pixelSize(points: screen.frame.size, scale: screen.backingScaleFactor))
        }
    }

    /// Works out which painting each screen should show, starts painting any that do not exist yet,
    /// and lets the switcher put up or take down whatever needs it.
    private func reconcile() {
        let all = screens()
        var wanted: [String: URL] = [:]
        // Screens whose painting is still being made. They are left exactly as they are until it is
        // ready, so the old picture does not flash up between one painting and the next.
        var waiting = Set<String>()

        if settings.changesWallpaper, settings.isEnabled {
            let effect = settings.effect
            for screen in all where settings.isScreenEnabled(screen.identifier) {
                let url = library.fileURL(for: effect, pixelSize: screen.pixelSize)
                if FileManager.default.fileExists(atPath: url.path) {
                    wanted[screen.identifier] = url
                } else {
                    waiting.insert(screen.identifier)
                    paint(effect, pixelSize: screen.pixelSize, to: url)
                }
            }
        }
        let ready = all.map(\.identifier).filter { !waiting.contains($0) }
        switcher.reconcile(screens: ready, wanted: wanted)
    }

    /// Paints one wallpaper in the background and comes back to put it up when it is ready.
    private func paint(_ effect: EffectKind, pixelSize: CGSize, to url: URL) {
        guard !inProgress.contains(url) else { return }
        inProgress.insert(url)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let saved = WallpaperPainter.paint(effect, pixelSize: pixelSize).map { WallpaperPainter.write($0, to: url) } ?? false
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.inProgress.remove(url)
                    // If it could not be saved there is nothing to show; leave the desktop as it is.
                    if saved { self.reconcile() }
                }
            }
        }
    }
}
