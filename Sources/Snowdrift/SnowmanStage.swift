import AppKit
import SnowCore

/// A panel that can be dragged about without ever taking focus from the app being used.
private final class SnowmanPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // Let it be dragged anywhere, including partly off a screen edge.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// The picture of a snowman. A right-click offers to take it away.
private final class SnowmanView: NSView {
    var onRemove: (() -> Void)?

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        menu.userInterfaceLayoutDirection = Localizer.shared.layoutDirection
        let item = NSMenuItem(
            title: L10n.text("snowman.remove", "Remove Snowman"), action: #selector(remove), keyEquivalent: ""
        )
        item.target = self
        menu.addItem(item)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func remove() {
        onRemove?()
    }

    // A click on a snowman moves the snowman; it does not first have to "activate" anything.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The snowmen standing on the desktop.
///
/// Each one is a small window of its own that sits on the desktop, behind every app window, like a
/// widget. That is what lets it be picked up and dragged with the mouse while the weather overlay
/// in front stays click-through. Where each one stands is saved in the app's settings.
@MainActor
final class SnowmanStage {
    private let settings: Settings
    private var panels: [String: SnowmanPanel] = [:]
    private var moveObservers: [String: NSObjectProtocol] = [:]
    private var isVisible = false
    private var hidesFromScreenCapture: Bool

    init(settings: Settings) {
        self.settings = settings
        hidesFromScreenCapture = settings.hidesFromScreenCapture
    }

    /// How many snowmen are standing.
    var count: Int { settings.snowmen.count }

    /// Shows or hides every snowman. They are winter characters, so they are out only while it snows.
    func setVisible(_ visible: Bool) {
        isVisible = visible
        sync()
    }

    /// Stands a new snowman on the main screen, just above the Dock, ready to be dragged anywhere.
    func addSnowman() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let size = Artwork.snowmanSize
        let area = screen.visibleFrame
        let x = area.midX - size.width / 2 + .random(in: -min(260, area.width / 3)...min(260, area.width / 3))
        var all = settings.snowmen
        all.append(PlacedCharacter(
            x: Double(x), y: Double(area.minY + 2),
            variant: Int.random(in: 0..<Artwork.snowmanVariants)
        ))
        settings.snowmen = all
        sync()
    }

    func removeAll() {
        settings.snowmen = []
        sync()
    }

    /// Makes the windows on screen match the saved snowmen.
    func sync() {
        let saved = isVisible ? settings.snowmen : []
        let wanted = Set(saved.map(\.id))

        for (id, panel) in panels where !wanted.contains(id) {
            if let observer = moveObservers.removeValue(forKey: id) {
                NotificationCenter.default.removeObserver(observer)
            }
            panel.orderOut(nil)
            panel.close()
            panels[id] = nil
        }

        let screens = NSScreen.screens.map(\.frame)
        for snowman in saved where panels[snowman.id] == nil {
            // If the screen it stood on has gone, it comes back into view on the nearest one.
            let origin = PlacedCharacter.visibleOrigin(for: snowman.origin, size: Artwork.snowmanSize, screens: screens)
            panels[snowman.id] = makePanel(for: snowman, at: origin)
        }
        if hidesFromScreenCapture != settings.hidesFromScreenCapture {
            hidesFromScreenCapture = settings.hidesFromScreenCapture
            panels.values.forEach { $0.sharingType = hidesFromScreenCapture ? .none : .readOnly }
        }
    }

    func close() {
        isVisible = false
        sync()
    }

    private func makePanel(for snowman: PlacedCharacter, at origin: CGPoint) -> SnowmanPanel {
        let size = Artwork.snowmanSize
        let panel = SnowmanPanel(
            contentRect: NSRect(origin: origin, size: size),
            // Non-activating: dragging a snowman never pulls focus away from the app in use.
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = false
        panel.isMovableByWindowBackground = true
        panel.animationBehavior = .none
        panel.isExcludedFromWindowsMenu = true
        // On the desktop: above the wallpaper, icons and widgets, below every app window.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.sharingType = hidesFromScreenCapture ? .none : .readOnly

        let view = SnowmanView(frame: NSRect(origin: .zero, size: size))
        let id = snowman.id
        view.onRemove = { [weak self] in self?.remove(id) }
        let picture = CALayer()
        picture.contents = Artwork.snowman(variant: snowman.variant)
        picture.frame = CGRect(origin: .zero, size: size)
        // Rocks very slightly about its feet. The system runs this; it costs the app nothing.
        picture.anchorPoint = CGPoint(x: 0.5, y: 0.06)
        picture.position = CGPoint(x: size.width / 2, y: size.height * 0.06)
        let sway = CABasicAnimation(keyPath: "transform.rotation.z")
        sway.fromValue = -0.022
        sway.toValue = 0.022
        sway.duration = 3.2 + Double(abs(snowman.variant % 3)) * 0.5
        sway.autoreverses = true
        sway.repeatCount = .infinity
        sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        picture.add(sway, forKey: "sway")

        let host = CALayer()
        host.addSublayer(picture)
        view.layer = host
        view.wantsLayer = true
        panel.contentView = view

        // Remember where it is put down.
        moveObservers[id] = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { [weak self, weak panel] _ in
            MainActor.assumeIsolated {
                guard let self, let panel else { return }
                self.savePosition(of: id, origin: panel.frame.origin)
            }
        }

        panel.orderFrontRegardless()
        return panel
    }

    private func savePosition(of id: String, origin: CGPoint) {
        var all = settings.snowmen
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        guard all[index].x != Double(origin.x) || all[index].y != Double(origin.y) else { return }
        all[index].x = Double(origin.x)
        all[index].y = Double(origin.y)
        settings.snowmen = all
    }

    private func remove(_ id: String) {
        settings.snowmen = settings.snowmen.filter { $0.id != id }
        sync()
    }
}
