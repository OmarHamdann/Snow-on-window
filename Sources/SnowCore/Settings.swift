import Foundation

/// The weather the app can show.
public enum EffectKind: String, CaseIterable, Sendable {
    case snow
    case rain
    /// Hailstones, which bounce off whatever they land on.
    case hail
    case leaves
    case sakura
    case fireflies
    /// Shooting stars.
    case meteors
}

/// User preferences, stored locally in `UserDefaults`. Nothing here ever leaves the Mac.
public final class Settings {
    public enum Key: String, CaseIterable {
        case isEnabled
        case hidesFromScreenCapture
        case pausesOnBattery
        case effect
        case intensity
        case wind
        case rainbowAfterRain
        case disabledScreens
        case throwsSnowballs
        case ploughsDockAutomatically
        case sleighVisits
        case snowmen
        case changesWallpaper
        case originalWallpapers
        case originalWallpaperFits
        case language
        case lightning
        case pointerPlay
        case sweepsSnowballs
        case keyboardShortcuts
        case shortcutKeys
        case gustyWind
        case weatherRhythm
        case weatherChangedAt
        case penguins
        case iceAndFrost
    }

    /// Posted on the main thread after any value changes. `object` is the `Settings` instance.
    public static let didChangeNotification = Notification.Name("SnowdriftSettingsDidChange")

    public static let intensityRange: ClosedRange<Double> = 0.25...2
    public static let windRange: ClosedRange<Double> = -1...1

