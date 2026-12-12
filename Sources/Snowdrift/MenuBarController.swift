import AppKit
import SnowCore

/// What the menu and the settings window need from the rest of the app to act on the weather.
struct WinterMenuActions {
    var isSnowing: () -> Bool
    var snowmanCount: () -> Int
    /// Does one of the things that also has a keyboard shortcut: switch the weather on or off,
    /// throw a snowball, build a snowman and so on.
    var perform: (ShortcutAction) -> Void
    var removeAllSnowmen: () -> Void
    var penguinCount: () -> Int
    /// Whether another grown penguin could drop in just now.
    var canAddPenguin: () -> Bool
    var removeAllPenguins: () -> Void
    /// Does one of the things that have no keyboard shortcut of their own.
    var play: (PlayCommand) -> Void
    /// Whether it could be done just now.
    var canPlay: (PlayCommand) -> Bool
    /// Whether anything flies past in the weather that is showing.
    var canSendFlyBy: () -> Bool
    /// Whether there is weather showing to make a postcard of.
    var canSavePostcard: () -> Bool
    /// Puts a ready-made scene into effect, switching the weather on if it was off.
    var chooseScene: (WeatherScene) -> Void
}

/// The menu bar icon and its menu: what the weather is doing, which weather, how much, and where.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let settings: Settings
    private let status: () -> OverlayManager.Status
    private let winter: WinterMenuActions
    private let openSettings: () -> Void
    private let openAlmanac: () -> Void
    /// What tonight's sky has in it, if anything: a line of its own under the status.
    private let skyLine: () -> String?
    private let skyLineItem = NSMenuItem()
    private let almanacItem = NSMenuItem()
    private let winterItem = NSMenuItem()
    private let snowballsItem = NSMenuItem()
    private let throwSnowballItem = NSMenuItem()
    private let flurryItem = NSMenuItem()
    private let sweepItem = NSMenuItem()
    private let iceItem = NSMenuItem()
    private let autoPloughItem = NSMenuItem()
    private let sendPloughItem = NSMenuItem()
    private let sendFlyByItem = NSMenuItem()
    private let breatheItem = NSMenuItem()
    private let postcardItem = NSMenuItem()
    private let addSnowmanItem = NSMenuItem()
    private let rollSnowballItem = NSMenuItem()
    private let removeSnowmenItem = NSMenuItem()
    private let addPenguinItem = NSMenuItem()
    private let removePenguinsItem = NSMenuItem()
    /// The items for the things that have no keyboard shortcut of their own.
    private var playItems: [PlayCommand: NSMenuItem] = [:]
    /// The items for the on/off choices added in version 3.
    private var switchItems: [PlaySwitch: NSMenuItem] = [:]
    /// The items for the things done at once that came with version 4, each of which has a
    /// keyboard shortcut too.
    private var actionItems: [ShortcutAction: NSMenuItem] = [:]
    private let sightsItem = NSMenuItem()
    private let statusItem: NSStatusItem
    private let statusLine = NSMenuItem()
    private let toggleItem = NSMenuItem()
    private var effectItems: [EffectKind: NSMenuItem] = [:]
    private let scenesItem = NSMenuItem()
    private var sceneItems: [WeatherScene: NSMenuItem] = [:]
    private let nextSceneItem = NSMenuItem()
    private let rhythmItem = NSMenuItem()
    private var rhythmItems: [WeatherRhythm: NSMenuItem] = [:]
    /// What the snow is like: one of these is always ticked.
    private let snowKindItem = NSMenuItem()
    private var snowKindItems: [SnowCondition: NSMenuItem] = [:]
    /// Shown only while real weather is matched: how it stands, and who supplies it.
    private let realSeparator = NSMenuItem.separator()
    private let realStatusItem = NSMenuItem()
    private let realCreditItem = NSMenuItem()
    private let weather: RealWeatherService
    private let gustsItem = NSMenuItem()
    private let clearSnowItem = NSMenuItem()
    private let intensitySlider = NSSlider()
    private let windSlider = NSSlider()
    private let rainbowItem = NSMenuItem()
    private let lightningItem = NSMenuItem()
    private let pointerItem = NSMenuItem()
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
        weather: RealWeatherService,
        openSettings: @escaping () -> Void,
        openAlmanac: @escaping () -> Void,
        skyLine: @escaping () -> String?
    ) {
        self.settings = settings
        self.status = status
        self.winter = winter
        self.weather = weather
        self.openSettings = openSettings
        self.openAlmanac = openAlmanac
        self.skyLine = skyLine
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
        // And another, on the nights when the sky has something of its own in it.
        skyLineItem.isEnabled = false
        skyLineItem.isHidden = true
        menu.addItem(skyLineItem)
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

        scenesItem.submenu = makeScenesMenu()
        menu.addItem(scenesItem)
        rhythmItem.submenu = makeRhythmMenu()
        menu.addItem(rhythmItem)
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
        gustsItem.target = self
        gustsItem.action = #selector(toggleGusts)
        menu.addItem(gustsItem)
        menu.addItem(.separator())

        rainbowItem.target = self
        rainbowItem.action = #selector(toggleRainbow)
        menu.addItem(rainbowItem)

        lightningItem.target = self
        lightningItem.action = #selector(toggleLightning)
        menu.addItem(lightningItem)

        pointerItem.target = self
        pointerItem.action = #selector(togglePointerPlay)
        menu.addItem(pointerItem)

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
        sightsItem.submenu = makeSightsMenu()
        menu.addItem(sightsItem)
        menu.addItem(.separator())

        almanacItem.target = self
        almanacItem.action = #selector(showAlmanac)
        menu.addItem(almanacItem)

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
        observers.append(NotificationCenter.default.addObserver(
            forName: RealWeatherService.didChangeNotification, object: weather, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        applyLanguage()
    }

    /// Puts every title into the language in use and lays the menu out in that language's reading direction.
    func applyLanguage() {
        let direction = Localizer.shared.layoutDirection
        for menu in [
            statusItem.menu, screensItem.submenu, winterItem.submenu, sightsItem.submenu, scenesItem.submenu,
            rhythmItem.submenu, snowKindItem.submenu,
        ] {
            menu?.userInterfaceLayoutDirection = direction
        }

        for (kind, item) in effectItems { item.title = kind.localizedName }
        scenesItem.title = L10n.text("menu.scenes", "Scenes")
        for (scene, item) in sceneItems { item.title = scene.localizedName }
        nextSceneItem.title = ShortcutAction.nextScene.localizedName
        rhythmItem.title = L10n.text("menu.rhythm", "Automatic Weather")
        for (rhythm, item) in rhythmItems { item.title = rhythm.localizedName }
        realCreditItem.title = L10n.text("real.credit", "Weather data by Open-Meteo.com")
        gustsItem.title = L10n.text("menu.gusts", "Gusty Wind")
        gustsItem.toolTip = L10n.text(
            "menu.gusts.tip",
            "Every so often the wind rises for a few seconds and dies away again. While it blows, loose snow comes off the tops of windows and leaves are lifted from where they lie."
        )
        clearSnowItem.title = ShortcutAction.clearSnow.localizedName
        clearSnowItem.toolTip = L10n.text(
            "winter.clearSnow.tip", "Melts away the snow that has settled. Snowmen, snowballs and penguins stay."
        )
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
        lightningItem.title = L10n.text("menu.lightning", "Lightning with Rain")
        pointerItem.title = L10n.text("menu.pointerPlay", "Weather Plays with the Pointer")
        pointerItem.toolTip = L10n.text(
            "menu.pointerPlay.tip",
            "Leaves and petals are swept aside as the pointer passes, and fireflies gather where it rests."
        )
        wallpaperItem.title = L10n.text("menu.wallpaper", "Change Wallpaper with the Weather")
        wallpaperItem.toolTip = L10n.text(
            "menu.wallpaper.tip",
            "Shows a painted wallpaper to match the weather. Your own wallpaper comes back when this is switched off."
        )
        batteryItem.title = L10n.text("menu.pauseOnBattery", "Pause on Battery")
        screensItem.title = L10n.text("menu.screens", "Screens")
        winterItem.title = L10n.text("menu.winter", "Winter Extras")
        snowKindItem.title = L10n.text("menu.snowKind", "Kind of Snow")
        snowKindItem.toolTip = L10n.text(
            "menu.snowKind.tip",
            "Powder is light: the wind blows it about and it packs badly. Wet snow is heavy: it sticks where it lands, stands up steeply, hangs over the edges of windows and packs into bigger snowballs. Sleet lays slush whichever is chosen, and with Match Real Weather the temperature decides."
        )
        for (kind, item) in snowKindItems { item.title = kind.localizedName }
        snowballsItem.title = L10n.text("winter.snowballs", "Throw Snowballs on Click")
        throwSnowballItem.title = ShortcutAction.throwSnowball.localizedName
        throwSnowballItem.toolTip = L10n.text(
            "winter.throwSnowball.tip",
            "A snowball flies in and bursts into loose snow where it lands. One that hits a snowman rocks it."
        )
        flurryItem.title = ShortcutAction.snowballFlurry.localizedName
        autoPloughItem.title = L10n.text("winter.autoPlough", "Snowplough Clears the Dock")
        sendPloughItem.title = L10n.text("winter.sendPlough", "Send Snowplough Now")
        sendFlyByItem.title = ShortcutAction.sendFlyBy.localizedName
        breatheItem.title = ShortcutAction.breatheOnGlass.localizedName
        breatheItem.toolTip = L10n.text(
            "sights.breathe.tip",
            "Mists a patch of the glass over, as breathing on a window does, in any weather: round the pointer when the shortcut is pressed. Write in it with the pointer. It clears by itself in about half a minute."
        )
        postcardItem.title = ShortcutAction.postcard.localizedName
        postcardItem.toolTip = L10n.text(
            "postcard.note",
            "A postcard is a picture of the weather as Snowdrift itself has drawn it: its own painting for a backdrop, a blank pane where each of your windows is, and over them the weather and everything that is out in it. Nothing is taken from your screen, so nothing your windows show is in it, and there is no permission for macOS to ask you for."
        )
        addSnowmanItem.title = L10n.text("winter.buildSnowman", "Build a Snowman")
        sweepItem.title = L10n.text("winter.sweep", "Roll Snowballs with the Pointer")
        sweepItem.toolTip = L10n.text(
            "winter.sweep.tip",
            "Sweep the pointer through settled snow and it rolls up into a snowball, which rolls on when you let it go. Pick one up and let go mid-swing to throw it. Dropped or thrown, it breaks where it lands and falls as snow again."
        )
        iceItem.title = L10n.text("winter.ice", "Icicles and Frost")
        iceItem.toolTip = L10n.text(
            "winter.ice.tip",
            "While snow lies on a window, icicles grow along its bottom edge. Shake the window and they snap off; move it gently and they stay. In a heavy snowfall, frost creeps in from the corners of the screen."
        )
        rollSnowballItem.title = L10n.text("winter.rollSnowball", "Roll a Snowball")
        rollSnowballItem.toolTip = L10n.text(
            "winter.rollSnowball.tip",
            "Drag the snowball along the snow and it grows. Stack three, biggest at the bottom, and they become a snowman."
        )
        removeSnowmenItem.title = L10n.text("winter.removeSnowmen", "Remove All Snowmen")
        addPenguinItem.title = ShortcutAction.addPenguin.localizedName
        addPenguinItem.toolTip = L10n.text(
            "winter.addPenguin.tip",
            "A penguin drops in and waddles about on window tops, the Dock and the bottom of the screen. Drag it to move it, click it for a flap, and right-click to remove it."
        )
        removePenguinsItem.title = L10n.text("winter.removePenguins", "Remove All Penguins")
        for (command, item) in playItems {
            item.title = command.localizedName
            item.toolTip = command.localizedTip
        }
        for (choice, item) in switchItems {
            item.title = choice.localizedName
            item.toolTip = choice.localizedTip
        }
        for (action, item) in actionItems {
            item.title = action.localizedName
            item.toolTip = action.localizedTip
        }
        sightsItem.title = L10n.text("menu.sights", "Sights and Sounds")
        almanacItem.title = L10n.text("menu.almanac", "Almanac…")
        almanacItem.toolTip = L10n.text(
            "menu.almanac.tip",
            "What the sky has in it tonight and what is coming, the deepest the snow has lain, how many snowmen have been built, and the uncommon things that have been seen."
        )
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
        let scene = WeatherScene.current(in: settings)
        for (each, item) in sceneItems { item.state = each == scene ? .on : .off }
        let rhythm = settings.weatherRhythm
        for (each, item) in rhythmItems { item.state = each == rhythm ? .on : .off }
        let snowKind = settings.snowCondition
        for (each, item) in snowKindItems { item.state = each == snowKind ? .on : .off }
        for item in [realSeparator, realStatusItem, realCreditItem] { item.isHidden = rhythm != .real }
        realStatusItem.title = weather.menuLine
        gustsItem.state = settings.gustyWind ? .on : .off
        // Left alone while being dragged, so the knob does not fight the pointer.
        if intensitySlider.doubleValue != settings.intensity { intensitySlider.doubleValue = settings.intensity }
        if windSlider.doubleValue != settings.wind { windSlider.doubleValue = settings.wind }
        rainbowItem.state = settings.rainbowAfterRain ? .on : .off
        lightningItem.state = settings.lightning ? .on : .off
        pointerItem.state = settings.pointerPlay ? .on : .off
        wallpaperItem.state = settings.changesWallpaper ? .on : .off
        batteryItem.state = settings.pausesOnBattery ? .on : .off

        // The extras belong to the snow, so the things that act at once are only offered while it snows.
        let snowing = winter.isSnowing()
        snowballsItem.state = settings.throwsSnowballs ? .on : .off
        sweepItem.state = settings.sweepsSnowballs ? .on : .off
        iceItem.state = settings.iceAndFrost ? .on : .off
        autoPloughItem.state = settings.ploughsDockAutomatically ? .on : .off
        sendPloughItem.isEnabled = snowing
        sendFlyByItem.isEnabled = winter.canSendFlyBy()
        // There is glass to breathe on wherever there is weather showing to make a postcard of.
        breatheItem.isEnabled = winter.canSavePostcard()
        postcardItem.isEnabled = winter.canSavePostcard()
        addSnowmanItem.isEnabled = snowing
        rollSnowballItem.isEnabled = snowing
        throwSnowballItem.isEnabled = snowing
        flurryItem.isEnabled = snowing
        clearSnowItem.isEnabled = snowing
        showShortcut(.toggleWeather, on: toggleItem)
        showShortcut(.nextScene, on: nextSceneItem)
        showShortcut(.clearSnow, on: clearSnowItem)
        showShortcut(.throwSnowball, on: throwSnowballItem)
        showShortcut(.snowballFlurry, on: flurryItem)
        showShortcut(.rollSnowball, on: rollSnowballItem)
        showShortcut(.buildSnowman, on: addSnowmanItem)
        addPenguinItem.isEnabled = winter.canAddPenguin()
        for (command, item) in playItems { item.isEnabled = winter.canPlay(command) }
        // One or the other: there is an igloo to take down, or there is not.
        let hasIgloo = winter.canPlay(.removeIgloo)
        playItems[.buildIgloo]?.isHidden = hasIgloo
        playItems[.removeIgloo]?.isHidden = !hasIgloo
        for (choice, item) in switchItems { item.state = settings[keyPath: choice.setting] ? .on : .off }
        // Those that need snow are offered while it snows, the rest wherever weather is showing.
        for (action, item) in actionItems {
            item.isEnabled = action.needsSnow ? snowing : winter.canSavePostcard()
            showShortcut(action, on: item)
        }
        // The fire and the lamp are switched on and off, and each has a shortcut that does it.
        if let item = switchItems[.campfire] { showShortcut(.lightCampfire, on: item) }
        if let item = switchItems[.warmLamp] { showShortcut(.warmLamp, on: item) }
        showShortcut(.addPenguin, on: addPenguinItem)
        removePenguinsItem.isEnabled = winter.penguinCount() > 0
        showShortcut(.sendSnowplough, on: sendPloughItem)
        showShortcut(.sendFlyBy, on: sendFlyByItem)
        showShortcut(.breatheOnGlass, on: breatheItem)
        showShortcut(.postcard, on: postcardItem)
        removeSnowmenItem.isEnabled = winter.snowmanCount() > 0
        statusLine.title = status().localizedDescription
        let sky = skyLine()
        skyLineItem.title = sky ?? ""
        skyLineItem.isHidden = sky == nil
        // A dimmed icon shows at a glance that the weather is off.
        statusItem.button?.appearsDisabled = !isOn
    }

    /// Shows an item's keyboard shortcut beside it, while shortcuts are switched on.
    private func showShortcut(_ action: ShortcutAction, on item: NSMenuItem) {
        guard settings.keyboardShortcuts else {
            if !item.keyEquivalent.isEmpty { item.keyEquivalent = "" }
            return
        }
        let keys = settings.shortcutKeys
        var held: NSEvent.ModifierFlags = [.control, .option]
        if keys.usesShift { held.insert(.shift) }
        if keys.usesCommand { held.insert(.command) }
        let letter = String(action.key).lowercased()
        if item.keyEquivalent != letter { item.keyEquivalent = letter }
        if item.keyEquivalentModifierMask != held { item.keyEquivalentModifierMask = held }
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

        // What the snow is like comes first: everything below is done with it.
        let kinds = NSMenu()
        kinds.autoenablesItems = false
        for kind in SnowCondition.choices {
            let item = NSMenuItem(title: "", action: #selector(chooseSnowKind(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = kind.rawValue
            kinds.addItem(item)
            snowKindItems[kind] = item
        }
        snowKindItem.submenu = kinds
        menu.addItem(snowKindItem)
        menu.addItem(.separator())

        add(snowballsItem, #selector(toggleSnowballs))
        add(throwSnowballItem, #selector(throwSnowball))
        add(flurryItem, #selector(snowballFlurry))
        menu.addItem(switchItem(.tinCans))
        menu.addItem(switchItem(.skittles))
        menu.addItem(.separator())
        add(autoPloughItem, #selector(toggleAutoPlough))
        add(sendPloughItem, #selector(sendPlough))
        add(clearSnowItem, #selector(clearSnow))
        add(iceItem, #selector(toggleIce))
        menu.addItem(switchItem(.remembersSnow))
        menu.addItem(.separator())
        add(sweepItem, #selector(toggleSweep))
        menu.addItem(switchItem(.snowDrawing))
        add(addSnowmanItem, #selector(addSnowman))
        add(rollSnowballItem, #selector(rollSnowball))
        add(playItem(.dressSnowmen), #selector(play(_:)))
        add(removeSnowmenItem, #selector(removeSnowmen))
        menu.addItem(.separator())
        menu.addItem(actionItem(.buildWithSnowballs))
        add(playItem(.buildWall), #selector(play(_:)))
        add(playItem(.buildArch), #selector(play(_:)))
        add(playItem(.buildLantern), #selector(play(_:)))
        menu.addItem(.separator())
        add(addPenguinItem, #selector(addPenguin))
        add(playItem(.addChick), #selector(play(_:)))
        add(playItem(.buildIgloo), #selector(play(_:)))
        add(playItem(.removeIgloo), #selector(play(_:)))
        add(removePenguinsItem, #selector(removePenguins))
        return menu
    }

    /// What there is to see and hear besides the weather itself, whatever the weather.
    private func makeSightsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(switchItem(.animals))
        menu.addItem(actionItem(.scatterCrumbs))
        menu.addItem(switchItem(.garden))
        menu.addItem(switchItem(.sounds))
        menu.addItem(.separator())
        menu.addItem(switchItem(.clouds))
        menu.addItem(switchItem(.skyCalendar))
        menu.addItem(switchItem(.whirlwinds))
        menu.addItem(actionItem(.sendWhirlwind))
        menu.addItem(.separator())
        menu.addItem(switchItem(.rainOnGlass))
        menu.addItem(switchItem(.mistedGlass))
        breatheItem.target = self
        breatheItem.action = #selector(breatheOnGlass)
        menu.addItem(breatheItem)
        menu.addItem(.separator())
        menu.addItem(switchItem(.flyBys))
        sendFlyByItem.target = self
        sendFlyByItem.action = #selector(sendFlyBy)
        menu.addItem(sendFlyByItem)
        menu.addItem(.separator())
        menu.addItem(switchItem(.kite))
        menu.addItem(switchItem(.paperBoats))
        menu.addItem(actionItem(.throwPaperPlane))
        menu.addItem(actionItem(.blowBubbles))
        menu.addItem(actionItem(.blowDandelion))
        menu.addItem(.separator())
        menu.addItem(switchItem(.campfire))
        menu.addItem(switchItem(.warmLamp))
        menu.addItem(.separator())
        let fireworks = playItem(.fireworks)
        fireworks.target = self
        fireworks.action = #selector(play(_:))
        menu.addItem(fireworks)
        menu.addItem(.separator())
        postcardItem.target = self
        postcardItem.action = #selector(savePostcard)
        menu.addItem(postcardItem)
        let postcards = playItem(.showPostcards)
        postcards.target = self
        postcards.action = #selector(play(_:))
        menu.addItem(postcards)
        return menu
    }

    /// The menu item for one of the on/off choices added in version 3.
    private func switchItem(_ choice: PlaySwitch) -> NSMenuItem {
        if let item = switchItems[choice] { return item }
        let item = NSMenuItem()
        item.representedObject = choice.rawValue
        item.target = self
        item.action = #selector(flip(_:))
        switchItems[choice] = item
        return item
    }

    /// The menu item for one of the things done at once that came with version 4.
    private func actionItem(_ action: ShortcutAction) -> NSMenuItem {
        if let item = actionItems[action] { return item }
        let item = NSMenuItem()
        item.representedObject = action.rawValue
        item.target = self
        item.action = #selector(performAction(_:))
        actionItems[action] = item
        return item
    }

    /// The menu item for one of the things that have no keyboard shortcut of their own.
    private func playItem(_ command: PlayCommand) -> NSMenuItem {
        if let item = playItems[command] { return item }
        let item = NSMenuItem()
        item.representedObject = command.rawValue
        playItems[command] = item
        return item
    }

    /// The ready-made scenes, and the command that moves on to the next one.
    private func makeScenesMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for scene in WeatherScene.allCases {
            let item = NSMenuItem(title: "", action: #selector(chooseScene(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = scene.rawValue
            menu.addItem(item)
            sceneItems[scene] = item
        }
        menu.addItem(.separator())
        nextSceneItem.target = self
        nextSceneItem.action = #selector(nextScene)
        menu.addItem(nextSceneItem)
        return menu
    }

    /// The ways the weather can change by itself; one of them is always ticked.
    private func makeRhythmMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for rhythm in WeatherRhythm.allCases {
            let item = NSMenuItem(title: "", action: #selector(chooseRhythm(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = rhythm.rawValue
            menu.addItem(item)
            rhythmItems[rhythm] = item
        }
        // While real weather is matched: the town and its weather, which opens Settings where
        // the town is chosen, and the credit the weather service asks for, which opens its site.
        menu.addItem(realSeparator)
        realStatusItem.target = self
        realStatusItem.action = #selector(showSettings)
        menu.addItem(realStatusItem)
        realCreditItem.target = self
        realCreditItem.action = #selector(openWeatherCredit)
        menu.addItem(realCreditItem)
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
                if item.isSeparatorItem { return item.isHidden ? [] : [indent + "--------"] }
                var line = indent
                if let row = item.view {
                    let label = row.subviews.compactMap { $0 as? NSTextField }.first
                    let slider = row.subviews.compactMap { $0 as? NSSlider }.first
                    line += "\(label?.stringValue ?? "?") [slider at \(String(format: "%.2f", slider?.doubleValue ?? 0))"
                    line += ", label x \(Int(label?.frame.minX ?? 0)), slider x \(Int(slider?.frame.minX ?? 0))"
                    line += slider?.userInterfaceLayoutDirection == .rightToLeft ? ", runs right to left]" : ", runs left to right]"
                } else {
                    line += item.title
                    if item.isHidden { line += "  (hidden)" }
                    if item.state == .on { line += "  ✓" }
                    if !item.isEnabled { line += "  (dimmed)" }
                    if !item.keyEquivalent.isEmpty {
                        let held = item.keyEquivalentModifierMask
                        line += "  " + (held.contains(.control) ? "⌃" : "") + (held.contains(.option) ? "⌥" : "")
                            + (held.contains(.shift) ? "⇧" : "") + (held.contains(.command) ? "⌘" : "")
                            + item.keyEquivalent.uppercased()
                    }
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
        winter.perform(.toggleWeather)
    }

    @objc private func throwSnowball() {
        winter.perform(.throwSnowball)
    }

    @objc private func snowballFlurry() {
        winter.perform(.snowballFlurry)
    }

    @objc private func chooseEffect(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let kind = EffectKind(rawValue: name) else { return }
        settings.effect = kind
        // Choosing a kind of weather is also asking to see it.
        if !settings.isEnabled { settings.isEnabled = true }
    }

    @objc private func chooseScene(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let scene = WeatherScene(rawValue: name) else { return }
        winter.chooseScene(scene)
    }

    @objc private func nextScene() {
        winter.perform(.nextScene)
    }

    @objc private func chooseSnowKind(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let kind = SnowCondition(rawValue: name) else { return }
        settings.snowCondition = kind
    }

    @objc private func chooseRhythm(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let rhythm = WeatherRhythm(rawValue: name) else { return }
        settings.weatherRhythm = rhythm
        // Real weather needs a town, and the settings window is where one is chosen.
        if rhythm == .real, settings.realWeatherPlace == nil { openSettings() }
    }

    @objc private func openWeatherCredit() {
        guard let address = URL(string: OpenMeteo.creditAddress) else { return }
        NSWorkspace.shared.open(address)
    }

    @objc private func toggleGusts() {
        settings.gustyWind.toggle()
    }

    @objc private func clearSnow() {
        winter.perform(.clearSnow)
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

    @objc private func toggleLightning() {
        settings.lightning.toggle()
    }

    @objc private func togglePointerPlay() {
        settings.pointerPlay.toggle()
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
        winter.perform(.sendSnowplough)
    }

    @objc private func savePostcard() {
        winter.perform(.postcard)
    }

    @objc private func sendFlyBy() {
        winter.perform(.sendFlyBy)
    }

    @objc private func breatheOnGlass() {
        winter.perform(.breatheOnGlass)
    }

    @objc private func addSnowman() {
        winter.perform(.buildSnowman)
    }

    @objc private func toggleSweep() {
        settings.sweepsSnowballs.toggle()
    }

    @objc private func toggleIce() {
        settings.iceAndFrost.toggle()
    }

    @objc private func rollSnowball() {
        winter.perform(.rollSnowball)
    }

    @objc private func removeSnowmen() {
        winter.removeAllSnowmen()
    }

    @objc private func addPenguin() {
        winter.perform(.addPenguin)
    }

    @objc private func removePenguins() {
        winter.removeAllPenguins()
    }

    @objc private func flip(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let choice = PlaySwitch(rawValue: name) else { return }
        settings[keyPath: choice.setting].toggle()
    }

    @objc private func performAction(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let action = ShortcutAction(rawValue: name) else { return }
        winter.perform(action)
    }

    @objc private func play(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let command = PlayCommand(rawValue: name) else { return }
        winter.play(command)
    }

    @objc private func showAlmanac() {
        openAlmanac()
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
