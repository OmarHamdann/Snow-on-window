import Foundation
import Testing
@testable import SnowCore

/// A `UserDefaults` that keeps everything in a dictionary instead of on disk.
private final class InMemoryDefaults: UserDefaults {
    private var registered: [String: Any] = [:]
    private var stored: [String: Any] = [:]

    init() {
        // The suite name is never used: every read and write below is answered from memory.
        super.init(suiteName: nil)!
    }

    override func register(defaults registrationDictionary: [String: Any]) {
        registered.merge(registrationDictionary) { _, new in new }
    }

    override func object(forKey defaultName: String) -> Any? {
        stored[defaultName] ?? registered[defaultName]
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        stored[defaultName] = value
    }

    override func removeObject(forKey defaultName: String) {
        stored[defaultName] = nil
    }

    override func bool(forKey defaultName: String) -> Bool {
        object(forKey: defaultName) as? Bool ?? false
    }

    override func double(forKey defaultName: String) -> Double {
        object(forKey: defaultName) as? Double ?? 0
    }

    override func string(forKey defaultName: String) -> String? {
        object(forKey: defaultName) as? String
    }

    override func stringArray(forKey defaultName: String) -> [String]? {
        object(forKey: defaultName) as? [String]
    }

    override func data(forKey defaultName: String) -> Data? {
        object(forKey: defaultName) as? Data
    }

    override func dictionary(forKey defaultName: String) -> [String: Any]? {
        object(forKey: defaultName) as? [String: Any]
    }
}

@Suite("Settings")
struct SettingsTests {
    /// A throwaway settings store kept in memory, so tests never touch the real preferences
    /// and leave nothing on disk.
    private func makeDefaults() -> (UserDefaults, String) {
        (InMemoryDefaults(), "unused")
    }

    @Test func snowIsOnAndHiddenFromCaptureByDefault() {
        let (defaults, name) = makeDefaults()
        _ = name

        let settings = Settings(defaults: defaults)
        #expect(settings.isEnabled)
        #expect(settings.hidesFromScreenCapture)
        #expect(!settings.pausesOnBattery)
    }

    @Test func pauseOnBatteryIsStoredAndAnnounced() {
        let (defaults, name) = makeDefaults()
        _ = name
        let settings = Settings(defaults: defaults)

        var announcements = 0
        let observer = NotificationCenter.default.addObserver(
            forName: Settings.didChangeNotification, object: settings, queue: nil
        ) { _ in announcements += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }

        settings.pausesOnBattery = true

        #expect(announcements == 1)
        #expect(Settings(defaults: defaults).pausesOnBattery)
    }

    @Test func theNewWeatherSettingsHaveSensibleDefaults() {
        let (defaults, name) = makeDefaults()
        _ = name
        let settings = Settings(defaults: defaults)

        #expect(settings.effect == .snow)
        #expect(settings.intensity == 1)
        #expect(settings.wind == 0.1)
        #expect(settings.rainbowAfterRain)
        #expect(settings.disabledScreens.isEmpty)
    }

    @Test func theChosenWeatherIsStored() {
        let (defaults, name) = makeDefaults()
        _ = name

        Settings(defaults: defaults).effect = .sakura
        #expect(Settings(defaults: defaults).effect == .sakura)
    }

    @Test func intensityAndWindAreKeptWithinTheirRanges() {
        let (defaults, name) = makeDefaults()
        _ = name
        let settings = Settings(defaults: defaults)

        settings.intensity = 9
        #expect(settings.intensity == 2)
        settings.intensity = 0
        #expect(settings.intensity == 0.25)
        settings.wind = -5
        #expect(settings.wind == -1)
        settings.wind = 0.4
        #expect(settings.wind == 0.4)
    }

    @Test func screensCanBeSwitchedOffAndBackOnOneAtATime() {
        let (defaults, name) = makeDefaults()
        _ = name
        let settings = Settings(defaults: defaults)

        settings.setScreen("A", enabled: false)
        settings.setScreen("B", enabled: false)
        #expect(!settings.isScreenEnabled("A"))
        #expect(settings.isScreenEnabled("C"))
        #expect(Settings(defaults: defaults).disabledScreens == ["A", "B"])

        settings.setScreen("A", enabled: true)
        #expect(settings.isScreenEnabled("A"))
        #expect(settings.disabledScreens == ["B"])
    }

    @Test func settingTheSameValueAgainIsNotAnnounced() {
        let (defaults, name) = makeDefaults()
        _ = name
        let settings = Settings(defaults: defaults)

        var announcements = 0
        let observer = NotificationCenter.default.addObserver(
            forName: Settings.didChangeNotification, object: settings, queue: nil
        ) { _ in announcements += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }

        settings.effect = .rain
        settings.effect = .rain
        settings.wind = 0.5
        settings.wind = 0.5
        settings.setScreen("A", enabled: false)
        settings.setScreen("A", enabled: false)
        #expect(announcements == 3)
    }