    private let defaults: UserDefaults
    /// How many `batch` calls are under way, and whether anything changed during them.
    private var batchDepth = 0
    private var changedInBatch = false

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.isEnabled.rawValue: true,
            Key.hidesFromScreenCapture.rawValue: true,
            Key.pausesOnBattery.rawValue: false,
            Key.effect.rawValue: EffectKind.snow.rawValue,
            Key.intensity.rawValue: 1.0,
            Key.wind.rawValue: 0.1,
            Key.rainbowAfterRain.rawValue: true,
            Key.disabledScreens.rawValue: [String](),
            Key.throwsSnowballs.rawValue: false,
            Key.ploughsDockAutomatically.rawValue: true,
            Key.sleighVisits.rawValue: true,
            Key.changesWallpaper.rawValue: false,
            Key.language.rawValue: AppLanguage.Preference.system.rawValue,
            Key.lightning.rawValue: true,
            Key.pointerPlay.rawValue: true,
            Key.sweepsSnowballs.rawValue: true,
            Key.keyboardShortcuts.rawValue: true,
            Key.shortcutKeys.rawValue: ShortcutModifiers.controlOption.rawValue,
            Key.gustyWind.rawValue: true,
            Key.weatherRhythm.rawValue: WeatherRhythm.off.rawValue,
            Key.iceAndFrost.rawValue: true,
        ])
    }

    /// Whether the weather is showing at all.
    public var isEnabled: Bool {
        get { defaults.bool(forKey: Key.isEnabled.rawValue) }
        set { set(newValue, for: .isEnabled) }
    }

    /// Keeps the overlay out of screenshots and screen sharing where macOS honours the request.
    public var hidesFromScreenCapture: Bool {
        get { defaults.bool(forKey: Key.hidesFromScreenCapture.rawValue) }
        set { set(newValue, for: .hidesFromScreenCapture) }
    }

    /// Stops the effect entirely while on battery, instead of only thinning it out.
    public var pausesOnBattery: Bool {
        get { defaults.bool(forKey: Key.pausesOnBattery.rawValue) }
        set { set(newValue, for: .pausesOnBattery) }
    }

    /// Which weather is showing.
    public var effect: EffectKind {
        get { EffectKind(rawValue: defaults.string(forKey: Key.effect.rawValue) ?? "") ?? .snow }
        set { set(newValue.rawValue, for: .effect) }
    }

    /// How much of it there is: 1 is normal, 0.25 a sprinkle, 2 a storm.
    public var intensity: Double {
        get { clamp(defaults.double(forKey: Key.intensity.rawValue), to: Self.intensityRange) }
        set { set(clamp(newValue, to: Self.intensityRange), for: .intensity) }
    }

    /// Which way and how hard the wind blows: -1 is hard to the left, 0 is calm, 1 is hard to the right.
    public var wind: Double {
        get { clamp(defaults.double(forKey: Key.wind.rawValue), to: Self.windRange) }
        set { set(clamp(newValue, to: Self.windRange), for: .wind) }
    }

    /// Shows a rainbow for a little while when the rain stops.
    public var rainbowAfterRain: Bool {
        get { defaults.bool(forKey: Key.rainbowAfterRain.rawValue) }
        set { set(newValue, for: .rainbowAfterRain) }
    }

    /// Screens the user has switched the weather off on, by their system identifier.
    public var disabledScreens: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.disabledScreens.rawValue) ?? []) }
        set { set(newValue.sorted(), for: .disabledScreens) }
    }

    /// While snowing, a click anywhere throws a snowball at that spot. Off unless the user asks for it.
    public var throwsSnowballs: Bool {
        get { defaults.bool(forKey: Key.throwsSnowballs.rawValue) }
        set { set(newValue, for: .throwsSnowballs) }
    }

    /// Sends the snowplough along the Dock by itself when the snow there gets deep.
    public var ploughsDockAutomatically: Bool {
        get { defaults.bool(forKey: Key.ploughsDockAutomatically.rawValue) }
        set { set(newValue, for: .ploughsDockAutomatically) }
    }

    /// Lets a sleigh fly across the sky every so often while it snows.
    public var sleighVisits: Bool {
        get { defaults.bool(forKey: Key.sleighVisits.rawValue) }
        set { set(newValue, for: .sleighVisits) }
    }

    /// The snowmen the user has put on the desktop, and where each one stands.
    public var snowmen: [PlacedCharacter] {
        get {
            guard let data = defaults.data(forKey: Key.snowmen.rawValue) else { return [] }
            return (try? JSONDecoder().decode([PlacedCharacter].self, from: data)) ?? []
        }
        set {
            guard newValue != snowmen, let data = try? JSONEncoder().encode(newValue) else { return }
            set(data, for: .snowmen)
        }
    }

    /// Puts one of the app's painted wallpapers on the desktop to match the weather. Off unless
    /// the user asks, because it changes their desktop picture.
    public var changesWallpaper: Bool {
        get { defaults.bool(forKey: Key.changesWallpaper.rawValue) }
        set { set(newValue, for: .changesWallpaper) }
    }

    /// The user's own wallpaper on each screen, remembered so it can be put back.
    public var originalWallpapers: [String: URL] {
        get {
            let stored = defaults.dictionary(forKey: Key.originalWallpapers.rawValue) as? [String: String] ?? [:]
            return stored.compactMapValues { URL(string: $0) }
        }
        set {
            let strings = newValue.mapValues(\.absoluteString)
            let current = defaults.dictionary(forKey: Key.originalWallpapers.rawValue) as? [String: String] ?? [:]
            guard strings != current else { return }
            // Bookkeeping, not a preference: saved quietly, without announcing a settings change.
            defaults.set(strings, forKey: Key.originalWallpapers.rawValue)
        }
    }

    /// How the user's own wallpaper was fitted to each screen: its scaling mode, then 1 if it may be cropped.
    public var originalWallpaperFits: [String: [Int]] {
        get { defaults.dictionary(forKey: Key.originalWallpaperFits.rawValue) as? [String: [Int]] ?? [:] }
        set {
            guard newValue != originalWallpaperFits else { return }
            defaults.set(newValue, forKey: Key.originalWallpaperFits.rawValue)
        }
    }

    /// Whether rain comes with the occasional soft flash of lightning.
    public var lightning: Bool {
        get { defaults.bool(forKey: Key.lightning.rawValue) }
        set { set(newValue, for: .lightning) }
    }

    /// Whether the weather reacts to the pointer: leaves and petals are swept aside as it passes,
    /// and fireflies gather where it rests.
    public var pointerPlay: Bool {
        get { defaults.bool(forKey: Key.pointerPlay.rawValue) }
        set { set(newValue, for: .pointerPlay) }
    }

    /// Whether sweeping the pointer through settled snow rolls it up into snowballs.
    public var sweepsSnowballs: Bool {
        get { defaults.bool(forKey: Key.sweepsSnowballs.rawValue) }
        set { set(newValue, for: .sweepsSnowballs) }
    }

    /// Whether the app's key combinations work. They work in every app, so they can be switched off.
    public var keyboardShortcuts: Bool {
        get { defaults.bool(forKey: Key.keyboardShortcuts.rawValue) }
        set { set(newValue, for: .keyboardShortcuts) }
    }

    /// Which keys are held down with a shortcut's letter.
    public var shortcutKeys: ShortcutModifiers {
        get { ShortcutModifiers(rawValue: defaults.string(forKey: Key.shortcutKeys.rawValue) ?? "") ?? .controlOption }
        set { set(newValue.rawValue, for: .shortcutKeys) }
    }

    /// Whether the wind comes in gusts: every so often it blows harder for a few seconds, and
    /// carries loose snow and leaves off the tops of windows.
    public var gustyWind: Bool {
        get { defaults.bool(forKey: Key.gustyWind.rawValue) }
        set { set(newValue, for: .gustyWind) }
    }

    /// Whether icicles grow under the windows that snow lies on, and frost creeps in from the
    /// corners of the screen in a heavy fall.
    public var iceAndFrost: Bool {
        get { defaults.bool(forKey: Key.iceAndFrost.rawValue) }
        set { set(newValue, for: .iceAndFrost) }
    }

    /// Whether the weather changes by itself, and how.
    public var weatherRhythm: WeatherRhythm {
        get { WeatherRhythm(rawValue: defaults.string(forKey: Key.weatherRhythm.rawValue) ?? "") ?? .off }
        set { set(newValue.rawValue, for: .weatherRhythm) }
    }

    /// When the weather last changed by itself.
    public var weatherChangedAt: Date? {
        get {
            let seconds = defaults.double(forKey: Key.weatherChangedAt.rawValue)
            return seconds > 0 ? Date(timeIntervalSince1970: seconds) : nil
        }
        set {
            // Bookkeeping, not a preference: saved quietly, without announcing a settings change.
            if let newValue {
                // As an object, the way every other setting is stored.
                defaults.set(NSNumber(value: newValue.timeIntervalSince1970), forKey: Key.weatherChangedAt.rawValue)
            } else {
                defaults.removeObject(forKey: Key.weatherChangedAt.rawValue)
            }
        }
    }

    /// The penguins the user has put on the desktop, and where each one stands.
    public var penguins: [PlacedCharacter] {
        get {
            guard let data = defaults.data(forKey: Key.penguins.rawValue) else { return [] }
            return (try? JSONDecoder().decode([PlacedCharacter].self, from: data)) ?? []
        }
        set {
            guard newValue != penguins, let data = try? JSONEncoder().encode(newValue) else { return }
            set(data, for: .penguins)
        }
    }

    /// Writes down where the penguins have wandered to: for each one named, its new bottom-left
    /// corner. Which penguins there are stays as it is. Bookkeeping, not a preference: saved
    /// quietly, without announcing a settings change.
    public func movePenguins(to places: [String: CGPoint]) {
        var all = penguins
        var changed = false
        for index in all.indices {
            guard let place = places[all[index].id] else { continue }
            let x = Double(place.x)
            let y = Double(place.y)
            guard all[index].x != x || all[index].y != y else { continue }
            all[index].x = x
            all[index].y = y
            changed = true
        }
        guard changed, let data = try? JSONEncoder().encode(all) else { return }
        defaults.set(data, forKey: Key.penguins.rawValue)
    }

    /// Which language the app's menus and windows use: the Mac's own, or one picked here.
    public var language: AppLanguage.Preference {
        get { AppLanguage.Preference(rawValue: defaults.string(forKey: Key.language.rawValue) ?? "") ?? .system }
        set { set(newValue.rawValue, for: .language) }
    }

    public func isScreenEnabled(_ identifier: String) -> Bool {
        !disabledScreens.contains(identifier)
    }

    public func setScreen(_ identifier: String, enabled: Bool) {
        var disabled = disabledScreens
        if enabled {
            disabled.remove(identifier)
        } else {
            disabled.insert(identifier)
        }
        disabledScreens = disabled
    }

    private func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    /// Makes several changes and announces them once, when all of them are made, so that
    /// nothing acts on a half-changed set of choices.
    public func batch(_ changes: () -> Void) {
        batchDepth += 1
        changes()
        batchDepth -= 1
        guard batchDepth == 0, changedInBatch else { return }
        changedInBatch = false
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    /// Stores a value and announces the change, unless it is the value already stored.
    private func set<Value: Equatable>(_ value: Value, for key: Key) {
        if let current = defaults.object(forKey: key.rawValue) as? Value, current == value { return }
        defaults.set(value, forKey: key.rawValue)
        if batchDepth > 0 {
            changedInBatch = true
        } else {
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }
}
