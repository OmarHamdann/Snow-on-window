import AppKit
import SnowCore

/// What the Winter Extras menu needs from the rest of the app.
struct WinterMenuActions {
    var isSnowing: () -> Bool
    var snowmanCount: () -> Int
    var addSnowman: () -> Void
    var removeAllSnowmen: () -> Void
    var sendSnowplough: () -> Void
    var sendSleigh: () -> Void
}

/// The menu bar icon and its menu: what the weather is doing, which weather, how much, and where.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let settings: Settings
    private let status: () -> OverlayManager.Status
    private let winter: WinterMenuActions
    private let openSettings: () -> Void
    private let winterItem = NSMenuItem()
    private let snowballsItem = NSMenuItem()
    private let autoPloughItem = NSMenuItem()
    private let sendPloughItem = NSMenuItem()
    private let sleighItem = NSMenuItem()
    private let sendSleighItem = NSMenuItem()
    private let addSnowmanItem = NSMenuItem()
    private let removeSnowmenItem = NSMenuItem()
    private let statusItem: NSStatusItem
    private let statusLine = NSMenuItem()
    private let toggleItem = NSMenuItem()
    private var effectItems: [EffectKind: NSMenuItem] = [:]
    private let intensitySlider = NSSlider()
    private let windSlider = NSSlider()
    private let rainbowItem = NSMenuItem()
    private let wallpaperItem = NSMenuItem()
    private let batteryItem = NSMenuItem()
    private let screensItem = NSMenuItem()
    private let settingsItem = NSMenuItem()
    private let quitItem = NSMenuItem()
    private let intensityLabel = NSTextField(labelWithString: "")
    private let windLabel = NSTextField(labelWithString: "")
    private var observers: [NSObjectProtocol] = []

    /// Width of the rows that hold a slider.
    private static let sliderRowWidth: CGFloat = 250

    init(
        settings: Settings,
        status: @escaping () -> OverlayManager.Status,
        winter: WinterMenuActions,
        openSettings: @escaping () -> Void
    ) {
        self.settings = settings
        self.status = status
        self.winter = winter
        self.openSettings = openSettings
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        statusItem.button?.image = Self.makeIcon()
        statusItem.button?.toolTip = "Snowdrift"
        statusItem.button?.setAccessibilityLabel("Snowdrift")

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        // A line of plain text saying what is happening and why; not clickable.
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())

        toggleItem.target = self
        toggleItem.action = #selector(toggleWeather)
        menu.addItem(toggleItem)
        menu.addItem(.separator())

        // Titles are filled in by `applyLanguage()`, so they can change with the language.
        for kind in EffectKind.allCases {
            let item = NSMenuItem(title: "", action: #selector(chooseEffect(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = kind.rawValue
            menu.addItem(item)
            effectItems[kind] = item
        }
        menu.addItem(.separator())

        menu.addItem(makeSliderItem(
            label: intensityLabel, slider: intensitySlider,
            range: Settings.intensityRange, action: #selector(intensityChanged)
        ))
        menu.addItem(makeSliderItem(
            label: windLabel, slider: windSlider,
            range: Settings.windRange, action: #selector(windChanged)
        ))
        // A notch in the middle of the wind slider marks "calm".
        windSlider.numberOfTickMarks = 3
        menu.addItem(.separator())

        rainbowItem.target = self
        rainbowItem.action = #selector(toggleRainbow)
        menu.addItem(rainbowItem)

        wallpaperItem.target = self
        wallpaperItem.action = #selector(toggleWallpaper)
        menu.addItem(wallpaperItem)

        batteryItem.target = self
        batteryItem.action = #selector(togglePauseOnBattery)
        menu.addItem(batteryItem)

        screensItem.submenu = NSMenu()
        menu.addItem(screensItem)

        winterItem.submenu = makeWinterMenu()
        menu.addItem(winterItem)
        menu.addItem(.separator())

        settingsItem.target = self
        settingsItem.action = #selector(showSettings)
        settingsItem.keyEquivalent = ","
        menu.addItem(settingsItem)

        quitItem.target = self
        quitItem.action = #selector(quit)
        quitItem.keyEquivalent = "q"
        menu.addItem(quitItem)
        statusItem.menu = menu

        observers.append(NotificationCenter.default.addObserver(
            forName: Settings.didChangeNotification, object: settings, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: Localizer.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyLanguage() }
        })
        applyLanguage()
    }

    /// Puts every title into the language in use and lays the menu out in that language's reading direction.
    func applyLanguage() {
        let direction = Localizer.shared.layoutDirection
        for menu in [statusItem.menu, screensItem.submenu, winterItem.submenu] {
            menu?.userInterfaceLayoutDirection = direction
        }

        for (kind, item) in effectItems { item.title = kind.localizedName }
        layoutSliderRow(
            label: intensityLabel, slider: intensitySlider,
            title: L10n.text("menu.intensity", "Intensity"), mirrorsSlider: true
        )
        // Wind is a real direction on the screen: dragging left always blows the weather to the left,
        // whichever way the language reads.
        layoutSliderRow(
            label: windLabel, slider: windSlider,
            title: L10n.text("menu.wind", "Wind"), mirrorsSlider: false
        )
        rainbowItem.title = L10n.text("menu.rainbow", "Rainbow After Rain")
        wallpaperItem.title = L10n.text("menu.wallpaper", "Change Wallpaper with the Weather")
        wallpaperItem.toolTip = L10n.text(
            "menu.wallpaper.tip",
            "Shows a painted wallpaper to match the weather. Your own wallpaper comes back when this is switched off."
        )
        batteryItem.title = L10n.text("menu.pauseOnBattery", "Pause on Battery")
        screensItem.title = L10n.text("menu.screens", "Screens")
        winterItem.title = L10n.text("menu.winter", "Winter Extras")
        snowballsItem.title = L10n.text("winter.snowballs", "Throw Snowballs on Click")
        autoPloughItem.title = L10n.text("winter.autoPlough", "Snowplough Clears the Dock")
        sendPloughItem.title = L10n.text("winter.sendPlough", "Send Snowplough Now")
        sleighItem.title = L10n.text("winter.sleigh", "Sleigh Fly-Bys")
        sendSleighItem.title = L10n.text("winter.sendSleigh", "Send Sleigh Now")
        addSnowmanItem.title = L10n.text("winter.addSnowman", "Add Snowman")
        removeSnowmenItem.title = L10n.text("winter.removeSnowmen", "Remove All Snowmen")
        settingsItem.title = L10n.text("menu.settings", "Settings…")
        quitItem.title = L10n.text("menu.quit", "Quit Snowdrift")
        refresh()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
        rebuildScreensMenu()
    }

    /// Brings the menu and icon in line with the settings and with what the weather is doing.
    func refresh() {
        let isOn = settings.isEnabled
        toggleItem.title = isOn
            ? L10n.text("menu.turnOff", "Turn Weather Off") : L10n.text("menu.turnOn", "Turn Weather On")
        for (kind, item) in effectItems {
            item.state = kind == settings.effect ? .on : .off
        }
        // Left alone while being dragged, so the knob does not fight the pointer.
        if intensitySlider.doubleValue != settings.intensity { intensitySlider.doubleValue = settings.intensity }
        if windSlider.doubleValue != settings.wind { windSlider.doubleValue = settings.wind }
        rainbowItem.state = settings.rainbowAfterRain ? .on : .off
        wallpaperItem.state = settings.changesWallpaper ? .on : .off
        batteryItem.state = settings.pausesOnBattery ? .on : .off

        // The extras belong to the snow, so the things that act at once are only offered while it snows.
        let snowing = winter.isSnowing()
        snowballsItem.state = settings.throwsSnowballs ? .on : .off
        autoPloughItem.state = settings.ploughsDockAutomatically ? .on : .off
        sleighItem.state = settings.sleighVisits ? .on : .off
        sendPloughItem.isEnabled = snowing
        sendSleighItem.isEnabled = snowing
        addSnowmanItem.isEnabled = snowing
        removeSnowmenItem.isEnabled = winter.snowmanCount() > 0
        statusLine.title = status().localizedDescription
        // A dimmed icon shows at a glance that the weather is off.
        statusItem.button?.appearsDisabled = !isOn
    }

    /// One entry per connected screen, ticked where the weather is on.
    private func rebuildScreensMenu() {
        guard let submenu = screensItem.submenu else { return }
        submenu.removeAllItems()
        for screen in NSScreen.screens {
            let geometry = ScreenGeometry(screen: screen)
            let item = NSMenuItem(title: geometry.name, action: #selector(toggleScreen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = geometry.identifier
            item.state = settings.isScreenEnabled(geometry.identifier) ? .on : .off
            submenu.addItem(item)
        }
    }

    private func makeWinterMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        func add(_ item: NSMenuItem, _ action: Selector) {
            item.target = self
            item.action = action
            menu.addItem(item)
        }

        add(snowballsItem, #selector(toggleSnowballs))
        menu.addItem(.separator())
        add(autoPloughItem, #selector(toggleAutoPlough))
        add(sendPloughItem, #selector(sendPlough))
        menu.addItem(.separator())
        add(sleighItem, #selector(toggleSleigh))
        add(sendSleighItem, #selector(sendSleigh))
        menu.addItem(.separator())
        add(addSnowmanItem, #selector(addSnowman))
        add(removeSnowmenItem, #selector(removeSnowmen))
        return menu
    }

    /// A menu row holding a label and a slider. `layoutSliderRow` gives the two their words and places.
    private func makeSliderItem(label: NSTextField, slider: NSSlider, range: ClosedRange<Double>, action: Selector) -> NSMenuItem {
        let row = NSView(frame: NSRect(x: 0, y: 0, width: Self.sliderRowWidth, height: 30))

        label.font = .menuFont(ofSize: 0)
        row.addSubview(label)

        slider.minValue = range.lowerBound
        slider.maxValue = range.upperBound
        slider.isContinuous = true
        slider.controlSize = .small
        slider.target = self
        slider.action = action
        row.addSubview(slider)

        let item = NSMenuItem()
        item.view = row
        return item
    }

    /// Places a row's label and slider for the reading direction: label first, then the slider.
    ///
    /// - Parameter mirrorsSlider: Whether the slider itself runs right to left in a right-to-left language.
    private func layoutSliderRow(label: NSTextField, slider: NSSlider, title: String, mirrorsSlider: Bool) {
        let rightToLeft = Localizer.shared.isRightToLeft
        let width = Self.sliderRowWidth

        label.stringValue = title
        label.alignment = rightToLeft ? .right : .left
        label.frame = NSRect(x: rightToLeft ? width - 21 - 70 : 21, y: 6, width: 70, height: 18)

        slider.frame = NSRect(x: rightToLeft ? width - 94 - 140 : 94, y: 4, width: 140, height: 22)
        slider.userInterfaceLayoutDirection = rightToLeft && mirrorsSlider ? .rightToLeft : .leftToRight
        slider.setAccessibilityLabel(title)
        slider.needsDisplay = true
    }

    /// Developer aid: the menu as text, one line per item, to check wording and layout without opening it.
    func debugLines() -> [String] {
        refresh()
        rebuildScreensMenu()

        func lines(of menu: NSMenu, indent: String) -> [String] {
            menu.items.flatMap { item -> [String] in
                if item.isSeparatorItem { return [indent + "--------"] }
                var line = indent
                if let row = item.view {
                    let label = row.subviews.compactMap { $0 as? NSTextField }.first
                    let slider = row.subviews.compactMap { $0 as? NSSlider }.first
                    line += "\(label?.stringValue ?? "?") [slider at \(String(format: "%.2f", slider?.doubleValue ?? 0))"
                    line += ", label x \(Int(label?.frame.minX ?? 0)), slider x \(Int(slider?.frame.minX ?? 0))"
                    line += slider?.userInterfaceLayoutDirection == .rightToLeft ? ", runs right to left]" : ", runs left to right]"
                } else {
                    line += item.title
                    if item.state == .on { line += "  ✓" }
                    if !item.isEnabled { line += "  (dimmed)" }
                    if !item.keyEquivalent.isEmpty { line += "  ⌘" + item.keyEquivalent.uppercased() }
                }
                return [line] + (item.submenu.map { lines(of: $0, indent: indent + "    ") } ?? [])
            }
        }

        guard let menu = statusItem.menu else { return [] }
        let direction = menu.userInterfaceLayoutDirection == .rightToLeft ? "right to left" : "left to right"
        return ["menu laid out \(direction)"] + lines(of: menu, indent: "  ")
    }

    // MARK: - Actions

    @objc private func toggleWeather() {
        settings.isEnabled.toggle()
    }

    @objc private func chooseEffect(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let kind = EffectKind(rawValue: name) else { return }
        settings.effect = kind
        // Choosing a kind of weather is also asking to see it.
        if !settings.isEnabled { settings.isEnabled = true }
    }

    @objc private func intensityChanged() {
        settings.intensity = intensitySlider.doubleValue
    }

    @objc private func windChanged() {
        // Snap to calm near the middle, so it is easy to find.
        let value = windSlider.doubleValue
        settings.wind = abs(value) < 0.06 ? 0 : value
    }

    @objc private func toggleRainbow() {
        settings.rainbowAfterRain.toggle()
    }

    @objc private func toggleWallpaper() {
        settings.changesWallpaper.toggle()
    }

    @objc private func togglePauseOnBattery() {
        settings.pausesOnBattery.toggle()
    }

    @objc private func toggleScreen(_ sender: NSMenuItem) {
        guard let identifier = sender.representedObject as? String else { return }
        settings.setScreen(identifier, enabled: !settings.isScreenEnabled(identifier))
    }

    @objc private func toggleSnowballs() {
        settings.throwsSnowballs.toggle()
    }

    @objc private func toggleAutoPlough() {
        settings.ploughsDockAutomatically.toggle()
    }

    @objc private func sendPlough() {
        winter.sendSnowplough()
    }

    @objc private func toggleSleigh() {
        settings.sleighVisits.toggle()
    }

    @objc private func sendSleigh() {
        winter.sendSleigh()
    }

    @objc private func addSnowman() {
        winter.addSnowman()
    }

    @objc private func removeSnowmen() {
        winter.removeAllSnowmen()
    }

    @objc private func showSettings() {
        openSettings()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    /// A six-armed snowflake drawn in code. Template image, so it follows the menu bar's light or dark look.
    private static func makeIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let armLength: CGFloat = 7.3
            let path = NSBezierPath()
            path.lineWidth = 1.35
            path.lineCapStyle = .round

            for arm in 0..<6 {
                let angle = CGFloat(arm) * .pi / 3 + .pi / 2
                let direction = CGVector(dx: cos(angle), dy: sin(angle))
                path.move(to: center)
                path.line(to: NSPoint(x: center.x + direction.dx * armLength, y: center.y + direction.dy * armLength))

                // Two short barbs partway along each arm.
                let joint = NSPoint(
                    x: center.x + direction.dx * armLength * 0.58,
                    y: center.y + direction.dy * armLength * 0.58
                )
                for side in [-1.0, 1.0] {
                    let barbAngle = angle + CGFloat(side) * .pi / 3.4
                    path.move(to: joint)
                    path.line(to: NSPoint(
                        x: joint.x + cos(barbAngle) * armLength * 0.32,
                        y: joint.y + sin(barbAngle) * armLength * 0.32
                    ))
                }
            }

            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}
