import AppKit
import SnowCore
import SwiftUI

/// The settings window: made the first time it is asked for, then kept and shown again.
@MainActor
final class SettingsWindowController: NSObject {
    private let model: SettingsModel
    private var window: NSWindow?
    private var observer: NSObjectProtocol?

    init(
        settings: Settings,
        status: @escaping () -> OverlayManager.Status,
        winter: WinterMenuActions,
        weather: RealWeatherService,
        shortcutProblems: @escaping () -> [ShortcutAction]
    ) {
        model = SettingsModel(
            settings: settings, status: status, actions: winter, weather: weather, shortcutProblems: shortcutProblems
        )
        super.init()
        observer = NotificationCenter.default.addObserver(
            forName: Localizer.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.window?.title = Self.title }
        }
    }

    private static var title: String { L10n.text("settings.title", "Snowdrift Settings") }

    func show() {
        let window = self.window ?? makeWindow()
        model.refresh()
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
        // The app has no Dock icon and is rarely the active app, so make sure the window
        // really does come to the front where it can be seen.
        window.orderFrontRegardless()
        NSApp.activate()
    }

    func close() {
        window?.close()
    }

    /// The weather started, paused or resumed; the line under the app's name says which.
    func statusDidChange() {
        guard window?.isVisible == true else { return }
        model.statusDidChange()
    }

    private func makeWindow() -> NSWindow {
        let height: CGFloat = 660
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: SettingsView.width, height: height),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: true
        )
        window.title = Self.title
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView(model: model))
        // Fixed width; the height can be dragged, and the list scrolls when it does not all fit.
        window.contentMinSize = NSSize(width: SettingsView.width, height: 320)
        window.contentMaxSize = NSSize(width: SettingsView.width, height: 1900)
        window.setContentSize(NSSize(width: SettingsView.width, height: height))
        self.window = window
        return window
    }

    /// Developer aid: searches for a town as though its name had been typed and Find pressed.
    func debugFind(_ name: String) {
        model.townFinder.change()
        model.townFinder.query = name
        model.townFinder.find(with: model.weather)
    }

    /// Developer aid: a picture of the window's contents, tall enough to show all of it, drawn
    /// without putting the window on screen.
    func debugSnapshot() -> (image: CGImage, backdrop: CGColor)? {
        let window = self.window ?? makeWindow()
        model.refresh()
        let wasVisible = window.isVisible
        let oldSize = window.contentLayoutRect.size
        if !wasVisible { window.setContentSize(NSSize(width: SettingsView.width, height: 8000)) }
        defer { if !wasVisible { window.setContentSize(oldSize) } }

        guard let view = window.contentView else { return nil }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let image = bitmap.cgImage else { return nil }

        var backdrop = CGColor(gray: 0.93, alpha: 1)
        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            backdrop = NSColor.windowBackgroundColor.usingColorSpace(.sRGB)?.cgColor ?? backdrop
        }
        return (image, backdrop)
    }
}