    @Test func theWinterExtrasHaveSensibleDefaults() {
        let (defaults, name) = makeDefaults()
        _ = name
        let settings = Settings(defaults: defaults)

        // Throwing snowballs watches for clicks, so it is off until asked for.
        #expect(!settings.throwsSnowballs)
        #expect(settings.ploughsDockAutomatically)
        #expect(settings.sleighVisits)
        #expect(settings.snowmen.isEmpty)
    }

    @Test func snowmenAndWhereTheyStandAreRemembered() {
        let (defaults, name) = makeDefaults()
        _ = name
        let settings = Settings(defaults: defaults)
        let first = PlacedCharacter(id: "a", x: 120, y: 80, variant: 1)
        let second = PlacedCharacter(id: "b", x: 900.5, y: 66, variant: 2)

        settings.snowmen = [first, second]
        #expect(Settings(defaults: defaults).snowmen == [first, second])

        // Dragging one somewhere else.
        var moved = settings.snowmen
        moved[0].x = 400
        settings.snowmen = moved
        #expect(Settings(defaults: defaults).snowmen.first?.x == 400)

        settings.snowmen = []
        #expect(Settings(defaults: defaults).snowmen.isEmpty)
    }

    @Test func savingTheSameSnowmenAgainIsNotAnnounced() {
        let (defaults, name) = makeDefaults()
        _ = name
        let settings = Settings(defaults: defaults)
        settings.snowmen = [PlacedCharacter(id: "a", x: 1, y: 2, variant: 0)]

        var announcements = 0
        let observer = NotificationCenter.default.addObserver(
            forName: Settings.didChangeNotification, object: settings, queue: nil
        ) { _ in announcements += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }

        settings.snowmen = [PlacedCharacter(id: "a", x: 1, y: 2, variant: 0)]
        #expect(announcements == 0)
    }

    @Test func changingTheWallpaperIsOffUntilAskedFor() {
        let (defaults, name) = makeDefaults()
        _ = name
        let settings = Settings(defaults: defaults)
        #expect(!settings.changesWallpaper)
        settings.changesWallpaper = true
        #expect(Settings(defaults: defaults).changesWallpaper)
    }

    @Test func theUsersOwnWallpapersAreRememberedQuietly() {
        let (defaults, name) = makeDefaults()
        _ = name
        let settings = Settings(defaults: defaults)
        var announcements = 0
        let observer = NotificationCenter.default.addObserver(
            forName: Settings.didChangeNotification, object: settings, queue: nil
        ) { _ in announcements += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }

        let picture = URL(fileURLWithPath: "/Users/someone/Pictures/Holiday photo.heic")
        settings.originalWallpapers = ["screen-a": picture]

        #expect(Settings(defaults: defaults).originalWallpapers == ["screen-a": picture])
        // Remembering them is bookkeeping, not a preference change.
        #expect(announcements == 0)
    }

    @Test func aChangeIsStoredAndSurvivesANewInstance() {
        let (defaults, name) = makeDefaults()
        _ = name

        Settings(defaults: defaults).isEnabled = false
        #expect(!Settings(defaults: defaults).isEnabled)
    }

    @Test func lightningAndPointerPlayAreOnUntilSwitchedOff() {
        let (defaults, _) = makeDefaults()
        let settings = Settings(defaults: defaults)
        #expect(settings.lightning)
        #expect(settings.pointerPlay)
        #expect(settings.sweepsSnowballs)

        settings.lightning = false
        settings.pointerPlay = false
        settings.sweepsSnowballs = false
        let again = Settings(defaults: defaults)
        #expect(!again.lightning)
        #expect(!again.pointerPlay)
        #expect(!again.sweepsSnowballs)
    }

    @Test func shootingStarsAreAKindOfWeatherThatIsRemembered() {
        let (defaults, _) = makeDefaults()
        let settings = Settings(defaults: defaults)
        settings.effect = .meteors
        #expect(Settings(defaults: defaults).effect == .meteors)
        #expect(EffectKind.allCases.count == 7)
    }

    @Test func theLanguageFollowsTheMacUntilOneIsPicked() {
        let (defaults, _) = makeDefaults()
        let settings = Settings(defaults: defaults)
        #expect(settings.language == .system)

        settings.language = .arabic
        #expect(Settings(defaults: defaults).language == .arabic)

        settings.language = .system
        #expect(Settings(defaults: defaults).language == .system)
    }

    @Test func aStoredLanguageThatMakesNoSenseFallsBackToTheMacs() {
        let (defaults, _) = makeDefaults()
        defaults.set("klingon", forKey: "language")
        #expect(Settings(defaults: defaults).language == .system)
    }

