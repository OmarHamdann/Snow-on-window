import AppKit
import SnowCore
import SwiftUI

/// SwiftUI has a type of its own called `Settings`. Throughout the app the name means the app's settings.
typealias Settings = SnowCore.Settings

/// What the settings window shows and changes.
///
/// The window has no copy of the settings: every switch reads and writes the same `Settings` the
/// menu uses, so the two can never disagree. This object's job is to tell the window when to look again.
@MainActor
final class SettingsModel: ObservableObject {
    let settings: Settings
    let actions: WinterMenuActions
    /// What is known of the real weather, for the rows that show it.
    let weather: RealWeatherService
    /// The search for a town to match the weather of.
    let townFinder = TownFinder()
    private let status: () -> OverlayManager.Status
    private let shortcutProblems: () -> [ShortcutAction]
    private let loginItem = LoginItem()
    private var observers: [NSObjectProtocol] = []

    @Published private(set) var screens: [ScreenGeometry] = []
    @Published private(set) var loginState: LoginItem.State = .off
    /// Why macOS refused the last change to "Open at Login", if it did.
    @Published private(set) var loginFailure: String?

    init(
        settings: Settings,
        status: @escaping () -> OverlayManager.Status,
        actions: WinterMenuActions,
        weather: RealWeatherService,
        shortcutProblems: @escaping () -> [ShortcutAction]
    ) {
        self.settings = settings
        self.status = status
        self.actions = actions
        self.weather = weather
        self.shortcutProblems = shortcutProblems

        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: Settings.didChangeNotification, object: settings, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.objectWillChange.send() }
        })
        observers.append(center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        refresh()
    }

    /// Looks again at the things that can change outside the app: the screens, and the login item.
    func refresh() {
        screens = NSScreen.screens.map(ScreenGeometry.init(screen:))
        loginState = loginItem.state
    }

    /// The weather's state changed (started, paused, resumed).
    func statusDidChange() {
        objectWillChange.send()
    }

    var statusText: String { status().localizedDescription }
    var isSnowing: Bool { actions.isSnowing() }
    var snowmanCount: Int { actions.snowmanCount() }
    var penguinCount: Int { actions.penguinCount() }
    /// The keyboard shortcuts macOS would not hand over, if any.
    var refusedShortcuts: [ShortcutAction] { shortcutProblems() }

    var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }

    // MARK: - Bindings

    /// A two-way link between a control and one setting.
    func binding<Value>(_ keyPath: ReferenceWritableKeyPath<Settings, Value>) -> Binding<Value> {
        Binding(
            get: { [settings] in settings[keyPath: keyPath] },
            set: { [settings] in settings[keyPath: keyPath] = $0 }
        )
    }

    /// The ready-made scene the settings amount to, if they are one. Choosing one sets them all.
    var scene: Binding<WeatherScene?> {
        Binding(
            get: { [settings] in WeatherScene.current(in: settings) },
            set: { [actions] in
                if let scene = $0 { actions.chooseScene(scene) }
            }
        )
    }

    /// The month of the user's own day, and the day of that month.
    var ownMonth: Binding<Int> {
        Binding(
            get: { [settings] in settings.ownDay.month },
            // A day the new month has not got becomes its last.
            set: { [settings] in settings.ownDay = MonthDay(month: $0, day: settings.ownDay.day) }
        )
    }

    var ownDayOfMonth: Binding<Int> {
        Binding(
            get: { [settings] in settings.ownDay.day },
            set: { [settings] in settings.ownDay = MonthDay(month: settings.ownDay.month, day: $0) }
        )
    }

    /// What a month is called in the language the app is showing.
    func monthName(_ month: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: Localizer.shared.language.rawValue)
        let names = calendar.standaloneMonthSymbols
        return names.indices.contains(month - 1) ? names[month - 1] : "\(month)"
    }

    /// A day of the month, in that language's own digits.
    func dayName(_ day: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: Localizer.shared.language.rawValue)
        return formatter.string(from: NSNumber(value: day)) ?? "\(day)"
    }

    var wind: Binding<Double> {
        Binding(
            get: { [settings] in settings.wind },
            // Snap to calm near the middle, so it is easy to find.
            set: { [settings] in settings.wind = abs($0) < 0.06 ? 0 : $0 }
        )
    }

    func isScreenEnabled(_ identifier: String) -> Binding<Bool> {
        Binding(
            get: { [settings] in settings.isScreenEnabled(identifier) },
            set: { [settings] in settings.setScreen(identifier, enabled: $0) }
        )
    }

    var opensAtLogin: Binding<Bool> {
        Binding(
            get: { self.loginState != .off },
            set: { self.setOpensAtLogin($0) }
        )
    }

    private func setOpensAtLogin(_ opensAtLogin: Bool) {
        do {
            try loginItem.set(opensAtLogin)
            loginFailure = nil
        } catch {
            loginFailure = error.localizedDescription
        }
        loginState = loginItem.state
    }

    func openLoginItemsSettings() {
        loginItem.openSystemSettings()
    }
}
