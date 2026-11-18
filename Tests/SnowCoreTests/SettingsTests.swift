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