    @Test func keyboardShortcutsAreOnWithControlAndOptionUntilChanged() {
        let (defaults, _) = makeDefaults()
        let settings = Settings(defaults: defaults)
        #expect(settings.keyboardShortcuts)
        #expect(settings.shortcutKeys == .controlOption)

        settings.keyboardShortcuts = false
        settings.shortcutKeys = .controlOptionCommand
        let again = Settings(defaults: defaults)
        #expect(!again.keyboardShortcuts)
        #expect(again.shortcutKeys == .controlOptionCommand)
    }

    @Test func aStoredChoiceOfShortcutKeysThatMakesNoSenseFallsBackToTheUsualOnes() {
        let (defaults, _) = makeDefaults()
        defaults.set("hyper", forKey: "shortcutKeys")
        #expect(Settings(defaults: defaults).shortcutKeys == .controlOption)
    }

    @Test func aChangeIsAnnouncedOnceAndARepeatIsNot() {
        let (defaults, name) = makeDefaults()
        _ = name
        let settings = Settings(defaults: defaults)

        var announcements = 0
        let observer = NotificationCenter.default.addObserver(
            forName: Settings.didChangeNotification, object: settings, queue: nil
        ) { _ in announcements += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }

        settings.isEnabled = false
        settings.isEnabled = false
        #expect(announcements == 1)

        settings.isEnabled = true
        #expect(announcements == 2)
    }
}

/// Counts the settings changes announced while it is alive.
private final class Announcements {
    private(set) var count = 0
    private var observer: NSObjectProtocol?

    init(of settings: Settings) {
        observer = NotificationCenter.default.addObserver(
            forName: Settings.didChangeNotification, object: settings, queue: nil
        ) { [weak self] _ in self?.count += 1 }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }
}

@Suite("Settings for version 2")
struct VersionTwoSettingsTests {
    private func makeSettings() -> (Settings, UserDefaults) {
        let defaults = InMemoryDefaults()
        return (Settings(defaults: defaults), defaults)
    }

    @Test func gustsAreOnAndTheWeatherStaysPutByDefault() {
        let (settings, _) = makeSettings()
        #expect(settings.gustyWind)
        #expect(settings.weatherRhythm == .off)
        #expect(settings.weatherChangedAt == nil)
        #expect(settings.penguins.isEmpty)
    }

    @Test func theNewChoicesAreRemembered() {
        let (settings, defaults) = makeSettings()
        settings.gustyWind = false
        settings.weatherRhythm = .seasons
        settings.effect = .hail

        let again = Settings(defaults: defaults)
        #expect(!again.gustyWind)
        #expect(again.weatherRhythm == .seasons)
        #expect(again.effect == .hail)
    }

    @Test func aStoredRhythmThatMakesNoSenseCountsAsOff() {
        let (_, defaults) = makeSettings()
        defaults.set("monthly", forKey: "weatherRhythm")
        #expect(Settings(defaults: defaults).weatherRhythm == .off)
    }

    @Test func whenTheWeatherLastChangedIsKeptQuietly() {
        let (settings, defaults) = makeSettings()
        let heard = Announcements(of: settings)
        let moment = Date(timeIntervalSince1970: 1_800_000_000)

        settings.weatherChangedAt = moment
        #expect(Settings(defaults: defaults).weatherChangedAt == moment)
        settings.weatherChangedAt = nil
        #expect(Settings(defaults: defaults).weatherChangedAt == nil)
        // Bookkeeping: nobody is told.
        #expect(heard.count == 0)
    }

    @Test func penguinsAreRememberedAndAnnounced() {
        let (settings, defaults) = makeSettings()
        let heard = Announcements(of: settings)
        let penguin = PlacedCharacter(x: 300, y: 40, variant: 2)

        settings.penguins = [penguin]
        #expect(heard.count == 1)
        #expect(Settings(defaults: defaults).penguins == [penguin])

        // The same again is no change.
        settings.penguins = [penguin]
        #expect(heard.count == 1)
    }

    @Test func whereAPenguinHasWanderedToIsKeptQuietly() {
        let (settings, defaults) = makeSettings()
        let first = PlacedCharacter(x: 300, y: 40, variant: 0)
        let second = PlacedCharacter(x: 500, y: 40, variant: 1)
        settings.penguins = [first, second]
        let heard = Announcements(of: settings)

        settings.movePenguins(to: [first.id: CGPoint(x: 340, y: 220), "nobody": CGPoint(x: 1, y: 1)])

        let saved = Settings(defaults: defaults).penguins
        #expect(saved.count == 2)
        #expect(saved[0].id == first.id)
        #expect(saved[0].origin == CGPoint(x: 340, y: 220))
        #expect(saved[0].variant == 0)
        // The other one is where it was, and nobody was told.
        #expect(saved[1] == second)
        #expect(heard.count == 0)
    }

