import Foundation

/// The weather the app can show.
public enum EffectKind: String, CaseIterable, Sendable {
    case snow
    /// Sleet: rain and snow falling together, which lies as slush.
    case sleet
    case rain
    /// Hailstones, which bounce off whatever they land on.
    case hail
    /// A sandstorm: sand blown nearly flat across the screen, which lies in rippled dunes and
    /// runs off the ends of what it lies on in thin streams.
    case sandstorm
    case leaves
    case sakura
    case fireflies
    /// Shooting stars.
    case meteors
    /// Fog, drifting by in banks.
    case fog
    /// Clouds drifting across a sky that nothing falls from.
    case cloudy
    /// The northern lights.
    case aurora
    /// A clear sky. Nothing falls: by day a few swallows cross it, and at night the stars are out.
    case clear

    /// Weather that belongs to the night, and is painted as night whatever the hour.
    public var isOfTheNight: Bool {
        self == .fireflies || self == .meteors || self == .aurora
    }
}

/// User preferences, stored locally in `UserDefaults`.
///
/// Nothing here leaves the Mac, with one exception that the user has to ask for: while
/// Automatic Weather is set to match real weather, the rounded position of the town they chose
/// is sent to a public weather service, to ask what the weather is there. See `RealWeather`.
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
        case animals
        case wallpaperFollowsClock
        case sounds
        case soundVolume
        case newYearFireworks
        case ramadanLanterns
        case keepsOwnDay
        case ownDayMonth
        case ownDayDay
        case drawsInSnow
        case igloo
        case bestCanThrows
        case bestSkittleThrows
        case tinCans
        case skittles
        case paperBoats
        case flyKite
        case realWeatherPlace
        case clouds
        case snowCondition
        case rainOnGlass
        case mistedGlass
        case garden
        case whirlwinds
        case campfire
        case warmLamp
        case skyCalendar
        case remembersSnow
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
            Key.animals.rawValue: true,
            Key.wallpaperFollowsClock.rawValue: true,
            Key.sounds.rawValue: false,
            Key.soundVolume.rawValue: 0.5,
            Key.newYearFireworks.rawValue: true,
            Key.ramadanLanterns.rawValue: true,
            Key.keepsOwnDay.rawValue: false,
            Key.ownDayMonth.rawValue: 1,
            Key.ownDayDay.rawValue: 1,
            Key.drawsInSnow.rawValue: true,
            Key.tinCans.rawValue: false,
            Key.skittles.rawValue: false,
            Key.paperBoats.rawValue: true,
            Key.flyKite.rawValue: false,
            Key.clouds.rawValue: true,
            Key.snowCondition.rawValue: SnowCondition.ordinary.rawValue,
            Key.rainOnGlass.rawValue: true,
            Key.mistedGlass.rawValue: true,
            Key.garden.rawValue: true,
            Key.whirlwinds.rawValue: true,
            Key.campfire.rawValue: false,
            Key.warmLamp.rawValue: false,
            Key.skyCalendar.rawValue: true,
            Key.remembersSnow.rawValue: true,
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

    /// Lets something fly across the sky every so often: a sleigh while it snows, and in other
    /// weather whatever belongs to it. Kept under the name it had when there was only the sleigh.
    public var flyBys: Bool {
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

    /// The games that are set up, of those there are.
    public var games: Set<KnockGame.Kind> {
        var chosen: Set<KnockGame.Kind> = []
        if tinCans { chosen.insert(.tinCans) }
        if skittles { chosen.insert(.skittles) }
        return chosen
    }

    private static func bestKey(for game: KnockGame.Kind) -> Key {
        switch game {
        case .tinCans: return .bestCanThrows
        case .skittles: return .bestSkittleThrows
        }
    }

    /// The fewest snowballs a game has ever been cleared with. Nil if it never has been.
    public func bestThrows(for game: KnockGame.Kind) -> Int? {
        let best = defaults.integer(forKey: Self.bestKey(for: game).rawValue)
        return best > 0 ? best : nil
    }

    /// Writes down a new best, if it is one. Bookkeeping, not a preference: saved quietly,
    /// without announcing a settings change.
    /// - Returns: Whether it was better than what was written down before.
    @discardableResult
    public func recordThrows(_ count: Int, for game: KnockGame.Kind) -> Bool {
        guard KnockGame.isBetter(count, than: bestThrows(for: game)) else { return false }
        defaults.set(count, forKey: Self.bestKey(for: game).rawValue)
        return true
    }

    /// Where the penguins' igloo stands: the middle of its foot along the bottom of a screen, in
    /// the screen coordinates AppKit uses. Nil while there is none.
    public var igloo: CGPoint? {
        get {
            guard let values = defaults.array(forKey: Key.igloo.rawValue) as? [Double], values.count == 2 else { return nil }
            return CGPoint(x: values[0], y: values[1])
        }
        set {
            guard newValue != igloo else { return }
            if let newValue {
                set([Double(newValue.x), Double(newValue.y)], for: .igloo)
            } else {
                defaults.removeObject(forKey: Key.igloo.rawValue)
                if batchDepth > 0 {
                    changedInBatch = true
                } else {
                    NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
                }
            }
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

    /// An animal comes out in some kinds of weather: a frog in the rain, a hedgehog among the
    /// leaves, butterflies in the blossom, an owl on starry nights.
    public var animals: Bool {
        get { defaults.bool(forKey: Key.animals.rawValue) }
        set { set(newValue, for: .animals) }
    }

    /// Whether the painted wallpaper follows the clock: dawn, day, dusk and night, with the moon
    /// in the phase it is really in. It only does anything while the wallpaper changes with the weather.
    public var wallpaperFollowsClock: Bool {
        get { defaults.bool(forKey: Key.wallpaperFollowsClock.rawValue) }
        set { set(newValue, for: .wallpaperFollowsClock) }
    }

    /// Whether the weather can be heard: rain, hail, wind, crickets, and thunder after lightning.
    /// The app makes the sounds itself. Off unless the user switches it on.
    public var sounds: Bool {
        get { defaults.bool(forKey: Key.sounds.rawValue) }
        set { set(newValue, for: .sounds) }
    }

    /// How loud the sounds are, from 0 to 1.
    public var soundVolume: Double {
        get { min(max(defaults.double(forKey: Key.soundVolume.rawValue), 0), 1) }
        set { set(min(max(newValue, 0), 1), for: .soundVolume) }
    }

    /// Whether fireworks go up after dark on New Year's Eve and New Year's Day.
    public var newYearFireworks: Bool {
        get { defaults.bool(forKey: Key.newYearFireworks.rawValue) }
        set { set(newValue, for: .newYearFireworks) }
    }

    /// Whether a string of lanterns hangs along the top of the screen through Ramadan.
    public var ramadanLanterns: Bool {
        get { defaults.bool(forKey: Key.ramadanLanterns.rawValue) }
        set { set(newValue, for: .ramadanLanterns) }
    }

    /// Whether the user keeps a day of their own, with balloons by day and fireworks after dark.
    public var keepsOwnDay: Bool {
        get { defaults.bool(forKey: Key.keepsOwnDay.rawValue) }
        set { set(newValue, for: .keepsOwnDay) }
    }

    /// The user's own day, which comes round every year. Kept whether or not it is switched on.
    public var ownDay: MonthDay {
        get { MonthDay(month: defaults.integer(forKey: Key.ownDayMonth.rawValue), day: defaults.integer(forKey: Key.ownDayDay.rawValue)) }
        set {
            batch {
                set(newValue.month, for: .ownDayMonth)
                set(newValue.day, for: .ownDayDay)
            }
        }
    }

    /// The occasions the user keeps, as the calendar is to be asked about them.
    public var occasionChoices: OccasionChoices {
        OccasionChoices(newYear: newYearFireworks, ramadan: ramadanLanterns, ownDay: keepsOwnDay ? ownDay : nil)
    }

    /// Whether the pointer leaves furrows in settled snow as it passes through it.
    public var drawsInSnow: Bool {
        get { defaults.bool(forKey: Key.drawsInSnow.rawValue) }
        set { set(newValue, for: .drawsInSnow) }
    }

    /// Whether a stack of tin cans stands on a window while it snows, to be knocked down with snowballs.
    public var tinCans: Bool {
        get { defaults.bool(forKey: Key.tinCans.rawValue) }
        set { set(newValue, for: .tinCans) }
    }

    /// Whether a row of ice skittles stands at the bottom of the screen while it snows, to be bowled at.
    public var skittles: Bool {
        get { defaults.bool(forKey: Key.skittles.rawValue) }
        set { set(newValue, for: .skittles) }
    }

    /// A paper boat floats on a rain puddle that is wide enough for one.
    public var paperBoats: Bool {
        get { defaults.bool(forKey: Key.paperBoats.rawValue) }
        set { set(newValue, for: .paperBoats) }
    }

    /// A kite flies on a string held by the pointer.
    public var flyKite: Bool {
        get { defaults.bool(forKey: Key.flyKite.rawValue) }
        set { set(newValue, for: .flyKite) }
    }

    /// The town whose real weather is shown while Automatic Weather is set to match it. The
    /// user types its name; nothing ever finds out where the Mac itself is.
    public var realWeatherPlace: WeatherPlace? {
        get { WeatherPlace(encoded: defaults.string(forKey: Key.realWeatherPlace.rawValue) ?? "") }
        set { set(newValue?.encoded ?? "", for: .realWeatherPlace) }
    }

    /// Clouds drift across the top of the screen in the kinds of weather that have them: dark over
    /// rain, pale over snow, a few over falling leaves. The Clouds kind of weather has them whatever
    /// this says.
    public var clouds: Bool {
        get { defaults.bool(forKey: Key.clouds.rawValue) }
        set { set(newValue, for: .clouds) }
    }

    /// What the snow is like when it snows: powder, as it usually is, or wet. Sleet lays slush
    /// whatever is chosen here, and slush is never what is chosen.
    public var snowCondition: SnowCondition {
        get {
            let stored = SnowCondition(rawValue: defaults.string(forKey: Key.snowCondition.rawValue) ?? "") ?? .ordinary
            return SnowCondition.choices.contains(stored) ? stored : .ordinary
        }
        set { set((SnowCondition.choices.contains(newValue) ? newValue : .ordinary).rawValue, for: .snowCondition) }
    }

    /// In wet weather drops land on the glass of the screen itself, sit there, and run down it.
    public var rainOnGlass: Bool {
        get { defaults.bool(forKey: Key.rainOnGlass.rawValue) }
        set { set(newValue, for: .rainOnGlass) }
    }

    /// In damp weather the glass of the screen mists over, and the pointer wipes it clear.
    public var mistedGlass: Bool {
        get { defaults.bool(forKey: Key.mistedGlass.rawValue) }
        set { set(newValue, for: .mistedGlass) }
    }

    /// Grass, small flowers and mushrooms come up along the tops of the windows and the Dock after
    /// rain, and frost or a hard shake knocks them back.
    public var garden: Bool {
        get { defaults.bool(forKey: Key.garden.rawValue) }
        set { set(newValue, for: .garden) }
    }

    /// A small whirlwind crosses now and then in snow, a sandstorm, autumn leaves and blossom.
    public var whirlwinds: Bool {
        get { defaults.bool(forKey: Key.whirlwinds.rawValue) }
        set { set(newValue, for: .whirlwinds) }
    }

    /// A campfire burns on the Dock: snow near it melts, and animals come to it.
    public var campfire: Bool {
        get { defaults.bool(forKey: Key.campfire.rawValue) }
        set { set(newValue, for: .campfire) }
    }

    /// A warm lamp goes about with the pointer, and melts the snow it is held near.
    public var warmLamp: Bool {
        get { defaults.bool(forKey: Key.warmLamp.rawValue) }
        set { set(newValue, for: .warmLamp) }
    }

    /// Shooting stars on the nights of the yearly showers, a sky full of stars on the longest night, and a full moon that lights the snow.
    public var skyCalendar: Bool {
        get { defaults.bool(forKey: Key.skyCalendar.rawValue) }
        set { set(newValue, for: .skyCalendar) }
    }

    /// What is lying when the app is closed is still lying when it is opened again, and deeper for the time it went on falling unseen.
    public var remembersSnow: Bool {
        get { defaults.bool(forKey: Key.remembersSnow.rawValue) }
        set { set(newValue, for: .remembersSnow) }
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