    @Test func severalChangesMadeTogetherAreAnnouncedOnce() {
        let (settings, _) = makeSettings()
        let heard = Announcements(of: settings)

        settings.batch {
            settings.effect = .rain
            settings.intensity = 1.5
            settings.batch { settings.wind = -0.4 }
            #expect(heard.count == 0)
        }
        #expect(heard.count == 1)
        #expect(settings.effect == .rain)
        #expect(settings.wind == -0.4)

        // Nothing changed, nothing said.
        settings.batch { settings.effect = .rain }
        #expect(heard.count == 1)
    }
}

@Suite("Weather scenes")
struct WeatherSceneTests {
    private func makeSettings() -> Settings {
        Settings(defaults: InMemoryDefaults())
    }

    @Test func everySceneAsksForSomethingTheSettingsAllow() {
        for scene in WeatherScene.allCases {
            let recipe = scene.recipe
            #expect(Settings.intensityRange.contains(recipe.intensity), "\(scene)")
            #expect(Settings.windRange.contains(recipe.wind), "\(scene)")
            // Only rain has lightning to switch on or off.
            #expect((recipe.lightning != nil) == (recipe.effect == .rain), "\(scene)")
        }
    }

    @Test func noTwoScenesAreTheSame() {
        let recipes = WeatherScene.allCases.map(\.recipe)
        for (index, recipe) in recipes.enumerated() {
            #expect(!recipes[(index + 1)...].contains(recipe))
        }
        // And between them they show every kind of weather there is.
        #expect(Set(recipes.map(\.effect)) == Set(EffectKind.allCases))
    }

    @Test func choosingASceneSetsItAllAtOnce() {
        let settings = makeSettings()
        let heard = Announcements(of: settings)

        WeatherScene.thunderstorm.apply(to: settings)

        #expect(heard.count == 1)
        #expect(settings.effect == .rain)
        #expect(settings.intensity == 1.8)
        #expect(settings.wind == 0.45)
        #expect(settings.gustyWind)
        #expect(settings.lightning)
        #expect(WeatherScene.current(in: settings) == .thunderstorm)

        // Choosing the scene already showing changes nothing.
        WeatherScene.thunderstorm.apply(to: settings)
        #expect(heard.count == 1)
    }

    @Test func everySceneIsRecognisedOnceItIsSet() {
        let settings = makeSettings()
        for scene in WeatherScene.allCases {
            scene.apply(to: settings)
            #expect(WeatherScene.current(in: settings) == scene)
        }
    }

    @Test func settingsChangedByHandAreNoSceneAtAll() {
        let settings = makeSettings()
        WeatherScene.blizzard.apply(to: settings)
        settings.intensity = 1.2
        #expect(WeatherScene.current(in: settings) == nil)
        #expect(!WeatherScene.blizzard.matches(settings))
    }

    @Test func aSceneWithoutRainLeavesTheLightningAsItWas() {
        let settings = makeSettings()
        settings.lightning = true
        WeatherScene.blizzard.apply(to: settings)
        #expect(settings.lightning)
        settings.lightning = false
        #expect(WeatherScene.current(in: settings) == .blizzard)
        // A light shower is a shower without it.
        WeatherScene.lightShower.apply(to: settings)
        #expect(!settings.lightning)
    }

    @Test func nextSceneGoesRoundThemAll() {
        var seen: [WeatherScene] = []
        var scene = WeatherScene.allCases[0]
        for _ in WeatherScene.allCases {
            seen.append(scene)
            scene = scene.next
        }
        #expect(Set(seen).count == WeatherScene.allCases.count)
        #expect(scene == WeatherScene.allCases[0])
    }
}

@Suite("Settings for version 3")
struct VersionThreeSettingsTests {
    private func makeSettings() -> (Settings, UserDefaults) {
        let defaults = InMemoryDefaults()
        return (Settings(defaults: defaults), defaults)
    }

    @Test func iciclesAndFrostAreOnUntilSwitchedOff() {
        let (settings, _) = makeSettings()
        #expect(settings.iceAndFrost)
    }

    @Test func switchingThemOffIsRememberedAndAnnouncedOnce() {
        let (settings, defaults) = makeSettings()
        let heard = Announcements(of: settings)

        settings.iceAndFrost = false
        #expect(heard.count == 1)
        #expect(!Settings(defaults: defaults).iceAndFrost)

        // Saying the same again changes nothing, and nobody is told.
        settings.iceAndFrost = false
        #expect(heard.count == 1)
        settings.iceAndFrost = true
        #expect(heard.count == 2)
        #expect(Settings(defaults: defaults).iceAndFrost)
    }
}
